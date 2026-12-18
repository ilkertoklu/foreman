require "test_helper"

class Agent::FaceTest < ActiveSupport::TestCase
  test "a running tool's face is the kind of work its name says it does" do
    {
      "search_files" => :searching, "fake_tools_search_documents" => :searching,
      "atlassian_searchJiraIssuesUsingJql" => :searching, "gmail_list_drafts" => :searching,
      "read_web_page" => :reading, "gmail_get_message" => :reading,
      "remember" => :typing,
      "fake_tools_create_ticket" => :typing, "gmail_send_message" => :typing,
      "run_code" => :pondering, "ask_person" => :pondering, "propose_agent" => :pondering, nil => :pondering
    }.each do |tool, face|
      assert_equal face, Agent::Face.at_work(tool), tool.inspect
    end
  end

  test "a run shows each reader what it waits on, what it is doing, or how it ended" do
    timeline = Timeline.new(running_call: RubyLLM::ActiveRecord::ToolCall.new(name: "read_web_page"), stopped?: false)

    assert_equal :expecting, face_of_run(Chat.new(status: :waiting_for_approval), yours: true)
    assert_equal :calm, face_of_run(Chat.new(status: :waiting_for_approval), yours: false)
    assert_equal :reading, Agent::Face.of_run(Chat.new(status: :responding), timeline: timeline, yours: false)
    assert_equal :pondering, face_of_run(Chat.new(status: :responding))
    assert_equal :failed, face_of_run(Chat.new(status: :failed))
    stopped = agents(:daily_summary).run_later.tap { it.update_columns status: "idle" }
    assert_equal :paused, Agent::Face.of_run(stopped, timeline: Chat::Timeline.of(stopped), yours: false)
    assert_equal :done, face_of_run(Chat.new(status: :idle))
  end

  test "an agent's row shows it paused, waiting on the reader, at work, failed or calm" do
    agent = agents(:daily_summary)

    assert_equal :calm, Agent::Face.of_agent(agent, waiting_on_you: false)
    assert_equal :expecting, Agent::Face.of_agent(agent, waiting_on_you: true)

    agent.run_later.update!(status: :responding)
    assert_equal :pondering, Agent::Face.of_agent(agent.reload, waiting_on_you: false)

    agent.last_run.update!(status: :failed)
    assert_equal :failed, Agent::Face.of_agent(agent.reload, waiting_on_you: false)
    assert_equal :expecting, Agent::Face.of_agent(agent, waiting_on_you: true)

    Agent::Pause.create!(agent: agent, creator: users(:amy_acme))
    agent.reload
    assert_equal :paused, Agent::Face.of_agent(agent, waiting_on_you: true)
  end

  test "only working and finished states carry a prop" do
    assert_equal %i[ pondering reading searching typing expecting done failed paused ], Agent::Face::Drawing::FRAMES.keys.select { Agent::Face.prop?(it) }
  end

  test "a calm reel is open, then looking at you" do
    assert_equal %w[ calm-1 peeking-1 ], Agent::Face.reel(:calm, wide: false)
    assert_equal %w[ calm-1 peeking-1 ], Agent::Face.reel(:calm, wide: true)
  end

  test "every state has its frames, the first being the pose a still face holds" do
    counts = { calm: 2, peeking: 1, pondering: 6, reading: 3, searching: 4, typing: 4, expecting: 2, done: 1, failed: 1, paused: 1 }

    counts.each do |state, count|
      frames = Agent::Face.reel(state, wide: false)
      assert_equal "#{state}-1", frames.first
      assert_equal count, frames.size, state
      assert frames.none? { it.end_with?("-wide") }
    end
    assert_equal Agent::Face::Drawing::FRAMES.keys, counts.keys
    assert_raises(KeyError) { Agent::Face.reel(:asleep, wide: false) }
  end

  test "with a prop it is half as wide again, so a slot never changes width" do
    assert_equal %w[ typing-1-wide typing-2-wide typing-3-wide typing-4-wide ], Agent::Face.reel(:typing, wide: true)
    assert_equal [ 16, 32, 48 ], Agent::Face::SIZES.map { Agent::Face.width(it, prop: false) }
    assert_equal [ 48, 72 ], Agent::Face::SIZES_WITH_ROOM_FOR_A_PROP.map { Agent::Face.width(it, prop: true) }
  end

  test "is drawn only at whole multiples of its grid, and a prop only where there is room" do
    assert_raises(ArgumentError) { Agent::Face.width(40, prop: false) }
    assert_raises(ArgumentError) { Agent::Face.width(16, prop: true) }
  end

  test "the sprite is drawn from the cell art and holds every frame" do
    sprite = Rails.root.join("app/assets/images/agent_faces.svg").read

    assert_equal Agent::Face::Drawing.sprite, sprite, "run bin/rails agent_faces:sprite"
    Agent::Face::Drawing::FRAMES.keys.each do |state|
      Agent::Face.reel(state, wide: true).each { assert_includes sprite, %(<symbol id="#{it}") }
    end
  end

  private
    Timeline = Data.define(:running_call, :stopped?)

    def face_of_run(run, yours: false)
      Agent::Face.of_run(run, timeline: Timeline.new(running_call: nil, stopped?: false), yours: yours)
    end
end
