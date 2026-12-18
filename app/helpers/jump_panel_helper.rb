module JumpPanelHelper
  def jump_panel
    @jump_panel ||= JumpPanel.new(Current.user, view: cookies[:sidebar_view], closed_projects: cookies[:sidebar_closed_projects])
  end

  def jump_panel_page?(record)
    url_for(record) == page_beside_jump_panel
  end

  def page_beside_jump_panel
    request.path
  end
end
