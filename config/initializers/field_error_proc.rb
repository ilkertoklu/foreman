ActionView::Base.field_error_proc = ->(html_tag, _instance) do
  html = html_tag.to_str
  wrapper = +%( class="field_with_errors")

  if html.match?(/\A<(input|textarea|select)\b/) && !html.include?("aria-invalid")
    attributes = +%( aria-invalid="true")

    if (id = html[/\sid="([^"]+)"/, 1]) && !html.match?(/type="(radio|checkbox|hidden)"/) && !html.include?("#{id}_error")
      if html.match?(/\A<[^>]*\saria-describedby="/)
        html = html.sub(/\A<[^>]*\saria-describedby="\K[^"]*/) { "#{it} #{id}_error".strip }
      else
        attributes << %( aria-describedby="#{id}_error")
      end
    end

    unless @first_field_to_fix_marked || html.match?(/type="hidden"/)
      @first_field_to_fix_marked = true
      attributes << " autofocus" unless html.match?(/\A<[^>]*\sautofocus\b/)
      wrapper << %( data-controller="autofocus" data-autofocus-render-value="#{request&.request_id}")
    end

    html = html.sub(/\A<(input|textarea|select)\b/, "\\0#{attributes}")
  end

  %(<div#{wrapper}>#{html}</div>).html_safe
end
