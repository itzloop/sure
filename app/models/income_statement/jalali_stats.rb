# Shared Ruby-side fallback for CategoryStats/FamilyStats under a Jalali
# calendar. Postgres' date_trunc('month', ...) only matches a Gregorian
# month, so their median/average SQL (date_trunc, and for CategoryStats a
# generate_series + interval-arithmetic rolling window) can't bucket by
# Jalali months without a second SQL implementation of Jalali month math.
# Instead this fetches the same rows grouped by exact day (calendar-agnostic)
# and re-aggregates into Jalali months here, where Calendar already does the
# month math once. Each including class keeps its own avg logic -- Family-
# Stats' is a flat mean, CategoryStats' is a zero-filled rolling window -- so
# this only does the shared parts: the day-level fetch, monthly bucketing and
# median.
#
# ponytail: unlike the SQL path, this does not distinguish "no transactions
# that month" from "every transaction that month was in an unconvertible
# currency" -- both are simply absent from the monthly hash here. Revisit if
# a Jalali family hits this in practice (multi-currency without an exchange
# rate for some day).
module IncomeStatement::JalaliStats
  private
    # { key => { Jalali month start Date => total } }, keyed by whatever the
    # block extracts from a daily row (e.g. category_id+classification).
    def monthly_totals_by_key
      rows = ActiveRecord::Base.connection.select_all(sanitized_daily_query_sql)
      calendar = @family.calendar

      rows.group_by { |row| yield(row) }.transform_values do |day_rows|
        day_rows.group_by { |row| calendar.beginning_of_month(row["date"].to_date) }
          .transform_values { |rs| rs.filter_map { |r| r["total"]&.to_d }.presence&.sum }
          .compact
      end
    end

    def sanitized_daily_query_sql
      ActiveRecord::Base.sanitize_sql_array([ daily_query_sql, base_sql_params ])
    end

    def median(values)
      return 0 if values.empty?

      sorted = values.sort
      mid = sorted.size / 2
      (sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2).abs
    end
end
