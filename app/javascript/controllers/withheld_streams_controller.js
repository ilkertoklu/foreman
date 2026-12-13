import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { viewer: String }

  skipOwn(event) {
    const withheldFrom = event.target.dataset?.withheldFrom
    if (withheldFrom && withheldFrom.split(" ").includes(this.viewerValue)) event.preventDefault()
  }
}
