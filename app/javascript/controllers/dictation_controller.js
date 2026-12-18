import { Controller } from "@hotwired/stimulus"
import { setCookie, deleteCookie } from "helpers/cookie_helpers"

const UNSUPPORTED = "speech_recognition_unsupported"

export default class extends Controller {
  static targets = [ "input", "button" ]

  connect() {
    const Recognition = window.SpeechRecognition || window.webkitSpeechRecognition
    this.#offer(Boolean(Recognition))
    if (!Recognition) return

    this.recognition = new Recognition()
    this.recognition.interimResults = true
    this.recognition.continuous = true
    this.recognition.onresult = event => this.#transcribe(event)
    this.recognition.onend = () => this.#stopped()
    this.recognition.onerror = () => this.#stopped()
  }

  disconnect() {
    this.recognition?.abort()
  }

  toggle() {
    if (this.listening) {
      this.recognition.stop()
    } else {
      this.prefix = this.inputTarget.value.trim()
      this.recognition.start()
      this.listening = true
      this.#press(true)
      this.inputTarget.focus()
    }
  }

  #transcribe(event) {
    const spoken = Array.from(event.results).map(result => result[0].transcript).join(" ").trim()
    this.inputTarget.value = [ this.prefix, spoken ].filter(Boolean).join(" ")
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  #stopped() {
    this.listening = false
    this.#press(false)
  }

  #offer(supported) {
    if (this.buttonTargets.every(button => button.hidden !== supported)) return

    this.buttonTargets.forEach(button => button.hidden = !supported)
    if (supported) deleteCookie(UNSUPPORTED)
    else setCookie(UNSUPPORTED, 1)
  }

  #press(pressed) {
    this.buttonTargets.forEach(button => {
      button.setAttribute("aria-pressed", pressed)
      if (button.title) button.title = pressed ? button.dataset.onLabel : button.dataset.label
    })
  }
}
