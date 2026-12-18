ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "turbo/broadcastable/test_helper"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/name_resolution_test_helper"
require_relative "test_helpers/fake_llm"
require_relative "test_helpers/model_replies_test_helper"
require_relative "test_helpers/fake_tools_test_helper"
require_relative "test_helpers/teams_bot_test_helper"
require_relative "test_helpers/whatsapp_test_helper"
require_relative "test_helpers/offline_oauth_test_helper"
require_relative "test_helpers/oauth_apps_test_helper"
require_relative "test_helpers/microsoft_test_helper"
require_relative "test_helpers/office_files_test_helper"
require_relative "test_helpers/push_test_helper"
require_relative "test_helpers/request_body_test_helper"
require_relative "test_helpers/code_execution_test_helper"
require_relative "test_helpers/query_count_test_helper"

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)
    parallelize_setup { |worker| ImageFile.slots = ImageFile::Slots.new(2, directory: Rails.root.join("tmp/image_file/test-#{worker}")) }

    fixtures :all

    include NameResolutionTestHelper
    include ModelRepliesTestHelper
    include FakeToolsTestHelper
    include OAuthAppsTestHelper
    include MicrosoftTestHelper
    include OfficeFilesTestHelper
    include CodeExecutionTestHelper
    include QueryCountTestHelper
    include Turbo::Broadcastable::TestHelper

    setup :forget_rate_limits, :stub_upstream_calls
    teardown :restore_env, :restore_chat_models

    def hold(chat)
      claim chat, claimed_until: 30.seconds.from_now
    end

    def crash_while_holding(*chats)
      claim(*chats, claimed_until: 1.second.ago)
    end

    def release(chat)
      Chat.where(id: chat.id).update_all(claim_token: nil, claimed_until: nil)
    end

    def with_chat_models(models)
      original = Rails.configuration.x.chat_models
      Rails.configuration.x.chat_models = models
      yield
    ensure
      Rails.configuration.x.chat_models = original
    end

    def without_billing
      original = Rails.configuration.x.billing
      Rails.configuration.x.billing = false
      yield
    ensure
      Rails.configuration.x.billing = original
    end

    def with_thinker(&)
      with_chat_models [ *FakeLLM::CHAT_MODELS, FakeLLM::THINKER ], &
    end

    def thinker
      ChatModel.for("fake-thinker", "fake")
    end

    def stub_env(values)
      @env_before = values.keys.index_with { ENV[it] }.merge(@env_before.to_h)
      ENV.update(values)
    end

    def with_env(values)
      before = values.keys.index_with { ENV[it] }
      ENV.update(values)
      yield
    ensure
      ENV.update(before)
    end

    def respond(chat)
      Chat.find(chat.id).respond
    ensure
      chat.reload if Chat.exists?(chat.id)
    end

    private
      def forget_rate_limits
        Rails.cache.clear
      end

      def stub_upstream_calls
        @stubs = Faraday::Adapter::Test::Stubs.new
        @stubs.singleton_class.attr_accessor :ipaddr
        Upstream.http_adapter = [ :test, @stubs ]
      end

      def restore_env
        ENV.update(@env_before) if @env_before
      end

      def restore_chat_models
        Rails.configuration.x.chat_models = FakeLLM::CHAT_MODELS
      end

      def claim(*chats, claimed_until:)
        Chat.where(id: chats).update_all(claim_token: SecureRandom.uuid, claimed_until:)
      end
  end
end

class ActionDispatch::IntegrationTest
  include SessionTestHelper

  def queries_during(on: nil, &)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || (on && !payload[:sql].include?(on)) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end
end

class ActionCable::Channel::TestCase
  include Rails::Dom::Testing::Assertions
  include Turbo::TestAssertions

  private
    def document_root_element
      Rails::Dom::Testing.html_document.parse(transmissions.last).root
    end
end
