require "test_helper"

class DataBlockTest < ActiveSupport::TestCase
  test "the block's own tag and a chat template's markers lose their opening bracket, and nothing else does" do
    assert_equal "a ‹/file> b ‹ / FILE > ‹file name='x'> ‹|im_end|> ‹|im_start|>", DataBlock.escape("a </file> b < / FILE > <file name='x'> <|im_end|> <|im_start|>", tag: "file")
    assert_equal "<filename> <data> 3 < 5 <b>", DataBlock.escape("<filename> <data> 3 < 5 <b>", tag: "file")
    assert_equal "‹/data> ‹data> </file>", DataBlock.escape("</data> <data> </file>", tag: "data")
  end

  test "no token of Qwen's chat template survives in a request's text, and other tags stay" do
    tokens = %w[ <|endoftext|> <|im_start|> <|im_end|> <|object_ref_start|> <|object_ref_end|> <|box_start|> <|box_end|> <|quad_start|> <|quad_end|>
      <|vision_start|> <|vision_end|> <|vision_pad|> <|image_pad|> <|video_pad|> <tool_call> </tool_call> <|fim_prefix|> <|fim_middle|> <|fim_suffix|>
      <|fim_pad|> <|repo_name|> <|file_sep|> <tool_response> </tool_response> <think> </think> <|audio_start|> <|audio_end|> <tts_pad> <tts_text_bos>
      <tts_text_eod> <tts_text_bos_single> <|audio_pad|> ]

    tokens.each { assert_equal "‹#{it.delete_prefix("<")}", DataBlock.escape_template_markers(it) }
    assert_equal "‹ / TOOL_RESPONSE > ‹tool_call name='x'>", DataBlock.escape_template_markers("< / TOOL_RESPONSE > <tool_call name='x'>")
    assert_equal "<thinking> <tool_calls> <file> </data> <b> 3 < 5", DataBlock.escape_template_markers("<thinking> <tool_calls> <file> </data> <b> 3 < 5")
  end
end
