import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "dialog" ]

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  closeOnSuccess({ detail: { success } }) {
    if (success) this.close()
  }

  keepOpenWhileMorphed(event) {
    if (event.target === this.dialogTarget && event.detail.attributeName === "open") event.preventDefault()
  }

  closeOnBackdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
