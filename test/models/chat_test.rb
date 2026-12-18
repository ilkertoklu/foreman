require "test_helper"

class ChatTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, ActionCable::TestHelper

  setup { @user = users(:amy_acme) }

  test "start saves the question, titles the chat and queues the answer" do
    assert_enqueued_with job: Chat::ResponseJob do
      @chat = @user.chats.start("  Summarize   last month’s sales report  ", model: ChatModel.default_for(@user))
    end

    assert_equal accounts(:acme), @chat.account
    assert_equal "Summarize last month’s sales report", @chat.title
    assert @chat.responding?
    assert_equal [ "user" ], @chat.messages.pluck(:role)
  end

  test "a chat starts only with something to send, files that fit and a model to answer" do
    model = ChatModel.default_for(@user)
    program = Rack::Test::UploadedFile.new(file_fixture("setup.exe"), "application/octet-stream")

    assert_no_difference -> { Chat.count } do
      assert_equal [ Chat::NOTHING_TO_SEND ], @user.chats.start("  ", model: model, files: [ "" ]).errors.full_messages
      assert_match "setup.exe isn’t supported", @user.chats.start("Open this", model: model, files: [ program ]).errors.full_messages.sole
      assert_equal [ ChatModel::NONE_AVAILABLE ], @user.chats.start("Hello", model: nil).errors.full_messages
    end

    chat = @user.chats.start("", model: model, files: [ Rack::Test::UploadedFile.new(file_fixture("invoice.pdf")) ])
    assert chat.persisted?
    assert_equal "Look at the attached file.", chat.messages.questions.sole.content
  end

  test "a blank follow-up is not posted, and says why" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }

    assert_no_difference -> { chat.messages.count } do
      assert_not chat.post(" \n")
    end
    assert_equal [ Chat::NOTHING_TO_SEND ], chat.errors.full_messages
  end

  test "attached files reach the model with the question" do
    chat = @user.chats.start("What’s this invoice’s total?", model: ChatModel.default_for(@user), files: [ Rack::Test::UploadedFile.new(file_fixture("invoice.pdf")) ])
    respond(chat)

    question = llm(chat).messages.find { it.role == :user }
    assert_equal [ "invoice.pdf" ], question.attachments.map(&:filename)
    assert_equal :pdf, question.attachments.sole.type
  end

  test "a person's message is broadcast with its files" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) do
      chat.post "Read this", files: [ Rack::Test::UploadedFile.new(file_fixture("invoice.pdf")) ]
    end

    assert streams.find { it["action"] == "append" && it["target"] == "messages" }.to_html.include?("invoice.pdf")
  end

  test "a model that can't read a file type fails with an explanation" do
    chat = @user.chats.start("Read this", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::UnsupportedAttachmentError.new("pptx not supported")

    respond(chat)
    assert_match "can’t read one of the attached file types", chat.reload.reply_error
  end

  test "a post while a run holds the chat waits in RubyLLM's queue, from its sender, and the run answers it" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    hold(chat)

    Current.set(user: @user) { Chat.find(chat.id).post("Once more", files: [ Rack::Test::UploadedFile.new(file_fixture("invoice.pdf")) ]) }

    assert_equal 1, chat.messages.count
    queued = chat.queued_messages.sole
    assert_equal [ "Once more", @user, true ], [ queued.content, queued.sender, queued.steer? ]
    assert_equal [ "invoice.pdf" ], queued.attachments.map { it.filename.to_s }
    assert_equal [ queued ], chat.queued_by(@user)
    assert_empty chat.queued_by(users(:mike_acme))

    release(chat)
    respond(chat)

    assert_empty chat.queued_messages
    assert_equal [ "Hello", "Once more" ], chat.messages.questions.order(:id).pluck(:content)
    assert_equal [ "invoice.pdf" ], chat.messages.questions.order(:id).last.attachments.map { it.filename.to_s }
    assert_equal "assistant", chat.messages.order(:id).last.role
    assert chat.idle?
  end

  test "a queued message shows only on its sender's own stream, and goes when it joins" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    hold(chat)

    everyone = capture_turbo_stream_broadcasts([ chat, :messages ]) { Current.set(user: @user) { chat.post "Once more" } }
    own = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { Current.set(user: @user) { chat.post "This one too" } }
    assert_includes own.find { it["target"] == "queue_chat_#{chat.id}" }.to_html, "Once more"
    assert_not everyone.any? { it.to_html.include?("Once more") }

    release(chat)
    own = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { respond(chat) }
    assert_not_includes own.select { it["target"] == "queue_chat_#{chat.id}" }.last.to_html, "This one too"
  end

  test "only its sender withdraws a queued message, and their stream drops it" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    hold(chat)
    Current.set(user: @user) { chat.post "Once more" }
    queued = chat.queued_messages.sole

    chat.withdraw_queued(queued.id, by: users(:mike_acme))
    assert_equal [ queued ], chat.queued_messages.reload

    own = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { chat.withdraw_queued(queued.id, by: @user) }
    assert_empty chat.queued_messages.reload
    assert_not_includes own.find { it["target"] == "queue_chat_#{chat.id}" }.to_html, "Once more"
  end

  test "a post while a change waits on a decision is queued without starting a run, and joins once it is decided" do
    connect_fake_tools(@user)
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Note"), "OK."
    chat = @user.chats.start("Open ticket", model: ChatModel.default_for(@user), permission_mode: "ask").tap { respond(it) }
    assert chat.waiting_for_approval?

    assert_no_enqueued_jobs only: Chat::ResponseJob do
      chat.post "Make the title November"
    end
    assert chat.reload.waiting_for_approval?
    assert_equal "Make the title November", chat.queued_messages.sole.content

    stub_replies "Opened the ticket, titled November."
    chat.decide chat.undecided_tool_calls.sole, approved: true, by: @user
    perform_enqueued_jobs only: Chat::ResponseJob

    assert_empty chat.queued_messages
    assert_equal %w[ user assistant tool user assistant ], chat.messages.order(:id).pluck(:role)
    assert_equal "Opened the ticket, titled November.", chat.reload.report
  end

  test "a question sent twice before its answer starts is answered once" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    assert Chat.find(chat.id).post("Hello")

    perform_enqueued_jobs only: Chat::ResponseJob

    assert_equal %w[ user user assistant ], chat.messages.order(:id).pluck(:role)
    assert_equal 1, model_calls(chat)
    assert chat.reload.idle?
  end

  test "respond streams the answer and saves it" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies "Hello, how can I help?"

    assert_turbo_stream_broadcasts [ chat, :messages ] do
      respond(chat)
    end

    assert chat.reload.idle?
    assert_equal "Hello, how can I help?", chat.messages.last.content
    assert_equal "assistant", chat.messages.last.role
  end

  test "broadcast links keep the account prefix" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::RateLimitError.new(nil)

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }

    status = streams.find { it["target"] == "status_chat_#{chat.id}" }
    assert_includes status.to_html, %(action="/1000001/chats/#{chat.id}/messages/#{chat.messages.questions.sole.id}/retry")
  end

  test "an answer that ends after the next one started doesn't show the chat as idle" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    as_soon_as_the_answer_settles { Chat.find(chat.id).post "One more thing" }

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }

    assert_includes streams.select { it["target"] == "status_chat_#{chat.id}" }.last.to_html, "chat-status--responding"
  end

  test "status changes are announced as plain text" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    chat.update!(status: :failed)

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { chat.respond_later }
    announcement = streams.find { it["target"] == "announcement_chat_#{chat.id}" }

    assert_equal "update", announcement["action"]
    assert_equal "Writing a reply…", announcement.at("template").text.strip
  end

  test "each streamed chunk reaches the chat once, escaped and numbered after the one before" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies "Total **$1,250** <script>alert(1)</script>"

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }
    answer = chat.messages.answers.last
    chunks = streams.select { it["target"] == "#{dom_id(answer)}_stream" }
    spans = chunks.map { Nokogiri::HTML5.fragment(it.at("template").inner_html).at("span") }

    assert_equal [ "append" ], chunks.map { it["action"] }.uniq
    assert_equal answer.content, spans.map(&:text).join
    assert_equal [ nil, *spans.map { it["data-seq"] }[0...-1] ], spans.map { it["data-after"] }
    assert_not_includes streams.map(&:to_html).join, "<script"
    assert_empty streams.select { it["target"] == dom_id(answer, :content) }
  end

  test "an answer that failed before its first word leaves the chat, so no empty reply waits on the page" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::RateLimitError.new("slow down")

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }
    appended = streams.find { it["action"] == "append" && it["target"] == "messages" && it.to_html.include?("data-streaming") }

    assert appended
    removed = Nokogiri::HTML5.fragment(appended.at("template").inner_html).at("[data-streaming]")["id"]
    assert_includes streams.select { it["action"] == "remove" }.map { it["target"] }, removed
    assert_empty chat.messages.answers
  end

  test "text drawn for those who can't read it all goes out at most once an interval" do
    freeze_time
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user), project: projects(:budget)).tap { it.show_to_guests }
    stub_replies "One two three four five"

    updates = capture_turbo_stream_broadcasts([ chat, :messages, :guests ]) { respond(chat) }.select { it["action"] == "update" && it["target"].start_with?("content_message_") }

    assert_equal 1, updates.size
    assert_equal "One two three four five", chat.messages.last.content
  end

  test "respond records usage for the account" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    respond(chat)

    assert_equal accounts(:acme), RubyLLM::ActiveRecord::Usage.last.owner
  end

  test "a provider error fails the chat with an explanation" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::RateLimitError.new("slow down")

    respond(chat)

    assert chat.reload.failed?
    assert_equal "The model provider is too busy right now. Try again in a little while.", chat.reply_error
  end

  test "a provider whose quota, spend limit or billing ran out says the model can't be used, not that the provider is busy" do
    %w[ insufficient_quota project_spend_limit_exceeded billing_not_active ].each do |code|
      chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
      stub_replies RubyLLM::RateLimitError.new("Your project has reached its configured enforced spend limit.", error_code: code)

      respond(chat)

      assert chat.reload.failed?
      assert_match "This model isn’t available right now", chat.reply_error, code
    end
  end

  test "a failed answer leaves the provider's own error in the log" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::RateLimitError.new("Your project has reached its configured enforced spend limit.", error_code: "project_spend_limit_exceeded")

    log = StringIO.new
    Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
    respond(chat)
    Rails.logger.stop_broadcasting_to(logger)

    assert_match(/Chat #{chat.id} failed: RubyLLM::RateLimitError \(project_spend_limit_exceeded\): Your project has reached/, log.string)
  end

  test "trying again after an unexpected failure mid-answer asks the model again" do
    chat = @user.chats.start("Work out the Q3 total", model: ChatModel.default_for(@user))
    stub_replies run_code("print(1 + 1)"), RuntimeError.new("The provider didn’t respond")
    requests = requested_messages do
      assert_raises(RuntimeError) { respond(chat) }

      stub_replies "The total is 2."
      retry_answer chat
    end

    assert chat.reload.idle?
    assert_equal "The total is 2.", chat.messages.order(:id).last.content
    assert_equal 3, requests.size
  end

  test "trying again after credits ran out mid-answer asks the model again" do
    chat = @user.chats.start("Work out the Q3 total", model: ChatModel.default_for(@user))
    stub_replies run_code("print(1 + 1)"), "OK."
    ChatAgent.find(chat.id).tap { it.to_llm.after_tool_result { accounts(:acme).credit_grants.delete_all } }.reply
    assert_match "out of credits", chat.reload.reply_error
    assert chat.failed?
    assert_not chat.messages.where(role: "assistant", content: [ nil, "" ]).where.missing(:ruby_llm_tool_calls).exists?

    accounts(:acme).grant_credits 1000, source: :top_up, expires_at: 1.year.from_now
    stub_replies "The total is 2."
    retry_answer chat

    assert_equal "The total is 2.", chat.reload.messages.order(:id).last.content
    assert_not chat.messages.where(role: "assistant", content: [ nil, "" ]).where.missing(:ruby_llm_tool_calls).exists?
  end

  test "projects count the chats moved in and out" do
    project = projects(:budget)
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    assert_difference -> { project.reload.chats_count }, 1 do
      chat.move_to(project)
    end
    assert_difference -> { project.reload.chats_count }, -1 do
      chat.move_to(nil)
    end
  end

  test "a chat can only join a project in its own account" do
    elsewhere = users(:zoe_globex).account.projects.create!(name: "Secret", creator: users(:zoe_globex))
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    assert_not chat.move_to(elsewhere)
    assert_nil chat.reload.project
  end

  test "a member's chat can only join a project they can see" do
    member = users(:mike_acme)
    hidden = @user.account.projects.create!(name: "Secret", creator: @user, all_access: false)
    chat = member.chats.start("Hello", model: ChatModel.default_for(member))

    assert_not chat.move_to(hidden)
    assert_nil chat.reload.project

    hidden.invite(member)
    assert chat.move_to(hidden)
  end

  test "cancelling ends the answer without failing" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    chat.cancel

    respond(chat)
    assert chat.reload.idle?
    assert chat.stopped?
  end

  test "teammates' open streams reconnect, and are refused, once a chat leaves its project" do
    chat = @user.chats.start("Budget", model: ChatModel.default_for(@user))
    chat.move_to(projects(:budget))

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
        chat.move_to(nil)
      end
    end
  end

  test "deleting a project reconnects its readers' streams too" do
    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      projects(:budget).destroy!
    end
  end

  test "a job for a chat already answered asks nothing and reports nothing" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }
    clear_enqueued_jobs

    assert_empty requested_messages { assert_empty capture_turbo_stream_broadcasts([ chat, :messages ]) { Chat::ResponseJob.perform_now(chat) } }

    assert_equal 1, model_calls(chat)
    assert_no_enqueued_jobs
    assert chat.reload.idle?
  end

  test "a message that fails to post leaves the chat open for the next one" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }
    unreadable = Struct.new(:original_filename, :size) { def tempfile = raise(IOError, "disk gone") }.new("not.txt", 1)

    assert_raises(IOError) { chat.post "Look", files: [ unreadable ] }

    assert chat.reload.post("Look")
  end

  test "an answer whose job can't be queued fails, so it can be tried again" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }

    with_job_queue_down { assert_raises(ActiveRecord::ConnectionTimeoutError) { chat.post "Look" } }

    assert chat.reload.failed?
    assert_equal "Couldn’t send the message. Try again.", chat.reply_error
  end

  test "an answer that can't be set up fails instead of staying in progress" do
    connect_fake_tools(@user).update_column :integration_key, "retired"
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    assert_raises(ActiveRecord::RecordNotFound) { Chat::ResponseJob.perform_now(chat) }

    assert chat.reload.failed?
    assert_equal I18n.t("ruby_llm.reply_error.failed"), chat.reply_error
  end

  test "an answer whose job died before it began is queued again" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    clear_enqueued_jobs

    ResumeInterruptedChatsJob.perform_now
    assert_no_enqueued_jobs only: Chat::ResponseJob

    travel Chat::STALLED_AFTER + 1.second
    ResumeInterruptedChatsJob.perform_now
    perform_enqueued_jobs only: Chat::ResumeJob

    assert chat.reload.idle?
    assert_equal %w[ user assistant ], chat.messages.order(:id).pluck(:role)
  end

  test "an answer still waiting in a busy queue is resumed by one job, however many sweeps find it" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    other = @user.chats.start("Hi", model: ChatModel.default_for(@user))
    travel Chat::STALLED_AFTER + 1.second

    assert_enqueued_with(job: Chat::ResumeJob, args: [ chat ]) { ResumeInterruptedChatsJob.perform_now }
    assert_equal :discard, Chat::ResumeJob.concurrency_on_conflict
    assert_equal Chat::ResumeJob.new(chat).concurrency_key, Chat::ResumeJob.new(Chat.find(chat.id)).concurrency_key
    assert_not_equal Chat::ResumeJob.new(chat).concurrency_key, Chat::ResumeJob.new(other).concurrency_key
  end

  test "a job that finds another run holding the chat leaves the status to it and tries again later" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    hold(chat)
    clear_enqueued_jobs

    requests = requested_messages do
      assert_enqueued_with job: Chat::ResponseJob, args: [ chat ] do
        Chat::ResponseJob.perform_now(chat)
      end
    end
    assert_empty requests
    assert chat.reload.responding?

    travel 1.minute
    Chat::ResponseJob.perform_now(chat)

    assert chat.reload.idle?
    assert_equal %w[ user assistant ], chat.messages.order(:id).pluck(:role)
  end

  test "a question sent while a run that died still holds the chat waits in sight, and is answered once the hold runs out" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }
    hold(chat)

    chat.reload.post("Second question")
    assert_not chat.ask_again(chat.messages.questions.last)
    assert_equal "Second question", chat.queued_messages.sole.content
    assert_equal %w[ user assistant ], chat.messages.order(:id).pluck(:role)

    travel 1.minute
    Chat::ResponseJob.perform_now(chat)

    assert_empty chat.queued_messages
    assert_equal %w[ user assistant user assistant ], chat.messages.order(:id).pluck(:role)
  end

  test "a change the cut-off answer had started isn't made again when the answer goes on" do
    connect_fake_tools(@user)
    chat = @user.chats.start("Open ticket", model: ChatModel.default_for(@user), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole
    chat.decide tool_call, approved: true
    tool_call.update_columns(claimed_until: 1.minute.ago)
    crash_while_holding(chat)
    clear_enqueued_jobs

    stub_replies "The ticket may have been opened."
    ResumeInterruptedChatsJob.perform_now
    perform_enqueued_jobs only: Chat::ResponseJob

    assert_empty fake_tools.calls
    assert_match "did not finish", tool_call.reload.result.content
    assert chat.reload.idle?
  end

  test "no method of ours shares a name with one RubyLLM gives chats and messages, where theirs would silently replace ours" do
    [ Chat, Message ].each do |model|
      methods_of = ->(modules) { modules.flat_map { it.instance_methods(false) + it.private_instance_methods(false) } }
      theirs = methods_of.(model.ancestors.select { it.name.to_s.start_with?("RubyLLM::") })
      ours = methods_of.(model.ancestors.select { it == model || (it.name.to_s.start_with?("#{model.name}::") && !it.name.include?("Generated")) })

      assert_empty ours & theirs, "#{model} shares these names with RubyLLM"
    end
  end

  test "the next question clears a stop" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    chat.cancel
    respond(chat)
    assert chat.reload.stopped?

    chat.post("Go on")

    assert_not chat.reload.stopped?
  end

  test "instructions tell the model who it works for, in English" do
    instructions = sent_instructions(@user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) })
    assert_match "an AI assistant for Amy Young, who works at Acme", instructions
    assert_match "Always reply in English", instructions
  end

  test "a chat keeps the effort it was started with and asks the model to think that hard" do
    with_thinker do
      chat = @user.chats.start("Review the budget", model: thinker, effort: "high")

      assert_equal "high", chat.reload.thinking_effort
      assert_equal({ "effort" => "high" }, request_body(chat)["reasoning"])
    end
  end

  test "left on automatic, the chat leaves thinking to the model" do
    with_thinker do
      chat = @user.chats.start("Review the budget", model: thinker, effort: "")

      assert_nil chat.reload.thinking_effort
      assert_nil request_body(chat)["reasoning"]
    end
  end

  test "an effort the model doesn't offer is not kept" do
    with_thinker do
      assert_nil @user.chats.start("Question", model: thinker, effort: "max").thinking_effort
      assert_nil @user.chats.start("Question", model: ChatModel.for("fake-model", "fake"), effort: "high").thinking_effort
    end
  end

  test "each message may change the effort, and switching to a model without it drops it" do
    with_thinker do
      chat = @user.chats.start("Question", model: thinker)
      respond(chat)

      chat.post "Think harder", effort: "medium"
      assert_equal "medium", chat.reload.thinking_effort
      respond(chat)

      chat.post "Keep going"
      assert_equal "medium", chat.reload.thinking_effort
      respond(chat)

      chat.post "Keep it short", model: ChatModel.for("fake-model", "fake")
      assert_nil chat.reload.thinking_effort
    end
  end

  test "answering again with another model keeps the effort only when that model offers it" do
    with_deep_thinker do
      chat = @user.chats.start("Review the budget", model: thinker, effort: "high")
      respond(chat)

      chat.ask_again(chat.messages.answers.last, model: deep_thinker)
      assert_equal "high", chat.reload.thinking_effort
      respond(chat)

      chat.ask_again(chat.messages.answers.last, model: ChatModel.for("fake-model", "fake"))
      assert_nil chat.reload.thinking_effort
      assert_nil request_body(chat)["reasoning"]
    end
  end

  test "answering again with a model that lacks the chat's effort drops it" do
    with_deep_thinker do
      chat = @user.chats.start("Review the budget", model: thinker, effort: "low")
      respond(chat)

      chat.ask_again(chat.messages.answers.last, model: deep_thinker)
      assert_nil chat.reload.thinking_effort
    end
  end

  private
    def with_job_queue_down
      Chat::ResponseJob.define_singleton_method(:perform_later) { |*| raise ActiveRecord::ConnectionTimeoutError }
      yield
    ensure
      Chat::ResponseJob.singleton_class.remove_method(:perform_later)
    end

    def retry_answer(chat)
      clear_enqueued_jobs
      Chat.find(chat.id).ask_again(chat.messages.questions.last)
      perform_enqueued_jobs only: Chat::ResponseJob
    end

    def with_deep_thinker(&)
      with_chat_models [ *FakeLLM::CHAT_MODELS, FakeLLM::THINKER, { id: "fake-deep-thinker", provider: "fake", name: "Deep Sample Thinker" } ], &
    end

    def deep_thinker
      ChatModel.for("fake-deep-thinker", "fake")
    end
end
