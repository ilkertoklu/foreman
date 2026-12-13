class AccountMailer < ApplicationMailer
  def invitation(account, identity, inviter)
    @account, @inviter = account, inviter
    @url = join_url(account.join_code, script_name: "")

    mail to: identity.email_address, subject: "#{inviter.name} invited you to #{account.name} on Foreman"
  end

  def guest_invitation(guest, project, inviter)
    @account, @project, @inviter = guest.account, project, inviter
    @url = chats_url(script_name: @account.slug)

    mail to: guest.email_address, subject: "#{inviter.name} invited you to read the chats in #{project.name} on Foreman"
  end

  def credits_exhausted(account)
    @account = account
    @url = billing_url(script_name: account.slug)

    mail to: account.owner_identities.pluck(:email_address), subject: "#{account.name} is out of Foreman credits"
  end
end
