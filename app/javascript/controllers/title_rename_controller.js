import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "button", "form", "field" ]
  static values = { jumpPanelTitle: String }

  edit() {
    this.saved = this.#title.textContent
    this.fieldTarget.value = this.saved
    this.#editing(true)
    this.fieldTarget.focus()
    this.fieldTarget.select()
  }

  cancel(event) {
    if (event.target !== this.fieldTarget || this.formTarget.hidden) return

    event.preventDefault()
    this.#editing(false)
  }

  commit() {
    if (this.formTarget.hidden) return

    const typed = this.#typed
    typed && typed !== this.saved ? this.formTarget.requestSubmit() : this.#editing(false)
  }

  show() {
    this.#name(this.#typed)
    this.#editing(false)
  }

  settle({ detail: { success } }) {
    if (!success) this.#name(this.saved)
  }

  #name(title) {
    const shown = this.#title.textContent
    if (document.title.includes(shown)) document.title = document.title.replace(shown, title)
    this.#title.textContent = title
    this.#jumpPanelTitles.forEach(name => name.textContent = title)
  }

  #editing(editing) {
    const focused = this.element.contains(document.activeElement)
    this.buttonTarget.hidden = editing
    this.formTarget.hidden = !editing
    if (!editing && focused) this.buttonTarget.focus()
  }

  get #typed() {
    return this.fieldTarget.value.trim()
  }

  get #title() {
    return this.buttonTarget.firstElementChild
  }

  get #jumpPanelTitles() {
    return document.querySelectorAll(`[id="${this.jumpPanelTitleValue}"]`)
  }
}
