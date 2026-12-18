require "test_helper"

class GuestManagementTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "an owner invites guests into a project, and the email leads to the chats, not to the join link" do
    assert_enqueued_emails 1 do
      post users_guest_invitations_path, params: { email_addresses: "dana@customer.example", project_id: projects(:budget).id }
    end

    guest = accounts(:acme).users.joins(:identity).find_by!(identities: { email_address: "dana@customer.example" })
    assert guest.guest?
    assert_includes projects(:budget).guests, guest
    assert_redirected_to users_path
    assert_match(/invited.*2026 budget.*guest|guest.*2026 budget/i, flash[:notice])

    email = AccountMailer.guest_invitation(guest, projects(:budget), users(:amy_acme))
    assert_includes email.text_part.decoded, "#{accounts(:acme).slug}/chats"
    assert_no_match accounts(:acme).join_code, email.text_part.decoded
  end

  test "inviting a member as a guest changes nothing for them" do
    post users_guest_invitations_path, params: { email_addresses: "mike@acme.example", project_id: projects(:budget).id }

    assert users(:mike_acme).reload.member?
    assert_match(/already a member/i, flash[:notice])
  end

  test "members don't invite guests" do
    sign_in_as identities(:mike)
    post users_guest_invitations_path, params: { email_addresses: "dana@customer.example", project_id: projects(:budget).id }

    assert_response :forbidden
  end

  test "the people page lists guests after the members, marked, and an owner can make one a member or remove them" do
    guest = invite_guest

    get users_path
    assert_select "#members ##{dom_id(guest, :guest)} .settings__flag", "Guest"
    assert_select "##{dom_id(guest, :guest)}", /2026 budget/
    assert_select "select#guest_project_id option", projects(:budget).name

    post user_membership_path(guest)
    assert guest.reload.member?

    other = invite_guest("erin@customer.example")
    delete user_path(other)
    assert other.reload.deactivated?
    assert_equal [ users(:customer_acme) ], projects(:budget).reload.guests
  end

  test "a member sees a guest's projects only where they see the project" do
    guest = invite_guest
    projects(:budget).update!(creator: users(:amy_acme))
    projects(:budget).update!(all_access: false)
    sign_in_as identities(:mike)

    get users_path
    assert_select "##{dom_id(guest, :guest)}", text: /#{guest.name}/
    assert_select "##{dom_id(guest, :guest)}", text: /2026 budget/, count: 0

    projects(:budget).accesses.create!(user: users(:mike_acme))
    get users_path
    assert_select "##{dom_id(guest, :guest)} .settings__row-text", guest.email_address
    assert_select "##{dom_id(guest, :guest)} .settings__row-note", "Projects: 2026 budget"
  end

  test "a guest isn't made an owner" do
    guest = invite_guest

    post user_ownership_path(guest)
    assert_response :not_found
  end

  test "whoever manages a project lets account guests in and out" do
    guest = invite_guest
    project = accounts(:acme).projects.create!(name: "Launch", creator: users(:mike_acme))
    sign_in_as identities(:mike)

    patch project_path(project), params: { project: { person_ids: [ "", guest.id ] } }
    assert_includes project.guests, guest

    get project_path(project)
    assert_select "##{dom_id(guest, :project_person)}", /#{guest.name}.*Guest/m

    patch project_path(project), params: { project: { person_ids: [ "" ] } }
    assert_not_includes project.reload.guests, guest
  end

  test "someone who doesn't manage the project can't" do
    guest = invite_guest
    sign_in_as identities(:mike)
    patch project_path(projects(:budget).tap { it.update!(creator: users(:amy_acme)) }), params: { project: { person_ids: [ "", guest.id ] } }

    assert_response :forbidden
  end

  test "a chat's author shows it to guests from its details" do
    chat = users(:amy_acme).chats.start("Budget", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))

    get chat_details_path(chat)
    assert_select "dd", /Can’t see it/
    assert_select "form[data-turbo-frame=_top] button[aria-label=?]", "Show to guests", text: "Show"

    post chat_guest_share_path(chat)
    assert chat.reload.shown_to_guests?
    assert_equal users(:amy_acme), chat.guest_share.creator
    assert_equal "Guests of #{projects(:budget).name} can now see this chat. They can only read the replies.", flash[:notice]

    get chat_details_path(chat)
    assert_select "dd", /Can see it, but not its connections and tools/
    assert_select "button[aria-label=?]", "Hide from guests", text: "Hide"

    delete chat_guest_share_path(chat)
    assert_not chat.reload.shown_to_guests?
    assert_equal "Guests can no longer see this chat.", flash[:notice]
  end

  test "a chat in the project everyone is in can't be shown to guests, and its details don't offer it" do
    chat = users(:amy_acme).chats.start("Announcement", model: ChatModel.default_for(users(:amy_acme)), project: projects(:acme_hq))

    get chat_details_path(chat)
    assert_select "button[aria-label=?]", "Show to guests", count: 0

    post chat_guest_share_path(chat)
    assert_not chat.reload.shown_to_guests?
    assert_match(/guest/i, flash[:alert])
  end

  test "a guest chosen for a project is let in as a guest, never invited as a member" do
    guest = invite_guest

    patch project_path(projects(:budget)), params: { project: { person_ids: [ "", guest.id ] } }
    assert_empty projects(:budget).members
    assert_includes projects(:budget).guests, guest
  end

  test "the join link turns away a removed guest" do
    guest = invite_guest
    guest.deactivate
    sign_in_as guest.identity
    within_account accounts(:acme)

    get join_path(accounts(:acme).join_code, script_name: "")
    assert_redirected_to session_menu_url(script_name: "")
  end

  private
    def invite_guest(address = "dana@customer.example")
      identity = Identity.create!(email_address: address)
      accounts(:acme).invite_guests([ identity ], to: projects(:budget), by: users(:amy_acme))
      accounts(:acme).guests.find_by!(identity: identity)
    end
end
