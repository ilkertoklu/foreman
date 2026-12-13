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

  closeWhenMorphedShut(event) {
    if (event.target !== this.dialogTarget || event.detail.attributeName !== "open") return

    event.preventDefault()
    this.close()
  }

  closeOnBackdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
