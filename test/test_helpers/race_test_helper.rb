module RaceTestHelper
  # Runs the rival right before the block's first save, where a second request lands between a check and its write.
  # Tests wrap every save in a savepoint, so the rival goes just before it and isn't rolled back with it.
  def racing(rival, &)
    listener = Object.new
    listener.define_singleton_method(:finish) { |*| }
    listener.define_singleton_method(:start) do |_name, _id, payload|
      if rival && payload[:sql].start_with?("SAVEPOINT")
        racing, rival = rival, nil
        racing.call
      end
    end
    ActiveSupport::Notifications.subscribed(listener, "sql.active_record", &)
  end
end
