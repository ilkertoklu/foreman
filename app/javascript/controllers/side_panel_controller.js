import { Controller } from "@hotwired/stimulus"
import { setCookie } from "helpers/cookie_helpers"

const DOCKED = "(width >= 64rem)"
const DRAG_START = 4
const DRAGGED_AWAY = 1 / 3
const FLICK_SPEED = 0.5

export default class extends Controller {
  static targets = [ "hide", "grip" ]
  static classes = [ "open", "moving", "dragging" ]
  static values = { cookie: String }

  #docking = window.matchMedia(DOCKED)

  connect() {
    this.#docking.addEventListener("change", this.#dockedOrNot)
    this.announce()
  }

  disconnect() {
    this.#docking.removeEventListener("change", this.#dockedOrNot)
  }

  toggle() {
    if (this.#docked) {
      this.#dockedOpen ? this.close() : this.open()
    } else if (this.#sheet) {
      this.element.togglePopover()
    }
  }

  open() {
    this.#move(true)
    if (!document.activeElement?.checkVisibility()) this.hideTarget.focus({ preventScroll: true })
  }

  close() {
    if (!this.#docked) return this.element.hidePopover?.()

    this.#move(false)
  }

  announce() {
    this.dispatch("changed", { detail: { shown: this.shown } })
  }

  grab(event) {
    if (this.#docked || !this.#sheetOpen || event.button !== 0) return
    if (event.target.closest("button, a, input, [role=tab]") && !this.gripTargets.includes(event.target)) return

    const start = { y: event.clientY, time: event.timeStamp }
    const height = this.element.getBoundingClientRect().height
    let dragging = false

    const follow = ({ clientY }) => {
      const offset = Math.max(0, clientY - start.y)
      if (!dragging && offset < DRAG_START) return

      dragging = true
      this.element.classList.add(this.draggingClass)
      this.element.style.setProperty("--side-panel-drag", `${offset}px`)
    }

    const release = ({ clientY, timeStamp }) => {
      removeEventListener("pointermove", follow)
      removeEventListener("pointerup", release)
      removeEventListener("pointercancel", release)
      if (!dragging) return

      const offset = clientY - start.y
      const flicked = offset / Math.max(1, timeStamp - start.time) > FLICK_SPEED
      this.element.classList.remove(this.draggingClass)
      this.element.style.removeProperty("--side-panel-drag")
      if (offset > height * DRAGGED_AWAY || flicked) this.element.hidePopover()
    }

    addEventListener("pointermove", follow)
    addEventListener("pointerup", release)
    addEventListener("pointercancel", release)
  }

  get shown() {
    if (this.#docked) return this.#dockedOpen
    return this.#sheet ? this.#sheetOpen : true
  }

  #move(open) {
    if (window.matchMedia("(prefers-reduced-motion: no-preference)").matches) {
      this.element.classList.add(this.movingClass)
      this.element.addEventListener("transitionend", () => this.element.classList.remove(this.movingClass), { once: true })
    }
    this.element.classList.toggle(this.openClass, open)
    setCookie(this.cookieValue, open ? "open" : "closed")
    this.announce()
  }

  #dockedOrNot = () => {
    if (this.#docked && this.#sheetOpen) this.element.hidePopover()
    this.announce()
  }

  get #docked() {
    return this.#docking.matches
  }

  get #dockedOpen() {
    return this.element.classList.contains(this.openClass)
  }

  get #sheet() {
    return this.element.hasAttribute("popover")
  }

  get #sheetOpen() {
    return this.#sheet && this.element.matches(":popover-open")
  }
}
