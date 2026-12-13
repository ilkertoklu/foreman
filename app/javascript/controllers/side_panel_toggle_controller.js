import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static outlets = [ "side-panel" ]

  sidePanelOutletConnected(panel) {
    this.#expanded(panel.shown)
  }

  toggle(event) {
    if (!this.hasSidePanelOutlet) return

    event.preventDefault()
    this.sidePanelOutlet.toggle()
  }

  reflect({ target, detail: { shown } }) {
    if (!this.hasSidePanelOutlet || target !== this.sidePanelOutletElement) return

    const focusLeftInside = !shown && target.contains(document.activeElement)
    this.#expanded(shown)
    if (focusLeftInside && this.element.checkVisibility()) this.element.focus({ preventScroll: true })
  }

  #expanded(shown) {
    this.element.ariaExpanded = String(shown)
  }
}
