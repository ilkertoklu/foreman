module Project::Hq
  extend ActiveSupport::Concern

  included do
    validate :named_after_its_account, :open_to_everyone, :instructed_by_its_account, if: :hq?
    before_destroy :stay_with_its_account, if: :hq?, unless: :destroyed_by_association

    scope :hq_first, -> { order(hq: :desc) }
    scope :excluding_hq, -> { where(hq: false) }
  end

  def guidance_owner
    hq? ? account : self
  end

  private
    def named_after_its_account
      errors.add :base, "The account’s project has the account’s name. To change it, rename the account." unless name == account.name
    end

    def open_to_everyone
      errors.add :base, "The account’s project stays open to everyone in the account." unless all_access?
    end

    def instructed_by_its_account
      errors.add :base, "The account’s project has no instructions of its own. Its chats read the account’s instructions." if instructions.present?
    end

    def stay_with_its_account
      errors.add :base, "The account’s project can’t be deleted."
      throw :abort
    end
end
