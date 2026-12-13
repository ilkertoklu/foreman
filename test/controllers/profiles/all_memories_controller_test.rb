require "test_helper"

class Profiles::AllMemoriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @user = users(:amy_acme)
  end

  test "everything is forgotten at once, and only this person's" do
    @user.memories.create!(content: "Finance manager.")
    @user.memories.create!(content: "Based in Denver.")
    other = users(:mike_acme).memories.create!(content: "Works in sales.")

    delete profile_all_memories_path

    assert_redirected_to profile_assistant_path(anchor: "memories")
    assert_empty @user.memories.reload
    assert other.reload
  end

  test "forgetting everything keeps the project picked on the page" do
    @user.memories.create!(content: "Finance manager.")

    delete profile_all_memories_path, headers: { "Referer" => profile_assistant_url(project: projects(:budget).id) }

    assert_redirected_to profile_assistant_url(project: projects(:budget).id)
  end
end
