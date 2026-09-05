require "test_helper"

class Loan::PaymentProjectionTest < ActiveSupport::TestCase
  test "amortizes a fixed rate loan across its term" do
    travel_to Date.new(2025, 1, 1) do
      account = create_loan(balance: 12_000, interest_rate: 12, term_months: 12, rate_type: "fixed")
      ranges = [ Date.new(2025, 2, 1)..Date.new(2025, 2, 28), Date.new(2025, 3, 1)..Date.new(2025, 3, 31) ]

      totals = Loan::PaymentProjection.new(account.family).totals_for(ranges)

      assert_in_delta totals.first, totals.second, 0.01
      assert_operator totals.first, :>, 1_000
    end
  end

  test "uses principal once when loan terms are incomplete" do
    travel_to Date.new(2025, 1, 1) do
      account = create_loan(balance: 20_000, interest_rate: 0, rate_type: "fixed", term_months: nil)
      ranges = [ Date.new(2025, 1, 1)..Date.new(2025, 1, 31), Date.new(2025, 2, 1)..Date.new(2025, 2, 28) ]

      totals = Loan::PaymentProjection.new(account.family).totals_for(ranges)

      assert_equal [ 20_000, 0 ], totals
    end
  end

  test "uses the outstanding balance when the opening valuation was zero" do
    travel_to Date.new(2025, 1, 1) do
      account = create_loan(balance: 20_000, interest_rate: 0, rate_type: "fixed", term_months: 1)
      account.entries.create!(
        name: "Opening balance",
        date: Date.current,
        amount: 0,
        currency: "USD",
        entryable: Valuation.new(kind: "opening_anchor")
      )
      account.entries.create!(
        name: "Loan transfer",
        date: Date.new(2025, 1, 15),
        amount: 20_000,
        currency: "USD",
        entryable: Transaction.new(kind: "funds_movement")
      )

      totals = Loan::PaymentProjection.new(account.family).totals_for(
        [
          Date.new(2025, 1, 1)..Date.new(2025, 1, 31),
          Date.new(2025, 2, 1)..Date.new(2025, 2, 28)
        ]
      )

      assert_equal [ 20_000, 0 ], totals
    end
  end

  private
    def create_loan(balance:, **loan_attributes)
      Account.create!(
        family: families(:empty),
        name: "Projected loan",
        balance: balance,
        currency: "USD",
        accountable: Loan.create!(loan_attributes)
      )
    end
end
