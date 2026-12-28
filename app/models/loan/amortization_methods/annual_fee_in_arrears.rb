# Qarz al-Hasaneh / Iranian marriage loan: an interest-free loan whose only
# charge is a once-a-year service fee. The term is split into 12-month
# blocks -- the last one may be shorter, e.g. a 10-month loan is a single
# partial block -- and the first month of each block is a fee-only
# installment (no principal) equal to the flat annual rate times whatever
# balance remains at that block's start. Every other month is an equal
# principal-only installment, interest-free.
#
# `fee_months = ceil(term_months / 12)` and `regular_installment =
# principal / (term_months - fee_months)` generalize cleanly to a
# sub-12-month term (one fee month, no closed "years" needed) and to a
# whole-year term (the real marriage-loan table: 10 years, 10 fee months,
# 110 regular installments).
class Loan::AmortizationMethods::AnnualFeeInArrears
  def initialize(loan)
    @rate = BigDecimal(loan.interest_rate.to_s)
    @rate_fraction = @rate / BigDecimal(100)
    @start_date = loan.origination_date
    term_months = loan.term_months.to_i
    fee_months = (term_months / 12.0).ceil
    regular_months = term_months - fee_months
    principal = BigDecimal(loan.original_balance.amount.to_s)
    @regular_installment = regular_months.positive? ? principal / regular_months : BigDecimal(0)
  end

  # `Simulator#run` always divides whatever this returns by 100 and then by
  # 12 before charging it (AmortizationMath.monthly_rate), so `rate * 12`
  # round-trips back to the full annual fee (`balance * rate/100`) -- a
  # twelfth of that would just be ordinary monthly interest, which this loan
  # does not charge.
  def accrual_rate_for
    ->(period_start) { fee_month?(period_start) ? @rate * 12 : BigDecimal(0) }
  end

  # No rate changes to re-amortise around; this method runs at one fee rate
  # for its whole life (see Loan::AmortizationSchedule.for's "scoped out of
  # v1" note on combining this with a variable rate).
  def re_amortisation_events
    nil
  end

  def payment_strategy
    :scheduled
  end

  # The fee is computed directly from balance * rate_fraction rather than
  # read back off `sizing_rate` -- `sizing_rate` is priced off the period's
  # CLOSING date (one period ahead of the fee month we're charging for), so
  # it would read 0 here. Computing it the same way `Simulator#run` computes
  # that period's interest is what makes `step`'s `principal = payment -
  # interest` land on exactly 0 for a fee month.
  def payment_amount
    ->(index:, balance:, sizing_rate:, remaining_payments:) do
      fee_index?(index) ? balance * @rate_fraction : @regular_installment
    end
  end

  # Forced to thirty_360: that's the only convention under which `rate * 12`
  # fed through `accrual_rate_for` reduces to exactly `balance * rate/100`.
  # actual_365/actual_actual would prorate the fee by the days in whichever
  # month happens to open the block, which is not how this product's fee is
  # quoted.
  def day_count_convention
    :thirty_360
  end

  private
    def fee_month?(date)
      fee_index?(months_between(@start_date, date))
    end

    def fee_index?(index)
      (index % 12).zero?
    end

    def months_between(start_date, date)
      (date.year * 12 + date.month) - (start_date.year * 12 + start_date.month)
    end
end
