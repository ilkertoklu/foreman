class Users::GuestInvitationsController < ApplicationController
  include InvitesByEmail

  before_action :set_project

  def create
    invited, members = Current.account.invite_guests(@identities, to: @project, by: Current.user)

    redirect_to users_path, notice: [
      ("We invited #{invited.map(&:email_address).to_sentence} to #{@project.name} as #{"guest".pluralize(invited.size)}." if invited.any?),
      ("#{members.map(&:email_address).to_sentence} #{members.one? ? "is already a member and can" : "are already members and can"} see the project." if members.any?)
    ].compact.join(" ")
  end

  private
    def set_project
      @project = Current.account.projects.excluding_hq.find(params.expect(:project_id))
    end
end
