require "test_helper"

class Whatsapp::MessagesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper, WhatsappTestHelper

  test "Meta's check of the address is answered with its challenge only for the right token" do
    get whatsapp_messages_path, params: { "hub.mode" => "subscribe", "hub.verify_token" => "verify-me", "hub.challenge" => "1158201444" }
    assert_response :ok
    assert_equal "1158201444", response.body

    get whatsapp_messages_path, params: { "hub.mode" => "subscribe", "hub.verify_token" => "wrong", "hub.challenge" => "1" }
    assert_response :forbidden
  end

  test "a signed delivery queues each message" do
    body = { entry: [ { changes: [ { field: "messages", value: { messages: [ whatsapp_message(from: "15550101234", text: "Hello") ] } } ] } ] }.to_json

    assert_enqueued_jobs 1, only: Whatsapp::ReceiveJob do
      post whatsapp_messages_path, params: body, headers: signed(body)
    end
    assert_response :ok
  end

  test "an unsigned or wrongly signed delivery is refused" do
    body = { entry: [] }.to_json

    post whatsapp_messages_path, params: body, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized

    post whatsapp_messages_path, params: body, headers: signed(body).merge("X-Hub-Signature-256" => "sha256=#{"0" * 64}")
    assert_response :unauthorized
    assert_no_enqueued_jobs
  end

  test "without WhatsApp set up there's nothing here" do
    stub_env "WHATSAPP_APP_SECRET" => nil
    post whatsapp_messages_path, params: "{}", headers: signed("{}")
    assert_response :not_found
  end

  private
    def signed(body)
      { "Content-Type" => "application/json", "X-Hub-Signature-256" => "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", "app-secret", body)}" }
    end
end
