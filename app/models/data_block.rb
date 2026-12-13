module DataBlock
  QWEN_TOKENIZER_TAGS = %w[ tool_call tool_response think tts_pad tts_text_bos tts_text_eod tts_text_bos_single ]

  LOOKALIKE_OF_LESS_THAN = "‹"

  def self.escape(text, tag:)
    text.gsub(%r{<(?=\s*/?\s*#{tag}\b|\|)}i, LOOKALIKE_OF_LESS_THAN)
  end

  def self.escape_template_markers(text)
    escape(text, tag: "(?:#{QWEN_TOKENIZER_TAGS.join("|")})")
  end
end
