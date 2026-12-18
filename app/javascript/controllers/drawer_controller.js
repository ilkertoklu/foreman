import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  #inerted = []
  #role
  #focusedBefore

  disconnect() {
    this.#release()
  }

  close() {
    if (this.element.matches(":popover-open")) this.element.hidePopover()
  }

  closeWithoutButton() {
    if (!this.#opener?.getClientRects().length) this.close()
  }

  beforeToggle(event) {
    if (event.newState === "open") this.#focusedBefore = this.element.contains(document.activeElement) ? null : document.activeElement
    else this.#release()
  }

  toggled(event) {
    if (event.newState === "open") {
      this.#shelter()
      if (!this.element.contains(document.activeElement)) this.#focusables.at(0)?.focus()
    } else {
      this.#returnFocus()
    }
  }

  keepSheltered(event) {
    const { target, detail: { attributeName } } = event
    const pageBehind = attributeName === "inert" && this.#inerted.includes(target)
    const modalMark = target === this.element && this.#role !== undefined && [ "role", "aria-modal" ].includes(attributeName)
    if (pageBehind || modalMark) event.preventDefault()
  }

  closeOnTabbingOut(event) {
    if (event.key !== "Tab" || !this.element.matches(":popover-open")) return

    if (document.activeElement === (event.shiftKey ? this.#focusables.at(0) : this.#focusables.at(-1))) {
      event.preventDefault()
      this.close()
    }

    setTimeout(() => {
      if (!this.element.contains(document.activeElement)) this.close()
    })
  }

  #shelter() {
    this.#release()
    this.#role = this.element.getAttribute("role")
    this.element.setAttribute("role", "dialog")
    this.element.setAttribute("aria-modal", "true")

    for (let node = this.element; node.parentElement && node !== document.body; node = node.parentElement) {
      for (const sibling of node.parentElement.children) {
        if (sibling === node || sibling.inert) continue

        sibling.inert = true
        this.#inerted.push(sibling)
      }
    }
  }

  #release() {
    this.#inerted.forEach(element => element.inert = false)
    this.#inerted = []

    if (this.#role === undefined) return
    this.#role === null ? this.element.removeAttribute("role") : this.element.setAttribute("role", this.#role)
    this.element.removeAttribute("aria-modal")
    this.#role = undefined
  }

  #returnFocus() {
    const focused = document.activeElement
    if (focused && focused !== document.body && !this.element.contains(focused)) return

    const returnPoint = [ this.#focusedBefore, this.#opener ].find(element => element?.isConnected && element !== document.body && element.checkVisibility())
    returnPoint?.focus({ preventScroll: true })
    this.#focusedBefore = null
  }

  get #opener() {
    return document.querySelector(`[popovertarget="${this.element.id}"]:not([popovertargetaction="hide"])`)
  }

  get #focusables() {
    return [ ...this.element.querySelectorAll("a[href], button:not([disabled]), input:not([disabled], [type=hidden]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex='-1'])") ]
      .filter(element => element.getClientRects().length)
  }
}
