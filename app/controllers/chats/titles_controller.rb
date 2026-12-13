class Chats::TitlesController < ApplicationController
  include ChatScoped

  def edit
  end

  def update
    @chat.rename params.expect(chat: [ :title ])[:title]
  end
end
