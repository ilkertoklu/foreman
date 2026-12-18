class ChatsController < ApplicationController
  include Paginated, AnswerRateLimited, FramedInPanel

  allow_guests only: %i[ index show new ]
  before_action :set_chat, only: :destroy
  before_action :set_readable_chat, only: :show
  before_action :send_guests_to_their_chats, only: :new
  before_action :welcome_with_first_agent, only: :new, if: :landing?

  CHAT_LISTS = %w[ mine all archived ].freeze
  DEFAULT_CHAT_LIST = "mine"

  def index
    if Current.user.guest?
      @chats = paginate Chat.shown_to_guest(Current.user).recent.includes(:project, :creator)
      render :guest_index
    else
      @list = params[:list].presence_in(CHAT_LISTS) || DEFAULT_CHAT_LIST
      @projects = Current.user.visible_projects.hq_first.alphabetically
      if (@query = params[:q].to_s.squish.first(200)).present?
        @results = Chat.search(@query, by: Current.user)
      else
        chats = chats_in_list
        @chats_count, @chats = chats.count, paginate((@list == "mine" ? chats.pinned_first : chats.recent).includes(:creator, :project, :pin, :archival))
        @waiting_chat_ids = Current.user.waiting_chat_ids
      end
    end
  end

  def new
    @project = Current.user.visible_projects.find_by(id: params[:project_id])
    keep_draft shared_from_another_app
    set_desk
  end

  def create
    @chat = Current.user.chats.start(chat_params[:content], model: ChatModel.find_or_default_for(Current.user, chat_params[:model]), project: project,
      files: chat_params[:files], web_search: chat_params.fetch(:web_search, false), effort: chat_params[:thinking_effort],
      permission_mode: chat_params[:permission_mode].presence_in(Chat.permission_modes_in(Current.account)))

    if @chat.persisted?
      redirect_to @chat
    else
      @project, @model = @chat.project, ChatModel.find_available(chat_params[:model])
      keep_draft chat_params[:content]
      set_desk
      render :new, status: :unprocessable_content
    end
  end

  def show
    render :guest_show if Current.user.guest?
  end

  def destroy
    @chat.destroy!
    if came_from_list?
      redirect_back_or_to chats_path, notice: "Deleted the chat."
    else
      redirect_to new_chat_path, notice: "Deleted the chat."
    end
  end

  private
    def send_guests_to_their_chats
      redirect_to chats_path if Current.user.guest?
    end

    def landing?
      request.path == root_path
    end

    def welcome_with_first_agent
      redirect_to first_agent_path if Current.user.awaiting_first_agent?
    end

    def set_desk
      @gallery = Agent::RecipeGallery.new(Current.user)
      @decisions = Decision::Queue.new(Current.user)
      @recent_chats = Current.user.chats.conversations.unarchived.pinned_first.includes(:project, :pin).limit(7)
      @projects = Current.user.visible_projects.hq_first.alphabetically
      @agent_counts = Current.user.agent_counts_by_project
      @decision_counts = Current.user.pending_decision_counts_by_project
      @broken_connections = Current.user.connections.broken.to_a
      @connections = Current.user.available_connections.alphabetically
      @models_available = ChatModel.available.any?
      @credit_limit = Current.user.credit_usage.most_pressing if Foreman.billing?
      if (@welcome = !@gallery.agents_made? || params.key?(:welcome))
        @recipes_to_try = Agent::RecipeSetup.to_try_for(Current.user)
        @integrations_to_connect = Current.user.unconnected_integrations.first(2)
      end
    end

    def keep_draft(content)
      @content, @effort, @permission_mode = content, params.dig(:chat, :thinking_effort), params.dig(:chat, :permission_mode)
      @web_search = params.dig(:chat, :web_search) == "1"
    end

    def shared_from_another_app
      content, url = params[:content].to_s, params[:url].to_s
      content.include?(url) ? content : [ content, url ].compact_blank.join("\n")
    end

    def set_chat
      @chat = Current.user.chats.find(params[:id])
    end

    def set_readable_chat
      @chat = Current.user.accessible_chats.find_by(id: params[:id]) or redirect_to chats_path, alert: "That chat doesn’t exist anymore."
    end

    def chats_in_list
      case @list
      when "all" then Current.user.accessible_chats.conversations.unarchived
      when "archived" then Current.user.chats.conversations.archived
      else Current.user.chats.conversations.unarchived
      end
    end

    def came_from_list?
      request.referer.present? && URI(request.referer).path.end_with?("/chats")
    end

    def chat_params
      params.expect(chat: [ :content, :model, :thinking_effort, :permission_mode, :project_id, :web_search, files: [] ])
    end

    def project
      Current.user.visible_projects.find_by(id: chat_params[:project_id])
    end
end
