class AgentDraftAgent < ApplicationAgent
  inputs :draft

  owner { draft.account }
  schema -> { draft.schema }
end
