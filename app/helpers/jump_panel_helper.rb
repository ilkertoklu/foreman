module JumpPanelHelper
  def jump_panel
    @jump_panel ||= JumpPanel.new(Current.user, view: cookies[:sidebar_view], closed_projects: cookies[:sidebar_closed_projects])
  end
end
