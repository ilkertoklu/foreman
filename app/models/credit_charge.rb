class CreditCharge < ApplicationRecord
  belongs_to :account
  belongs_to :usage, class_name: "RubyLLM::ActiveRecord::Usage", optional: true
  belongs_to :chat, optional: true
  belongs_to :user, optional: true
end
