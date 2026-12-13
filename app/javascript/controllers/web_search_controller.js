import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "switch", "price", "checkbox", "pill", "note", "notePrice", "input" ]

  connect() {
    this.show()
  }

  update({ params: { offered, price } }) {
    if (!this.hasSwitchTarget) return

    this.switchTarget.hidden = !offered
    if (this.hasPriceTarget) this.priceTarget.textContent = price || ""
    if (this.hasNotePriceTarget) this.notePriceTarget.textContent = price || ""
    this.show()
  }

  show() {
    if (!this.hasPillTarget) return

    const on = this.checkboxTarget.checked && !this.switchTarget.hidden
    this.pillTarget.hidden = !on
    if (this.hasNoteTarget) this.noteTarget.hidden = !on
  }

  turnOff() {
    this.checkboxTarget.checked = false
    this.show()
    this.inputTarget.focus()
  }
}
