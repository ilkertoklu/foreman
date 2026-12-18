class Chat::Pin < ApplicationRecord
  belongs_to :chat, touch: true
  belongs_to :creator, class_name: "User", optional: true
end
