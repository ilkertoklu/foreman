import { Controller } from "@hotwired/stimulus"

const SMALLEST_SHARE_WORTH_HIDING = 1 / 3

export default class extends Controller {
  static targets = [ "content", "toggle" ]
  static classes = [ "folded" ]

  connect() {
    this.observer = new ResizeObserver(() => this.measure())
    this.observer.observe(this.contentTarget)
  }

  disconnect() {
    this.observer.disconnect()
  }

  toggle() {
    this.toggleTarget.setAttribute("aria-expanded", !this.expanded)
    this.element.classList.toggle(this.foldedClass, !this.expanded)
  }

  measure() {
    this.element.classList.add(this.foldedClass)
    const long = this.worthFolding
    this.toggleTarget.hidden = !long
    this.element.classList.toggle(this.foldedClass, long && !this.expanded)
  }

  get worthFolding() {
    const { scrollHeight, clientHeight } = this.contentTarget
    return scrollHeight - clientHeight > clientHeight * SMALLEST_SHARE_WORTH_HIDING
  }

  get expanded() {
    return this.toggleTarget.getAttribute("aria-expanded") === "true"
  }
}
