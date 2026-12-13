class Teams::MessagesController < ActionController::API
  include InboundPosts

  wrap_parameters false
  limit_body_to 1.megabyte
  before_action { head :unauthorized unless TeamsBot.available? && TeamsBot.authentic?(request.authorization, service_url: activity["serviceUrl"]) }

  def create
    TeamsBot::ReceiveJob.perform_later(activity) if TeamsBot::Activity.new(activity).then { it.message? || it.bot_added_to_personal_chat? }
    head :ok
  end

  private
    def activity
      @activity ||= JSON.parse(request.raw_post).then { it.is_a?(Hash) ? it : {} }
    rescue JSON::ParserError
      @activity = {}
    end
end
