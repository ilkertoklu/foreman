module SidePanelHelper
  def side_panel_open?(cookie, by_default:)
    cookies[cookie].present? ? cookies[cookie] == "open" : by_default
  end
end
