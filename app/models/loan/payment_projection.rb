class Loan::PaymentProjection
  Payment = Data.define(:date, :amount)

  def initialize(family)
    @family = family
  end

  def totals_for(bucket_ranges)
    payments = projected_payments
    bucket_ranges.map do |range|
      payments.select { |payment| range.cover?(payment.date) }.sum(&:amount)
    end
  end

  private
    attr_reader :family

    def projected_payments
      family.accounts
        .where(accountable_type: "Loan", status: %w[draft active])
        .includes(:accountable, :entries)
        .flat_map { |account| payments_for(account) }
    end

    def payments_for(account)
      loan = account.loan
      opening_principal = loan.original_balance.amount.abs
      if opening_principal.zero?
        principal = account.balance_money.amount.abs
        originated_on = first_nonzero_entry_date(account) || account.created_at.to_date
        return [] if principal.zero?

        return [ Payment.new(date: originated_on, amount: convert(principal, account.currency, originated_on)) ]
      end

      principal = opening_principal
      return [] if principal.zero?

      originated_on = account.first_valuation&.date || account.created_at.to_date
      unless amortizable?(loan)
        return [ Payment.new(date: originated_on, amount: convert(principal, account.currency, originated_on)) ]
      end

      first_payment_on = originated_on.next_month
      monthly_payment = amortized_monthly_payment(principal, loan.interest_rate.to_d, loan.term_months)
      loan.term_months.times.map do |month|
        payment_on = first_payment_on.next_month(month)
        Payment.new(date: payment_on, amount: convert(monthly_payment, account.currency, payment_on))
      end
    end

    def first_nonzero_entry_date(account)
      account.entries
        .select { |entry| !entry.amount.zero? }
        .min_by(&:date)
        &.date
    end

    def amortizable?(loan)
      loan.interest_rate.present? && loan.term_months.to_i.positive? && loan.rate_type.present?
    end

    def amortized_monthly_payment(principal, annual_percentage_rate, term_months)
      monthly_rate = annual_percentage_rate / 100 / 12
      return principal / term_months if monthly_rate.zero?

      growth = (1 + monthly_rate)**term_months
      principal * monthly_rate * growth / (growth - 1)
    end

    def convert(amount, currency, date)
      return amount if currency == family.currency

      Money.new(amount, currency).exchange_to(family.currency, date: date).amount
    rescue Money::Bank::UnknownRate
      0.to_d
    end
end
