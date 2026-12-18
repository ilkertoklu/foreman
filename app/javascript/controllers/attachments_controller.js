import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "input", "camera", "list", "error", "errorMessage" ]
  static classes = [ "dragging" ]
  static values = { unsupported: String }

  connect() {
    if (!this.inputTarget.files.length) this.listTarget.replaceChildren()
  }

  choose() {
    this.inputTarget.click()
  }

  scan() {
    this.cameraTarget.click()
  }

  scanned() {
    this.#add([ ...this.cameraTarget.files ])
    this.cameraTarget.value = ""
  }

  render() {
    this.listTarget.replaceChildren(...[ ...this.inputTarget.files ].map((file, index) => this.#chip(file, index)))
    this.errorTarget.hidden = true
  }

  clear() {
    this.#setFiles([])
  }

  remove({ params: { index } }) {
    this.#setFiles([ ...this.inputTarget.files ].filter((_, i) => i !== index))
  }

  dragOver(event) {
    if (!event.dataTransfer.types.includes("Files")) return
    event.preventDefault()
    this.element.classList.add(this.draggingClass)
  }

  dragLeave(event) {
    if (!this.element.contains(event.relatedTarget)) this.element.classList.remove(this.draggingClass)
  }

  drop(event) {
    if (!event.dataTransfer.files.length) return
    event.preventDefault()
    this.element.classList.remove(this.draggingClass)

    this.#add([ ...event.dataTransfer.files ])
  }

  #add(files) {
    const refused = files.filter(file => !this.#accepts(file))
    this.#setFiles([ ...this.inputTarget.files, ...files.filter(file => this.#accepts(file)) ])
    if (refused.length) this.#showError(`${refused.map(file => file.name).join(", ")} ${this.unsupportedValue}`)
  }

  #showError(message) {
    this.errorMessageTarget.textContent = message
    this.errorTarget.hidden = false
  }

  #accepts(file) {
    const name = file.name.toLowerCase()
    return this.inputTarget.accept.split(",").some(extension => name.endsWith(extension))
  }

  #setFiles(files) {
    const transfer = new DataTransfer()
    files.forEach(file => transfer.items.add(file))
    this.inputTarget.files = transfer.files
    this.render()
  }

  #chip(file, index) {
    const item = document.createElement("li")
    item.className = "file-chip"

    const name = document.createElement("span")
    name.className = "file-chip__name"
    name.textContent = file.name

    const size = document.createElement("span")
    size.className = "file-chip__size"
    size.textContent = this.#size(file.size)

    const remove = document.createElement("button")
    remove.type = "button"
    remove.className = "file-chip__remove"
    remove.dataset.attachmentsIndexParam = index
    remove.dataset.action = "attachments#remove"
    remove.setAttribute("aria-label", `Remove ${file.name}`)
    remove.textContent = "×"

    item.append(name, size, remove)
    return item
  }

  #size(bytes) {
    if (bytes < 1024) return `${bytes} bytes`
    if (bytes < 1024 * 1024) return `${Math.round(bytes / 1024)} KB`
    return `${(bytes / 1024 / 1024).toFixed(1)} MB`
  }
}
