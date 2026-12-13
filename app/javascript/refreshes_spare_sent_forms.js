let formsOnTheirWay = 0
let refreshArriving = false

addEventListener("turbo:submit-start", () => formsOnTheirWay++)
addEventListener("turbo:submit-end", () => formsOnTheirWay--)

addEventListener("turbo:before-stream-render", ({ target }) => {
  if (target.action === "refresh") refreshArriving = true
})

addEventListener("turbo:before-visit", (event) => {
  if (!refreshArriving || event.detail.url !== location.href) return

  refreshArriving = false
  if (formsOnTheirWay > 0) event.preventDefault()
})
