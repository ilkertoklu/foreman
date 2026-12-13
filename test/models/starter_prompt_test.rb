require "test_helper"

class StarterPromptTest < ActiveSupport::TestCase
  setup { @user = users(:amy_acme) }

  test "a question's gloss is the question it writes, trailing off where the person goes on writing" do
    reading, summing_up = StarterPrompt::EVERYDAY

    assert_equal "Read this page and tell me what matters: …", reading.gloss
    assert_equal "Summarize the file I attached, then list what I need to do.", summing_up.gloss
  end

  test "offers no example questions before a tool is connected" do
    assert_empty @user.starter_prompts
  end

  test "one connection gets that tool's questions" do
    connect "microsoft"

    prompts = @user.starter_prompts

    assert_equal [ "Contract renewals", "Asked of me in Teams", "Ready for tomorrow" ], prompts.map(&:label)
    assert_match "OneDrive", prompts.first.question
  end

  test "several connections put questions across tools first and let each tool take a turn" do
    %w[ gmail google_drive github ].each { connect it }

    prompts = @user.starter_prompts

    assert_equal 4, prompts.size
    assert_equal "Contract renewals", prompts.first.label
    assert_match "Gmail", prompts.first.question
    assert_match "Drive", prompts.first.question
    assert_equal prompts.map(&:label).uniq, prompts.map(&:label)
    assert_includes prompts.map(&:label), "What’s holding up the release"
  end

  test "Microsoft keeps a turn among a full Google set, even when its first question is already shown" do
    %w[ google_calendar google_drive gmail microsoft ].each { connect it }

    prompts = @user.starter_prompts

    assert_equal [ "Contract renewals", "Ready for tomorrow", "Asked of me in Teams", "Waiting for a reply" ], prompts.map(&:label)
  end

  test "a tool without its own questions is asked about by name" do
    @user.connections.create!(integration_key: "custom", name: "Help desk", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)

    assert_equal [ "What changed in Help desk this week? Summarize what matters.", "What in Help desk is waiting for my reply or approval?" ],
      @user.starter_prompts.map(&:question)
  end

  test "a broken connection offers nothing to ask" do
    connect("hubspot").update!(broken_at: 1.hour.ago)

    assert_empty @user.starter_prompts
  end

  private
    def connect(key)
      @user.connections.create!(integration_key: key, status: :connected, access_token: "t")
    end
end
