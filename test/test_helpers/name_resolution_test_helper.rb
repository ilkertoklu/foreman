module NameResolutionTestHelper
  SAMPLE_SITES_DOMAIN = ".example"
  PUBLIC_ADDRESS_OF_SAMPLE_SITES = "203.0.113.10"

  module Answers
    mattr_accessor :every_name_resolves_to

    def each_address(name)
      if (address = Answers.every_name_resolves_to || (PUBLIC_ADDRESS_OF_SAMPLE_SITES if name.to_s.end_with?(SAMPLE_SITES_DOMAIN)))
        yield address
      else
        super
      end
    end
  end

  def resolving_every_name_to(address)
    Answers.every_name_resolves_to = address
    yield
  ensure
    Answers.every_name_resolves_to = nil
  end
end

Resolv::DNS.prepend NameResolutionTestHelper::Answers
