module MenuHelper
  MENU_ACTIONS = "beforetoggle->dropdown#noteFocus toggle->dropdown#toggled keydown->dropdown#navigate keydown->dropdown#closeOnTabbingOut " \
    "pointermove->dropdown#focusPointedItem pointerleave->dropdown#releasePointedItem submit->dropdown#close"

  def menu_tag(**options, &block)
    data = options.fetch(:data, {})
    tag.div(role: "group", tabindex: -1, **options, class: class_names("menu", options[:class]), popover: "",
      data: { **data, dropdown_target: "menu", action: token_list(MENU_ACTIONS, data[:action]) }, &block)
  end
end
