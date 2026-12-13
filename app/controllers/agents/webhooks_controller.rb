class Agents::WebhooksController < ActionController::API
  include InboundPosts

  wrap_parameters false
  limit_body_to 5.megabytes
  rate_limit to: 30, within: 1.minute, by: -> { params[:token] }, with: -> { response.set_header("Retry-After", "60"); head :too_many_requests }

  def create
    agent = Agent.accepting_webhooks.find_by!(token: params[:token])
    agent.run_later(trigger: :webhook, input: payload)
    head :accepted
  end

  private
    def payload
      text = form_text || request.raw_post.to_s.dup.force_encoding(Encoding::UTF_8).scrub
      JSON.pretty_generate(JSON.parse(text))
    rescue JSON::ParserError
      text
    end

    def form_text
      if request.media_type == "application/x-www-form-urlencoded"
        fields = request.request_parameters
        json_in_one_field?(fields) ? fields.values.first : fields.to_json
      end
    end

    def json_in_one_field?(fields)
      fields.one? && fields.values.first.is_a?(String)
    end
end
