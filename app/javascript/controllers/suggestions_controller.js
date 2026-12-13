import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "input", "agentRequest" ]
  static values = { agentRequest: String }

  use({ params: { text } }) {
    this.#write(text)
  }

  toggleAgentRequest() {
    const asking = this.agentRequestTarget.ariaPressed !== "true"
    const rest = this.inputTarget.value.startsWith(this.agentRequestValue) ? this.inputTarget.value.slice(this.agentRequestValue.length) : this.inputTarget.value

    this.agentRequestTarget.ariaPressed = String(asking)
    this.#write(asking ? this.agentRequestValue + rest : rest)
  }

  #write(text) {
    this.inputTarget.value = text
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(text.length, text.length)
  }
}
