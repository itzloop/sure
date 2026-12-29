require "test_helper"

# A linked loan's rows as a bank's loan statement has them, and as the
# self-hosted aggregator sends them (SCHEMA.md "Loans in Sure"): the payout,
# then each installment as one payment of the full amount. Through the real
# SimpleFIN import, the payout and payments pair with the account they moved
# through, and cash flow counts each payment once and the payout not at all.
# Borrow 1000, pay a fee-only installment of 40 (like a Qarz al-Hasaneh
# year's fee), then 100.
class SimplefinEntry::LoanRowsTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @family.update!(currency: "USD")
    @item = SimplefinItem.create!(family: @family, name: "Aggregator", access_url: "https://example.com/access")
    @deposit, @deposit_sfa = linked("bank:D", Depository.new, "checking")
    @loan, @loan_sfa = linked("bank:L", Loan.new, "loan")
    @day = Date.new(2026, 11, 2)
  end

  test "a loan's payout and payments each count exactly once" do
    import(@loan_sfa, [
      row("L:payout", -1000, @day, peer: %w[bank:D D:payout]),
      row("L:p1", 40, @day + 15, peer: %w[bank:D D:p1]),
      row("L:p2", 100, @day + 45, peer: %w[bank:D D:p2])
    ])
    import(@deposit_sfa, [
      row("D:payout", 1000, @day, peer: %w[bank:L L:payout], extra: { "from_account" => "L" }),
      row("D:p1", -40, @day + 15, peer: %w[bank:L L:p1], extra: { "to_account" => "L" }),
      row("D:p2", -100, @day + 45, peer: %w[bank:L L:p2], extra: { "to_account" => "L" })
    ])

    @family.auto_match_transfers!

    # transfers: payout and both payments, each confirmed
    assert_equal 3, Transfer.where(inflow_transaction_id: transaction_ids, status: "confirmed").count, "confirmed transfers"

    # cash flow: the 140 paid to the loan is spending, once; the borrowed 1000 is not income
    scope = @family.transactions.visible.excluding_pending.where(entries: { account_id: [ @deposit.id, @loan.id ] })
    totals = IncomeStatement.new(@family).totals(transactions_scope: scope, date_range: (@day - 1)..(@day + 60))
    assert_equal 0, totals.income_money.amount.to_i, "income (the payout is borrowed money)"
    assert_equal 140, totals.expense_money.amount.to_i, "spending (each payment once)"
  end

  private
    def linked(simplefin_id, accountable, type)
      account = @family.accounts.create!(name: simplefin_id, balance: 0, currency: "USD", accountable:)
      sfa = SimplefinAccount.create!(simplefin_item: @item, name: simplefin_id, account_id: simplefin_id,
                                     currency: "USD", account_type: type, current_balance: 0)
      AccountProvider.create!(account:, provider: sfa)
      [ account, sfa.reload ]
    end

    def row(id, amount, date, peer: nil, extra: {})
      extra = extra.merge("transfer_peer_account" => peer[0], "transfer_peer" => peer[1]) if peer
      { "id" => id, "posted" => date.to_time.to_i + 12 * 3600, "amount" => amount.to_s, "description" => id,
        "payee" => "", "memo" => "", "pending" => false, "extra" => extra }
    end

    def import(sfa, rows)
      sfa.update!(raw_transactions_payload: rows)
      SimplefinAccount::Transactions::Processor.new(sfa).process
    end

    def transaction_ids
      Entry.where(account: [ @deposit, @loan ], entryable_type: "Transaction").pluck(:entryable_id)
    end
end
