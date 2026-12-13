class Chats::CancellationsController < ApplicationController
  include ChatScoped

  def create
    @chat.cancel
    head :no_content
  end
end
