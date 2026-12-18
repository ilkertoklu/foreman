import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { edited } from "helpers/form_helpers"

export default class extends Controller {
  holdRefresh(event) {
    if (!this.#drafting || event.detail.url !== location.href) return

    event.preventDefault()
    this.refreshMissed = true
  }

  catchUp() {
    if (this.#drafting || !this.refreshMissed) return

    this.refreshMissed = false
    Turbo.session.refresh(location.href)
  }

  get #drafting() {
    return edited(this.element)
  }
}
