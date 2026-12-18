module DialogHelper
  def dialog_tag(**options, &block)
    tag.dialog(**options, class: class_names("dialog", options[:class]),
      data: { dialog_target: "dialog", action: "click->dialog#closeOnBackdrop turbo:before-morph-attribute->dialog#keepOpenWhileMorphed turbo:submit-end->dialog#closeOnSuccess turbo:before-cache@document->dialog#close" }, &block)
  end

  def drawer_tag(**options, &block)
    data = options.fetch(:data, {})
    tag.div(**options, class: class_names("drawer", options[:class]), popover: "",
      data: { **data, controller: token_list("drawer", data[:controller]),
              action: token_list(data[:action], "beforetoggle->drawer#beforeToggle toggle->drawer#toggled keydown->drawer#closeOnTabbingOut",
                "turbo:before-cache@document->drawer#close resize@window->drawer#closeWithoutButton turbo:before-morph-attribute@document->drawer#keepSheltered") }, &block)
  end
end
