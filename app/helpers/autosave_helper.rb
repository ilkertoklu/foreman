module AutosaveHelper
  def autosave_data
    { controller: "autosave",
      action: "input->autosave#input change->autosave#change focusout->autosave#leave submit->autosave#holdWhileSending " \
        "turbo:submit-start->autosave#sending turbo:submit-end->autosave#sent " \
        "turbo:before-morph-element->autosave#keepUnsent turbo:before-morph-attribute->autosave#keepTyped pagehide@window->autosave#saveBeforeLeaving",
      autosave_saving_value: "Saving…", autosave_saved_value: "Saved", autosave_refused_value: "Not saved",
      autosave_unreachable_value: "We couldn’t reach the server, so your change wasn’t saved. Check your connection and try again." }
  end
end
