class Connection < ApplicationRecord
  include PublicUrl, Health

  belongs_to :user, default: -> { Current.user }
  belongs_to :account, default: -> { user.account }

  encrypts :access_token
  serialize :microsoft_credentials, coder: JSON
  encrypts :microsoft_credentials

  enum :status, %w[ pending connected ].index_by(&:itself), default: :pending

  validates :integration_key, inclusion: { in: ->(_) { Integration.keys } }
  validates :url, presence: true, if: :custom?
  validates :access_token, presence: true, if: :custom?

  before_destroy :deauthorize, if: :uses_oauth?
  after_update_commit :continue_chats_waiting_for_it_later, if: :became_usable?

  scope :alphabetically, -> { order(:integration_key, :name) }
  scope :custom, -> { where(integration_key: "custom") }
  scope :standard, -> { where.not(integration_key: "custom") }
  scope :abandoned, -> { pending.where(created_at: ...1.day.ago) }
  scope :awaiting_authorization, -> { pending.or(broken) }

  def self.cleanup
    abandoned.destroy_all
  end

  delegate :authorization_url, :deauthorize, to: :authorization

  def integration
    Integration.find(integration_key)
  end

  def custom?
    integration_key == "custom"
  end

  def display_name
    name.presence || integration.name
  end

  def tool_prefix
    custom? ? "custom#{id}" : integration_key
  end

  def server_url
    custom? ? url : integration.url
  end

  def mcp(chat: nil)
    (@mcps ||= {})[chat] ||= integration.mcp_for(self, chat: chat)
  end

  def tools
    mcp.tools
  end

  def read_tools
    tools.select(&:read_only?)
  end

  def tool_named(name)
    tools.detect { server_tool_name(it.name) == name }
  end

  def tool_inputs(tool)
    tool.parameters_schema.to_h["properties"].to_h.keys
  end

  def uses_oauth?
    access_token.blank? && integration.oauth_ready? && !custom?
  end

  def authorization
    @authorization ||= integration.authorization_for(self)
  end

  def authorize(params)
    authorization.authorize(params)
    update!(status: :connected, broken_at: nil, failure: nil)
    note_who_signed_in
  end

  def abandon
    destroy if pending?
  end

  def verify
    reach
    connected!
    note_who_signed_in
    true
  rescue Health::Unreachable => error
    errors.add :base, error.message
    false
  end

  def continue_chats_waiting_for_it
    Chat.continue_after_connecting(user)
  end

  def note_who_signed_in
    if (account = integration.signed_in_as(self))
      update!(signed_in_as: account)
    end
  rescue *Upstream::FAILURES, JSON::ParserError
    nil
  end

  def owns_tool?(tool_name)
    tool_name.start_with?("#{tool_prefix}_")
  end

  def server_tool_name(tool_name)
    tool_name.delete_prefix("#{tool_prefix}_")
  end

  def always_asks?(tool_name)
    integration.always_asks?(server_tool_name(tool_name))
  end

  def tool_title(tool_name)
    name = server_tool_name(tool_name)
    integration.tool_title(name, server_title: tool_titles[name])
  end

  def remember_tool_titles(titles)
    return if titles == tool_titles

    persisted? ? update_column(:tool_titles, titles) : self.tool_titles = titles
  end

  private
    def became_usable?
      usable? && (saved_change_to_status? || saved_change_to_broken_at?)
    end

    def continue_chats_waiting_for_it_later
      Connection::ContinueChatsJob.perform_later(self)
    end
end
