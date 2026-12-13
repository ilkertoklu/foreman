import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static targets = [ "title", "description", "accept" ]
  static classes = [ "destructive", "destructiveSubmitter" ]
  static values = { acceptLabel: String }

  connect() {
    Turbo.config.forms.confirm = (message, form, submitter) => this.ask(message, form, submitter)
  }

  ask(message, form, submitter) {
    const [ title, ...rest ] = message.split(/(?<=\?)\s+/)
    this.titleTarget.textContent = title
    this.descriptionTarget.textContent = rest.join(" ")
    this.descriptionTarget.hidden = rest.length === 0
    this.acceptTarget.textContent = this.#label(submitter)
    this.acceptTarget.classList.toggle(this.destructiveClass, this.#destructive(form, submitter))
    this.element.showModal()

    return new Promise(resolve => { this.resolve = resolve })
  }

  accept() { this.#answer(true) }
  cancel() { this.#answer(false) }
  closed() { this.#answer(false) }

  closeOnBackdrop(event) {
    if (event.target === this.element) this.cancel()
  }

  #answer(answer) {
    const resolve = this.resolve
    this.resolve = null
    if (this.element.open) this.element.close()
    resolve?.(answer)
  }

  #label(submitter) {
    return submitter?.textContent.trim() || submitter?.getAttribute("aria-label") || this.acceptLabelValue
  }

  #destructive(form, submitter) {
    return this.destructiveSubmitterClasses.some(name => submitter?.classList?.contains(name)) ||
      form.querySelector("input[name=_method][value=delete]") !== null
  }
}
