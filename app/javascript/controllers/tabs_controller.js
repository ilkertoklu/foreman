import { Controller } from "@hotwired/stimulus"

const STEPS = { ArrowRight: 1, ArrowLeft: -1 }

export default class extends Controller {
  static targets = [ "tab", "panel" ]

  select({ currentTarget }) {
    this.#show(currentTarget)
  }

  step(event) {
    const step = STEPS[event.key]
    if (!step) return

    const tabs = this.tabTargets
    const next = tabs[(tabs.indexOf(event.currentTarget) + step + tabs.length) % tabs.length]
    event.preventDefault()
    next.focus()
    this.#show(next)
  }

  #show(tab) {
    const panel = this.#panelOf(tab)
    this.tabTargets.forEach(each => {
      const chosen = each === tab
      each.ariaSelected = String(chosen)
      each.tabIndex = chosen ? 0 : -1
      this.#panelOf(each).hidden = !chosen
    })
    this.dispatch("shown", { target: panel })
  }

  #panelOf(tab) {
    return this.panelTargets.find(panel => panel.id === tab.getAttribute("aria-controls"))
  }
}
