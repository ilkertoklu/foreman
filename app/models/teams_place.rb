class TeamsPlace < ApplicationRecord
  include Asking

  NO_AGENT_NOTICE_EVERY = 1.day

  belongs_to :account
  belongs_to :agent, optional: true
  belongs_to :added_by, class_name: "User", optional: true
  has_many :channels, class_name: "TeamsPlace::Channel", dependent: :delete_all
  has_many :threads, class_name: "TeamsThread", dependent: :delete_all

  validates :tenant_id, uniqueness: true
  validates :agent, inclusion: { in: ->(place) { place.shared_agents } }, allow_nil: true

  def self.receive(activity)
    find_by(tenant_id: activity.tenant_id)&.receive(activity)
  end

  def receive(activity)
    return unless activity.mentions_bot? && answers?(activity)

    if (answering = agent_for(activity.channel_id))
      thread_of(activity).hear activity.text, from: activity.sender_name, agent: answering
    else
      tell_no_agent_yet activity
      ask_who_answers activity.sender_name
    end
  end

  def shared_agents
    account.agents.where.not(project_id: nil).alphabetically
  end

  def title
    "Teams · #{name}"
  end

  def url
    Rails.application.routes.url_helpers.account_apps_url(script_name: account.slug, anchor: "teams", **Rails.application.config.action_mailer.default_url_options)
  end

  private
    def agent_for(channel_id)
      channels.find_by(channel_id: channel_id)&.agent || agent
    end

    def answers?(activity)
      answers_other_companies? || TeamsBot.tenant_of(activity.sender_account_id, service_url: activity.service_url, conversation_id: activity.conversation_id) == tenant_id
    rescue TeamsBot::Error
      false
    end

    def thread_of(activity)
      threads.create_or_find_by!(conversation_id: activity.conversation_id) { it.service_url = activity.service_url }.tap do
        it.update! service_url: activity.service_url, reply_to_id: activity.id
      end
    end

    def tell_no_agent_yet(activity)
      if Rails.cache.write([ "teams_places", id, "no_agent_notice", activity.sender_account_id ], true, unless_exist: true, expires_in: NO_AGENT_NOTICE_EVERY)
        TeamsBot.deliver activity.service_url, activity.conversation_id, type: "message", textFormat: "markdown", replyToId: activity.id,
          text: "There’s no agent here yet. Once someone chooses one [in Foreman](#{url}), it will answer your questions here."
      end
    end
end
