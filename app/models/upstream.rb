module Upstream
  FAILURES = [ RubyLLM::Error, RubyLLM::MCP::Error, RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, Faraday::Error, Timeout::Error ].freeze

  mattr_accessor :http_adapter, default: Faraday.default_adapter

  ADAPTERS_PINNED_TO_PUBLIC_ADDRESSES = Concurrent::Map.new

  def self.http(url = nil, timeout:, address: nil)
    Faraday.new(url, request: { timeout: timeout.to_i }) do |faraday|
      if address
        faraday.adapter(*Array(http_adapter)) { it.ipaddr = address }
      else
        faraday.adapter(*Array(http_adapter))
      end
    end
  end

  def self.adapter_pinned_to_public_address_of(host)
    ADAPTERS_PINNED_TO_PUBLIC_ADDRESSES.compute_if_absent([ host, http_adapter ]) do
      adapter, *options = Array(http_adapter)

      Class.new(Faraday::Adapter.lookup_middleware(adapter)) do
        define_method(:initialize) do |app = nil, *|
          address = PublicAddress.for(host) or raise Faraday::ConnectionFailed, "#{host} no longer points to a public server"
          super(app, *options) { it.ipaddr = address }
        end
      end
    end
  end
end
