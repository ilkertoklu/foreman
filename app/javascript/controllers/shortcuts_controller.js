import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const PLACES = { d: "decisions", c: "chats", a: "agents", p: "projects", ",": "settings" }
const SECOND_KEY_WAIT = 1500
const TYPED_INTO = "textarea, select, input:not([type=checkbox], [type=radio], [type=button], [type=submit], [type=reset])"

let placeAwaitedUntil = 0

export default class extends Controller {
  static targets = [ "overlay", "composer" ]
  static outlets = [ "jump-panel", "decisions", "side-panel" ]
  static values = { paths: Object }

  press(event) {
    if (event.defaultPrevented || event.isComposing) return

    const action = this.#chord(event) ?? (this.#free(event) ? this.#singleKey(event) : null)
    if (action && action() !== false) event.preventDefault()
  }

  #chord(event) {
    const command = (event.metaKey || event.ctrlKey) && !event.altKey
    const option = event.altKey && !event.metaKey && !event.ctrlKey

    if (option && event.code === "KeyN") return () => this.#visit("new_chat")
    if (option && event.code === "KeyA") return () => this.#visit("new_agent")
    if (command && event.key === "/") return () => this.#write()
    if (event.key === "?" && this.#overlay.open && this.#singleKeysOn) return () => this.#overlay.close()
    if (event.key === "Escape" && this.#typing(event) && !event.target.closest("dialog, :popover-open") && !this.#listOpenFrom(event.target)) return () => event.target.blur()
  }

  #singleKey(event) {
    const character = event.key.length === 1
    if (character && !this.#singleKeysOn) return

    const key = character ? event.key.toLowerCase() : event.key

    if (performance.now() < placeAwaitedUntil) {
      placeAwaitedUntil = 0
      return PLACES[key] && (() => this.#visit(PLACES[key]))
    }
    if (event.altKey) {
      if (key === "ArrowDown") return () => this.jumpPanelOutlet.visitNeighbourChat(1)
      if (key === "ArrowUp") return () => this.jumpPanelOutlet.visitNeighbourChat(-1)
      if (key.length > 1 || /\p{L}/u.test(key)) return
    }

    switch (key) {
      case "?": return () => this.#overlay.showModal()
      case "/": return () => this.jumpPanelOutlet.search(event)
      case "n": return () => this.#visit("new_chat")
      case "a": return this.hasDecisionsOutlet ? null : () => this.#visit("new_agent")
      case "]": return this.hasSidePanelOutlet ? () => this.sidePanelOutlet.toggle() : null
      case "c": return () => this.#write()
      case "g": return () => this.#waitForPlace()
      case "j": return () => this.#step(1)
      case "k": return () => this.#step(-1)
      case ".": return () => this.jumpPanelOutlet.openRowMenu()
      case "ArrowRight": return () => this.jumpPanelOutlet.openFocusedProject(true)
      case "ArrowLeft": return () => this.jumpPanelOutlet.openFocusedProject(false)
    }
  }

  #free(event) {
    const command = event.metaKey || (event.ctrlKey && !event.altKey)
    return !command && !this.#typing(event) && !event.target.closest?.("dialog, .menu") && !document.querySelector("dialog:modal")
  }

  #typing(event) {
    return event.target.isContentEditable || event.target.matches?.(TYPED_INTO)
  }

  #listOpenFrom(field) {
    const list = field.getAttribute("aria-controls")
    return Boolean(list && document.getElementById(list)?.closest(":popover-open"))
  }

  #visit(place) {
    Turbo.visit(this.pathsValue[place])
  }

  #write() {
    const composer = this.composerTargets.find(field => field.checkVisibility())
    if (!composer) return false

    composer.focus()
  }

  #step(by) {
    return this.hasDecisionsOutlet ? this.decisionsOutlet.step(by) : this.jumpPanelOutlet.step(by)
  }

  #waitForPlace() {
    placeAwaitedUntil = performance.now() + SECOND_KEY_WAIT
  }

  get #singleKeysOn() {
    return this.overlayTarget.dataset.singleKeys === "true"
  }

  get #overlay() {
    return this.overlayTarget.querySelector("dialog")
  }
}
