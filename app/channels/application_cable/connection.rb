module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_identity

    def connect
      self.current_identity = Session.active.find_signed(cookies.signed[:session_token])&.identity || reject_unauthorized_connection
    end
  end
end
