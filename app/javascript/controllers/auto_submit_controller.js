import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "submitter" ]
  static values = { immediately: Boolean }

  immediatelyValueChanged(immediately) {
    if (immediately) this.element.requestSubmit(this.hasSubmitterTarget ? this.submitterTarget : null)
  }

  submit({ target }) {
    (target.form ?? this.element).requestSubmit()
  }
}
