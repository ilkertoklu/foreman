module ApplicationHelper
  def nav_link_to(name = nil, path = nil, place:, **options, &block)
    options[:aria] = { current: ("page" if nav_current?(place)) }
    block ? link_to(name, options, &block) : link_to(name, path, options)
  end

  def nav_current?(section)
    place == section
  end

  def unbroken_hyphens(text)
    text.tr("-", "\u2011")
  end

  def mail_to_support(**options, &block)
    mail_to Rails.application.config.x.support_email, subject: "Foreman · #{Current.account.name}", **options, &block
  end

  def time_ago(time)
    tag.time "#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: l(time, format: :long)
  end

  def time_ago_short(time)
    tag.time short_time_since(time), datetime: time.iso8601, title: l(time, format: :long)
  end

  def short_time_since(time)
    minutes = ((Time.current - time) / 60).floor
    if minutes < 1 then "now"
    elsif minutes < 60 then "#{minutes}m"
    elsif time.to_date == Date.current then "#{minutes / 60}h"
    elsif time.to_date == Date.yesterday then "Yesterday"
    elsif time.year == Date.current.year then l(time, format: "%b %-d")
    else l(time, format: "%b %-d, %Y")
    end
  end

  def field_error(form, attribute)
    if (messages = form.object.errors.full_messages_for(attribute)).any?
      tag.p messages.to_sentence, class: "field__error", id: form.field_id(attribute, :error)
    end
  end
end
