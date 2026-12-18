class User < ApplicationRecord
  include Initials

  belongs_to :account
  belongs_to :identity
  has_many :chats, foreign_key: :creator_id, dependent: :destroy, inverse_of: :creator
  has_many :connections, dependent: :destroy
  has_one :phone, dependent: :destroy
  has_many :document_templates, as: :owner, dependent: :destroy
  has_many :credit_charges, dependent: :nullify
  has_many :agents, foreign_key: :creator_id, dependent: :destroy, inverse_of: :creator
  has_many :keeperships, class_name: "Agent::Keeper", dependent: :delete_all
  has_many :agent_pins, class_name: "Agent::Pin", dependent: :delete_all
  has_many :projects, foreign_key: :creator_id, inverse_of: :creator
  has_many :decision_snoozes, class_name: "Decision::Snooze", dependent: :delete_all
  has_many :project_accesses, class_name: "Project::Access", dependent: :delete_all
  has_many :memories, dependent: :delete_all
  has_many :push_subscriptions, dependent: :delete_all
  has_and_belongs_to_many :guest_projects, class_name: "Project", join_table: :project_guests

  ROLES = { "owner" => "Owner", "member" => "Member", "guest" => "Guest" }.freeze

  enum :role, ROLES.keys.index_by(&:itself), default: :member

  MAX_INSTRUCTIONS = 4_000
  MAX_NAME = 100

  validates :name, presence: true
  validates :name, length: { maximum: MAX_NAME }, if: :name_changed?
  normalizes :instructions, with: -> { it.gsub("\r\n", "\n") }
  validates :instructions, length: { maximum: MAX_INSTRUCTIONS }

  delegate :email_address, to: :identity

  scope :alphabetically, -> { order(:name) }
  scope :active, -> { where(deactivated_at: nil) }
  scope :seeing, ->(projects) { where(projects.visible_to_the_joined_user.arel.exists) }

  def self.reconnect_streams
    includes(:identity).find_each(&:reconnect_streams)
  end

  def first_name
    name.split.first
  end

  def teammates
    account.members.where.not(id: id)
  end

  def templates_editable_by?(user)
    self == user
  end

  def template_owner_name
    "personal template"
  end

  def visible_projects
    Project.visible_to(self)
  end

  def guest_projects_seen_by(viewer)
    guest_projects.where(id: viewer.visible_projects).alphabetically
  end

  def role_name
    ROLES.fetch(role)
  end

  def starter_prompts
    StarterPrompt.for(self)
  end

  def accessible_chats
    Chat.accessible_to(self)
  end

  def accessible_agents
    Agent.accessible_to(self)
  end

  def runs_awaiting_approval
    accessible_chats.runs.where.not(agent_id: nil)
      .where(id: Message.where(id: pending_decisions.reorder(nil).select(:message_id)).select(:chat_id)).includes(:agent).recent
  end

  def waiting_agent_ids
    runs_awaiting_approval.pluck(:agent_id).to_set
  end

  def waiting_chat_ids
    Message.where(id: pending_decisions.reorder(nil).select(:message_id)).distinct.pluck(:chat_id).to_set
  end

  def agent_counts_by_project
    accessible_agents.group(:project_id).count
  end

  def pending_decision_counts_by_project
    Chat.joins(:tool_calls).left_joins(:agent).where(ruby_llm_tool_calls: { id: pending_decisions.reorder(nil).select(:id) })
      .group(Arel.sql("COALESCE(chats.project_id, agents.project_id)")).count
  end

  def decidable_chats
    Chat.with_agent_deciders.where(agent: Agent.with_decider(self)).or(Chat.where(creator: self).and(Chat.with_agent_deciders.invert_where))
  end

  def pending_decisions
    RubyLLM::ActiveRecord::ToolCall.undecided.where(message: Message.where(chat: decidable_chats.waiting_for_approval)).order(:created_at, :id)
  end

  def navigation_names_stream(accounts: identity.memberships.map(&:account), projects: projects_in_navigation, agents: agents_in_navigation, sent_at: SendOrder.now)
    ApplicationController.renderer.new(script_name: account.slug).render partial: "layouts/navigation_names", formats: [ :turbo_stream ],
      locals: { viewer: self, accounts: accounts, projects: projects, agents: agents, sent_at: sent_at }
  end

  def navigation_names_version
    accounts = identity.memberships.map { [ :account, it.account_id, it.account.name ] }
    projects = projects_in_navigation.pluck(:id, :name).map { [ :project, *it ] }
    agents = agents_in_navigation.pluck(:id, :name).map { [ :agent, *it ] }
    Digest::SHA256.hexdigest((accounts + projects + agents).to_json)
  end

  def decisions_waiting_count
    Decision::Queue.new(self).now_count
  end

  def decides_in?(chat)
    chat.deciders.include?(self)
  end

  def awaiting_first_agent?
    !guest? && first_agent_skipped_at.nil? && agents.none? && chats.none?
  end

  def skip_first_agent
    update! first_agent_skipped_at: Time.current
  end

  def wants_push?(event)
    event.to_s.in?(PushNotification::EVENTS) && self[:"push_#{event}"]
  end

  def monthly_credit_budget
    account.member_credit_budget
  end

  def credits_spent(period = Time.current.all_month)
    credit_charges.where(created_at: period).sum(:amount)
  end

  def credit_usage
    @credit_usage ||= User::CreditUsage.new(self)
  end

  def over_budget?
    Foreman.billing? && monthly_credit_budget.present? && credits_spent >= monthly_credit_budget
  end

  def available_connections
    connections.usable
  end

  def connection_to(integration_key)
    available_connections.find_by(integration_key: integration_key)
  end

  def unconnected_integrations
    connected = available_connections.pluck(:integration_key)
    Integration.connectable.reject { connected.include?(it.key) }
  end

  def manageable_by?(viewer)
    viewer.owner? && viewer.account_id == account_id && (!owner? || account.owners.many?)
  end

  def removable_by?(viewer)
    !owner? && (viewer == self || manageable_by?(viewer))
  end

  def deactivated?
    deactivated_at.present?
  end

  def demote_unless_last_owner
    account.with_lock { account.owners.many? && member! }
  end

  def become_member
    transaction do
      member!
      guest_projects.clear
    end
    reconnect_streams
  end

  def deactivate(by: self)
    transaction do
      chats.responding.find_each(&:cancel)
      agents.each { it.pause_by(by) }
      Agent.where(id: keeperships.select(:agent_id)).find_each { it.release(self) }
      connections.destroy_all
      push_subscriptions.delete_all
      phone&.destroy
      project_accesses.delete_all
      guest_projects.clear
      update!(deactivated_at: Time.current)
      account.regenerate_join_code if removed_member?(by)
    end
    reconnect_streams
  end

  def reconnect_streams
    ActionCable.server.remote_connections.where(current_identity: identity).disconnect
  end

  private
    def projects_in_navigation
      guest? ? Project.none : visible_projects
    end

    def agents_in_navigation
      guest? ? Agent.none : accessible_agents
    end

    def removed_member?(by)
      by != self && !guest?
    end
end
