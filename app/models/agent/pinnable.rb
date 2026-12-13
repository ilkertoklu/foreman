module Agent::Pinnable
  extend ActiveSupport::Concern

  included do
    has_many :pins, dependent: :delete_all
  end

  def pinned_by?(user)
    pins.exists?(user: user)
  end

  def pin_by(user)
    pins.create_or_find_by!(user: user)
  end

  def unpin_by(user)
    pins.where(user: user).delete_all
  end
end
