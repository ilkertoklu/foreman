import { Controller } from "@hotwired/stimulus"

const SHORTCUTS = { a: "approve", d: "deny", e: "draft", w: "why", z: "snooze", s: "skip", o: "open" }
const SHIFTED_SHORTCUTS = { a: "approveInChat" }

export default class extends Controller {
  static targets = [ "card", "approve", "approveInChat", "deny", "draft", "why", "snooze", "skip", "open", "option", "previous", "next" ]

  cardTargetConnected(card) {
    if (!document.activeElement || document.activeElement === document.body) card.focus({ preventScroll: true })
  }

  shortcut(event) {
    if (event.defaultPrevented || event.repeat || event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return
    if (event.target.closest("input, textarea, select, [contenteditable], dialog, [popover]")) return

    const key = event.key.toLowerCase()
    const name = (event.shiftKey && SHIFTED_SHORTCUTS[key]) || SHORTCUTS[key]
    const target = /^[1-9]$/.test(event.key) ? this.optionTargets[event.key - 1] : name && this.targets.find(name)
    if (target?.checkVisibility()) {
      event.preventDefault()
      if (name === "draft") return this.#edit(target)

      target.click()
      if (name === "why") target.focus()
    }
  }

  approve(event) {
    if (this.hasApproveTarget) {
      event.preventDefault()
      this.approveTarget.click()
    }
  }

  step(by) {
    const neighbour = this.targets.find(by > 0 ? "next" : "previous")
    if (!neighbour) return false

    neighbour.click()
  }

  next() {
    this.step(1)
  }

  previous() {
    this.step(-1)
  }

  #edit(draft) {
    draft.focus()
    draft.setSelectionRange(draft.value.length, draft.value.length)
  }
}
