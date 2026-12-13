module Account::Hq
  extend ActiveSupport::Concern

  included do
    has_one :hq, -> { where(hq: true) }, class_name: "Project"

    after_update :rename_hq, if: :saved_change_to_name?
  end

  def open_hq(started_by:)
    create_hq!(name: name, creator: started_by)
  end

  private
    def rename_hq
      hq&.update!(name: name)
    end
end
