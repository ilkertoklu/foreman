import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  holdRefresh(event) {
    if (!this.#writing || event.detail.url !== location.href) return

    event.preventDefault()
    this.refreshMissed = true
  }

  catchUp() {
    if (this.#writing || !this.refreshMissed) return

    this.refreshMissed = false
    Turbo.session.refresh(location.href)
  }

  get #writing() {
    return [ ...this.element.querySelectorAll("textarea") ].some(field => field.value.trim())
  }
}
