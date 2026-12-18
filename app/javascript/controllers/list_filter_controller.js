import { Controller } from "@hotwired/stimulus"
import { searchable } from "helpers/search_helpers"

export default class extends Controller {
  static targets = [ "input", "item", "name", "fold", "none", "announcement" ]
  static classes = [ "filtering" ]
  static values = { none: String }

  filter() {
    if (!this.hasInputTarget) return

    const query = this.#query
    if (this.hasFilteringClass) this.element.classList.toggle(this.filteringClass, query.length > 0)
    this.foldTargets.forEach(fold => fold.hidden = !query && this.#buttonOf(fold)?.ariaExpanded !== "true")
    this.itemTargets.toReversed().forEach(item => item.hidden = query.length > 0 && !this.#matches(item, query) && !this.#holdsShownItem(item))

    const found = this.#shownItems.length > 0
    if (this.hasNoneTarget) this.noneTarget.hidden = found || !query
    if (this.hasAnnouncementTarget) this.announcementTarget.textContent = found || !query ? "" : this.noneValue
  }

  clear(event) {
    if (!this.inputTarget.value) return

    event.preventDefault()
    this.inputTarget.value = ""
    this.filter()
  }

  enterList(event) {
    const first = this.#bestMatch ?? this.#controlOf(this.#shownItems.at(0))
    if (!first) return

    event.preventDefault()
    first.focus()
  }

  openBestMatch(event) {
    if (!this.#query) return event.preventDefault()

    const best = this.#bestMatch
    if (!best) return

    event.preventDefault()
    best.click()
  }

  #matches(item, query) {
    return query.split(" ").every(word => this.#termsOf(item).includes(word))
  }

  #holdsShownItem(item) {
    return this.itemTargets.some(other => other !== item && !other.hidden && item.contains(other))
  }

  #termsOf(item) {
    return searchable(item.dataset.terms ?? this.#nameIn(item)?.textContent ?? "")
  }

  #nameIn(item) {
    return this.nameTargets.find(name => item.contains(name))
  }

  #rank(item, query) {
    const terms = this.#termsOf(item)
    if (terms.startsWith(query)) return 0
    if (terms.includes(` ${query}`)) return 1
    return 2
  }

  #controlOf(item) {
    return item?.querySelector("a[href], input[type=checkbox]")
  }

  #buttonOf(fold) {
    return this.element.querySelector(`[aria-controls~="${fold.id}"]`)
  }

  get #bestMatch() {
    const query = this.#query
    if (!query) return null

    const items = this.#shownItems
    return this.#controlOf(items.reduce((best, item) => this.#rank(item, query) < this.#rank(best, query) ? item : best, items[0]))
  }

  get #query() {
    return searchable(this.inputTarget.value)
  }

  get #shownItems() {
    return this.itemTargets.filter(item => item.checkVisibility())
  }
}
