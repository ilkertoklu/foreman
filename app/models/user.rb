class User < ApplicationRecord
  include Initials, Role, Deactivatable, Decider, Navigation, Budgeted

  belongs_to :account
  belongs_to :identity
  has_many :chats, foreign_key: :creator_id, dependent: :destroy, inverse_of: :creator
  has_many :connections, dependent: :destroy
  has_one :phone, dependent: :destroy
  has_many :document_templates, as: :owner, dependent: :destroy
  has_many :agents, foreign_key: :creator_id, dependent: :destroy, inverse_of: :creator
  has_many :approverships, class_name: "Agent::Approver", dependent: :delete_all
  has_many :agent_pins, class_name: "Agent::Pin", dependent: :delete_all
  has_many :projects, foreign_key: :creator_id, inverse_of: :creator
  has_many :decision_snoozes, class_name: "Decision::Snooze", dependent: :delete_all
  has_many :project_accesses, class_name: "Project::Access", dependent: :delete_all
  has_many :memories, dependent: :delete_all
  has_many :push_subscriptions, dependent: :delete_all
  has_many :invited_projects, through: :project_accesses, source: :project

  MAX_INSTRUCTIONS = 4_000
  MAX_NAME = 100

  validates :name, presence: true
  validates :name, length: { maximum: MAX_NAME }, if: :name_changed?
  normalizes :instructions, with: -> { it.gsub("\r\n", "\n") }
  validates :instructions, length: { maximum: MAX_INSTRUCTIONS }

  delegate :email_address, :reconnect_streams, to: :identity

  after_update_commit :reconnect_streams, if: -> { saved_change_to_role? || saved_change_to_deactivated_at? }

  scope :alphabetically, -> { order(:name) }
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

  def starter_prompts
    StarterPrompt.for(self)
  end

  def accessible_chats
    Chat.accessible_to(self)
  end

  def accessible_agents
    Agent.accessible_to(self)
  end

  def agent_counts_by_project
    accessible_agents.group(:project_id).count
  end

  def awaiting_first_agent?
    !guest? && first_agent_skipped_at.nil? && agents.none? && chats.none?
  end

  def skip_first_agent
    update! first_agent_skipped_at: Time.current
  end

  def wants_push?(event)
    case event.to_sym
    when :decisions then push_decisions?
    when :chat_finished then push_chat_finished?
    when :run_failed then push_run_failed?
    end
  end

  def available_connections
    connections.usable
  end

  def connection_to(integration_key)
    available_connections.find_by(integration_key: integration_key)
  end

  def start_linking_phone
    # By id, so a phone another request created first doesn't leave the discarded copy cached as this user's phone.
    Phone.create_or_find_by!(user_id: id).start_linking
  end

  def unconnected_integrations
    connected = available_connections.pluck(:integration_key)
    Integration.connectable.reject { connected.include?(it.key) }
  end
end
