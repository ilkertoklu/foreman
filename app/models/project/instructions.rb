module Project::Instructions
  extend ActiveSupport::Concern

  MAX_INSTRUCTIONS = 10_000

  included do
    belongs_to :instructions_author, class_name: "User", optional: true

    normalizes :instructions, with: -> { it.gsub("\r\n", "\n") }
    validates :instructions, length: { maximum: MAX_INSTRUCTIONS }

    before_save -> { self.instructions_author = Current.user }, if: :instructions_changed?
  end

  def instructions_from_others?(user)
    instructions.present? && instructions_author != user
  end
end
