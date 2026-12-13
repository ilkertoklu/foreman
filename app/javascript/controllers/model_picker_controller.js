import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "trigger", "model", "logo", "name", "rate", "effortName", "effortValue", "efforts", "effortLevel" ]
  static values = { modelLabel: String, effortLabel: String }

  choose({ target }) {
    const { label, maker, rate, efforts } = target.dataset
    this.nameTarget.textContent = label
    if (this.hasRateTarget) {
      this.rateTarget.textContent = rate
    } else if (rate) {
      this.triggerTarget.title = rate
    }
    this.logoTargets.forEach(logo => logo.hidden = logo.dataset.maker !== maker)
    if (this.hasEffortsTarget) this.#offer(JSON.parse(efforts || "[]"))
    this.#show()
  }

  chooseEffort() {
    this.#show()
  }

  #offer(efforts) {
    this.effortsTarget.hidden = efforts.length === 0
    this.effortLevelTargets.forEach(level => {
      const offered = !level.dataset.effort || efforts.includes(level.dataset.effort)
      const radio = level.querySelector("input")
      level.hidden = !offered
      if (!offered && radio.checked) this.#automatic.checked = true
    })
  }

  #show() {
    const chosen = this.effortLevelTargets.map(level => level.querySelector("input")).find(radio => radio.checked && radio.value)
    const effort = chosen?.dataset.label ?? ""
    this.effortNameTarget.textContent = effort
    if (this.hasEffortValueTarget) this.effortValueTarget.textContent = effort || this.#automatic.dataset.label
    this.triggerTarget.setAttribute("aria-label", [ `${this.modelLabelValue}: ${this.nameTarget.textContent}`, effort && `${this.effortLabelValue}: ${effort}` ].filter(Boolean).join(", "))
  }

  get picked() {
    return this.modelTargets.find(model => model.checked)?.value
  }

  get #automatic() {
    return this.effortLevelTargets.find(level => !level.dataset.effort).querySelector("input")
  }
}
