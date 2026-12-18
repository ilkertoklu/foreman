class Account::UsageReport
  Row = Data.define(:person, :credits, :chats)

  attr_reader :account, :month

  def initialize(account, month: Time.current)
    @account, @month = account, month.beginning_of_month
  end

  def total
    @total ||= charges.sum(:amount)
  end

  def by_person
    @by_person ||= begin
      credits = charges.group(:user_id).order(CreditCharge.arel_table[:amount].sum.desc).sum(:amount)
      chats = charges.group(:user_id).distinct.count(:chat_id)
      people = account.users.where(id: credits.keys).index_by(&:id)

      credits.map { |user_id, amount| Row.new(person: people[user_id], credits: amount, chats: chats[user_id].to_i) }
    end
  end

  def share_of(row)
    total.positive? ? (row.credits / total * 100).round : 0
  end

  private
    def charges
      account.credit_charges.where(created_at: month.all_month)
    end
end
