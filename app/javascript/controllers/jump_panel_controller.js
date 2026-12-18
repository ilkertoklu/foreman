import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { getCookie, setCookie } from "helpers/cookie_helpers"

const CLOSED_PROJECTS = "sidebar_closed_projects"

export default class extends Controller {
  static targets = [ "panel", "search" ]

  search(event) {
    if (!this.hasSearchTarget) return

    event.preventDefault()
    if (this.#open && document.activeElement === this.searchTarget) return this.panelTarget.hidePopover()

    this.panelTarget.showPopover()
    this.searchTarget.focus()
    this.searchTarget.select()
  }

  step(by) {
    this.panelTarget.showPopover()
    const items = this.#listedItems
    if (!items.length) return

    const focused = items.indexOf(document.activeElement)
    const from = focused >= 0 ? focused : items.findIndex(item => item.ariaCurrent === "page")
    const next = from < 0 ? (by > 0 ? 0 : items.length - 1) : Math.min(Math.max(from + by, 0), items.length - 1)
    items[next].focus()
  }

  typeIntoSearch(event) {
    if (!this.hasSearchTarget || !this.#open || event.key.length !== 1 || event.metaKey || event.ctrlKey || event.altKey) return
    if (!event.target.matches?.("a.jump-panel__item") || !this.panelTarget.contains(event.target)) return
    if (!this.searchTarget.value && this.#singleKeysOn && "jk.".includes(event.key.toLowerCase())) return

    event.stopPropagation()
    const end = this.searchTarget.value.length
    this.searchTarget.focus()
    this.searchTarget.setSelectionRange(end, end)
  }

  walkList(event) {
    if (!event.target.matches("a.jump-panel__item") || event.altKey || event.metaKey || event.ctrlKey) return

    event.preventDefault()
    const by = event.key === "ArrowDown" ? 1 : -1
    if (by < 0 && event.target === this.#listedItems.at(0) && this.hasSearchTarget) this.searchTarget.focus()
    else this.step(by)
  }

  openRowMenu() {
    const trigger = this.#focusedRow?.querySelector(".jump-panel__row-actions [popovertarget]")
    if (!trigger) return false

    trigger.focus()
    trigger.click()
  }

  openFocusedProject(open) {
    const toggle = this.#focusedRow?.querySelector(".jump-panel__toggle")
    if (!toggle || (toggle.ariaExpanded === "true") === open) return false

    toggle.click()
  }

  visitNeighbourChat(by) {
    const chats = [ ...new Set(Array.from(this.panelTarget.querySelectorAll("a.jump-panel__item[id^='jump_panel_chat_']"), link => link.href)) ]
    const current = chats.indexOf(this.panelTarget.querySelector("a.jump-panel__item[id^='jump_panel_chat_'][aria-current=page]")?.href)
    const neighbour = current < 0 ? chats.at(by > 0 ? 0 : -1) : chats[current + by]
    if (!neighbour) return false

    Turbo.visit(neighbour)
  }

  show({ target, params: { url } }) {
    setCookie("sidebar_view", target.value)
    Turbo.visit(url, { frame: "jump_panel_list" })
  }

  morphList(event) {
    event.detail.render = Turbo.morphTurboFrameElements
  }

  visitPageWithoutList(event) {
    event.preventDefault()
    event.detail.visit(event.detail.response)
  }

  rememberProject({ currentTarget, params: { project } }) {
    const closed = this.#closedProjects
    currentTarget.ariaExpanded === "true" ? closed.delete(String(project)) : closed.add(String(project))
    setCookie(CLOSED_PROJECTS, [ ...closed ].join(","))
  }

  get #singleKeysOn() {
    return document.getElementById("keyboard_shortcuts_overlay")?.dataset.singleKeys === "true"
  }

  get #open() {
    return this.panelTarget.matches(":popover-open")
  }

  get #listedItems() {
    return Array.from(this.panelTarget.querySelectorAll(".jump-panel__content a.jump-panel__item")).filter(item => item.checkVisibility())
  }

  get #focusedRow() {
    return this.panelTarget.contains(document.activeElement) ? document.activeElement.closest(".jump-panel__row, .jump-panel__project-head") : null
  }

  get #closedProjects() {
    return new Set((getCookie(CLOSED_PROJECTS) ?? "").split(",").filter(Boolean))
  }
}
