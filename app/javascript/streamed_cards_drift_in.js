addEventListener("turbo:before-stream-render", (event) => {
  const render = event.detail.render
  event.detail.render = async (stream) => {
    const shown = new Set(document.querySelectorAll(".approval"))
    await render(stream)
    for (const card of document.querySelectorAll(".approval")) {
      if (!shown.has(card)) card.classList.add("approval--arriving")
    }
  }
})
