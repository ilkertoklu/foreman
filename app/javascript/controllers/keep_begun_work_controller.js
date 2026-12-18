import { Controller } from "@hotwired/stimulus"
import { edited } from "helpers/form_helpers"

export default class extends Controller {
  static targets = [ "work" ]

  keep(event) {
    const work = event.target
    if (begun(work) && event.detail.newElement?.id === work.id) event.preventDefault()
  }

  carry({ detail: { newBody } }) {
    for (const work of this.workTargets.filter(begun)) {
      const twin = newBody.querySelector(`#${CSS.escape(work.id)}`)
      if (twin && work.open) twin.open = true
      else if (twin && work.matches("textarea")) twin.value = work.value
    }
  }
}

function begun(work) {
  return work.open || edited(work)
}
