require "ruby_llm/test_helper"

module ModelRepliesTestHelper
  extend ActiveSupport::Concern
  include RubyLLM::TestHelper

  SECONDS_BETWEEN_STOP_CHECKS = 1

  class ScriptedReply < StandardError
    attr_reader :reply

    def initialize(reply)
      @reply = reply
      super("Scripted reply")
    end
  end

  module StubbedProvider
    def complete(messages, headers: {}, usage_recorder: nil, progress_recorder: nil, **options, &)
      render(messages, **options)
      super
    rescue ScriptedReply => scripted
      yield RubyLLM::Chunk.new(role: :assistant, content: scripted.reply.content) if block_given? && scripted.reply.content.present?
      scripted.reply
    end
  end
  RubyLLM::Provider.prepend StubbedProvider

  AtNextRequestStart = Struct.new(:block) do
    def start(*)
      pending, self.block = block, nil
      pending&.call
    end

    def finish(*) = nil
  end

  included do
    setup { stub_replies "OK."; @answering = [] }
    teardown { @answering.each { ActiveSupport::Notifications.unsubscribe(it) } }
  end

  def reply_with(content = "", tool_calls: [], searches: nil, pages_found: [], citations: nil, cost: nil)
    ScriptedReply.new RubyLLM::Message.new(role: :assistant, content: content, tool_calls: tool_calls.index_by(&:id).presence, citations: citations,
      input_tokens: 1, output_tokens: 1, server_tool_use: ({ "web_search_requests" => searches } if searches), reported_cost: cost,
      server_tool_calls: pages_found.map { { type: "web_search_call", raw: { "type" => "web_search_call", "action" => { "sources" => [ { "url" => it } ] } } } })
  end

  def stub_reply_slow_enough_to_stop(text)
    stub_replies text, interval: SECONDS_BETWEEN_STOP_CHECKS
  end

  def while_answering(&block)
    @answering << ActiveSupport::Notifications.subscribe("chat.ruby_llm", AtNextRequestStart.new(block))
  end

  def as_soon_as_the_answer_settles(&next_message)
    settling = ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
      if event.payload[:sql].start_with?(%(UPDATE "chats" SET "status"))
        ActiveSupport::Notifications.unsubscribe(settling)
        next_message.call
      end
    end
    @answering << settling
  end

  def model_calls(chat)
    chat.ruby_llm_usages.where(operation: "chat").count
  end

  def llm(chat)
    ChatAgent.find(chat.id).to_llm
  end

  def request_body(chat)
    JSON.parse(llm(chat).render.to_json)
  end

  def sent_messages(chat)
    strings_in(request_body(chat).values_at("instructions", "input")).join("\n")
  end

  def sent_instructions(chat)
    body = request_body(chat)
    strings_in([ body["instructions"], body["input"].select { instruction?(it) } ]).join("\n")
  end

  def sent_conversation(chat)
    strings_in(request_body(chat)["input"].reject { instruction?(it) }).join("\n")
  end

  def sent_tool_results(chat)
    request_body(chat)["input"].select { it["type"] == "function_call_output" }.map { strings_in(it["output"]).join("\n") }
  end

  def offered_tools(chat)
    Array(request_body(chat)["tools"]).filter_map { it["name"] if it["type"] == "function" }
  end

  def requested_messages
    requests = []
    subscriber = ActiveSupport::Notifications.subscribe("chat.ruby_llm") { |*, payload| requests << payload[:input_messages] }
    yield
    requests
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  private
    def instruction?(item)
      item["role"].in?(%w[ system developer ])
    end

    def strings_in(value)
      case value
      when Hash then value.values.flat_map { strings_in(it) }
      when Array then value.flat_map { strings_in(it) }
      when String then [ value ]
      else []
      end
    end
end
