module ComposerHelper
  PERMISSION_MODE_ICONS = { "ask" => :hand, "edits" => :pencil, "everything" => :zap }.freeze

  MODEL_LOGOS = { "openai" => "openai.svg", "claude" => "claude.svg", "gemini" => "gemini.svg", "qwen" => "qwen.png" }.freeze
  MODEL_LOGOS_FOR_DARK_GROUNDS = %w[ openai ].freeze

  def dictation_offered?
    cookies[:speech_recognition_unsupported].blank?
  end

  def model_logo(chat_model, **options)
    file = MODEL_LOGOS[chat_model&.maker] or return tag.span(icon(:sparkles), class: "model-logo", **options)

    tag.picture class: "model-logo", **options do
      dark = tag.source(srcset: image_path("models/#{chat_model.maker}-on-dark.svg"), media: dark_ground_media) if MODEL_LOGOS_FOR_DARK_GROUNDS.include?(chat_model.maker)
      safe_join [ dark, image_tag("models/#{file}", alt: "", width: 16, height: 16, decoding: "async") ].compact
    end
  end

  def permission_mode_icon(mode)
    PERMISSION_MODE_ICONS.fetch(mode)
  end

  def permission_mode_off_note
    if Current.user.owner?
      safe_join [ "Turned off for this account. You can turn it on in the ", link_to("assistant settings", profile_assistant_path(anchor: "permission_limit"), class: "link", data: { dropdown_target: "item", turbo_frame: "_top" }), "." ]
    else
      "Turned off for this account."
    end
  end
end
