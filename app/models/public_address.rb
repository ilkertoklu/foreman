module PublicAddress
  BLOCKED_RANGES = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24
    192.168.0.0/16 198.18.0.0/15 224.0.0.0/4 240.0.0.0/4 ::1/128 ::/128 fc00::/7 fe80::/10 ::ffff:0:0/96
    64:ff9b::/96 64:ff9b:1::/48 2002::/16
  ].map { IPAddr.new(it) }

  RESOLVE_TIMEOUT = 2.seconds

  def self.private?(host)
    self.for(host).nil?
  end

  def self.for(host)
    addresses = addresses_of(host).map { IPAddr.new(it.to_s) }
    addresses.min_by { it.ipv4? ? 0 : 1 }&.to_s if addresses.none? { |address| BLOCKED_RANGES.any? { it.include?(address) } }
  rescue IPAddr::InvalidAddressError
    nil
  end

  def self.addresses_of(host)
    Resolv::DNS.open do |dns|
      dns.timeouts = RESOLVE_TIMEOUT.to_i
      Resolv.new([ Resolv::Hosts.new, dns ]).getaddresses(host.to_s)
    end
  end
  private_class_method :addresses_of
end
