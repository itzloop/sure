require "test_helper"

# Regression fixtures against two user-verified Qarz al-Hasaneh examples: a
# short, sub-12-month loan (one partial block, so one fee month) and the
# real Iranian marriage loan (ten full 12-month blocks). JPY stands in for
# Toman -- both have no minor currency unit, which is what makes the
# fee/installment figures land on whole units the way the user's own
# hand-verified table does.
class Loan::AmortizationMethods::AnnualFeeInArrearsTest < ActiveSupport::TestCase
  test "a 10-month loan has one fee month on the full principal, then flat principal installments" do
    pm = schedule_for(balance: 100_000_000, term_months: 10).payments

    assert_equal 10, pm.size
    assert_equal BigDecimal("4000000"), pm[0].interest.amount
    assert_equal BigDecimal("0"), pm[0].principal.amount
    assert_equal BigDecimal("100000000"), pm[0].ending_balance.amount

    # 100,000,000 / 9 == 11,111,111.11..., rounded to the whole units JPY
    # (and Toman) have; the final installment absorbs the 1-unit residue.
    pm[1..8].each { |payment| assert_equal BigDecimal("11111111"), payment.principal.amount }
    assert_equal BigDecimal("11111112"), pm[9].principal.amount
    assert_equal BigDecimal("0"), pm[9].ending_balance.amount

    assert_equal BigDecimal("104000000"), schedule_for(balance: 100_000_000, term_months: 10).total_paid.amount
  end

  test "the real marriage loan: ten annual fees on the declining balance, 110 flat principal installments" do
    schedule = schedule_for(balance: 300_000_000, term_months: 120)
    pm = schedule.payments

    assert_equal 120, pm.size

    fee_rows = pm.select.with_index { |_payment, index| index % 12 == 0 }
    assert_equal 10, fee_rows.size
    assert fee_rows.all? { |payment| payment.principal.amount.zero? }

    # The user's own verified figures for the first four years, matched
    # exactly -- the declining balance hasn't drifted far enough yet for
    # per-period rounding (see below) to move the fee off its ideal value.
    assert_equal [ 12_000_000, 10_800_000, 9_600_000, 8_400_000 ],
      fee_rows.first(4).map { |payment| payment.interest.amount.to_i }

    # From year 6 on the fee is 1 unit below the idealized `rate *
    # (principal - elapsed_years * 11 * regular_installment)` figure --
    # 299,999,999 (not clean) rather than 300,000,000, because the shared
    # Loan::AmortizationMath.step rounds the running balance to whole JPY
    # every single period, not just once a year. That per-period rounding
    # is upstream's engine, which this method deliberately does not touch;
    # the drift is 5 units out of 366,000,000 (lifetime total below), far
    # below anything a borrower or lender would notice.
    assert_equal [ 5_999_999, 4_799_999, 3_599_999, 2_399_999, 1_199_999 ],
      fee_rows.last(5).map { |payment| payment.interest.amount.to_i }

    assert_equal BigDecimal("65999995"), schedule.payments.sum(BigDecimal(0)) { |payment| payment.interest.amount }
    assert_equal BigDecimal("300000000"), schedule.payments.sum(BigDecimal(0)) { |payment| payment.principal.amount }
    assert_equal BigDecimal("365999995"), schedule.total_paid.amount
    assert_equal BigDecimal("0"), pm.last.ending_balance.amount
  end

  test "regular installments reuse the engine's own principal-only math, not interest" do
    pm = schedule_for(balance: 300_000_000, term_months: 120).payments

    assert_equal BigDecimal("2727273"), pm[1].payment.amount
    assert_equal BigDecimal("0"), pm[1].interest.amount
  end

  # periodic_payment (the schedule's first row) is the once-a-year fee, not
  # the regular installment -- fine for the Schedule tab's "Opening Payment"
  # card, wrong for anything presenting it as the recurring amount.
  # typical_payment (and therefore Loan#monthly_payment, which reads it) must
  # read the regular installment instead, the one that actually recurs.
  test "typical_payment is the regular installment, not the opening fee" do
    schedule = schedule_for(balance: 300_000_000, term_months: 120)

    assert_equal BigDecimal("12000000"), schedule.periodic_payment.amount
    assert_equal BigDecimal("2727273"), schedule.typical_payment.amount

    loan = loan_account(amortization_method: "annual_fee_in_arrears", interest_rate: 4, term_months: 120,
                        balance: 300_000_000).loan
    assert_equal BigDecimal("2727273"), loan.monthly_payment.amount
  end

  test "builds from a loan record via the amortization_method dispatch" do
    loan = loan_account(amortization_method: "annual_fee_in_arrears", interest_rate: 4, term_months: 10, balance: 100_000_000).loan

    schedule = Loan::AmortizationSchedule.for(loan)

    assert_equal BigDecimal("4000000"), schedule.payments.first.interest.amount
  end

  private
    def schedule_for(balance:, term_months:, interest_rate: 4, start_date: Date.new(2020, 1, 1))
      loan = loan_account(amortization_method: "annual_fee_in_arrears", interest_rate: interest_rate,
                          term_months: term_months, start_date: start_date, balance: balance).loan
      Loan::AmortizationSchedule.for(loan)
    end

    def loan_account(balance:, **loan_attrs)
      Account.create! \
        family: families(:dylan_family),
        name: "Marriage Loan",
        balance: balance,
        currency: "JPY",
        accountable: Loan.create!(subtype: "other", rate_type: "fixed", **loan_attrs)
    end
end
