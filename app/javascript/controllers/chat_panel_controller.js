import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "details", "list", "rows", "item", "head", "hint", "name", "page", "frame" ]
  static values = { newSideChatUrl: String, newSideChatTitle: String, anySideChats: Boolean }

  refresh({ detail: { shown } }) {
    if (!shown) return

    if (this.detailsTarget.complete) this.detailsTarget.reload()
    if (this.rowsTarget.complete) this.rowsTarget.reload()
  }

  reach({ params: { control } }) {
    if (this.element.matches(":popover-open")) this.element.hidePopover()
    this.dispatch("reach", { detail: { control } })
  }

  startFirstSideChat() {
    if (!this.anySideChatsValue && this.itemTarget.hidden) this.newSideChat()
  }

  openSideChat(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.button !== 0) return

    event.preventDefault()
    this.#openItem(event.currentTarget.href, event.params.title, { back: true })
  }

  newSideChat() {
    this.#openItem(this.newSideChatUrlValue, this.newSideChatTitleValue, { back: this.anySideChatsValue })
  }

  back() {
    this.itemTarget.hidden = true
    this.frameTarget.removeAttribute("src")
    this.listTarget.hidden = false
    if (this.rowsTarget.complete) this.rowsTarget.reload()
    this.listTarget.querySelector("a, button")?.focus()
  }

  framed({ detail: { url, title, sideChat } }) {
    this.nameTarget.textContent = sideChat ? title : this.newSideChatTitleValue
    this.pageTarget.hidden = !sideChat
    this.pageTarget.href = url
    if (sideChat) {
      this.anySideChatsValue = true
      this.#headed(true)
    }
  }

  #openItem(url, name, { back }) {
    this.nameTarget.textContent = name
    this.#headed(back)
    this.pageTarget.hidden = true
    this.listTarget.hidden = true
    this.itemTarget.hidden = false
    this.frameTarget.src = url
  }

  #headed(headed) {
    this.headTarget.hidden = this.hintTarget.hidden = !headed
  }
}
