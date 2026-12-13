class Message::Feedback < ApplicationRecord
  belongs_to :message
  belongs_to :user, default: -> { Current.user }

  enum :rating, %w[ up down ].index_by(&:itself)
end
