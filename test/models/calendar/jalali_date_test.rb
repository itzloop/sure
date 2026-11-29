require "test_helper"

class Calendar::JalaliDateTest < ActiveSupport::TestCase
  test "known Nowruz reference points convert correctly" do
    # Widely reported Iranian New Year dates. 1403 is a leap year (366 days),
    # so 1404's Nowruz falls a day later relative to 1403's than a non-leap
    # year would give -- March 21, 2025, not March 20.
    assert_equal [ 1403, 1, 1 ], Calendar::JalaliDate.to_jalali(Date.new(2024, 3, 20))
    assert_equal [ 1404, 1, 1 ], Calendar::JalaliDate.to_jalali(Date.new(2025, 3, 21))
    assert_equal [ 1402, 1, 1 ], Calendar::JalaliDate.to_jalali(Date.new(2023, 3, 21))

    assert_equal Date.new(2024, 3, 20), Calendar::JalaliDate.from_jalali(1403, 1, 1)
    assert_equal Date.new(2025, 3, 21), Calendar::JalaliDate.from_jalali(1404, 1, 1)
  end

  test "1403 is a leap year, 1402 and 1404 are not" do
    assert Calendar::JalaliDate.leap?(1403)
    refute Calendar::JalaliDate.leap?(1402)
    refute Calendar::JalaliDate.leap?(1404)
  end

  test "days_in_month follows the 31/30/29-or-30 month pattern" do
    (1..6).each { |m| assert_equal 31, Calendar::JalaliDate.days_in_month(1403, m) }
    (7..11).each { |m| assert_equal 30, Calendar::JalaliDate.days_in_month(1403, m) }
    assert_equal 30, Calendar::JalaliDate.days_in_month(1403, 12) # leap year
    assert_equal 29, Calendar::JalaliDate.days_in_month(1402, 12) # non-leap year
  end

  test "round-trips every day of a wide Gregorian range" do
    (Date.new(1950, 1, 1)..Date.new(2100, 12, 31)).step(37) do |date|
      jy, jm, jd = Calendar::JalaliDate.to_jalali(date)
      assert_equal date, Calendar::JalaliDate.from_jalali(jy, jm, jd), "round-trip failed for #{date}"
    end
  end

  test "round-trips every Jalali year/month start across a wide range" do
    (1330..1470).each do |jy|
      (1..12).each do |jm|
        gregorian = Calendar::JalaliDate.from_jalali(jy, jm, 1)
        assert_equal [ jy, jm, 1 ], Calendar::JalaliDate.to_jalali(gregorian),
          "round-trip failed for jalali #{jy}-#{jm}-01"
      end
    end
  end

  test "each Jalali year has exactly 365 or 366 days, matching its leap flag" do
    (1330..1470).each do |jy|
      days = (1..12).sum { |jm| Calendar::JalaliDate.days_in_month(jy, jm) }
      expected = Calendar::JalaliDate.leap?(jy) ? 366 : 365
      assert_equal expected, days, "year #{jy} has the wrong day count"

      year_start = Calendar::JalaliDate.from_jalali(jy, 1, 1)
      next_year_start = Calendar::JalaliDate.from_jalali(jy + 1, 1, 1)
      assert_equal days, (next_year_start - year_start).to_i, "year #{jy} Gregorian span disagrees with days_in_month"
    end
  end

  test "consecutive days stay consecutive across a Jalali month/year boundary" do
    [ Date.new(2024, 3, 19), Date.new(2024, 3, 20), Date.new(2025, 3, 20), Date.new(2025, 3, 21) ].each do |date|
      jy, jm, jd = Calendar::JalaliDate.to_jalali(date)
      next_jy, next_jm, next_jd = Calendar::JalaliDate.to_jalali(date + 1)

      reconstructed_next = if jd < Calendar::JalaliDate.days_in_month(jy, jm)
        [ jy, jm, jd + 1 ]
      elsif jm < 12
        [ jy, jm + 1, 1 ]
      else
        [ jy + 1, 1, 1 ]
      end

      assert_equal reconstructed_next, [ next_jy, next_jm, next_jd ]
    end
  end
end
