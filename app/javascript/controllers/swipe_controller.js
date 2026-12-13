import { Controller } from "@hotwired/stimulus"

const SWIPE_LENGTH = 80
const SIDEWAYS_OVER_DOWNWARDS = 2
const TYPED_INTO = "input, textarea, select, [contenteditable]"

export default class extends Controller {
  start({ touches, target }) {
    this.startedAt = touches.length > 1 || this.#swipesItself(target) ? null : { x: touches[0].clientX, y: touches[0].clientY }
  }

  end({ changedTouches }) {
    const start = this.startedAt
    this.startedAt = null
    if (!start || !document.getSelection().isCollapsed) return

    const across = changedTouches[0].clientX - start.x
    const down = changedTouches[0].clientY - start.y
    if (Math.abs(across) >= SWIPE_LENGTH && Math.abs(across) >= Math.abs(down) * SIDEWAYS_OVER_DOWNWARDS) this.dispatch(across < 0 ? "left" : "right")
  }

  cancel() {
    this.startedAt = null
  }

  #swipesItself(element) {
    if (element.closest(TYPED_INTO)) return true

    for (let box = element; box && box !== this.element; box = box.parentElement) {
      if (box.scrollWidth > box.clientWidth && /auto|scroll/.test(getComputedStyle(box).overflowX)) return true
    }
    return false
  }
}
