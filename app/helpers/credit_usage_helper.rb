module CreditUsageHelper
  def credit_usage_headline(limit)
    if limit.budget?
      limit.used_up? ? "You’ve reached your monthly limit" : "You’re close to your monthly limit"
    else
      limit.used_up? ? "You’re out of credits" : "You’re running low on credits"
    end
  end

  def credit_left(limit)
    if without_plan_or_credit?(limit) then "No plan"
    elsif limit.used_up? then limit.budget? ? "Monthly limit reached" : "Out of credits"
    else tag.span(safe_join([ pluralize(credits(limit.remaining.floor), "credit"), tag.span(" left", class: "bar__credit-left") ]))
    end
  end

  def credit_warning(limit)
    if without_plan_or_credit?(limit) then nil
    elsif limit.used_up? then "out"
    elsif limit.running_low? then "low"
    end
  end

  def without_plan_or_credit?(limit)
    limit.account? && limit.total.zero? && Current.account.plan.nil?
  end

  def credit_usage_tone(limit)
    if limit.used_up? then "used-up"
    elsif limit.nearing? then "nearing"
    end
  end

  def credit_limit_title(limit)
    limit.budget? ? "Your monthly limit" : "Account credits"
  end

  def credit_limit_renewal(limit)
    limit.renews_on ? "Renews on #{l(limit.renews_on, format: "%B %-d")}" : "Doesn’t renew"
  end

  def credit_usage_details_path
    billing_path(anchor: "your_usage")
  end
end
