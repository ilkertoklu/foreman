import { Controller } from "@hotwired/stimulus"
import { searchable } from "helpers/search_helpers"

const COMMAND = /^\/([^\n/]{0,40})$/

export default class extends Controller {
  static targets = [ "input", "popover", "list", "optionTemplate", "nothing", "status", "command" ]
  static values = { position: String }

  connect() {
    this.commands = []
    this.active = 0
    if (document.activeElement === this.inputTarget) this.update()
  }

  disconnect() {
    this.close()
  }

  update() {
    const query = this.#query

    if (query === null) {
      this.dismissed = false
      this.close()
    } else if (!this.dismissed) {
      this.#open(query)
    }
  }

  navigate(event) {
    if (!this.#isOpen || event.isComposing || event.keyCode === 229) return

    const plain = !(event.shiftKey || event.altKey || event.ctrlKey || event.metaKey)
    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp":
        if (!plain) return
        this.#activate(this.active + (event.key === "ArrowDown" ? 1 : -1))
        break
      case "Enter":
        if (event.shiftKey) return
        this.#run(this.commands[this.active])
        break
      case "Escape":
        this.dismissed = true
        this.close()
        break
      case "Tab": return this.close()
      default: return
    }

    event.preventDefault()
    event.stopPropagation()
  }

  keepFocus(event) {
    event.preventDefault()
  }

  point({ target }) {
    const index = Number(target.closest("[role=option]")?.dataset.index ?? this.active)
    if (index !== this.active) this.#activate(index, { scroll: false })
  }

  pick({ target }) {
    const option = target.closest("[role=option]")
    if (option) this.#run(this.commands[Number(option.dataset.index)])
  }

  keepWhileOpen(event) {
    if (this.#isOpen) event.preventDefault()
  }

  close() {
    if (this.#isOpen) this.popoverTarget.hidePopover()
    this.statusTarget.textContent = ""
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.inputTarget.removeAttribute("aria-autocomplete")
    this.inputTarget.removeAttribute("aria-controls")
  }

  get #isOpen() {
    return this.hasPopoverTarget && this.popoverTarget.matches(":popover-open")
  }

  get #query() {
    return this.inputTarget.value.match(COMMAND)?.[1].trimStart() ?? null
  }

  #open(query) {
    const words = searchable(query).split(" ").filter(Boolean)
    const matching = this.#offered.filter(command => words.every(word => command.searchable.includes(word)))
    const named = command => words.every(word => searchable(command.label).includes(word))
    this.commands = [ ...matching.filter(named), ...matching.filter(command => !named(command)) ]

    if (this.commands.length === 0 && /\s/.test(query)) return this.close()

    this.listTarget.replaceChildren(...this.commands.map((command, index) => this.#option(command, index)))
    this.listTarget.hidden = this.commands.length === 0
    this.nothingTarget.hidden = this.commands.length > 0

    if (!this.#isOpen) {
      this.popoverTarget.showPopover()
      this.popoverTarget.classList.toggle("menu--above", this.popoverTarget.getBoundingClientRect().bottom <= this.inputTarget.getBoundingClientRect().top)
      this.inputTarget.setAttribute("aria-autocomplete", "list")
      this.inputTarget.setAttribute("aria-controls", this.listTarget.id)
    }
    this.#activate(0)
  }

  #activate(index, { scroll = true } = {}) {
    const count = this.commands.length
    this.active = count ? (index + count) % count : 0
    const options = [ ...this.listTarget.querySelectorAll("[role=option]") ]
    options.forEach((option, position) => option.setAttribute("aria-selected", position === this.active))

    const option = options[this.active]
    if (option) {
      this.inputTarget.setAttribute("aria-activedescendant", option.id)
      if (scroll) option.scrollIntoView({ block: "nearest" })
      this.statusTarget.textContent = this.positionValue
        .replace("{label}", this.commands[this.active].label).replace("{count}", count).replace("{position}", this.active + 1)
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
      this.statusTarget.textContent = this.nothingTarget.textContent
    }
  }

  #run(command) {
    if (!command) return

    const { element } = command
    this.close()
    this.inputTarget.value = element.dataset.insert ?? ""
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(this.inputTarget.value.length, this.inputTarget.value.length)
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
    if (element.dataset.insert === undefined) element.click()
  }

  get #offered() {
    const commands = this.commandTargets.filter(available).map(element => {
      const { label, onLabel = label, onHint = "", shortcut = "", words = "" } = element.dataset
      const on = isOn(element)
      const shownLabel = on ? onLabel : label
      return { element, label: shownLabel, hint: on ? onHint : shortcut, choice: isChoice(element), searchable: searchable(`${shownLabel} ${words}`) }
    })
    return [ ...commands.filter(command => !command.choice), ...commands.filter(command => command.choice) ]
  }

  #option(command, index) {
    const option = this.optionTemplateTarget.content.firstElementChild.cloneNode(true)
    option.id = `${this.listTarget.id}_${index}`
    option.dataset.index = index
    if (command.choice && isOn(command.element)) option.ariaCurrent = "true"

    const icon = command.element.querySelector("svg, picture, img")
    if (icon) option.querySelector(".composer__command-icon").append(icon.cloneNode(true))
    option.querySelector(".composer__command-label").textContent = command.label
    option.querySelector(".composer__command-hint").textContent = command.hint
    if (command.element.ariaKeyShortcuts) option.ariaKeyShortcuts = command.element.ariaKeyShortcuts
    return option
  }
}

function controlOf(element) {
  return element.control ?? element
}

function available(element) {
  const control = controlOf(element)
  return !element.hidden && !control.disabled && control.ariaDisabled !== "true" && getComputedStyle(element).display !== "none"
}

function isOn(element) {
  const control = controlOf(element)
  return control.checked === true || control.ariaPressed === "true"
}

function isChoice(element) {
  return controlOf(element).type === "radio"
}
