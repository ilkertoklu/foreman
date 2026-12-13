require "test_helper"

class BillingHelperTest < ActionView::TestCase
  test "a typical answer shows two significant digits with a decimal point" do
    assert_equal "≈ 0.25 credits", typical_credits(priced("fake-model"))
    assert_equal "≈ 0.035 credits", typical_credits(priced("fake-cheap"))
    assert_equal "≈ 1,200 credits", typical_credits(priced("fake-costly"))
  end

  test "a free model is free" do
    assert_equal "free", typical_credits(ChatModel.new(id: "free", provider: "fake", name: "Open model (free)", free: true))
  end

  test "a paid model gives its credits per answer and a free one says it spends none" do
    assert_equal "≈ 0.25 credits per answer", credits_per_answer(priced("fake-model"))
    assert_equal "Uses no credits", credits_per_answer(ChatModel.new(id: "free", provider: "fake", name: "Open model", free: true))
  end

  test "prices show in dollars, with cents only when they aren't whole" do
    assert_equal "$35", dollars(3_500)
    assert_equal "$1,490", dollars(149_000)
    assert_equal "$19.50", dollars(1_950)
  end

  test "without billing, models name no credits or search prices" do
    without_billing do
      assert_nil credits_per_answer(priced("fake-model"))
      assert_nil web_search_price(priced("fake-model"))
    end
  end

  private
    def priced(id)
      ChatModel.new(id: id, provider: "fake", name: id)
    end
end
