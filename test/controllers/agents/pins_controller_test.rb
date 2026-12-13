require "test_helper"

class Agents::PinsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @agent = agents(:daily_summary)
  end

  test "an agent pins and unpins for the person alone" do
    sign_in_as identities(:amy)

    post agent_pin_path(@agent)
    assert @agent.pinned_by?(users(:amy_acme))
    assert_not @agent.pinned_by?(users(:mike_acme))
    assert_equal "Pinned #{@agent.name}.", flash[:notice]

    delete agent_pin_path(@agent)
    assert_not @agent.pinned_by?(users(:amy_acme))
  end

  test "a teammate pins an agent shared in a project they can see" do
    @agent.update!(project: projects(:budget))
    sign_in_as identities(:mike)

    post agent_pin_path(@agent)
    assert @agent.pinned_by?(users(:mike_acme))
  end

  test "an agent nobody shared with you can't be pinned" do
    sign_in_as identities(:mike)

    post agent_pin_path(@agent)
    assert_response :not_found
    assert_not @agent.pinned_by?(users(:mike_acme))
  end
end
