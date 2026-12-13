import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [ "switch", "status" ]
  static values = { publicKey: String, url: String, endpoints: Array, unsupported: String, failed: String, subscribed: String, unsubscribed: String, blocked: String }

  async connect() {
    if (!("serviceWorker" in navigator && "PushManager" in window && "Notification" in window)) {
      this.#say(this.unsupportedValue)
      return
    }

    this.registration = await navigator.serviceWorker.register("/service-worker.js", { scope: "/" })
    const subscription = await this.registration.pushManager.getSubscription()
    this.switchTarget.checked = Notification.permission === "granted" && this.endpointsValue.includes(subscription?.endpoint) &&
      this.#isOurKey(subscription.options.applicationServerKey)
    this.switchTarget.disabled = false
    if (Notification.permission === "denied") this.#say(this.blockedValue)
  }

  async toggle() {
    const on = this.switchTarget.checked
    this.switchTarget.disabled = true

    try {
      on ? await this.#subscribe() : await this.#unsubscribe()
    } catch {
      this.switchTarget.checked = !on
      this.#say(this.failedValue)
    } finally {
      this.switchTarget.disabled = false
    }
  }

  async #subscribe() {
    if (await Notification.requestPermission() !== "granted") {
      this.switchTarget.checked = false
      this.#say(this.blockedValue)
      return
    }

    await navigator.serviceWorker.ready
    const { endpoint, keys } = (await this.#subscriptionUnderOurKey()).toJSON()

    await this.#send("POST", { push_subscription: { endpoint, p256dh_key: keys.p256dh, auth_key: keys.auth } })
    this.endpointsValue = [ ...this.endpointsValue, endpoint ]
    this.#say(this.subscribedValue)
  }

  async #subscriptionUnderOurKey() {
    const existing = await this.registration.pushManager.getSubscription()
    if (existing && this.#isOurKey(existing.options.applicationServerKey)) return existing

    await existing?.unsubscribe()
    return this.registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: this.#publicKey })
  }

  async #unsubscribe() {
    const subscription = await this.registration.pushManager.getSubscription()
    if (subscription) {
      await this.#send("DELETE", { endpoint: subscription.endpoint })
      this.endpointsValue = this.endpointsValue.filter(endpoint => endpoint !== subscription.endpoint)
    }
    this.#say(this.unsubscribedValue)
  }

  async #send(method, body) {
    const response = await fetch(this.urlValue, {
      method,
      headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body: JSON.stringify(body)
    })
    if (!response.ok) throw new Error(response.statusText)
  }

  get #publicKey() {
    const base64 = this.publicKeyValue.replace(/-/g, "+").replace(/_/g, "/")
    return Uint8Array.from(atob(base64), character => character.charCodeAt(0))
  }

  #isOurKey(buffer) {
    const key = new Uint8Array(buffer ?? [])
    const ours = this.#publicKey
    return key.length === ours.length && key.every((byte, index) => byte === ours[index])
  }

  #say(text) {
    this.statusTarget.textContent = text
  }
}
