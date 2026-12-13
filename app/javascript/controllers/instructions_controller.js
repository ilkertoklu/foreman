import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "input", "meter", "share", "start" ]
  static values = { starter: String }

  update() {
    const length = this.inputTarget.value.length
    const limit = this.inputTarget.maxLength

    this.meterTarget.value = length
    this.shareTarget.textContent = Math.ceil(length * 100 / limit)
    this.startTarget.hidden = length > 0
  }

  start() {
    this.inputTarget.value = this.starterValue
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
    const firstLine = this.starterValue.indexOf("\n") + 1
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(firstLine, firstLine)
    this.inputTarget.scrollTop = 0
  }
}
