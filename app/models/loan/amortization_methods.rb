class Loan
  # Dispatches a loan to the strategy object that builds its Simulator inputs.
  # One lookup point, mirroring how Loan::RateResolver.for(loan) is already
  # looked up -- see Loan::AmortizationSchedule.for.
  module AmortizationMethods
    def self.for(loan)
      case loan.amortization_method
      when "annual_fee_in_arrears"
        AnnualFeeInArrears.new(loan)
      else
        ConstantPayment.new(loan)
      end
    end
  end
end
