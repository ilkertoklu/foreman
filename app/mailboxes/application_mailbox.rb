class ApplicationMailbox < ActionMailbox::Base
  routing(Agent::InboundMail::ADDRESS => :agents)
end
