class AgentsMailbox < ApplicationMailbox
  before_processing :bounce_unless_an_agent_takes_it

  def process
    inbound_mail.run_agent
  end

  private
    def inbound_mail
      @inbound_mail ||= Agent::InboundMail.new(mail)
    end

    def bounce_unless_an_agent_takes_it
      bounced! unless inbound_mail.agent&.accepts_more_email?
    end
end
