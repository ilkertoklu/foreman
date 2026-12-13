import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "scroller", "jump" ]

  connect() {
    this.nearBottom = true
    this.trackedScrollTop = this.scrollerTarget.scrollTop
    this.#settle()
    this.observer = new MutationObserver(() => this.#settle())
    this.observer.observe(this.scrollerTarget, { childList: true, subtree: true, characterData: true })
    this.scrollerTarget.addEventListener("scroll", this.trackPosition, { passive: true })
    this.trackPosition()
  }

  disconnect() {
    this.observer.disconnect()
    this.scrollerTarget.removeEventListener("scroll", this.trackPosition)
  }

  trackPosition = () => {
    const { scrollTop, scrollHeight, clientHeight } = this.scrollerTarget
    this.trackedScrollTop = scrollTop
    this.nearBottom = scrollHeight - scrollTop - clientHeight < 80
    if (this.hasJumpTarget) this.jumpTarget.hidden = this.nearBottom

    this.dispatch("moved")
  }

  scrollToBottom() {
    this.scrollerTarget.scrollTop = this.scrollerTarget.scrollHeight
  }

  jump() {
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.scrollerTarget.scrollTo({ top: this.scrollerTarget.scrollHeight, behavior: reduced ? "auto" : "smooth" })
  }

  #settle() {
    if (this.scrollerTarget.scrollTop !== this.trackedScrollTop) this.trackPosition()
    const settling = this.dispatch("settle", { cancelable: true })
    if (!settling.defaultPrevented && this.nearBottom) this.scrollToBottom()
  }
}
