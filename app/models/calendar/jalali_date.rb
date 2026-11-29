# Pure Gregorian <-> Jalali (Solar Hijri / Shamsi) date conversion.
#
# Ported from the jalaali-js reference algorithm (the de facto standard used
# by jalaali-js, moment-jalaali, Python's jdatetime, and most other Jalali
# calendar libraries): leap years follow the 2820-year grand cycle described
# by the `BREAKS` table rather than a flat 33-year rule, so it stays accurate
# across the whole practical range (Jalali years -61..3177).
#
# `div`/`mod` here intentionally truncate toward zero (matching the
# algorithm's own `~~(a / b)` in JS) rather than Ruby's floor-dividing `/`,
# which is wrong for the negative intermediate values this math produces.
module Calendar::JalaliDate
  MONTH_NAMES = %w[
    Farvardin Ordibehesht Khordad Tir Mordad Shahrivar
    Mehr Aban Azar Dey Bahman Esfand
  ].freeze

  BREAKS = [
    -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210,
    1635, 2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178
  ].freeze

  module_function

  def to_jalali(date)
    jy, jm, jd = d2j(g2d(date.year, date.month, date.day))
    [ jy, jm, jd ]
  end

  def from_jalali(jy, jm, jd)
    gy, gm, gd = d2g(j2d(jy, jm, jd))
    Date.new(gy, gm, gd)
  end

  def leap?(jy)
    jal_cal(jy)[:leap] == 0
  end

  def days_in_month(jy, jm)
    return 31 if jm <= 6
    return 30 if jm <= 11
    leap?(jy) ? 30 : 29
  end

  # --- internals -------------------------------------------------------

  def div(a, b)
    q = a / b
    a % b != 0 && (a < 0) != (b < 0) ? q + 1 : q
  end

  def mod(a, b)
    a - div(a, b) * b
  end

  def jal_cal(jy)
    jp = BREAKS[0]
    leap_j = -14
    jump = nil

    raise ArgumentError, "invalid Jalaali year #{jy}" if jy < jp || jy >= BREAKS.last

    1.upto(BREAKS.length - 1) do |i|
      jm = BREAKS[i]
      jump = jm - jp
      break if jy < jm

      leap_j += div(jump, 33) * 8 + div(mod(jump, 33), 4)
      jp = jm
    end

    n = jy - jp
    leap_j += div(n, 33) * 8 + div(mod(n, 33) + 3, 4)
    leap_j += 1 if mod(jump, 33) == 4 && jump - n == 4

    gy = jy + 621
    leap_g = div(gy, 4) - div((div(gy, 100) + 1) * 3, 4) - 150
    march = 20 + leap_j - leap_g

    if jump - n < 6
      n = n - jump + div(jump, 33) * 33
    end
    leap = mod(mod(n + 1, 33) - 1, 4)
    leap = 4 if leap == -1

    { leap: leap, gy: gy, march: march }
  end

  def j2d(jy, jm, jd)
    r = jal_cal(jy)
    g2d(r[:gy], 3, r[:march]) + (jm - 1) * 31 - div(jm, 7) * (jm - 7) + jd - 1
  end

  def d2j(jdn)
    gy = d2g(jdn)[0]
    jy = gy - 621
    r = jal_cal(jy)
    jdn1f = g2d(r[:gy], 3, r[:march])

    k = jdn - jdn1f
    if k >= 0
      if k <= 185
        return [ jy, 1 + div(k, 31), mod(k, 31) + 1 ]
      end
      k -= 186
    else
      jy -= 1
      k += 179
      k += 1 if r[:leap] == 1
    end

    [ jy, 7 + div(k, 30), mod(k, 30) + 1 ]
  end

  def g2d(gy, gm, gd)
    d = div((gy + div(gm - 8, 6) + 100100) * 1461, 4) +
      div(153 * mod(gm + 9, 12) + 2, 5) +
      gd - 34840408
    d - div(div(gy + 100100 + div(gm - 8, 6), 100) * 3, 4) + 752
  end

  def d2g(jdn)
    j = 4 * jdn + 139361631
    j += div(div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908
    i = div(mod(j, 1461), 4) * 5 + 308
    gd = div(mod(i, 153), 5) + 1
    gm = mod(div(i, 153), 12) + 1
    gy = div(j, 1461) - 100100 + div(8 - gm, 6)
    [ gy, gm, gd ]
  end
end
