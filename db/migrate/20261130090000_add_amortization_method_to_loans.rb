# frozen_string_literal: true

# Which amortization method a loan's schedule is built with. A plain string
# with a check constraint, matching `day_count_convention`
# (`chk_loans_day_count_convention`): adding a method later is a constraint
# swap, not a type change.
#
# Defaults every existing loan to "constant_payment" -- the only method this
# column has ever implicitly meant -- so Loan::AmortizationMethods.for(loan)
# dispatches every loan already in the database exactly where it already was.
class AddAmortizationMethodToLoans < ActiveRecord::Migration[8.1]
  METHODS = %w[constant_payment annual_fee_in_arrears].freeze
  CONSTRAINT = "chk_loans_amortization_method"

  def change
    add_column :loans, :amortization_method, :string,
      null: false, default: "constant_payment"

    add_check_constraint :loans,
      "amortization_method IN (#{METHODS.map { |v| "'#{v}'" }.join(', ')})",
      name: CONSTRAINT
  end
end
