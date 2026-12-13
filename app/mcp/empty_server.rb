class EmptyServer
  PROTOCOL_VERSION = "2025-06-18"

  def request(message, **)
    case message[:method]
    when "initialize" then { "result" => { "protocolVersion" => PROTOCOL_VERSION } }
    when "tools/list" then { "result" => { "tools" => [] } }
    else { "error" => { "code" => -32601, "message" => "Method not found" } }
    end
  end

  def notify(*, **) = nil
  def cancel(*, **) = nil
  def close = nil
end
