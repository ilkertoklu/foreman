import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.reachWideTables = this.reachWideTables.bind(this)
    this.mutations = new MutationObserver(this.reachWideTables)
    this.mutations.observe(this.element, { childList: true, subtree: true })
    this.resizes = new ResizeObserver(this.reachWideTables)
    this.resizes.observe(this.element)
  }

  disconnect() {
    this.mutations.disconnect()
    this.resizes.disconnect()
  }

  keepOwnAttributes(event) {
    const { target, detail: { attributeName } } = event
    if ((target instanceof HTMLDetailsElement && attributeName === "open") ||
        (target instanceof HTMLTableElement && attributeName === "tabindex")) event.preventDefault()
  }

  reachWideTables() {
    for (const table of this.element.querySelectorAll(".prose table")) {
      if (table.scrollWidth > table.clientWidth) table.tabIndex = 0
      else table.removeAttribute("tabindex")
    }
  }
}
