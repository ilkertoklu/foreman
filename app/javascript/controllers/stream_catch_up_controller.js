import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { shown: String }

  connect() {
    this.observer = new MutationObserver(this.#catchUp)
    this.observer.observe(this.element, { attributeFilter: [ "connected" ] })
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepConnected)
    this.element.addEventListener("turbo:morph-element", this.#catchUp)
    this.#catchUp()
  }

  disconnect() {
    this.observer.disconnect()
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepConnected)
    this.element.removeEventListener("turbo:morph-element", this.#catchUp)
  }

  #catchUp = () => {
    if (this.element.hasAttribute("connected")) this.element.subscription?.perform("catch_up", { shown: this.shownValue })
  }

  #keepConnected = (event) => {
    if (event.detail.attributeName === "connected") event.preventDefault()
  }
}
