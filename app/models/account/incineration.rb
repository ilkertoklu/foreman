module Account::Incineration
  extend ActiveSupport::Concern

  def incinerate_later
    transaction do
      users.update_all(deactivated_at: Time.current)
      regenerate_join_code
    end
    users.each(&:reconnect_streams)
    Account::IncinerationJob.perform_later(self)
  end

  def incinerate
    chats.find_each(&:destroy)
    destroy!
  end
end
