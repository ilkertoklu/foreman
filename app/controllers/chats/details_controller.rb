class Chats::DetailsController < ApplicationController
  include ChatScoped

  def show
    @memories_count = @chat.memories.count
  end
end
