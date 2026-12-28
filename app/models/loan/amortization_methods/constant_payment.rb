# The schedule Sure has always built: one level payment, re-sized whenever a
# variable loan's recorded rate changes. Extracted into the same strategy
# interface as the other amortization methods purely so dispatch is uniform
# -- for a loan using this method, the Simulator run is byte-identical to
# before this strategy existed.
class Loan::AmortizationMethods::ConstantPayment
  def initialize(loan)
    @annual_rate = loan.interest_rate
    @rate_resolver = (Loan::RateResolver.for(loan) if loan.variable_rate_type?)
  end

  def accrual_rate_for
    @rate_resolver ? @rate_resolver.method(:accrual_rate_for) : ->(_date) { @annual_rate }
  end

  def re_amortisation_events
    @rate_resolver&.method(:re_amortisation_events)
  end

  def payment_strategy
    :reamortize
  end

  def payment_amount
    nil
  end

  # nil defers to the loan's own day_count_convention.
  def day_count_convention
    nil
  end
end
