require "test_helper"

class MemoryTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
  end

  test "a fact is kept on one line and short" do
    assert_equal "Finance manager; wants amounts in dollars.", @user.memories.create!(content: "  Finance manager;\n wants amounts in dollars. ").content
    assert_not @user.memories.build(content: "a" * (Memory::MAX_LENGTH + 1)).valid?
    assert_not @user.memories.build(content: " ").valid?
  end

  test "a full memory turns new facts away and keeps the old ones" do
    Memory.insert_all Array.new(Memory::LIMIT_PER_USER) { { user_id: @user.id, content: "Note #{it}" } }

    memory = @user.memories.create(content: "One more note")

    assert_not memory.persisted?
    assert_match "Memory is full", memory.errors.full_messages.to_sentence
    assert_equal Memory::LIMIT_PER_USER, @user.memories.count
    assert users(:mike_acme).memories.create(content: "Someone else’s memory is separate").persisted?
  end
end
