require "test_helper"

class SimplefinAccount::Liabilities::LoanProcessorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    item = SimplefinItem.create!(family: @family, name: "Aggregator", access_url: "https://example.com/access")
    @simplefin_account = SimplefinAccount.create!(
      simplefin_item: item, name: "Loan · bank loan", account_id: "bank:L1",
      currency: "IRR", account_type: "loan", current_balance: -265_868_449
    )
    @account = @family.accounts.create!(name: "Bank loan", balance: 265_868_449, currency: "IRR", accountable: Loan.new)
    @loan = @account.accountable
    AccountProvider.create!(account: @account, provider: @simplefin_account)
    @simplefin_account.reload
  end

  test "fills a blank loan from extra.loan" do
    send_terms

    process

    assert_equal BigDecimal("600000000"), @loan.initial_balance
    assert_equal BigDecimal("20"), @loan.interest_rate
    assert_equal "fixed", @loan.rate_type
    assert_equal 12, @loan.term_months
    assert_equal Date.new(2026, 6, 17), @loan.start_date
    assert_equal "constant_payment", @loan.amortization_method
    assert_equal "simplefin", DataEnrichment.where(enrichable: @loan, attribute_name: "interest_rate").pick(:source)
  end

  test "a value the user edited is never overwritten" do
    @loan.update!(interest_rate: 18, rate_type: "fixed")
    @loan.lock_attr!(:interest_rate)
    send_terms

    process

    assert_equal BigDecimal("18"), @loan.interest_rate
    assert_equal 12, @loan.term_months, "unlocked fields are still filled"
  end

  test "the date is the calendar day in the bridge's offset" do
    send_terms(start_date: "2026-06-17T00:30:00+03:30") # 2026-06-16 in UTC

    process

    assert_equal Date.new(2026, 6, 17), @loan.start_date
  end

  test "unusable values are skipped and the sync is not interrupted" do
    send_terms(principal: -5, interest_rate: "abc", term_months: 0,
               start_date: 2.days.from_now.iso8601, amortization_method: "balloon")

    assert_nothing_raised { process }

    assert_nil @loan.initial_balance
    assert_nil @loan.interest_rate
    assert_nil @loan.term_months
    assert_nil @loan.start_date
    assert_equal "constant_payment", @loan.amortization_method
  end

  test "Qarz al-Hasaneh's method and an interest-free rate are written" do
    send_terms(interest_rate: "0", amortization_method: "annual_fee_in_arrears")

    process

    assert_equal BigDecimal("0"), @loan.interest_rate
    assert_equal "annual_fee_in_arrears", @loan.amortization_method
  end

  test "a variable loan keeps its rate: the bridge sends no effective date" do
    @loan.update!(rate_type: "variable", interest_rate: 18)
    send_terms

    process

    assert_equal BigDecimal("18"), @loan.interest_rate
    assert_equal "variable", @loan.rate_type
  end

  test "no loan terms in extra changes nothing" do
    @simplefin_account.update!(raw_payload: { "id" => "bank:L1", "extra" => { "provider" => "bank" } })

    assert_no_difference -> { DataEnrichment.count } do
      process
    end
    assert_nil @loan.reload.term_months
  end

  private
    def send_terms(**overrides)
      terms = {
        principal: 600_000_000, interest_rate: "20", term_months: 12,
        start_date: "2026-06-17T00:00:00+03:30", amortization_method: "constant_payment"
      }.merge(overrides)
      # where the importer puts it: the account as received, extra column unset
      @simplefin_account.update!(raw_payload: { "id" => "bank:L1", "extra" => { "loan" => terms.stringify_keys } })
    end

    def process
      SimplefinAccount::Liabilities::LoanProcessor.new(@simplefin_account).process
      @loan.reload
    end
end
