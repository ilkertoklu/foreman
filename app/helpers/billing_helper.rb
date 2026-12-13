module BillingHelper
  def credits(amount)
    number_with_precision(amount, precision: 2, strip_insignificant_zeros: true, delimiter: ",")
  end

  def typical_credits(chat_model)
    if chat_model.free?
      "free"
    else
      "≈ #{pluralize(number_with_precision(chat_model.typical_credits, precision: 2, significant: true, strip_insignificant_zeros: true, delimiter: ","), "credit")}"
    end
  end

  def credits_per_answer(chat_model)
    if Foreman.billing? && chat_model
      chat_model.free? ? "Uses no credits" : "#{typical_credits(chat_model)} per answer"
    end
  end

  def web_search_price(chat_model)
    "#{pluralize(credits(chat_model.web_search_credits), "credit")} per search" if Foreman.billing? && chat_model&.web_search?
  end

  def credits_field_value(amount)
    number_with_precision(amount, precision: 2, strip_insignificant_zeros: true, separator: ".", delimiter: "") if amount
  end

  def monthly_answers(plan, chat_model)
    if chat_model && !chat_model.free? && chat_model.typical_credits.to_d.positive?
      number_with_precision(plan.credits_per_seat / chat_model.typical_credits.to_d, precision: 2, significant: true, delimiter: ",")
    end
  end

  def usage_person(person)
    if person.nil? then tag.span("Deleted chats", class: "txt-muted")
    elsif person.deactivated? then safe_join([ person.name, tag.span(" (left)", class: "txt-muted") ])
    else person.name
    end
  end

  def dollars(cents)
    number_to_currency(cents / 100.0, precision: (cents % 100).zero? ? 0 : 2)
  end
end
