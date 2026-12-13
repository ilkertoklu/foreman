import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "source", "button", "label" ]
  static values = { copied: String }

  async copy() {
    await navigator.clipboard.writeText(this.sourceTarget.value ?? this.sourceTarget.innerText)

    this.label ??= this.#labelElement.textContent
    this.#labelElement.textContent = this.copiedValue
    if (this.hasButtonTarget) this.buttonTarget.toggleAttribute("data-copied", true)
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.reset(), 2000)
  }

  reset() {
    clearTimeout(this.timeout)
    if (this.label) this.#labelElement.textContent = this.label
    if (this.hasButtonTarget) this.buttonTarget.removeAttribute("data-copied")
  }

  disconnect() {
    clearTimeout(this.timeout)
  }

  get #labelElement() {
    return this.hasLabelTarget ? this.labelTarget : this.buttonTarget
  }
}
