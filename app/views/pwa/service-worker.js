const GENERIC = {
  decisions: "A decision is waiting for you.",
  chat_finished: "One of your chats has a reply.",
  run_failed: "An agent run couldn’t finish."
}

self.addEventListener("install", () => self.skipWaiting())
self.addEventListener("activate", event => event.waitUntil(self.clients.claim()))

self.addEventListener("push", event => {
  event.waitUntil(show(event.data?.json() ?? {}))
})

self.addEventListener("pushsubscriptionchange", event => {
  event.waitUntil(renew(event.oldSubscription, event.newSubscription))
})

self.addEventListener("notificationclick", event => {
  event.notification.close()
  event.waitUntil(open(event.notification.data?.path))
})

async function show({ account, event, path }) {
  const { title, body, path: named } = await preview(path) ?? { title: account || "Foreman", body: GENERIC[event] ?? "There’s something new in Foreman." }

  await self.registration.showNotification(title, {
    body,
    lang: "en",
    icon: "/icon.png",
    tag: event === "decisions" ? path : `${event}:${path}`,
    renotify: true,
    data: { path: named ?? path }
  })
}

async function preview(path) {
  if (!path) return null

  try {
    const url = new URL(`${path}/preview.json`, self.location.origin)
    if (url.origin !== self.location.origin) return null

    const response = await fetch(url, { credentials: "same-origin" })
    return response.ok ? await response.json() : null
  } catch {
    return null
  }
}

async function open(path) {
  const url = new URL(path ?? "/", self.location.origin)
  if (url.origin !== self.location.origin) return

  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true })
  const existing = windows.find(client => client.url === url.href)
  return existing ? existing.focus() : self.clients.openWindow(url.href)
}

async function renew(old, renewed) {
  if (!old) return

  renewed ??= await self.registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: old.options.applicationServerKey })
  const { endpoint, keys } = renewed.toJSON()

  await fetch("/push_subscriptions/renewal", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ old_endpoint: old.endpoint, old_auth_key: old.toJSON().keys.auth, push_subscription: { endpoint, p256dh_key: keys.p256dh, auth_key: keys.auth } })
  })
}
