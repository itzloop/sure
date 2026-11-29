require "test_helper"

class CalendarTest < ActiveSupport::TestCase
  setup do
    @gregorian = Calendar.new(system: "gregorian")
    @jalali = Calendar.new(system: "jalali")
  end

  test "for builds from a family's calendar_system, defaulting to gregorian" do
    assert_equal "gregorian", Calendar.for(nil).system
    assert_equal "gregorian", Calendar.for(families(:dylan_family)).system

    families(:dylan_family).update!(calendar_system: "jalali")
    assert_equal "jalali", Calendar.for(families(:dylan_family)).system
  end

  test "gregorian calendar delegates straight to ActiveSupport, unchanged" do
    date = Date.new(2026, 11, 28) # Saturday

    assert_equal date.beginning_of_week(:monday), @gregorian.beginning_of_week(date)
    assert_equal date.end_of_week(:monday), @gregorian.end_of_week(date)
    assert_equal date.beginning_of_month, @gregorian.beginning_of_month(date)
    assert_equal date.end_of_month, @gregorian.end_of_month(date)
    assert_equal date.beginning_of_year, @gregorian.beginning_of_year(date)
    assert_equal date.end_of_year, @gregorian.end_of_year(date)
    assert_equal date.next_month, @gregorian.next_month(date)
    assert_equal date.prev_month, @gregorian.prev_month(date)
    assert_equal date.advance(months: 5), @gregorian.advance_months(date, 5)
    assert_equal date.advance(months: -5), @gregorian.advance_months(date, -5)
  end

  test "jalali week starts Saturday, gregorian week starts Monday" do
    saturday = Date.new(2026, 11, 28)

    assert_equal saturday, @jalali.beginning_of_week(saturday)
    assert_equal saturday + 6.days, @jalali.end_of_week(saturday)

    assert_equal saturday - 5.days, @gregorian.beginning_of_week(saturday) # the preceding Monday
  end

  test "jalali month/year boundaries follow the Jalali calendar" do
    middle_of_azar = Date.new(2024, 12, 10) # 1403-09-20

    assert_equal Date.new(2024, 11, 21), @jalali.beginning_of_month(middle_of_azar) # 1403-09-01
    assert_equal Date.new(2024, 12, 20), @jalali.end_of_month(middle_of_azar) # 1403-09-30
    assert_equal Date.new(2024, 3, 20), @jalali.beginning_of_year(middle_of_azar) # 1403-01-01
    assert_equal Date.new(2025, 3, 20), @jalali.end_of_year(middle_of_azar) # 1403-12-30 (leap)
  end

  test "jalali next_month/prev_month/advance_months cross year boundaries and clamp short months" do
    esfand_30_of_leap_year = Date.new(2025, 3, 20) # 1403-12-30, the last day of a leap year

    # Next month is Farvardin 1404, which has 30 days, so day 30 carries over unclamped.
    assert_equal Date.new(2025, 4, 19), @jalali.next_month(esfand_30_of_leap_year)
    assert_equal [ 1404, 1, 30 ], Calendar::JalaliDate.to_jalali(@jalali.next_month(esfand_30_of_leap_year))

    assert_equal [ 1402, 12, 1 ], Calendar::JalaliDate.to_jalali(@jalali.prev_month(Date.new(2024, 3, 20)))

    # A day-30 date in a 31-day month, advanced 6 months into Esfand of a non-leap year (29 days), clamps to day 29.
    day_30 = Calendar::JalaliDate.from_jalali(1402, 6, 30)
    advanced = @jalali.advance_months(day_30, 6)
    assert_equal Calendar::JalaliDate.from_jalali(1402, 12, 29), advanced
  end

  test "day_of_month returns the day within each calendar's own month" do
    assert_equal 10, @gregorian.day_of_month(Date.new(2024, 12, 10))
    assert_equal 20, @jalali.day_of_month(Date.new(2024, 12, 10)) # 1403-09-20
  end

  test "month_boundary?/year_boundary? detect each calendar's own 1st-of-period" do
    assert @gregorian.month_boundary?(Date.new(2026, 11, 1))
    refute @gregorian.month_boundary?(Date.new(2026, 11, 2))

    assert @jalali.month_boundary?(Date.new(2024, 11, 21)) # 1403-09-01
    refute @jalali.month_boundary?(Date.new(2024, 11, 22))

    assert @jalali.year_boundary?(Date.new(2024, 3, 20)) # 1403-01-01
    refute @jalali.year_boundary?(Date.new(2024, 3, 21))
  end

  test "next_year/prev_year cross the Jalali year boundary, gregorian unchanged" do
    date = Date.new(2026, 11, 28)
    assert_equal date.next_year, @gregorian.next_year(date)
    assert_equal date.prev_year, @gregorian.prev_year(date)

    jalali_new_year = Date.new(2024, 3, 20) # 1403-01-01
    assert_equal [ 1404, 1, 1 ], Calendar::JalaliDate.to_jalali(@jalali.next_year(jalali_new_year))
    assert_equal [ 1402, 1, 1 ], Calendar::JalaliDate.to_jalali(@jalali.prev_year(jalali_new_year))
  end

  test "year_label/month_label/short_month_label use Jalali names and years for a jalali calendar" do
    date = Date.new(2024, 12, 10) # 1403-09-20 (Azar)

    assert_equal "2024", @gregorian.year_label(date)
    assert_equal "1403", @jalali.year_label(date)

    assert_equal "Azar 1403", @jalali.month_label(date)
    assert_equal "Azar", @jalali.short_month_label(date)
  end
end
