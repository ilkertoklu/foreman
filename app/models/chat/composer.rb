class Chat::Composer
  attr_reader :chat, :picker, :selected_model, :permission_mode

  def initialize(user, chat: nil, picks_model: false, model: nil, permission_mode: nil, starting: false, web_search: nil)
    @user, @chat, @starting, @web_search = user, chat, starting, web_search
    @picker = ChatModel.picker_for(user) if picks_model && ChatModel.available.any?
    @selected_model = picker ? picker.choose(model || picker.recommended) : model
    @permission_mode = chat&.permission_mode || permission_mode.presence_in(Chat.permission_modes_in(account)) || Chat::DEFAULT_PERMISSION_MODE if offers_permission_modes?
  end

  def starting?
    @starting
  end

  def web_search?
    @web_search == true
  end

  def web_search_offered?
    !@web_search.nil? && account.web_search_enabled? && (picker&.all || [ selected_model ]).compact.any?(&:web_search?)
  end

  def web_search_on?
    web_search_offered? && web_search? && selected_model&.web_search? || false
  end

  def projects
    starting? ? @user.visible_projects.hq_first.alphabetically.to_a : []
  end

  private
    def account
      @user.account
    end

    def offers_permission_modes?
      chat&.relaxable? || (starting? && !account.changes_disabled?)
    end
end
