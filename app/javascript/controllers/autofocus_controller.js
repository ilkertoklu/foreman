import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { render: String }

  renderValueChanged() {
    this.element.querySelector("[autofocus]")?.focus()
  }
}
