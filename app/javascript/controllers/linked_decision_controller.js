import { Controller } from "@hotwired/stimulus"

const LINK_FROM_A_DECISION_CARD = /^#decision_(.+)$/

export default class extends Controller {
  static targets = [ "scroller", "jump" ]

  connect() {
    const decision = this.#linkedDecision()
    if (!decision) return

    this.heldDecision = decision.id
    this.#unfoldTheStepsBefore(decision)
    this.resizes = new ResizeObserver(() => this.keepInView())
    for (const child of this.scrollerTarget.children) this.resizes.observe(child)
    this.keepInView()
  }

  disconnect() {
    this.letGo()
  }

  letGo() {
    if (!this.heldDecision) return

    this.heldDecision = null
    this.resizes.disconnect()
  }

  keepInView(event) {
    if (!this.heldDecision) return

    event?.preventDefault()
    const decision = document.getElementById(this.heldDecision)
    if (decision) this.#placeAboveTheJump(decision)
  }

  #linkedDecision() {
    const [ , id ] = location.hash.match(LINK_FROM_A_DECISION_CARD) ?? []
    const decision = id && document.getElementById(decodeURIComponent(id))
    return decision && this.scrollerTarget.contains(decision) ? decision : null
  }

  #unfoldTheStepsBefore(decision) {
    const steps = this.#turnUpTo(decision).flatMap((message) => [ ...message.querySelectorAll(".tool-call[id]") ])
      .filter((step) => stepNumber(step) < stepNumber(decision))

    steps.forEach(unfold)
    unfold(decision)
  }

  #turnUpTo(decision) {
    const messages = []
    for (let message = decision.closest(".message"); message; message = message.previousElementSibling) {
      messages.push(message)
      if (message.matches(".message--user, .message--event")) break
    }
    return messages
  }

  #placeAboveTheJump(decision) {
    const { paddingBlockEnd } = getComputedStyle(this.scrollerTarget)
    const bottom = Math.min(this.scrollerTarget.getBoundingClientRect().bottom - parseFloat(paddingBlockEnd), this.#topOfTheJump())

    const scrollTop = Math.round(this.scrollerTarget.scrollTop + restingBottomOf(decision) - bottom)
    if (scrollTop !== this.scrollerTarget.scrollTop) this.scrollerTarget.scrollTop = scrollTop
  }

  #topOfTheJump() {
    if (!this.hasJumpTarget || this.jumpTarget.hidden) return Infinity

    return this.jumpTarget.getBoundingClientRect().top - parseFloat(getComputedStyle(this.jumpTarget).marginBlockStart)
  }
}

function restingBottomOf(element) {
  const [ , driftedDown = "0" ] = getComputedStyle(element).translate.split(" ")
  return element.getBoundingClientRect().bottom - parseFloat(driftedDown)
}

function stepNumber(element) {
  return Number(element.id.match(/\d+$/)?.[0] ?? Infinity)
}

function unfold(element) {
  for (let fold = element; fold; fold = fold.parentElement) {
    if (fold instanceof HTMLDetailsElement) fold.open = true
  }
}
