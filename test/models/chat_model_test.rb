require "test_helper"

class ChatModelTest < ActiveSupport::TestCase
  test "a paid model whose price RubyLLM doesn't know is not offered, so no answer goes uncharged" do
    with_chat_models [
      { id: "fake-model", provider: "fake", name: "Priced" },
      { id: "fake-unpriced", provider: "fake", name: "Unpriced" },
      { id: "fake-unpriced", provider: "fake", name: "Free", free: true },
      { id: "not-in-registry", provider: "fake", name: "Unknown" }
    ] do
      assert_equal %w[ Priced Free ], ChatModel.available.map(&:name)
      assert_equal "Priced", ChatModel.find_available("fake:fake-model").name
      assert_nil ChatModel.find_available("fake:not-in-registry")
    end
  end

  test "a typical answer costs the median of the last 30 days' answers, counting a tool loop as one answer and leaving agent runs out" do
    chat = users(:amy_acme).chats.start("Question", model: ChatModel.default_for(users(:amy_acme)))
    19.times { |i| answer chat, credits: [ i + 1 ] }
    answer chat, credits: [ 30, 40 ]
    answer chat, credits: [ 500 ], at: 31.days.ago
    run = users(:amy_acme).chats.start("Task", model: ChatModel.default_for(users(:amy_acme)))
    run.update!(trigger: "schedule")
    5.times { answer run, credits: [ 900 ] }

    assert_equal 10.5, chat_model.typical_credits
    assert_equal 20, chat_model.typical_credits_answers
  end

  test "without 20 recent answers a typical answer is priced at 1.500 input and 500 output tokens" do
    chat = users(:amy_acme).chats.start("Question", model: ChatModel.default_for(users(:amy_acme)))
    19.times { answer chat, credits: [ 9 ] }

    assert_equal 0.25, chat_model.typical_credits
    assert_equal 0, chat_model.typical_credits_answers
  end

  test "a new account starts on the model marked default while it's available; an account made before starts on the first" do
    models = [ { id: "fake-model", provider: "fake", name: "Best" }, { id: "fake-unpriced", provider: "fake", name: "Cheap", free: true, default: true } ]

    with_chat_models models do
      account = Account.create_with_owner(name: "New", owner_identity: identities(:zoe), owner_name: "Zoe King")
      assert_equal "Cheap", ChatModel.default_for(account.users.first).name
      assert_equal "Best", ChatModel.default_for(users(:amy_acme)).name

      account.update_column :default_model, "fake:gone"
      assert_equal "Best", ChatModel.default_for(account.users.first).name
    end
  end

  test "a free model's answer costs nothing" do
    with_chat_models [ { id: "fake-model", provider: "fake", name: "Free", free: true } ] do
      assert_equal 0, chat_model.typical_credits
    end
  end

  test "every model Foreman offers is one RubyLLM's registry knows" do
    registry = RubyLLM::Models.new(RubyLLM::Models.models_from_bundle)

    FakeLLM::OFFERED_MODELS.each do |model|
      assert_equal model[:id], registry.find(model[:id], provider: model[:provider]).id
    end
  end

  test "a model offers the effort levels RubyLLM's registry lists for it, never the level that turns thinking off" do
    with_thinker do
      assert_equal %w[ low medium high ], thinker.efforts
      assert_empty ChatModel.for("fake-model", "fake").efforts
      assert_empty ChatModel.new(id: "not-in-registry", provider: "fake", name: "Unknown").efforts
    end
  end

  test "the picker chooses the asked model, or its first once the asked one is gone from it" do
    sol, luna = ChatModel.new(id: "gpt-6-sol", provider: "fake", name: "GPT-6 Sol"), ChatModel.new(id: "gpt-6-luna", provider: "fake", name: "GPT-6 Luna")

    assert_equal luna, ChatModel::Picker.new(recommended: sol, everyday: [ sol ], costlier: [ luna ]).choose(luna)
    assert_equal sol, ChatModel::Picker.new(recommended: sol, everyday: [ sol ], costlier: []).choose(luna)
    assert_equal sol, ChatModel::Picker.new(recommended: sol, everyday: [ sol ], costlier: [ luna ]).choose(nil)
  end

  test "the picker leads with the recommended model and the cheaper ones, and keeps the costlier ones for later" do
    with_chat_models [
      { id: "fake-thinker", provider: "fake", name: "Pricey" },
      { id: "fake-model", provider: "fake", name: "Recommended", default: true },
      { id: "fake-unpriced", provider: "fake", name: "Free", free: true }
    ] do
      account = Account.create_with_owner(name: "New", owner_identity: identities(:zoe), owner_name: "Zoe King")
      picker = ChatModel.picker_for(account.users.first)

      assert_equal "Recommended", picker.recommended.name
      assert_equal %w[ Recommended Free ], picker.everyday.map(&:name)
      assert_equal %w[ Pricey ], picker.costlier.map(&:name)
      assert_equal %w[ Recommended Free Pricey ], picker.all.map(&:name)
    end
  end

  test "the default model setting lists the recommended model first, then the rest from the cheapest" do
    with_chat_models [
      { id: "fake-thinker", provider: "fake", name: "Pricey", default: true },
      { id: "fake-model", provider: "fake", name: "Middle" },
      { id: "fake-unpriced", provider: "fake", name: "Free", free: true }
    ] do
      assert_equal %w[ Pricey Free Middle ], ChatModel.recommended_first.map(&:name)
    end
  end

  test "tool results stay within a share of the model's window" do
    chat = users(:amy_acme).chats.start("Question", model: ChatModel.default_for(users(:amy_acme)))

    assert_equal 0.25, chat.to_llm.context_budget[:per_result]
  end

  test "thinking levels say what they cost in credits only with billing" do
    assert_match "credits", ChatModel.effort_choices.fetch("low").note

    without_billing do
      assert_equal "Faster.", ChatModel.effort_choices.fetch("low").note
      assert_no_match "credit", ChatModel.effort_choices.values.filter_map(&:note).join(" ")
    end
  end

  private
    def chat_model
      ChatModel.for("fake-model", "fake")
    end

    def answer(chat, credits:, at: Time.current)
      chat.messages.create!(role: "user", content: "Question")
      credits.each do |amount|
        message = chat.messages.create!(role: "assistant", content: "Answer")
        usage = RubyLLM::ActiveRecord::Usage.create!(owner: chat.account, chat: chat, message: message, model: "fake-model", provider: "fake", operation: "chat", status: "succeeded")
        chat.account.credit_charges.create!(usage: usage, chat: chat, amount: amount, created_at: at)
      end
    end
end
