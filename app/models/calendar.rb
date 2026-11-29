# Calendar-system-aware period math, so callers never call
# `beginning_of_month`/`beginning_of_week`/etc. on a bare `Date` when the
# boundary is a user-facing concept (budgets, reports, trends). DB storage
# stays plain Gregorian `date` columns either way -- this only decides which
# Gregorian date counts as "the 1st of the month" or "the start of the week"
# for a given family.
#
# Every method delegates straight to ActiveSupport's Gregorian Date methods
# for a "gregorian" family, so the default calendar system is behavior-
# identical to before this class existed.
class Calendar
  GREGORIAN_WEEK_START = :monday
  JALALI_WEEK_START = :saturday

  def self.for(family)
    new(system: family&.calendar_system || "gregorian")
  end

  attr_reader :system

  def initialize(system:)
    @system = system
  end

  def jalali?
    system == "jalali"
  end

  def week_start
    jalali? ? JALALI_WEEK_START : GREGORIAN_WEEK_START
  end

  def beginning_of_week(date)
    date.beginning_of_week(week_start)
  end

  def end_of_week(date)
    date.end_of_week(week_start)
  end

  def beginning_of_month(date)
    return date.beginning_of_month unless jalali?

    jy, jm, = Calendar::JalaliDate.to_jalali(date)
    Calendar::JalaliDate.from_jalali(jy, jm, 1)
  end

  def end_of_month(date)
    return date.end_of_month unless jalali?

    jy, jm, = Calendar::JalaliDate.to_jalali(date)
    Calendar::JalaliDate.from_jalali(jy, jm, Calendar::JalaliDate.days_in_month(jy, jm))
  end

  def beginning_of_year(date)
    return date.beginning_of_year unless jalali?

    jy, = Calendar::JalaliDate.to_jalali(date)
    Calendar::JalaliDate.from_jalali(jy, 1, 1)
  end

  def end_of_year(date)
    return date.end_of_year unless jalali?

    jy, = Calendar::JalaliDate.to_jalali(date)
    Calendar::JalaliDate.from_jalali(jy, 12, Calendar::JalaliDate.days_in_month(jy, 12))
  end

  def next_month(date)
    advance_months(date, 1)
  end

  def prev_month(date)
    advance_months(date, -1)
  end

  def next_year(date)
    jalali? ? advance_months(date, 12) : date.next_year
  end

  def prev_year(date)
    jalali? ? advance_months(date, -12) : date.prev_year
  end

  def advance_months(date, n)
    return date.advance(months: n) unless jalali?

    jy, jm, jd = Calendar::JalaliDate.to_jalali(date)
    # Plain Ruby integer `/`/`%` here, not Calendar::JalaliDate.div/mod: those
    # truncate toward zero (what the Jalali/Gregorian JDN conversion needs),
    # but this is ordinary floor-division month-offset math, where `-1 / 12`
    # must floor to -1 (Esfand of the previous year), not truncate to 0.
    total = jm - 1 + n
    new_jy = jy + total / 12
    new_jm = total % 12 + 1
    new_jd = [ jd, Calendar::JalaliDate.days_in_month(new_jy, new_jm) ].min
    Calendar::JalaliDate.from_jalali(new_jy, new_jm, new_jd)
  end

  def year_label(date)
    return date.year.to_s unless jalali?

    jy, = Calendar::JalaliDate.to_jalali(date)
    jy.to_s
  end

  def month_label(date)
    return I18n.l(date, format: :short_month_year) unless jalali?

    jy, jm, = Calendar::JalaliDate.to_jalali(date)
    "#{Calendar::JalaliDate::MONTH_NAMES[jm - 1]} #{jy}"
  end

  # Gregorian's "%b" is an abbreviation (Jan, Feb, ...); there's no equally
  # established abbreviation for Jalali month names, so this is the full
  # name without the year, which is the semantic the caller actually wants
  # (a bucket_label without its year, not a shorter string).
  def short_month_label(date)
    return I18n.l(date, format: "%b") unless jalali?

    _, jm, = Calendar::JalaliDate.to_jalali(date)
    Calendar::JalaliDate::MONTH_NAMES[jm - 1]
  end

  def day_of_month(date)
    return date.day unless jalali?

    _, _, jd = Calendar::JalaliDate.to_jalali(date)
    jd
  end

  def month_boundary?(date)
    date == beginning_of_month(date)
  end

  def year_boundary?(date)
    date == beginning_of_year(date)
  end
end
