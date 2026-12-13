require "test_helper"

class ComposerHelperTest < ActionView::TestCase
  include ThemesHelper

  test "a model shows its maker's own logo, with the light one on dark grounds where the maker gives one" do
    openai = Nokogiri::HTML5.fragment(model_logo(ChatModel.new(id: "gpt-6-luna", provider: "openai", name: "GPT-6 Luna", maker: "openai")))
    assert_match %r{models/openai-on-dark}, openai.at("source[media='(prefers-color-scheme: dark)']")["srcset"]
    assert_match %r{models/openai}, openai.at("img[alt='']")["src"]

    cookies[:theme] = "dark"
    assert Nokogiri::HTML5.fragment(model_logo(ChatModel.new(id: "gpt-6-luna", provider: "openai", name: "GPT-6 Luna", maker: "openai"))).at("source[media=all]")

    claude = Nokogiri::HTML5.fragment(model_logo(ChatModel.new(id: "claude-opus-5-5", provider: "anthropic", name: "Claude Opus 5.5", maker: "claude")))
    assert_nil claude.at("source")
    assert_match %r{models/claude}, claude.at("img")["src"]
  end
end
