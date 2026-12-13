import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static outlets = [ "model-picker" ]

  include({ formData }) {
    const picked = this.hasModelPickerOutlet && this.modelPickerOutlet.picked
    if (picked) formData.set("model", picked)
  }
}
