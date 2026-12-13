import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  choose({ target, params: { keepsMenuOpen } }) {
    const { choice, label, short } = target.dataset
    if (choice) this.#show(choice, label, short, target.value)
    if (!keepsMenuOpen) this.#closeMenus()
  }

  chooseOnEnter(event) {
    if (!event.target.matches("input[type=radio], input[type=checkbox]")) return

    event.preventDefault()
    event.target.click()
  }

  #show(choice, label, short, value) {
    this.element.querySelectorAll(`[data-composer-menu-value="${choice}"]`).forEach(element => element.textContent = label)
    this.element.querySelectorAll(`[data-composer-menu-short="${choice}"]`).forEach(element => element.textContent = short || label)
    this.element.querySelectorAll(`[data-composer-menu-named="${choice}"]`).forEach(control => {
      control.ariaLabel = control.title = `${control.dataset.composerMenuPrefix}${label}`
      control.dataset.value = value
    })
  }

  #closeMenus() {
    this.element.querySelectorAll("[popover]").forEach(menu => menu.matches(":popover-open") && menu.hidePopover())
  }
}
