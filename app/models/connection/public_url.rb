module Connection::PublicUrl
  extend ActiveSupport::Concern

  included do
    class_attribute :allow_private_urls, default: false

    validate :url_must_be_public, if: -> { custom? && url.present? && will_save_change_to_url? }
  end

  def public_url?
    !custom? || allow_private_urls || (url.to_s.start_with?("https://") && !PublicAddress.private?(URI.parse(url).hostname))
  rescue URI::InvalidURIError
    false
  end

  def mcp_context
    RubyLLM.context { it.faraday_adapter = Upstream.adapter_pinned_to_public_address_of(URI.parse(url).hostname) } if custom? && !allow_private_urls
  end

  private
    def url_must_be_public
      uri = URI.parse(url)

      if uri.scheme != "https" && !allow_private_urls
        errors.add :url, "must start with https://"
      elsif !allow_private_urls && PublicAddress.private?(uri.hostname)
        errors.add :url, "must point to a public server"
      end
    rescue URI::InvalidURIError
      errors.add :url, "isn’t a valid address"
    end
end
