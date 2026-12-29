# Fills a linked loan's terms from the SimpleFIN account's `extra["loan"]`.
#
# Standard SimpleFIN carries no loan terms; a bridge that knows them (the
# self-hosted aggregator in this fork) sends them there, provider-neutral:
#
#   "extra": { "loan": { "principal": 600000000, "interest_rate": "20",
#     "term_months": 12, "start_date": "2026-06-17T00:00:00+03:30",
#     "amortization_method": "constant_payment", ... } }
#
# Written through Enrichable, as RedbarkAccount::LoanDetailsProcessor does: a
# field the user edited on the loan form is locked and never overwritten, the
# provenance is recorded as "simplefin", and a value the model refuses is
# rolled back off the loan and logged, never raised into the sync. Absent or
# unusable values are skipped: the bridge saying nothing changes nothing.
class SimplefinAccount::Liabilities::LoanProcessor
  SOURCE = "simplefin"

  def initialize(simplefin_account)
    @simplefin_account = simplefin_account
  end

  def process
    return unless loan
    return unless terms.is_a?(Hash)

    attrs = {
      initial_balance: positive_decimal(terms["principal"]),
      start_date: past_date(terms["start_date"]),
      term_months: term(terms["term_months"]),
      amortization_method: terms["amortization_method"].presence_in(Loan::AMORTIZATION_METHODS.keys)
    }
    rate = rate(terms["interest_rate"])
    # A variable loan's rate changes live in its dated schedule, and the
    # bridge sends no effective date; only a fixed (or unset) loan takes it.
    unless rate.nil? || loan.variable_rate_type?
      attrs[:interest_rate] = rate
      attrs[:rate_type] = Loan::FIXED_RATE_TYPE if loan.rate_type.blank?
    end

    loan.with_schedule_lock { write(attrs.compact) }
  end

  private
    attr_reader :simplefin_account

    def loan
      return @loan if defined?(@loan)

      account = simplefin_account.current_account
      @loan = account&.accountable_type == "Loan" ? account.accountable : nil
    end

    # The importer keeps the account as received in raw_payload and leaves the
    # extra column unset, so the bridge's extra is read from there.
    def terms
      extra = simplefin_account.extra.presence || simplefin_account.raw_payload&.dig("extra")
      extra.is_a?(Hash) ? extra["loan"] : nil
    end

    def write(attrs)
      return if attrs.empty?

      loan.enrich_attributes(attrs, source: SOURCE)
      return if loan.errors.empty?

      errors = loan.errors.full_messages
      # Enrichable leaves refused values assigned and errors populated; clear
      # both so the loan is as it was and a later write isn't blamed for them.
      loan.restore_attributes(attrs.keys.map(&:to_s))
      loan.errors.clear

      DebugLogEntry.capture(
        category: "provider_sync",
        level: "warn",
        message: "SimpleFIN loan terms refused by the model",
        source: self.class.name,
        provider_key: SOURCE,
        account: simplefin_account.current_account,
        account_provider: simplefin_account.account_provider,
        metadata: { simplefin_account_id: simplefin_account.id, attributes: attrs.keys.map(&:to_s), errors: errors }
      )
    end

    def positive_decimal(value)
      decimal = to_decimal(value)
      decimal if decimal&.positive?
    end

    # 0 is a real rate (an interest-free loan); negative or over the form's
    # bound is not.
    def rate(value)
      decimal = to_decimal(value)
      decimal if decimal && decimal >= 0 && decimal <= Loan::MAX_INTEREST_RATE
    end

    def term(value)
      months = Integer(value, exception: false)
      months if months && months.positive? && months <= Loan::Simulator::MAX_PERIODS
    end

    # The calendar date in the bridge's own offset (a Tehran loan drawn at
    # 00:30 local is that day, not the UTC day before). Never in the future:
    # the model refuses it.
    def past_date(value)
      return nil if value.blank?

      date = Time.iso8601(value.to_s).to_date
      date if date <= Date.current
    rescue ArgumentError
      nil
    end

    def to_decimal(value)
      return nil if value.blank?

      BigDecimal(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end
end
