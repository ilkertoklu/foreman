module UsersHelper
  def credit_spending(spent, budget)
    if budget.nil?
      credits(spent)
    else
      tag.span "#{credits(spent)} / #{credits(budget)}", class: ("txt-destructive" if spent >= budget)
    end
  end

  def guest_note(guest, visible_projects:)
    if guest.invited_projects.none?
      "Projects: none"
    elsif (names = (visible_projects & guest.invited_projects).map(&:name)).any?
      "Projects: #{names.join(", ")}"
    end
  end

  def role_flag(user)
    tag.span user.role_name, class: "settings__flag"
  end

  def account_page_path(user)
    script_name = user.account.slug
    user.guest? ? root_path(script_name:) : project_path(user.account.hq, script_name:)
  end
end
