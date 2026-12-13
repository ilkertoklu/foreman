class Agents::ChatsController < ApplicationController
  include AgentScoped, AnswerRateLimited, Paginated, AgentPage

  allow_readers

  def create
    @chat = @agent.start_conversation(chat_params[:content], files: chat_params[:files], web_search: chat_params.fetch(:web_search, false))

    if @chat.persisted?
      redirect_to @chat
    else
      @runs = paginate @agent.runs if @agent.runs_visible_to?(Current.user)
      @content = chat_params[:content]
      prepare_agent_page
      render "agents/show", status: :unprocessable_content
    end
  end

  private
    def chat_params
      params.expect(chat: [ :content, :web_search, files: [] ])
    end
end
