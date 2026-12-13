import { Controller } from "@hotwired/stimulus"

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
      else if (twin && edited(work)) twin.value = work.value
    }
  }
}

function begun(work) {
  return work.open || edited(work) || [ ...work.querySelectorAll("textarea") ].some(edited)
}

function edited(field) {
  return field.value !== field.defaultValue
}
