class IncomeStatement::Totals
  # Bump when TotalsRow changes: persisted rows must deserialize with this shape.
  CACHE_VERSION = "v3"

  include IncomeStatement::ScopedTransactionsQuery

  def initialize(family, transactions_scope:, date_range:, include_trades: true, included_account_ids: nil, group_by_month: false)
    @family = family
    @transactions_scope = transactions_scope
    @date_range = date_range
    @include_trades = include_trades
    @included_account_ids = included_account_ids
    @group_by_month = group_by_month

    raise ArgumentError, "group_by_month requires include_trades" if @group_by_month && !@include_trades

    validate_date_range!
  end

  def call
    # No finance accounts means no transactions to report
    return [] if @included_account_ids&.empty?

    rows = ActiveRecord::Base.connection.select_all(query_sql).map do |row|
      TotalsRow.new(
        parent_category_id: row["parent_category_id"],
        category_id: row["category_id"],
        classification: row["classification"],
        total: row["total"],
        transactions_count: row["transactions_count"],
        is_uncategorized_investment: row["is_uncategorized_investment"],
        month: row["month"]&.to_date
      )
    end

    @group_by_month && @family.calendar.jalali? ? regroup_by_jalali_month(rows) : rows
  end

  private
    TotalsRow = Data.define(:parent_category_id, :category_id, :classification, :total, :transactions_count, :is_uncategorized_investment, :month) do
      def initialize(month: nil, **rest) = super
    end

    # Postgres' date_trunc('month', ...) can't bucket a Jalali month (it
    # doesn't start on the Gregorian 1st), so for a Jalali family the SQL
    # groups by exact day instead (see #month_sql) and this re-aggregates
    # those day rows into Jalali month buckets.
    def regroup_by_jalali_month(rows)
      rows.group_by { |row| [ row.category_id, row.parent_category_id, row.classification, row.is_uncategorized_investment, @family.calendar.beginning_of_month(row.month) ] }
        .map do |(category_id, parent_category_id, classification, is_uncategorized_investment, month), group|
          TotalsRow.new(
            category_id: category_id,
            parent_category_id: parent_category_id,
            classification: classification,
            is_uncategorized_investment: is_uncategorized_investment,
            month: month,
            total: group.sum { |row| row.total.to_d },
            transactions_count: group.sum { |row| row.transactions_count.to_i }
          )
        end
    end

    def query_sql
      ActiveRecord::Base.sanitize_sql_array([
        @include_trades ? combined_query_sql : transactions_only_query_sql,
        sql_params
      ])
    end

    # Combined query that includes both transactions and trades
    def combined_query_sql
      <<~SQL
        SELECT
          category_id,
          parent_category_id,
          classification,
          is_uncategorized_investment,
          #{"month," if @group_by_month}
          SUM(total) as total,
          SUM(entry_count) as transactions_count
        FROM (
          #{transactions_subquery_sql}
          UNION ALL
          #{trades_subquery_sql}
        ) combined
        GROUP BY category_id, parent_category_id, classification, is_uncategorized_investment#{", month" if @group_by_month};
      SQL
    end

    # Original transactions-only query (for backwards compatibility)
    def transactions_only_query_sql
      <<~SQL
        SELECT
          c.id as category_id,
          c.parent_id as parent_category_id,
          #{classification_sql("at")} as classification,
          ABS(COALESCE(SUM(#{converted_amount_sql("at")}), 0)) as total,
          COUNT(ae.id) as transactions_count,
          false as is_uncategorized_investment
        FROM (#{@transactions_scope.to_sql}) at
        #{entries_join_sql("at")}
        #{accounts_join_sql}
        LEFT JOIN categories c ON c.id = at.category_id
        WHERE at.kind NOT IN (#{budget_excluded_kinds_sql})
          AND ae.excluded = false
          AND a.family_id = :family_id
          AND a.status IN ('draft', 'active')
          AND a.exclude_from_reports = false
          #{exclude_tax_advantaged_sql}
          #{include_finance_accounts_sql}
        GROUP BY c.id, c.parent_id, #{classification_sql("at")};
      SQL
    end

    # date_trunc('month', ...) only matches a Gregorian month start, so a
    # Jalali family buckets by exact day here and Ruby re-aggregates into
    # Jalali months afterward (see #regroup_by_jalali_month).
    def month_sql
      @family.calendar.jalali? ? "ae.date" : "date_trunc('month', ae.date)::date"
    end

    def transactions_subquery_sql
      <<~SQL
        SELECT
          c.id as category_id,
          c.parent_id as parent_category_id,
          #{classification_sql("at")} as classification,
          ABS(COALESCE(SUM(#{converted_amount_sql("at")}), 0)) as total,
          COUNT(ae.id) as entry_count,
          false as is_uncategorized_investment#{",\n          #{month_sql} as month" if @group_by_month}
        FROM (#{@transactions_scope.to_sql}) at
        #{entries_join_sql("at")}
        #{accounts_join_sql}
        LEFT JOIN categories c ON c.id = at.category_id
        WHERE at.kind NOT IN (#{budget_excluded_kinds_sql})
          #{investment_activity_label_sql("at")}
          AND ae.excluded = false
          AND a.family_id = :family_id
          AND a.status IN ('draft', 'active')
          AND a.exclude_from_reports = false
          #{exclude_tax_advantaged_sql}
          #{include_finance_accounts_sql}
        GROUP BY c.id, c.parent_id, #{classification_sql("at")}#{", #{month_sql}" if @group_by_month}
      SQL
    end

    def trades_subquery_sql
      # Trades are completely excluded from income/expense budgets
      # Rationale: Trades represent portfolio rebalancing, not cash flow
      # Example: Selling $10k AAPL to buy MSFT = no net worth change, not an expense
      # Contributions/withdrawals are tracked separately as Transactions with activity labels
      <<~SQL
        SELECT NULL as category_id, NULL as parent_category_id, NULL as classification,
               NULL as total, NULL as entry_count, NULL as is_uncategorized_investment#{",\n               NULL::date as month" if @group_by_month}
        WHERE false
      SQL
    end

    def sql_params
      params = base_sql_params(start_date: @date_range.begin, end_date: @date_range.end)

      # Add included account IDs for per-user finance scoping
      params[:included_account_ids] = @included_account_ids if @included_account_ids

      params
    end
end
