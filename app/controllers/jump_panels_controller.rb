class JumpPanelsController < ApplicationController
  helper_method :page_beside_jump_panel

  def show
  end

  private
    def page_beside_jump_panel
      params[:from]
    end
end
