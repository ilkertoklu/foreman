import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  submit(event) {
    if (this.submitting) {
      event.preventDefault()
    } else {
      this.submitting = true
      this.submitter = event.submitter
      this.submitter?.setAttribute("aria-disabled", "true")
    }
  }

  reset(event) {
    if (event.persisted) {
      this.submitting = false
      this.submitter?.removeAttribute("aria-disabled")
    }
  }
}
