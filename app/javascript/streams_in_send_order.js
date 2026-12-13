import { Turbo } from "@hotwired/turbo-rails"

const insertedAt = new WeakMap()
const awaitingTheirTarget = new Map()

addEventListener("turbo:before-stream-render", (event) => {
  const sentAt = Number(event.target.dataset.sentAt)
  if (!sentAt) return

  const render = event.detail.render
  event.detail.render = async (stream) => {
    if (targetNotShownYet(stream)) return awaitTarget(stream, sentAt)
    if ([ ...stream.targetElements, ...addedElements(stream) ].some((element) => renderedAfter(element, sentAt))) return

    await keepingWhatWasRenderedAfter(sentAt, () => render(stream))
    for (const element of inserts(stream) ? addedElements(stream) : stream.targetElements) {
      element.dataset.sentAt = sentAt
      if (inserts(stream)) keepInsertsInSendOrder(element, sentAt, stream.action)
    }
    renderStreamsWhoseTargetArrived()
  }
})

addEventListener("turbo:load", () => awaitingTheirTarget.clear())

function inserts(stream) {
  return stream.action === "append" || stream.action === "prepend"
}

function addedElements(stream) {
  if (!inserts(stream)) return []
  return [ ...stream.templateContent.children ].map((child) => child.id && document.getElementById(child.id)).filter(Boolean)
}

function targetNotShownYet(stream) {
  return (stream.action === "replace" || stream.action === "update") && stream.target && stream.targetElements.length === 0
}

function awaitTarget(stream, sentAt) {
  if (!(awaitingTheirTarget.get(stream.target)?.sentAt > sentAt)) awaitingTheirTarget.set(stream.target, { sentAt, html: stream.outerHTML })
}

function renderStreamsWhoseTargetArrived() {
  for (const [ target, { html } ] of awaitingTheirTarget) {
    if (document.getElementById(target)) {
      awaitingTheirTarget.delete(target)
      Turbo.renderStreamMessage(html)
    }
  }
}

function renderedAfter(element, sentAt) {
  for (let node = element; node; node = node.parentElement) {
    if (Number(node.dataset.sentAt) > sentAt) return true
  }
  return false
}

async function keepingWhatWasRenderedAfter(sentAt, render) {
  const keepNewer = (event) => {
    if (Number(event.target.dataset?.sentAt) > sentAt) event.preventDefault()
  }

  addEventListener("turbo:before-morph-element", keepNewer)
  try {
    await render()
  } finally {
    removeEventListener("turbo:before-morph-element", keepNewer)
  }
}

function keepInsertsInSendOrder(element, sentAt, action) {
  insertedAt.set(element, sentAt)
  const insertedLater = [ ...element.parentElement.children ].filter((sibling) => insertedAt.get(sibling) > sentAt)
  if (action === "append") insertedLater.at(0)?.before(element)
  else insertedLater.at(-1)?.after(element)
}
