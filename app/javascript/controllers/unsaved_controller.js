import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static outlets = [ "confirm" ]
  static values = {
    message: String,
    leave: String,
    dirty: Boolean
  }

  connect() {
    this.dirty = this.dirtyValue
  }

  change() { this.dirty = true }
  submit() { this.dirty = false }
  submitted({ detail: { success } }) { this.dirty = !success }

  holdUnload(event) {
    if (this.dirty) event.preventDefault()
  }

  async holdVisit(event) {
    if (!this.dirty || this.leaving) return
    event.preventDefault()

    if (await this.confirmOutlet.ask(this.messageValue, this.element, { textContent: this.leaveValue })) {
      this.leaving = true
      Turbo.visit(event.detail.url)
    }
  }
}
