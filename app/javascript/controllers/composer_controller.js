import { Controller } from "@hotwired/stimulus"

let pageOnScreen = location.pathname
let arrivedFromAnotherPage = true
let sentFromHere = false

addEventListener("turbo:visit", ({ detail: { url } }) => arrivedFromAnotherPage = new URL(url).pathname !== pageOnScreen)
addEventListener("turbo:load", () => pageOnScreen = location.pathname)

export default class extends Controller {
  static targets = [ "input", "files", "send" ]
  static values = { focusOnArrival: { type: Boolean, default: true } }

  #caretAwaitsFocus = false

  connect() {
    this.#caretAwaitsFocus = this.inputTarget.value.length > 0
    if (document.activeElement === this.inputTarget) {
      this.placeCaretAfterPrefill()
    } else if (!this.#touchScreen && this.#nothingFocused && this.#onScreen && ((arrivedFromAnotherPage && this.focusOnArrivalValue) || sentFromHere)) {
      this.inputTarget.focus({ preventScroll: true })
    }
    sentFromHere = false
  }

  placeCaretAfterPrefill() {
    if (this.#caretAwaitsFocus) {
      this.#caretAwaitsFocus = false
      this.inputTarget.setSelectionRange(this.inputTarget.value.length, this.inputTarget.value.length)
    }
  }

  sent() {
    sentFromHere = true
  }

  clear() {
    this.inputTarget.value = ""
  }

  reach({ detail: { control } }) {
    const element = this.element.querySelector(`#${CSS.escape(control)}`)
    element?.focus()
    element?.click()
  }

  submitOnEnter(event) {
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing && event.target === this.inputTarget && !this.#touchScreen) {
      event.preventDefault()
      if (!this.sendTarget.disabled && (this.inputTarget.value.trim() || this.#hasFiles)) this.element.requestSubmit(this.sendTarget)
    }
  }

  get #touchScreen() {
    return window.matchMedia("(pointer: coarse)").matches
  }

  get #nothingFocused() {
    return !document.activeElement || document.activeElement === document.body
  }

  get #onScreen() {
    const { top, bottom } = this.inputTarget.getBoundingClientRect()
    return top >= 0 && bottom <= window.innerHeight
  }

  get #hasFiles() {
    return this.hasFilesTarget && this.filesTarget.files.length > 0
  }
}
