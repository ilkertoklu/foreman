class Project < ApplicationRecord
  include Instructions, People, Visibility, Hq

  belongs_to :account, default: -> { creator.account }
  belongs_to :creator, class_name: "User", default: -> { Current.user }, optional: true
  has_many :chats
  has_many :agents
  has_many :document_templates, as: :owner, dependent: :destroy

  MAX_NAME = 100
  MAX_DESCRIPTION = 1_000

  validates :name, presence: true, length: { maximum: MAX_NAME }
  validates :description, length: { maximum: MAX_DESCRIPTION }

  before_destroy -> { agents.find_each(&:stop_answering_in_teams) }
  after_update_commit :show_the_new_name_in_navigation, if: :saved_change_to_name?
  after_destroy_commit -> { account.users.active.reconnect_streams }

  scope :alphabetically, -> { order(:name) }

  def manageable_by?(user)
    creator_id == user.id || user.owner?
  end

  def templates_editable_by?(user)
    account == user.account && manageable_by?(user)
  end

  def template_owner_name
    "project template"
  end

  private
    def show_the_new_name_in_navigation
      sent_at = SendOrder.now

      viewers.active.not_guest.includes(:account, :identity).find_each do |viewer|
        Turbo::StreamsChannel.broadcast_stream_to [ viewer, :navigation_names ], content: viewer.navigation_names_stream(accounts: [], projects: [ self ], agents: [], sent_at: sent_at)
      end
    end
end
