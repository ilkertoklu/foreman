import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "trigger", "menu", "item" ]

  noteFocus(event) {
    this.#closingWithFocusInside = event.newState === "closed" && this.menuTarget.contains(document.activeElement)
  }

  toggled(event) {
    if (event.newState === "open") {
      this.#opener = event.source ?? this.triggerTarget
      this.#pointerMoved = false
      this.menuTarget.classList.toggle("menu--above", this.#opensAbove)
      this.#nameAfter(this.#opener)
      this.#opener.matches(":focus-visible") ? this.#opening?.focus() : this.menuTarget.focus()
    } else {
      this.#returnFocus()
    }
  }

  close() {
    this.menuTarget.hidePopover()
  }

  navigate(event) {
    const items = this.#items
    const index = items.indexOf(document.activeElement)

    switch (event.key) {
      case "ArrowDown": items[(index + 1) % items.length]?.focus(); break
      case "ArrowUp": items.at(index < 0 ? -1 : index - 1)?.focus(); break
      case "Home": items[0]?.focus(); break
      case "End": items.at(-1)?.focus(); break
      case "ArrowLeft": case "ArrowRight": if (!event.target.matches("input[type=radio]")) return; break
      default: return
    }

    event.preventDefault()
  }

  closeOnTabbingOut(event) {
    if (event.key !== "Tab" || event.defaultPrevented) return

    setTimeout(() => {
      if (!this.menuTarget.contains(document.activeElement) && this.menuTarget.matches(":popover-open")) this.close()
    })
  }

  focusPointedItem(event) {
    if (event.pointerType !== "mouse" || !this.#focusFollowsPointer) return

    this.#pointerMoved = true
    const item = this.#items.find(item => (item.labels?.[0] ?? item).contains(event.target))
    const target = item ?? this.menuTarget
    if (document.activeElement !== target) target.focus({ preventScroll: true })
  }

  releasePointedItem(event) {
    if (event.pointerType === "mouse" && this.#pointerMoved && this.#focusFollowsPointer) this.menuTarget.focus({ preventScroll: true })
    this.#pointerMoved = false
  }

  #opener
  #pointerMoved = false
  #closingWithFocusInside = false

  #returnFocus() {
    const focused = document.activeElement
    const lost = focused === document.body || this.menuTarget.contains(focused)
    if (this.#closingWithFocusInside && lost) this.#returnPoint?.focus()
  }

  #nameAfter(opener) {
    opener.id ||= `${this.menuTarget.id}_trigger`
    this.menuTarget.setAttribute("aria-labelledby", opener.id)
  }

  get #focusFollowsPointer() {
    const focused = document.activeElement
    return this.menuTarget.contains(focused) && !focused.matches("input:not([type=checkbox], [type=radio]), textarea, select, [contenteditable]")
  }

  get #returnPoint() {
    const shown = [ this.#opener, this.triggerTarget ].find(element => element?.checkVisibility())
    const menuOfOpener = this.#opener?.closest("[popover]")
    return shown ?? (menuOfOpener && document.querySelector(`[popovertarget="${menuOfOpener.id}"]`))
  }

  get #opensAbove() {
    return this.menuTarget.getBoundingClientRect().bottom <= this.#opener.getBoundingClientRect().top
  }

  get #opening() {
    return this.#items.find(item => item.ariaCurrent === "page" || item.matches("input[type=radio]:checked")) ?? this.#items[0]
  }

  get #items() {
    return this.itemTargets.filter(item => !item.disabled && item.ariaDisabled !== "true" && item.checkVisibility())
  }
}
