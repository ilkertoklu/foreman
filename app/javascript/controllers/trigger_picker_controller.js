import { Controller } from "@hotwired/stimulus"

const ARROWS = [ "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight" ]

export default class extends Controller {
  static targets = [ "change", "choice" ]
  static classes = [ "open" ]

  open() {
    this.element.classList.add(this.openClass)
    this.changeTarget.ariaExpanded = "true"
    this.#chosen?.focus()
  }

  choose({ target }) {
    if (this.#isChoice(target) && !this.steering) this.#close()
  }

  steer(event) {
    if (!this.#isChoice(event.target)) return

    if (ARROWS.includes(event.key)) {
      this.steering = true
    } else if ((event.key === "Enter" || event.key === "Escape") && this.#chosen.checked) {
      event.preventDefault()
      this.#close()
      this.changeTarget.focus()
    }
  }

  settle() {
    this.steering = false
  }

  #close() {
    this.element.classList.remove(this.openClass)
    this.changeTarget.ariaExpanded = "false"
  }

  #isChoice(target) {
    return this.choiceTargets.includes(target)
  }

  get #chosen() {
    return this.choiceTargets.find(choice => choice.checked) ?? this.choiceTargets[0]
  }
}
