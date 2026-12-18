class Account < ApplicationRecord
  include JoinCode, Guests, Credits, Billing, Incineration, Initials, Hq

  has_many :users, dependent: :destroy
  has_many :agents
  has_many :owners, -> { active.owner }, class_name: "User"
  has_many :members, -> { active.not_guest }, class_name: "User"
  has_many :owner_identities, through: :owners, source: :identity
  has_many :chats, dependent: :destroy
  has_many :connections
  has_many :projects, dependent: :destroy
  has_many :document_templates, as: :owner, dependent: :destroy
  has_one :teams_place, dependent: :destroy

  attribute :default_model, default: -> { ChatModel.for_new_accounts&.key }

  MAX_NAME = 100

  before_validation :assign_external_id, on: :create
  validates :name, presence: true
  validates :name, length: { maximum: MAX_NAME }, if: :name_changed?
  normalizes :instructions, with: -> { it.gsub("\r\n", "\n") }
  validates :instructions, length: { maximum: User::MAX_INSTRUCTIONS }
  validate :default_model_offered, on: :update, if: :default_model_changed?

  after_update_commit :show_the_new_name_in_navigation, if: :saved_change_to_name?

  scope :alphabetically, -> { order(:name) }

  def self.create_with_owner(name:, owner_identity:, owner_name:)
    transaction do
      create!(name: name).tap do |account|
        owner = account.users.create!(identity: owner_identity, name: owner_name, role: :owner)
        account.open_hq(started_by: owner)
        account.grant_trial_credits_for(owner_identity)
      end
    end
  end

  def slug
    AccountSlug.for(self)
  end

  def default_chat_model
    ChatModel.find_available(default_model) || ChatModel.available.first
  end

  def connect_teams(organization, by:)
    transaction do
      (reload_teams_place || build_teams_place(added_by: by)).update(tenant_id: organization.tenant_id, name: organization.name)
    end
  end

  def templates_editable_by?(user)
    user.owner? && user.account == self
  end

  def template_owner_name
    "account template"
  end

  private
    def default_model_offered
      errors.add :default_model, "isn’t a model this account can use" unless ChatModel.find_available(default_model)
    end

    def show_the_new_name_in_navigation
      sent_at = SendOrder.now

      User.active.where(identity_id: users.active.select(:identity_id)).includes(:account, :identity).find_each do |viewer|
        Turbo::StreamsChannel.broadcast_stream_to [ viewer, :navigation_names ], content: viewer.navigation_names_stream(accounts: [ self ], projects: [], agents: [], sent_at: sent_at)
      end
    end

    def assign_external_id
      self.external_id ||= loop do
        candidate = SecureRandom.random_number(1_000_000..9_999_999)
        break candidate unless self.class.exists?(external_id: candidate)
      end
    end
end
