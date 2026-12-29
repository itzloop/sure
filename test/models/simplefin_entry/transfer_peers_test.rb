require "test_helper"

class SimplefinEntry::TransferPeersTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @item = SimplefinItem.create!(family: @family, name: "Aggregator", access_url: "https://example.com/access")
    @main = linked_account("blu:M1")
    @box = linked_account("blu:B1")
    @day = Date.new(2026, 12, 23)
  end

  # The day Sure's guess paired a Box deposit with a same-amount پل to
  # another person, and the user confirmed it.
  test "links the feed's pairs, confirmed, and replaces a wrong pairing" do
    out1 = leg(@main, "out-1", 60, peer: [ "blu:B1", "in-1" ])
    pol = leg(@main, "pol", 60, transfer: "external")
    out2 = leg(@main, "out-2", 60, peer: [ "blu:B1", "in-2" ])
    in1 = leg(@box, "in-1", -60, peer: [ "blu:M1", "out-1" ])
    in2 = leg(@box, "in-2", -60, peer: [ "blu:M1", "out-2" ])
    Transfer.create!(inflow_transaction: in1.entryable, outflow_transaction: pol.entryable, status: "pending").confirm!

    @family.auto_match_transfers!

    pairs = Transfer.where(inflow_transaction_id: [ in1, in2, pol ].map(&:entryable_id))
                    .or(Transfer.where(outflow_transaction_id: [ out1, out2, pol ].map(&:entryable_id)))
                    .map { |t| [ t.inflow_transaction_id, t.outflow_transaction_id, t.status ] }
    assert_equal [ [ in1.entryable_id, out1.entryable_id, "confirmed" ], [ in2.entryable_id, out2.entryable_id, "confirmed" ] ].sort, pairs.sort
    assert_equal "standard", pol.entryable.reload.kind, "the payment to another person is spending again"
    assert_equal "funds_movement", out1.entryable.reload.kind
  end

  test "a pair the user rejected stays rejected" do
    out = leg(@main, "out", 60, peer: [ "blu:B1", "in" ])
    inflow = leg(@box, "in", -60, peer: [ "blu:M1", "out" ])
    RejectedTransfer.create!(inflow_transaction: inflow.entryable, outflow_transaction: out.entryable)

    assert_no_difference -> { Transfer.count } do
      @family.auto_match_transfers!
    end
  end

  test "legs that only one side names, or of different amounts, are not linked" do
    leg(@main, "out", 60, peer: [ "blu:B1", "in" ])
    leg(@box, "in", -60) # names nothing back
    leg(@main, "out-b", 70, peer: [ "blu:B1", "in-b" ])
    leg(@box, "in-b", -75, peer: [ "blu:M1", "out-b" ])

    assert_empty SimplefinEntry::TransferPeers.new(@family).match!
  end

  test "a leg the feed decided is never guessed into a transfer" do
    leg(@main, "pol", 60, transfer: "external")
    leg(@box, "unrelated", -60) # same amount, same day, no word from the feed

    assert_no_difference -> { Transfer.count } do
      @family.auto_match_transfers!
    end
  end

  private
    def linked_account(simplefin_id)
      account = @family.accounts.create!(name: simplefin_id, balance: 0, currency: "USD", accountable: Depository.new)
      simplefin_account = SimplefinAccount.create!(simplefin_item: @item, name: simplefin_id, account_id: simplefin_id,
                                                   currency: "USD", account_type: "checking", current_balance: 0)
      AccountProvider.create!(account:, provider: simplefin_account)
      account
    end

    def leg(account, id, amount, peer: nil, transfer: nil)
      extra = {}
      extra["transfer_peer_account"], extra["transfer_peer"] = peer if peer
      extra["transfer"] = transfer if transfer
      Entry.create!(account:, name: id, date: @day, currency: "USD", amount:, external_id: "simplefin_#{id}", source: "simplefin",
                    entryable: Transaction.new(extra: { "simplefin" => { "extra" => extra } }))
    end
end
