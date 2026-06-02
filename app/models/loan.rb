class Loan < ApplicationRecord
  include Accountable

  SUBTYPES = {
    "mortgage" => { short: "Mortgage", long: "Mortgage" },
    "student" => { short: "Student Loan", long: "Student Loan" },
    "auto" => { short: "Auto Loan", long: "Auto Loan" },
    "home_equity" => { short: "Home Equity", long: "Home Equity Loan" },
    "line_of_credit" => { short: "Line of Credit", long: "Line of Credit" },
    "business" => { short: "Business Loan", long: "Business Loan" },
    "other" => { short: "Other Loan", long: "Other Loan" }
  }.freeze

  validates :subtype, inclusion: { in: SUBTYPES.keys }, allow_blank: true

  def monthly_payment
    return nil if term_months.nil? || interest_rate.nil? || rate_type.nil? || rate_type != "fixed"
    return Money.new(0, account.currency) if account.loan.original_balance.amount.zero? || term_months.zero?

    annual_rate = interest_rate / 100.0
    monthly_rate = annual_rate / 12.0

    if monthly_rate.zero?
      payment = account.loan.original_balance.amount / term_months
    else
      payment = (account.loan.original_balance.amount * monthly_rate * (1 + monthly_rate)**term_months) / ((1 + monthly_rate)**term_months - 1)
    end

    Money.new(payment.round, account.currency)
  end

  def original_balance
    Money.new(account.first_valuation_amount, account.currency)
  end

  def remaining_principal(on: Date.current)
    return nil unless rate_type == "fixed" && interest_rate.present?

    annual_rate = interest_rate / 100.0
    monthly_rate = annual_rate / 12.0
    running_balance = original_balance.amount

    payment_entries(up_to: on).each do |entry|
      break if running_balance <= 0

      payment_amount = entry.amount.abs
      next if payment_amount.zero?

      interest_portion = running_balance * monthly_rate
      principal_portion = payment_amount - interest_portion
      running_balance -= principal_portion
    end

    Money.new([ running_balance, 0 ].max.round, account.currency)
  end

  def interest_paid
    return nil unless rate_type == "fixed" && interest_rate.present?

    monthly_rate = interest_rate / 100.0 / 12.0
    running_balance = original_balance.amount
    total_interest = 0.0

    payment_entries.each do |entry|
      break if running_balance <= 0

      payment_amount = entry.amount.abs
      next if payment_amount.zero?

      interest_portion = [ running_balance * monthly_rate, payment_amount ].min
      total_interest += interest_portion
      running_balance -= (payment_amount - interest_portion)
    end

    Money.new(total_interest.round, account.currency)
  end

  private

    def payment_entries(up_to: Date.current)
      account.entries
        .where(entryable_type: "Transaction")
        .where("amount < 0 AND date <= ?", up_to)
        .order(:date)
    end

  public

  class << self
    def color
      "#D444F1"
    end

    def icon
      "hand-coins"
    end

    def classification
      "liability"
    end
  end
end
