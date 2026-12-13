import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "frame" ]
  static values = { url: String }

  load({ target }) {
    if (target.value) this.frameTarget.src = this.urlValue.replace("__id__", encodeURIComponent(target.value))
  }
}
