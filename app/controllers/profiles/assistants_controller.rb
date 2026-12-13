class Profiles::AssistantsController < ApplicationController
  def show
    @memories = Current.user.memories.recent.includes(:chat)
    @templates = Current.user.document_templates.listed.index_by(&:kind)
    @account_templates = Current.account.document_templates.listed.index_by(&:kind)
    @models = ChatModel.recommended_first
    @default_model = Current.account.default_chat_model
    @server_model = ChatModel.server_default
    @own_model = ChatModel.default_for(Current.user)
  end
end
