import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "button", "content" ]

  toggle() {
    this.#expand(this.buttonTarget.ariaExpanded !== "true")
  }

  collapse() {
    this.#expand(false)
  }

  #expand(expanded) {
    this.buttonTarget.ariaExpanded = String(expanded)
    this.contentTarget.hidden = !expanded
  }
}
