class TitleAgent < ApplicationAgent
  inputs :account

  owner { account }
end
