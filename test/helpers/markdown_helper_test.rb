require "test_helper"

class MarkdownHelperTest < ActionView::TestCase
  test "renders tables and drops raw HTML" do
    html = markdown("| a | b |\n|---|---|\n| 1 | 2 |\n\n<script>alert(1)</script>")

    assert_includes html, "<table>"
    assert_not_includes html, "<script"
  end

  test "web links open beside the chat" do
    assert_includes markdown("[Report](https://sample.example/report)"),
      %(<a href="https://sample.example/report" target="_blank" rel="noopener noreferrer">Report</a>)
  end

  test "links that lead nowhere or into the app become plain text" do
    html = markdown("[a.xlsx](sandbox:/mnt/data/a.xlsx), [local](file:///etc/passwd), [relative](/1000001/billing), [js](javascript:alert(1))")

    assert_not_includes html, "<a"
    assert_includes html, "a.xlsx, local, relative, js"
  end

  test "headings start below the page's own" do
    html = markdown("# Summary\n\n## Detail\n\n###### Note")

    assert_includes html, "<h2>Summary</h2>"
    assert_includes html, "<h3>Detail</h3>"
    assert_includes html, "<h6>Note</h6>"
  end

  test "an answer's headings start at h2 whichever level it starts them at" do
    html = markdown("### By month\n\ntext\n\n#### Next step")

    assert_includes html, "<h2>By month</h2>"
    assert_includes html, "<h3>Next step</h3>"
  end

  test "a code block's language isn't given as the language of its text" do
    html = markdown("```python\nprint(1)\n```")

    assert_includes html, "<pre><code>print(1)"
    assert_not_includes html, "lang="
  end

  test "a streaming answer's open code block, bold run and code span show styled" do
    assert_includes streaming_markdown("Example:\n\n```ruby\nputs 1"), "<pre"
    assert_includes streaming_markdown("Total **1,250"), "<strong>1,250</strong>"
    assert_includes streaming_markdown("Command: `bin/rails"), "<code>bin/rails</code>"
    assert_equal markdown("Total"), streaming_markdown("Total **")
  end

  test "a streaming answer's closed markers are left alone" do
    text = "**Summary** and `code`\n\n```\nputs 1\n```\n\nEnd"
    assert_equal markdown(text), streaming_markdown(text)
  end
end
