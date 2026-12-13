import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static classes = [ "leaving" ]
  static values = { duration: { type: Number, default: 10000 } }

  connect() {
    this.resume()
    requestAnimationFrame(() => this.#makeRoom())
  }

  disconnect() {
    this.pause()
    this.#makeRoom()
  }

  pause() {
    clearTimeout(this.timeout)
  }

  resume() {
    if (this.durationValue > 0) {
      this.pause()
      this.timeout = setTimeout(() => this.dismiss(), this.durationValue)
    }
  }

  dismiss() {
    this.element.classList.add(this.leavingClass)
    this.#makeRoom()

    if (this.element.getAnimations().length) {
      this.element.addEventListener("animationend", () => this.element.remove(), { once: true })
    } else {
      this.element.remove()
    }
  }

  #makeRoom() {
    const toaster = document.getElementById("toaster")
    if (!toaster) return

    const showing = Array.from(toaster.querySelectorAll(`.toast:not(.${this.leavingClass})`))
    const room = window.scrollY < toaster.offsetTop ? Math.max(0, ...showing.map(toast => toast.offsetTop + toast.offsetHeight)) : 0
    document.documentElement.style.setProperty("--toaster-room", `${room}px`)
  }
}
