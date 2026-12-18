class Chat < ApplicationRecord
  include Responding, Files, Revising, Titling, Pinnable, Archivable, GuestVisibility, Moving, Forking, Recalling, Capabilities, Broadcasting, Approvals, Permissions, Connecting, Spending, SideChats

  acts_as_chat owner: :account

  belongs_to :account, default: -> { creator.account }
  belongs_to :creator, class_name: "User", default: -> { Current.user }
  belongs_to :agent, optional: true
  belongs_to :project, optional: true, counter_cache: true

  has_many :credit_charges, dependent: :nullify
  has_one :teams_conversation
  has_one :teams_thread
  has_one :asked_teams_place, class_name: "TeamsPlace", foreign_key: :question_id, inverse_of: :question
  has_many :memories, dependent: :nullify
  has_one :whatsapp_conversation
  has_many :message_attachments, through: :messages, source: :attachments_attachments
  has_many :tool_calls, through: :messages, source: :ruby_llm_tool_calls

  NOTHING_TO_SEND = "Write a message first."

  TRIGGER_EVENTS = {
    "manual" => "Run by hand", "schedule" => "Its time came", "webhook" => "A webhook arrived", "email" => "An email arrived at the agent’s address",
    "outlook" => "An email arrived in Outlook", "teams" => "Someone posted in Teams", "teams_mention" => "Someone asked in Teams", "watch" => "A new item in a tool"
  }.freeze

  enum :trigger, TRIGGER_EVENTS.keys.index_by(&:itself), prefix: :triggered_by

  validates :project, presence: true, if: :project_id?
  validates :project, inclusion: { in: ->(chat) { chat.creator.visible_projects } }, allow_nil: true, if: :will_save_change_to_project_id?
  validate :has_something_to_send, :has_files_that_fit, :has_a_model, on: :post

  after_destroy_commit :restore_agents_last_run, if: -> { run? && agent_id }
  before_destroy :find_deciders_while_their_calls_remain, if: :waiting_for_approval?, unless: :destroyed_by_association, prepend: true
  after_destroy_commit :tell_deciders_nothing_waits, if: -> { @deciders_to_tell }

  scope :recent, -> { order(updated_at: :desc) }
  scope :runs, -> { where.not(trigger: nil) }
  scope :conversations, -> { main_chats.where(trigger: nil) }
  scope :decided_by, ->(user) { where(id: joins(:tool_calls).where(ruby_llm_tool_calls: { id: Decision::Verdict.where(creator: user).select(:tool_call_id) }).select(:id)) }

  def self.destroy_orphaned_runs
    runs.where(agent_id: nil).find_each(&:destroy)
  end

  def self.accessible_to(user)
    return shown_to_guest(user) if user.guest?

    where(creator: user).or(where(account: user.account, project: user.visible_projects))
      .or(where(project: nil, agent: Agent.with_approver(user).or(Agent.shared_with(user))))
  end

  def self.start(content, model:, project: nil, files: [], web_search: false, effort: nil, permission_mode: nil)
    new(model: model&.id, provider: model&.provider, project: project, web_search: web_search, permission_mode: permission_mode || DEFAULT_PERMISSION_MODE)
      .tap { it.post content, files: files, effort: effort }
  end

  def transcript
    messages.questions_and_answers.includes(:feedbacks, ruby_llm_tool_calls: :result).with_attached_attachments
  end

  def post(content, files: [], model: nil, web_search: nil, effort: nil)
    @content_to_post, @upload = content.to_s.strip, Upload.new(files)
    return false unless valid?(:post)

    save! if new_record?
    switch_to model if model
    self.web_search = web_search unless web_search.nil?
    think_with effort.nil? ? thinking_effort : effort
    content = @content_to_post.presence || "Look at the attached #{@upload.files.many? ? "files" : "file"}."
    blobs = @upload.blobs.presence
    load_history_before_the_write_lock
    stage_in_one_commit content, blobs
    update! title: title.presence || self.class.auto_title(content)
    broadcast_queue if queued_messages.exists?
    respond_later unless pending_questions.any?
    true
  end

  def queued_by(user)
    queued_messages.where(sender: user).order(:id)
  end

  def withdraw_queued(id, by:)
    queued_by(by).find_by(id: id)&.withdraw
    broadcast_queue
  end

  def run?
    trigger.present?
  end

  def conversation?
    !run?
  end

  def opening_question_id
    @opening_question_id ||= messages.questions.minimum(:id)
  end

  def agent_keeps_quiet?
    run? && agent.present? && agent.notifies_never?
  end

  def stopped?
    idle? && messages.where.not(role: "system").last&.stops_the_reply?
  end

  def editable_by?(user)
    creator_id == user.id
  end

  def accessible_to?(user)
    self.class.accessible_to(user).exists?(id)
  end

  def display_title
    title.presence || "New chat"
  end

  def model_label
    chat_model&.name || model&.name
  end

  def url
    Rails.application.routes.url_helpers.chat_url(self, script_name: account.slug, **Rails.application.config.action_mailer.default_url_options)
  end

  private
    def think_with(effort)
      self.thinking_effort = effort.presence_in(chat_model&.efforts.to_a)
    end

    def has_something_to_send
      errors.add :base, NOTHING_TO_SEND if @content_to_post.blank? && !@upload.any?
    end

    def has_files_that_fit
      if (error = @upload.error)
        errors.add :base, error
      end
    end

    def has_a_model
      errors.add :base, ChatModel::NONE_AVAILABLE unless model_id
    end

    def load_history_before_the_write_lock
      to_llm
    end

    def stage_in_one_commit(content, blobs)
      transaction { stage content, blobs }
    end

    def stage(content, blobs)
      running? ? queue_from_sender(content, blobs) : ask_later(content, with: blobs)
    rescue RubyLLM::PendingToolCallsError
      queue_from_sender content, blobs
    end

    def queue_from_sender(content, blobs)
      queue content, with: blobs, sender: Current.user || creator
    end

    def find_deciders_while_their_calls_remain
      @deciders_to_tell = deciders
    end

    def tell_deciders_nothing_waits
      @deciders_to_tell.each { Decision.broadcast_to(it) }
    end

    def restore_agents_last_run
      Agent.where(id: agent_id, last_run_id: nil).update_all(last_run_id: Chat.runs.where(agent_id: agent_id).order(created_at: :desc).pick(:id))
    end
end
