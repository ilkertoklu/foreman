require "test_helper"

class ApplicationJobTest < ActiveJob::TestCase
  test "a chat deleted before its answer started is dropped" do
    chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    job = Chat::ResponseJob.new(chat).serialize
    chat.destroy!

    assert_nothing_raised { ActiveJob::Base.execute(job) }
  end

  test "other failures to load the chat stay failures" do
    job = Chat::ResponseJob.new(users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))).serialize
    job["arguments"] = [ { "_aj_globalid" => "gid://foreman/Nope/1" } ]

    assert_raises(ActiveJob::DeserializationError) { ActiveJob::Base.execute(job) }
  end
end
