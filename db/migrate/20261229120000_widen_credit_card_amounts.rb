class WidenCreditCardAmounts < ActiveRecord::Migration[8.1]
  # Amounts held as precision 10, scale 2 (at most 99,999,999.99) overflow
  # in large-unit currencies such as IRR or IDR; account balances are 19,4.
  COLUMNS = %i[available_credit minimum_payment annual_fee].freeze

  def up
    COLUMNS.each { |column| change_column :credit_cards, column, :decimal, precision: 19, scale: 4 }
  end

  def down
    COLUMNS.each { |column| change_column :credit_cards, column, :decimal, precision: 10, scale: 2 }
  end
end
