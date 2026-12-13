class MagicLinkMailer < ApplicationMailer
  def sign_in_instructions(magic_link)
    @magic_link = magic_link

    mail to: magic_link.identity.email_address, subject: "Your Foreman sign-in code is #{magic_link.code}"
  end
end
