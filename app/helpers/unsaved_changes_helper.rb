module UnsavedChangesHelper
  def unsaved_changes_guard(dirty: false)
    { controller: "unsaved", action: "input->unsaved#change submit->unsaved#submit turbo:submit-end->unsaved#submitted turbo:before-visit@document->unsaved#holdVisit beforeunload@window->unsaved#holdUnload", unsaved_confirm_outlet: "#confirm", unsaved_dirty_value: dirty,
      unsaved_message_value: "Leave this page? Unsaved changes will be lost.",
      unsaved_leave_value: "Leave" }
  end
end
