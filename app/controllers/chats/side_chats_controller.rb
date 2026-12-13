class Chats::SideChatsController < ApplicationController
  include ChatScoped, FramedInPanel, AnswerRateLimited

  def index
    @side_chats = @chat.side_chats.recent
  end

  def new
  end

  def create
    @side_chat = @chat.start_side_chat(side_chat_params[:content], model: ChatModel.find_or_default_for(Current.user, side_chat_params[:model]),
      files: side_chat_params[:files], web_search: side_chat_params.fetch(:web_search, false), effort: side_chat_params[:thinking_effort])

    if @side_chat.persisted?
      redirect_to @side_chat
    else
      render :new, status: :unprocessable_content
    end
  end

  private
    def side_chat_params
      params.expect(chat: [ :content, :model, :thinking_effort, :web_search, files: [] ])
    end
end
