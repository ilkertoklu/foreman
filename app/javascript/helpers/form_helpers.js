const CONTROLS = "input, select, textarea"

export function edited(element) {
  return [ element, ...element.querySelectorAll(CONTROLS) ].some(control => control.matches(CONTROLS) && changed(control))
}

function changed(control) {
  switch (control.type) {
    case "checkbox":
    case "radio":
      return control.checked !== control.defaultChecked
    case "select-one":
      return control.options[control.selectedIndex] !== ([ ...control.options ].findLast(option => option.defaultSelected) ?? control.options[0])
    case "select-multiple":
      return [ ...control.options ].some(option => option.selected !== option.defaultSelected)
    default:
      return control.value !== control.defaultValue
  }
}
