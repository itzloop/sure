# Pairs the transfers a SimpleFIN bridge has already paired.
#
# Standard SimpleFIN says nothing about transfers. A bridge that knows both
# sides of a move between the user's own accounts (the self-hosted aggregator
# in this fork) marks each leg with the other's id:
#
#   "extra": { "transfer_peer": "<the other leg's transaction id>",
#              "transfer_peer_account": "<the other leg's SimpleFIN account id>" }
#
# Those pairs are known, not guessed, so they are linked and confirmed here
# before Family#auto_match_transfers! guesses at the rest, and a different
# pairing either leg is in (a wrong guess, even a confirmed one) is replaced.
# A pair the user rejected stays rejected.
class SimplefinEntry::TransferPeers
  PEER = "transactions.extra->'simplefin'->'extra'->>'transfer_peer'"
  PEER_ACCOUNT = "transactions.extra->'simplefin'->'extra'->>'transfer_peer_account'"

  def initialize(family)
    @family = family
  end

  # @return [Array<Transfer>] the transfers created
  def match!
    created = []
    legs = peered_legs
    by_ref = legs.index_by { |leg| [ leg[:account], leg[:external_id] ] }

    legs.each do |outflow|
      next unless outflow[:amount].positive?

      inflow = by_ref[[ outflow[:peer_account], "simplefin_#{outflow[:peer]}" ]]
      next unless inflow && inflow[:amount] == -outflow[:amount]
      next unless by_ref[[ inflow[:peer_account], "simplefin_#{inflow[:peer]}" ]] == outflow

      transfer = link!(inflow_id: inflow[:id], outflow_id: outflow[:id])
      created << transfer if transfer
    end

    created
  end

  private
    attr_reader :family

    def peered_legs
      Transaction
        .joins(entry: :account)
        .joins("JOIN account_providers ON account_providers.account_id = accounts.id AND account_providers.provider_type = 'SimplefinAccount'")
        .joins("JOIN simplefin_accounts ON simplefin_accounts.id = account_providers.provider_id")
        .where(accounts: { family_id: family.id, status: %w[draft active] }, entries: { excluded: false })
        .where("#{PEER} IS NOT NULL")
        .pluck(:id, "entries.amount", "entries.external_id", "simplefin_accounts.account_id", Arel.sql(PEER), Arel.sql(PEER_ACCOUNT))
        .map { |id, amount, external_id, account, peer, peer_account| { id:, amount:, external_id:, account:, peer:, peer_account: } }
    end

    # The transfer for this pair, created and confirmed unless it already is.
    # Returns it only when it was created.
    def link!(inflow_id:, outflow_id:)
      existing = Transfer.find_by(inflow_transaction_id: inflow_id, outflow_transaction_id: outflow_id)
      if existing
        existing.confirm! if existing.pending?
        return nil
      end
      return nil if RejectedTransfer.exists?(inflow_transaction_id: inflow_id, outflow_transaction_id: outflow_id)

      Transfer.transaction(requires_new: true) do
        replaced = Transfer.where(inflow_transaction_id: [ inflow_id, outflow_id ])
                           .or(Transfer.where(outflow_transaction_id: [ inflow_id, outflow_id ]))
                           .lock.to_a
        log_replaced(replaced, inflow_id:, outflow_id:) if replaced.any?(&:confirmed?)
        replaced.each(&:destroy!)

        Transfer.create!(inflow_transaction_id: inflow_id, outflow_transaction_id: outflow_id, status: "pending").tap(&:confirm!)
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      DebugLogEntry.capture(
        category: "provider_sync", level: "warn", source: self.class.name, provider_key: "simplefin", family:,
        message: "SimpleFIN transfer pair not linked",
        metadata: { inflow_transaction_id: inflow_id, outflow_transaction_id: outflow_id, error: e.message }
      )
      nil
    end

    def log_replaced(transfers, inflow_id:, outflow_id:)
      DebugLogEntry.capture(
        category: "provider_sync", level: "info", source: self.class.name, provider_key: "simplefin", family:,
        message: "Confirmed transfer replaced by the SimpleFIN bridge's pairing",
        metadata: { replaced_transfer_ids: transfers.map(&:id), inflow_transaction_id: inflow_id, outflow_transaction_id: outflow_id }
      )
    end
end
