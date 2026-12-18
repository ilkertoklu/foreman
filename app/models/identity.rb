class Identity < ApplicationRecord
  has_many :sessions, dependent: :destroy
  has_many :magic_links, dependent: :delete_all
  has_many :users, dependent: :destroy
  has_many :accounts, -> { merge(User.active) }, through: :users
  has_many :memberships, -> { active.joins(:account).merge(Account.alphabetically).includes(:account) }, class_name: "User"
  has_many :connections, through: :users
  has_many :teams_conversations

  normalizes :email_address, with: ->(value) { value.strip.downcase.presence }
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }

  def self.for_microsoft_account(profile)
    microsoft_account = { microsoft_tenant_id: profile.tenant_id, microsoft_user_id: profile.user_id }

    find_by(microsoft_account) ||
      create_or_find_by!(email_address: profile.verified_email_address) { it.assign_attributes(microsoft_account) }.tap do |identity|
        identity.update!(microsoft_account) unless identity.previously_new_record?
      end
  end

  def self.for_typed_addresses(text, limit:)
    addresses = text.to_s.split(/[\s,;]+/).map { it.strip.downcase }.compact_blank.uniq.first(limit)
    addresses.select { it.match?(URI::MailTo::EMAIL_REGEXP) }.map { create_or_find_by!(email_address: it) }
  end

  def reconnect_streams
    ActionCable.server.remote_connections.where(current_identity: self).disconnect
  end

  def send_magic_link(purpose: :sign_in)
    transaction do
      magic_links.delete_all
      magic_links.create!(purpose: purpose)
    end.tap do |magic_link|
      MagicLinkMailer.sign_in_instructions(magic_link).deliver_later
    end
  end

  def claim_trial
    if trial_available?
      self.class.where(id: id, trial_claimed_at: nil).update_all(trial_claimed_at: Time.current) == 1
    end
  end

  def trial_available?
    same_inbox.where.not(trial_claimed_at: nil).none?
  end

  def membership_to_resume(account_external_id)
    memberships.find_by(accounts: { external_id: account_external_id }) || (memberships.first if memberships.one?)
  end

  def last_used_name
    users.order(:updated_at).last&.name
  end

  private
    def same_inbox
      local, domain = email_address.split("@", 2)
      base = local.split("+").first
      pattern = "#{self.class.sanitize_sql_like(base)}+%@#{self.class.sanitize_sql_like(domain)}"

      self.class.where(email_address: "#{base}@#{domain}").or(self.class.where(self.class.arel_table[:email_address].matches(pattern, "\\")))
    end
end
