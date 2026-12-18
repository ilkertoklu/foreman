module QueryCountTestHelper
  def queries_during(on: nil, &)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || (on && !payload[:sql].include?(on)) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end
end
