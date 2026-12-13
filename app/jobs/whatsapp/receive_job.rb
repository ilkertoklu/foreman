class Whatsapp::ReceiveJob < ApplicationJob
  def perform(data)
    Whatsapp::Message.new(data).receive
  end
end
