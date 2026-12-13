import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { sideChat: Boolean }

  connect() {
    window.frameElement?.dispatchEvent(new CustomEvent("framed-in-panel:shown", {
      detail: { url: location.pathname, title: document.title.split(" · ")[0], sideChat: this.sideChatValue }
    }))
  }

  markRequest({ detail: { fetchOptions } }) {
    fetchOptions.headers["X-Framed-In-Panel"] = "1"
  }
}
