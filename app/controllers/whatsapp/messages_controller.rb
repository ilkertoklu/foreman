class Whatsapp::MessagesController < ActionController::API
  include InboundPosts

  before_action { head :not_found unless Whatsapp.configured? }
  limit_body_to 1.megabyte

  def show
    if params["hub.mode"] == "subscribe" && Whatsapp.verify_token?(params["hub.verify_token"])
      render plain: params["hub.challenge"]
    else
      head :forbidden
    end
  end

  def create
    if Whatsapp.signed?(request.raw_post, request.headers["X-Hub-Signature-256"])
      Whatsapp::Message.all_in(JSON.parse(request.raw_post)).each { Whatsapp::ReceiveJob.perform_later(it) }
      head :ok
    else
      head :unauthorized
    end
  rescue JSON::ParserError
    head :bad_request
  end
end
