import { Controller } from "@hotwired/stimulus"

const TYPED = "textarea, input:not([type=checkbox], [type=radio], [type=file], [type=range], [type=color])"

export default class extends Controller {
  static targets = [ "form", "status", "announcement", "error", "message" ]
  static values = { delay: { type: Number, default: 600 }, saving: String, saved: String, refused: String, unreachable: String }

  #unsent = new Set()
  #sending = null
  #requesting = false
  #timer

  disconnect() {
    this.saveBeforeLeaving()
  }

  input({ target }) {
    const form = this.#formOf(target)
    if (!form || !target.matches(TYPED)) return

    this.#unsent.add(form)
    if (this.#savesOnLeave(target)) clearTimeout(this.#timer)
    else this.#submitSoon()
  }

  change({ target }) {
    const form = this.#formOf(target)
    if (!form || (this.#savesOnLeave(target) && target === document.activeElement)) return

    if (!target.matches(TYPED)) this.#unsent.add(form)
    this.#submitNext()
  }

  leave({ target }) {
    if (this.#savesOnLeave(target)) this.#submitNext()
  }

  holdWhileSending(event) {
    const form = this.#formOf(event.target)
    if (form && this.#sending && !this.#requesting) {
      event.preventDefault()
      this.#unsent.add(form)
    }
  }

  sending({ target }) {
    if (!this.formTargets.includes(target)) return

    this.#unsent.delete(target)
    this.#sending = target
    this.statusTarget.textContent = this.savingValue
    this.statusTarget.dataset.state = "saving"
  }

  sent({ target, detail: { success, fetchResponse, error } }) {
    if (target !== this.#sending) return

    this.#sending = null
    this.errorTarget.hidden = !error
    if (!fetchResponse) this.#unsent.add(target)

    if (error) {
      this.statusTarget.textContent = this.messageTarget.textContent = ""
      requestAnimationFrame(() => { this.messageTarget.textContent = this.unreachableValue })
    } else {
      if (fetchResponse) this.#report(success ? this.savedValue : this.refusedValue)
      if (this.#unsent.size) this.#submitSoon()
    }
  }

  retry() {
    this.#submitNext()
  }

  keepUnsent(event) {
    if (this.#unsent.has(event.target)) event.preventDefault()
  }

  keepTyped(event) {
    if (event.detail.attributeName === "value" && event.target === document.activeElement) event.preventDefault()
  }

  saveBeforeLeaving() {
    clearTimeout(this.#timer)
    new Set([ ...this.#unsent, this.#sending ]).forEach(form => form && navigator.sendBeacon(form.action, new FormData(form)))
    this.#unsent.clear()
  }

  #submitSoon() {
    clearTimeout(this.#timer)
    this.#timer = setTimeout(() => this.#submitNext(), this.delayValue)
  }

  #submitNext() {
    clearTimeout(this.#timer)
    const [ form ] = this.#unsent
    if (!form || this.#sending) return

    this.#unsent.delete(form)
    this.#sending = form
    this.#requesting = true
    form.requestSubmit()
    this.#requesting = false
  }

  #report(text) {
    this.statusTarget.textContent = text
    this.statusTarget.dataset.state = text === this.savedValue ? "saved" : "refused"
    if (document.activeElement?.matches(TYPED)) return

    this.announcementTarget.textContent = ""
    requestAnimationFrame(() => { this.announcementTarget.textContent = text })
  }

  #savesOnLeave(field) {
    return field.hasAttribute("data-autosave-on-leave")
  }

  #formOf(element) {
    const form = element instanceof HTMLFormElement ? element : element.form
    return this.formTargets.includes(form) ? form : null
  }
}
