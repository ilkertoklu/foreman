module InboundPosts
  extend ActiveSupport::Concern

  EVERY_PARAMETER = [ /./ ]

  class_methods do
    def limit_body_to(bytes)
      before_action { head :content_too_large if request.content_length.to_i > bytes }
    end
  end

  private
    def process_action(*)
      keep_senders_payloads_out_of_logs
      super
    end

    def keep_senders_payloads_out_of_logs
      request.set_header "action_dispatch.parameter_filter", EVERY_PARAMETER
    end
end
