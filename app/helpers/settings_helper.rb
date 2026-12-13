module SettingsHelper
  SettingsPage = Data.define(:key, :name, :path, :gloss, :describe_state) do
    def initialize(describe_state: nil, **) = super

    def state
      describe_state&.call
    end
  end

  def personal_settings_pages
    [
      SettingsPage.new(:profile, "Profile", edit_profile_path, "change the name your team sees, the theme and your keyboard shortcuts."),
      SettingsPage.new(:security, "Security", profile_security_path, "see which devices you’re signed in on and sign out of the ones you don’t recognize.",
        -> { pluralize(Current.identity.sessions.active.count, "session") }),
      SettingsPage.new(:connections, "Connections", connections_path, "connect the tools and MCP servers the assistant looks at for you.",
        -> { connections_state }),
      SettingsPage.new(:notifications, "Notifications", profile_notifications_path, "choose whether to hear about it when a decision waits for you or a reply is ready."),
      SettingsPage.new(:assistant, "Assistant", profile_assistant_path, "write your instructions and manage what the assistant remembers and your document templates.")
    ]
  end

  def account_settings_pages
    owner = Current.user.owner?
    people = SettingsPage.new(:people, "People", users_path,
      owner ? "see members and guests, invite new ones and change their roles." : "see the people in the account and the projects you’re in.",
      -> { people_state })

    if owner
      [
        SettingsPage.new(:account, "Account", edit_account_path, "set the account’s name and what the assistant can do for everyone."),
        SettingsPage.new(:apps, "Apps", account_apps_path, "add Foreman to the chat app your team works in."),
        people,
        (SettingsPage.new(:billing, "Billing", billing_path, "choose a plan, add credits and see who spent how much.",
          -> { Current.account.plan&.name || "No plan" }) if Foreman.billing?)
      ].compact
    else
      [ people ]
    end
  end

  def settings_page(key)
    (personal_settings_pages + account_settings_pages).find { it.key == key }
  end

  private
    def connections_state
      connections = Current.user.connections.connected.to_a
      broken = connections.count(&:broken?)

      if connections.none?
        "No services connected"
      else
        safe_join [ "#{connections.size - broken} connected", (tag.span("#{broken} broken", class: "txt-destructive") if broken.positive?) ].compact, " · "
      end
    end

    def people_state
      guests = Current.account.guests.count
      [ pluralize(Current.account.members.count, "member"), (pluralize(guests, "guest") if guests.positive?) ].compact.join(" · ")
    end
end
