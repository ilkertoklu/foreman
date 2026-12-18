class AddRenewalAttemptedForToSubscriptions < ActiveRecord::Migration[8.1]
  def change
    add_column :subscriptions, :renewal_attempted_for, :datetime
  end
end
