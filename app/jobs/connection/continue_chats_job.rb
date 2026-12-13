class Connection::ContinueChatsJob < ApplicationJob
  def perform(connection)
    connection.continue_chats_waiting_for_it
  end
end
