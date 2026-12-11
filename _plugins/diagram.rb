# frozen_string_literal: true
require "zlib"
#
# Charts for the analysis, drawn at build time as inline SVG from the price
# lists in _data/tariffer/, so a chart changes when the price list does and
# needs no JavaScript.
#
#   {% diagram kr_per_kilo npa-2026-04 tmr-2026 %}
#   {% diagram kr_per_ar npa-2026-04 tmr-2026 %}
#   {% diagram andel npa-2026-04 tmr-2026 %}
#   {% diagram andring npa-2026-04:0.0068-0.0082 tmr-2026:0.0002-0.0033 %}
#   {% diagram kvartal tmr-2026 papper_forenlig 2000 %}
#   {% diagram sammanslagning npa-2026-04 tmr-2026 papper_forenlig 50 %}
#   {% diagram staplar Mkr 22.6:npa:NPA:s_årsavgift 3328:idag:Nettoomsättning %}
#   {% diagram bindning 2026 %}
#   {% diagram statsavgifter %}
#   {% diagram prishistorik npa:0.0082 tmr:0.0033 papper_forenlig glas %}
#   {% diagram utfyllnad tmr-2025 npa-2026-04 %}
#   {% diagram storleksband golv@tmr-2025 golv@npa-2026-04 %}
#
# kr_per_kilo: what one kilo of paper for private use (förenligt med
# materialåtervinning) costs, all fees included, against the annual volume,
# both axes logarithmic. The volume is spread evenly over the year, as in the
# calculator; fees marked valfri are included, as they are unless the producer
# opts out. Labels are text in the SVG, so colour is never the only cue.
# Faint gridlines at 2–9 within each power of ten, and axis titles that say
# "tio gånger", mark the scales as logarithmic.
#
# kr_per_ar: the same, as kronor per year on linear axes from 0 to 1 000 kg:
# where the gap is. Each organisation's curve against its kilo price alone,
# the area between them shaded. Use it beside kr_per_kilo, not instead.
#
# andel: the share of the year's bill that does not follow the volume, against
# the volume on a log axis. While a minimum decides the bill, all of it is
# fixed (100 %); after that, the fixed fees over the total. The steps at the
# kinks are real: the share jumps when the minimum stops binding.
#
# andring: the change in a producer's annual payment if the fixed parts were
# removed and every kilo price raised by s, against today's kilo fees (kr per
# year, log axis). Each price list comes with a range lo-hi for s, drawn as a
# band; the analysis gives the range and says which end is a ceiling. Floors
# are taken over a whole year, with the volume spread evenly.
#
# kvartal: one price list with a quarterly minimum, the same year's volume
# sold evenly and sold all in the fourth quarter, quarter by quarter, each
# bar split into the kilo fee and the top-up to the minimum.
#
# sammanslagning: two producers with kg each against one with twice that,
# per price list, each bar split into the kilo fee and the rest.
#
# staplar: plain horizontal bars on one linear scale. The first argument is
# the unit; each further one is value:class:label, with _ for spaces.
#
# bindning: months from signing to the first possible exit, by signing day
# over one year: NPA to the end of the following calendar year (anslutnings-
# avtal 5.1), TMR to the end of the sixth calendar month after the month
# notice is given, here the month of signing (avtal 7.1).
#
# statsavgifter: the state's own annual fees to Naturvårdsverket before and
# after the 2022 reform, against volume on a log axis: the tillsynsavgift
# (500 kr for every producer, now 0 or 1 250 kr at 1 000 kg, 1998:940 8 s §)
# and the fee for producers in the retursystem (10 000 kr for every one, now
# four bands by containers, 8 r §).
#
# utfyllnad: for each price list with a minimum, the top-up a producer pays
# to reach it against the kilo fee, both in kronor per year: the floor minus
# the kilo fee, down to nothing where the kilo fee reaches it. The point is
# labelled with the volume of paper that gives that kilo fee.
# Fixed fees are left out: they are not top-up. The floor is taken over a
# whole year, with the volume spread evenly.
#
# storleksband also takes golv@<price list>: the share of producers under
# that list's floor, read off the fitted curve, shaded and labelled.
#
# prishistorik: chosen materials for private use, as bars: each organisation's kilo price in
# every list in force since the first, with the rise from the one before, and
# last the proposal.

module Diagram
  KATEGORI = "papper_forenlig"
  NBSP = " "

  module_function

  def tal(x, dec = 0)
    s = format("%.#{dec}f", x)
    heltal, bråk = s.split(".")
    heltal = heltal.reverse.scan(/\d{1,3}/).join(NBSP).reverse
    bråk ? "#{heltal},#{bråk}" : heltal
  end

  # Annual cost in kronor for kg of the chart's category.
  def arskostnad(t, kg)
    p = t.dig("per_kg", "privat", KATEGORI).to_f
    fast = Array(t["fasta_avgifter"]).sum { |f| f["kr_per_ar"].to_f }
    m = t["minimiavgift"]
    kilo = p * kg
    if m
      golv = m["kr"].to_f * (m["period"] == "kvartal" ? 4 : 1)
      kilo = [kilo, golv].max
    end
    fast + kilo
  end

  # The volume above which the minimum no longer decides the bill.
  def brytpunkt(t)
    m = t["minimiavgift"] or return nil
    m["kr"].to_f * (m["period"] == "kvartal" ? 4 : 1) / t.dig("per_kg", "privat", KATEGORI).to_f
  end

  def tariffer(site, ids)
    ids.map do |id|
      site.data.dig("tariffer", id) or raise ArgumentError, "diagram: no tariff #{id} in _data/tariffer/"
    end
  end

  # The volume between lo and hi at which two price lists cost the same, by
  # bisection; nil if they do not cross there.
  def korsning(tariffer, lo, hi)
    return nil unless tariffer.size == 2
    f = ->(kg) { arskostnad(tariffer[0], kg) - arskostnad(tariffer[1], kg) }
    return nil if (f.(lo) <=> 0) == (f.(hi) <=> 0)
    60.times do
      mid = (lo + hi) / 2
      (f.(mid) <=> 0) == (f.(lo) <=> 0) ? lo = mid : hi = mid
    end
    lo
  end

  # Share of the annual bill, 0–1, that would be the same at any volume.
  # The share of the year's bill that does not follow volume: everything
  # except what the kilo price alone would give. Under a minimum, the kilo
  # fee the producer would have paid anyway follows volume; only the
  # top-up and any fixed fee do not.
  def andel(t, kg)
    total = arskostnad(t, kg)
    (total - t.dig("per_kg", "privat", KATEGORI).to_f * kg) / total
  end

  def andel_diagram(site, ids)
    tariffer = tariffer(site, ids)
    w, h = 640.0, 380.0
    v, hm, o, u = 58.0, 40.0, 14.0, 46.0
    x0, x1 = 0.0, 5.0
    sx = ->(kg) { v + (Math.log10(kg) - x0) / (x1 - x0) * (w - v - hm) }
    sy = ->(a) { o + (1 - a) * (h - o - u) }
    pt = ->(kg, a) { format("%.1f,%.1f", sx.(kg), sy.(a)) }

    s = +""
    (0...5).each { |e| (2..9).each { |k| x = sx.(k * 10**e).round(1); s << %(<line class="rutnat-fin" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>) } }
    (0..5).each do |e|
      x = sx.(10**e).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - u + 18}" text-anchor="middle">#{tal(10**e)}</text>)
    end
    (0..4).each do |i|
      y = sy.(i / 4.0).round(1)
      s << %(<line class="rutnat" x1="#{v}" y1="#{y}" x2="#{w - hm}" y2="#{y}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{i * 25}#{NBSP}%</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">kilo förpackningar per år (varje steg är tio gånger mer)</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">andel som inte följer mängden</text>)

    tariffer.sort_by { |t| -(brytpunkt(t) || 0) }.each do |t|
      org = t["org"]
      xs = (0..250).map { |j| 10**(x0 + (x1 - x0) * j / 250.0) }
      b = brytpunkt(t)
      xs = (xs + [b]).select { |kg| kg >= 1 && kg <= 10**x1 }.sort if b
      s << %(<polyline class="kurva kurva-#{org}" points="#{xs.map { |kg| pt.(kg, andel(t, kg)) }.join(" ")}"/>)
    end
    tariffer.each do |t|
      b = brytpunkt(t) or next
      # Only where the share reaches zero: with a fixed fee on top, the end
      # of the minimum is a kink too slight to be worth marking.
      next if andel(t, b) > 0.01
      # A dot where the minimum stops deciding the bill, labelled with the
      # volume: below the curve if it is still high, above it if at zero.
      a = andel(t, b)
      s << %(<circle class="punkt punkt-#{t["org"]}" cx="#{sx.(b).round(1)}" cy="#{sy.(a).round(1)}" r="3.5"/>)
      # High up the curve falls to the right, so the label goes below-left;
      # at zero, above-left of the dot, clear of the name to its right.
      y = a > 0.5 ? sy.(a) + 18 : sy.(a) - 10
      s << %(<text class="etikett" x="#{(sx.(b) - 7).round(1)}" y="#{y.round(1)}" text-anchor="end">#{tal(b)}#{NBSP}kg</text>)
    end
    # Names: a curve still above zero on its tail, above that; one that has
    # fallen to zero, just right of its drop, where the others are still high.
    tariffer.each do |t|
      org = t["org"]
      if andel(t, 2000) > 0.01
        s << %(<text class="etikett namn namn-#{org}" x="#{sx.(2000).round(1)}" y="#{(sy.(andel(t, 2000)) - 8).round(1)}">#{org.upcase}</text>)
      else
        s << %(<text class="etikett namn namn-#{org}" x="#{(sx.(brytpunkt(t)) + 9).round(1)}" y="#{(sy.(0) - 8).round(1)}">#{org.upcase}</text>)
      end
    end

    namn = tariffer.map { |t| t["namn"] }.join(" och ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-andel-t">) +
      %(<title id="diagram-andel-t">Andel av årsbeloppet som inte följer mängden, #{namn}</title>#{s}</svg>)
  end

  # Splits an annual bill into [kilo fee, everything else] for kg of kat.
  def delar(t, kat, kg)
    kilo = t.dig("per_kg", "privat", kat).to_f * kg
    total = Array(t["fasta_avgifter"]).sum { |f| f["kr_per_ar"].to_f }
    m = t["minimiavgift"]
    total += if m.nil? then kilo
             elsif m["period"] == "kvartal" then 4 * [kilo / 4, m["kr"].to_f].max
             else [kilo, m["kr"].to_f].max
             end
    [kilo, total - kilo]
  end

  def legend_delar(org, x, fast_text)
    %(<rect class="del-kilo-#{org}" x="#{x}" y="8" width="12" height="10"/><text class="etikett" x="#{x + 17}" y="17">kiloavgift</text>) +
      %(<rect class="del-fast-#{org}" x="#{x + 90}" y="8" width="12" height="10"/><text class="etikett" x="#{x + 107}" y="17">#{fast_text}</text>)
  end

  def kvartal_diagram(site, args)
    id, kat, kg = args
    t = tariffer(site, [id]).first
    org = t["org"]
    kg = kg.to_f
    p = t.dig("per_kg", "privat", kat).to_f
    golv = t.dig("minimiavgift", "kr").to_f
    fall = [["Jämnt över året", [kg / 4] * 4], ["Allt under julhandeln", [0, 0, 0, kg]]]
    w, h = 640.0, 300.0
    o, u, v = 58.0, 40.0, 58.0
    ymax = ((p * kg) / 2000.0).ceil * 2000.0
    sy = ->(kr) { o + (1 - kr / ymax) * (h - o - u) }
    s = +legend_delar(org, v, "utfyllnad till 1#{NBSP}000 kr per kvartal")
    (0..(ymax / 2000).to_i).each do |i|
      y = sy.(2000.0 * i).round(1)
      s << %(<line class="rutnat" x1="#{v}" y1="#{y}" x2="#{w - 10}" y2="#{y}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{tal(2000.0 * i)}</text>)
    end
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">kronor per kvartal</text>)
    gb = (w - 10 - v) / 2
    fall.each_with_index do |(namn, kvartal), g|
      gx = v + g * gb
      summa = kvartal.sum { |q| [q * p, golv].max }
      s << %(<text class="etikett rubrik" x="#{(gx + gb / 2).round(1)}" y="#{o - 22}" text-anchor="middle">#{namn}</text>)
      s << %(<text class="etikett" x="#{(gx + gb / 2).round(1)}" y="#{o - 8}" text-anchor="middle">#{tal(summa)}#{NBSP}kr för året</text>)
      bw = gb / 4 * 0.6
      kvartal.each_with_index do |q, i|
        x = gx + gb / 4 * (i + 0.2)
        kilo = q * p
        fyll = [golv - kilo, 0].max
        s << %(<rect class="del-kilo-#{org}" x="#{x.round(1)}" y="#{sy.(kilo).round(1)}" width="#{bw.round(1)}" height="#{(sy.(0) - sy.(kilo)).round(1)}"/>) if kilo > 0
        s << %(<rect class="del-fast-#{org}" x="#{x.round(1)}" y="#{sy.(kilo + fyll).round(1)}" width="#{bw.round(1)}" height="#{(sy.(kilo) - sy.(kilo + fyll)).round(1)}"/>) if fyll > 0
        s << %(<text class="axel" x="#{(x + bw / 2).round(1)}" y="#{(sy.(kilo + fyll) - 5).round(1)}" text-anchor="middle">#{tal(kilo + fyll)}</text>)
        s << %(<text class="axel" x="#{(x + bw / 2).round(1)}" y="#{(h - u + 16).round(1)}" text-anchor="middle">kv #{i + 1}</text>)
      end
    end
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-kvartal-t">) +
      %(<title id="diagram-kvartal-t">#{tal(kg)} kilo per år hos #{org.upcase}, jämnt fördelat och allt under fjärde kvartalet, kvartal för kvartal</title>#{s}</svg>)
  end

  def sammanslagning(site, args)
    *ids, kat, kg = args
    kg = kg.to_f
    tar = tariffer(site, ids)
    w = 640.0
    v, hm, o, rad = 210.0, 80.0, 34.0, 24.0
    rader = tar.flat_map do |t|
      [[t, "två företag, #{tal(kg)}#{NBSP}kg var", [delar(t, kat, kg), delar(t, kat, kg)]],
       [t, "ett företag, #{tal(2 * kg)}#{NBSP}kg", [delar(t, kat, 2 * kg)]]]
    end
    h = o + rader.size * rad + tar.size * 10 + 30
    xmax = (rader.map { |_, _, d| d.sum(&:sum) }.max / 2000.0).ceil * 2000.0
    sx = ->(kr) { v + kr / xmax * (w - v - hm) }
    s = +""
    s << %(<rect class="del-kilo-neutral" x="#{v}" y="8" width="12" height="10"/><text class="etikett" x="#{v + 17}" y="17">kiloavgift</text>)
    s << %(<rect class="del-fast-neutral" x="#{v + 90}" y="8" width="12" height="10"/><text class="etikett" x="#{v + 107}" y="17">årsavgift och lägsta debitering</text>)
    (0..(xmax / 2000).to_i).each do |i|
      x = sx.(2000.0 * i).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o - 4}" x2="#{x}" y2="#{h - 22}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - 8}" text-anchor="middle">#{tal(2000.0 * i)}</text>)
    end
    s << %(<text class="axel-titel" x="#{v - 8}" y="#{h - 8}" text-anchor="end">kronor per år</text>)
    y = o
    forra = nil
    rader.each do |t, etikett, foretag|
      org = t["org"]
      y += 10 if forra && forra != org
      forra = org
      s << %(<text class="etikett"><tspan class="fet namn-#{org}" x="#{v - 8}" y="#{(y + 13).round(1)}" text-anchor="end">#{org.upcase}, #{etikett}</tspan></text>)
      x = v
      foretag.each_with_index do |(kilo, fast), i|
        [[kilo, "del-kilo-#{org}"], [fast, "del-fast-#{org}"]].each do |kr, klass|
          next unless kr > 0
          s << %(<rect class="#{klass}" x="#{x.round(1)}" y="#{y}" width="#{(sx.(kr) - v).round(1)}" height="16"/>)
          x += sx.(kr) - v
        end
        s << %(<line class="skiljelinje" x1="#{x.round(1)}" y1="#{y - 2}" x2="#{x.round(1)}" y2="#{y + 18}"/>) if i < foretag.size - 1
      end
      s << %(<text class="axel" x="#{(x + 6).round(1)}" y="#{(y + 12).round(1)}">#{tal(foretag.sum(&:sum))}#{NBSP}kr</text>)
      y += rad
    end
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-sammanslagning-t">) +
      %(<title id="diagram-sammanslagning-t">Två producenter med #{tal(kg)} kilo var mot en med #{tal(2 * kg)} kilo, per år</title>#{s}</svg>)
  end

  def staplar(site, args)
    enhet, *rader = args
    rader = rader.map { |r| v, k, e = r.split(":", 3); [v.to_f, k, e.tr("_", " ")] }
    w = 640.0
    v, hm, o, rad = 250.0, 90.0, 10.0, 26.0
    h = o + rader.size * rad + 30
    xmax = rader.map(&:first).max
    steg = [1, 2, 5].flat_map { |m| [m * 10**(Math.log10(xmax).floor - 1), m * 10**Math.log10(xmax).floor] }.sort.find { |st| xmax / st <= 6 }.to_f
    xmax = (xmax / steg).ceil * steg
    sx = ->(x) { v + x / xmax * (w - v - hm) }
    s = +""
    (0..(xmax / steg).round).each do |i|
      x = sx.(steg * i).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o - 4}" x2="#{x}" y2="#{h - 22}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - 8}" text-anchor="middle">#{tal(steg * i)}</text>)
    end
    s << %(<text class="axel-titel" x="#{v - 8}" y="#{h - 8}" text-anchor="end">#{enhet}</text>)
    y = o
    rader.each do |val, klass, etikett|
      s << %(<text class="etikett" x="#{v - 8}" y="#{(y + 13).round(1)}" text-anchor="end">#{etikett}</text>)
      s << %(<rect class="stapel-#{klass}" x="#{v}" y="#{y}" width="#{[sx.(val) - v, 1.5].max.round(1)}" height="16"/>)
      s << %(<text class="axel" x="#{(sx.(val) + 6).round(1)}" y="#{(y + 12).round(1)}">#{tal(val, val < 100 && val % 1 != 0 ? 1 : 0)}#{NBSP}#{enhet}</text>)
      y += rad
    end
    tid = "diagram-staplar-#{Zlib.crc32(args.join(" ")).to_s(36)}"
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="#{tid}">) +
      %(<title id="#{tid}">#{rader.map { |val, _, e| "#{e}: #{tal(val, 1)} #{enhet}" }.join("; ")}</title>#{s}</svg>)
  end

  # What one box costs at each rate of sale, split into the kilo fee and the
  # rest. args: tariff ids, then the category and the box weight in kg,
  # then boxes-per-year:label rows with _ for spaces.
  def kartong(site, args)
    ids = args.take_while { |a| site.data.dig("tariffer", a) }
    kat, vikt, *rader = args.drop(ids.size)
    vikt = vikt.to_f
    tariffer = tariffer(site, ids)
    rader = rader.map { |r| n, e = r.split(":", 2); [n.to_i, e.tr("_", " ")] }
    per = ->(t, n) { delar(t, kat, n * vikt).map { |x| x / n } }
    w = 640.0
    v, hm, o, bar, inre, grupp = 170.0, 70.0, 34.0, 14.0, 3.0, 16.0
    h = o + rader.size * (tariffer.size * (bar + inre) + grupp) + 26
    xmax = rader.flat_map { |n, _| tariffer.map { |t| per.(t, n).sum } }.max
    steg = xmax > 50 ? 10.0 : 5.0
    xmax = (xmax / steg).ceil * steg
    sx = ->(x) { v + x / xmax * (w - v - hm) }
    s = +""
    # One legend in neutral grey: each bar is named, and the colour already
    # says which organisation it is.
    s << legend_delar("neutral", v, "fast del och utfyllnad")
    (0..(xmax / steg).round).each do |i|
      x = sx.(steg * i).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o - 6}" x2="#{x}" y2="#{h - 22}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - 8}" text-anchor="middle">#{tal(steg * i)}</text>)
    end
    s << %(<text class="axel-titel" x="#{v - 8}" y="#{h - 8}" text-anchor="end">kronor per kartong</text>)
    y = o
    rader.each do |n, etikett|
      gh = tariffer.size * (bar + inre) - inre
      s << %(<text class="etikett" x="#{v - 10}" y="#{(y + gh / 2 - 2).round(1)}" text-anchor="end">#{etikett}</text>)
      s << %(<text class="axel" x="#{v - 10}" y="#{(y + gh / 2 + 12).round(1)}" text-anchor="end">#{tal(n)} kartonger per år</text>)
      tariffer.each do |t|
        org = t["org"]
        kilo, fast = per.(t, n)
        s << %(<rect class="del-kilo-#{org}" x="#{v}" y="#{y.round(1)}" width="#{[sx.(kilo) - v, 1.0].max.round(1)}" height="#{bar}"/>)
        s << %(<rect class="del-fast-#{org}" x="#{sx.(kilo).round(1)}" y="#{y.round(1)}" width="#{(sx.(kilo + fast) - sx.(kilo)).round(1)}" height="#{bar}"/>)
        s << %(<text class="axel" x="#{(sx.(kilo + fast) + 6).round(1)}" y="#{(y + 11).round(1)}">#{org.upcase} #{tal(kilo + fast, 2)}#{NBSP}kr</text>)
        y += bar + inre
      end
      y += grupp - inre
    end
    tid = "diagram-kartong-#{Zlib.crc32(args.join(" ")).to_s(36)}"
    titel = rader.map { |n, e| "#{e}: " + tariffer.map { |t| "#{t["org"].upcase} #{tal(per.(t, n).sum, 2)} kr" }.join(", ") }.join("; ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="#{tid}">) +
      %(<title id="#{tid}">Kronor per kartong som väger #{tal(vikt, 4)} kilo, efter hur många som skickas per år. #{titel}</title>#{s}</svg>)
  end

  # Lognormal fitted by maximum likelihood to grouped counts: returns
  # [mu, sigma] of ln(kg). A coarse grid, then a fine one around the best.
  def lognormal(band)
    cdf = lambda do |x, mu, sg|
      return 1.0 if x.nil?
      return 0.0 if x <= 0
      0.5 * (1 + Math.erf((Math.log(x) - mu) / (sg * Math.sqrt(2))))
    end
    ll = ->(mu, sg) { band.sum { |b| b["antal"] * Math.log([cdf.(b["hi"], mu, sg) - cdf.(b["lo"], mu, sg), 1e-300].max) } }
    best = nil
    sok = lambda do |mus, sgs|
      top = -Float::INFINITY
      mus.each { |mu| sgs.each { |sg| v = ll.(mu, sg); (top = v; best = [mu, sg]) if v > top } }
    end
    sok.((40..320).map { |i| i * 0.05 }, (10..250).map { |j| j * 0.02 })
    m, g = best
    sok.((-50..50).map { |i| m + i * 0.002 }, (-20..20).map { |j| g + j * 0.002 })
    best
  end

  # Share of registered producers below each amount: NV's 2021 bands as
  # points, the fitted lognormal as a curve. args: an optional shaded
  # range lo-hi:label and any number of lines kg:label, _ for spaces.
  def storleksband(site, args)
    d = site.data["storleksband"]
    band = d["band"]
    n = band.sum { |b| b["antal"] }.to_f
    mu, sg = lognormal(band)
    cdf = ->(x) { 0.5 * (1 + Math.erf((Math.log(x) - mu) / (sg * Math.sqrt(2)))) }
    w, h = 640.0, 330.0
    v, hm, o, u = 58.0, 38.0, 14.0, 46.0
    x0, x1 = 0.0, 7.0
    sx = ->(kg) { v + (Math.log10(kg) - x0) / (x1 - x0) * (w - v - hm) }
    sy = ->(a) { o + (1 - a) * (h - o - u) }
    s = +""
    namn = { 0 => "1 kg", 1 => "10 kg", 2 => "100 kg", 3 => "1 ton", 4 => "10 ton", 5 => "100 ton", 6 => "1 000 ton", 7 => "10 000 ton" }
    (0...7).each { |e| (2..9).each { |k| x = sx.(k * 10**e).round(1); s << %(<line class="rutnat-fin" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>) } }
    (0..7).each do |e|
      x = sx.(10**e).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - u + 18}" text-anchor="middle">#{namn[e].gsub(" ", NBSP)}</text>)
    end
    (0..4).each do |i|
      y = sy.(i / 4.0).round(1)
      s << %(<line class="rutnat" x1="#{v}" y1="#{y}" x2="#{w - hm}" y2="#{y}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{i * 25}#{NBSP}%</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">förpackningar per år (varje steg är tio gånger mer)</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">andel producenter som sätter ut mindre</text>)
    args.each do |a|
      if a.start_with?("golv@")
        t = tariffer(site, [a.delete_prefix("golv@")]).first
        b = brytpunkt(t) or raise ArgumentError, "diagram: #{t["namn"]} has no minimum"
        andel = cdf.(b)
        s << %(<rect class="fore-yta fore-yta-golv" x="#{sx.(10**x0).round(1)}" y="#{o}" width="#{(sx.(b) - sx.(10**x0)).round(1)}" height="#{h - o - u}"/>)
        s << %(<circle class="punkt punkt-#{t["org"]}" cx="#{sx.(b).round(1)}" cy="#{sy.(andel).round(1)}" r="4"/>)
        # Left of the point and a little above: the curve is lower there, and
        # the band points' own labels sit to the right of theirs.
        s << %(<text class="etikett" x="#{(sx.(b) - 9).round(1)}" y="#{(sy.(andel) - 6).round(1)}" text-anchor="end">#{t["org"].upcase}:s golv, #{tal(b)}#{NBSP}kg: #{(andel * 100).round}#{NBSP}%</text>)
        next
      end
      var, etikett = a.split(":", 2)
      etikett = etikett.to_s.tr("_", " ")
      if var.include?("-")
        lo, hi = var.split("-").map(&:to_f)
        s << %(<rect class="fore-yta" x="#{sx.(lo).round(1)}" y="#{o}" width="#{(sx.(hi) - sx.(lo)).round(1)}" height="#{h - o - u}"/>)
        # Right of the band and low: the curve is high there, so the space
        # below it is clear.
        s << %(<text class="etikett" x="#{(sx.(hi) + 6).round(1)}" y="#{sy.(0.4).round(1)}">#{etikett}</text>)
      else
        x = sx.(var.to_f).round(1)
        s << %(<line class="kilopris" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>)
        # Left of the line and high: the curve is low there.
        s << %(<text class="etikett" x="#{(x - 6).round(1)}" y="#{sy.(0.9).round(1)}" text-anchor="end">#{etikett}</text>)
      end
    end
    pts = (0..280).map { |j| 10**(x0 + (x1 - x0) * j / 280.0) }.map { |kg| "#{sx.(kg).round(1)},#{sy.(cdf.(kg)).round(1)}" }
    s << %(<polyline class="kurva kurva-neutral" points="#{pts.join(" ")}"/>)
    kum = 0
    band.each do |b|
      kum += b["antal"]
      next unless b["hi"]
      a = kum / n
      s << %(<circle class="punkt punkt-lika" cx="#{sx.(b["hi"]).round(1)}" cy="#{sy.(a).round(1)}" r="4"/>)
      s << %(<text class="axel" x="#{(sx.(b["hi"]) + 8).round(1)}" y="#{(sy.(a) + 14).round(1)}">#{(a * 100).round}#{NBSP}%</text>)
    end
    median = Math.exp(mu)
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-storleksband-t">) +
      %(<title id="diagram-storleksband-t">Andel registrerade producenter som satte ut mindre än en viss mängd förpackningar #{d["ar"]}, enligt Naturvårdsverket, med en anpassad lognormalkurva. Medianen är omkring #{tal(median / 1000.0)} ton.</title>#{s}</svg>)
  end

  def bindning(site, args)
    ar = args.first.to_i
    start = Date.new(ar, 1, 1)
    slut = Date.new(ar, 12, 31)
    manad = 365.25 / 12
    npa = ->(d) { (Date.new(ar + 1, 12, 31) - d + 1) / manad }
    tmr = ->(d) { m = d >> 6; (Date.new(m.year, m.month, -1) - d + 1) / manad }
    w, h = 640.0, 280.0
    v, hm, o, u = 50.0, 60.0, 16.0, 40.0
    dagar = (slut - start).to_f
    sx = ->(d) { v + (d - start).to_f / dagar * (w - v - hm) }
    sy = ->(m) { o + (1 - m / 26.0) * (h - o - u) }
    s = +""
    (0..26).step(6) do |m|
      next if m > 24
      y = sy.(m).round(1)
      s << %(<line class="rutnat" x1="#{v}" y1="#{y}" x2="#{w - hm}" y2="#{y}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{m}</text>)
    end
    namn = %w[jan feb mar apr maj jun jul aug sep okt nov dec]
    (1..12).each do |m|
      d = Date.new(ar, m, 1)
      x = sx.(d).round(1)
      s << %(<line class="rutnat-fin" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{(sx.(d + 15)).round(1)}" y="#{(h - u + 16).round(1)}" text-anchor="middle">#{namn[m - 1]}</text>)
    end
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">månader till första möjliga utträde</text>)
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">dag då avtalet skrivs under, #{ar}</text>)
    { "npa" => npa, "tmr" => tmr }.each do |org, f|
      pts = (start..slut).map { |d| "#{sx.(d).round(1)},#{sy.(f.(d)).round(1)}" }
      s << %(<polyline class="kurva kurva-#{org}" points="#{pts.join(" ")}"/>)
    end
    s << %(<text class="etikett namn namn-npa" x="#{(w - hm + 6).round(1)}" y="#{(sy.(npa.(slut)) + 4).round(1)}">NPA</text>)
    s << %(<text class="etikett namn namn-tmr" x="#{(w - hm + 6).round(1)}" y="#{(sy.(tmr.(slut)) + 4).round(1)}">TMR</text>)
    s << %(<text class="axel" x="#{(sx.(start) + 6).round(1)}" y="#{(sy.(npa.(start)) - 6).round(1)}">24 månader</text>)
    s << %(<text class="axel" x="#{(sx.(start) + 6).round(1)}" y="#{(sy.(7) - 6).round(1)}">6–7 månader</text>)
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-bindning-t">) +
      %(<title id="diagram-bindning-t">Månader från underskrift till första möjliga utträde, efter dag för underskrift under #{ar}: NPA från 24 till 12, TMR mellan 6 och 7</title>#{s}</svg>)
  end

  def statsavgifter(site, _args)
    paneler = [
      ["Tillsynsavgiften", "kilo förpackningar per år", 10.0, 100_000.0, 500.0, [[1000.0, 0.0], [Float::INFINITY, 1250.0]], 1500.0, 500.0],
      ["Avgiften för producenter i retursystemen", "flaskor och burkar per år", 1000.0, 100_000_000.0, 10_000.0,
       [[100_000.0, 2000.0], [1_000_000.0, 10_000.0], [10_000_000.0, 30_000.0], [Float::INFINITY, 40_000.0]], 45_000.0, 10_000.0]
    ]
    w, h = 640.0, 270.0
    pb, gap = 240.0, 80.0
    o, u = 40.0, 48.0
    s = +""
    s << %(<rect class="fore-yta" x="60" y="6" width="24" height="12"/><line class="kilopris" x1="60" y1="6" x2="84" y2="6"/><text class="etikett" x="90" y="16">före 2022: samma för alla</text>)
    s << %(<line class="kurva kurva-neutral" x1="250" y1="12" x2="274" y2="12"/><text class="etikett" x="280" y="16">i dag: efter mängd, i klasser</text>)
    paneler.each_with_index do |(rubrik, xtitel, lo, hi, fore, steg, ymax, ystep), i|
      v = 60.0 + i * (pb + gap)
      sx = ->(x) { v + (Math.log10(x) - Math.log10(lo)) / (Math.log10(hi) - Math.log10(lo)) * pb }
      sy = ->(kr) { o + 14 + (1 - kr / ymax) * (h - o - 14 - u) }
      s << %(<text class="etikett rubrik" x="#{v}" y="#{o + 2}">#{rubrik}</text>)
      (0..(ymax / ystep).to_i).each do |k|
        y = sy.(k * ystep).round(1)
        s << %(<line class="rutnat" x1="#{v}" y1="#{y}" x2="#{v + pb}" y2="#{y}"/>)
        s << %(<text class="axel" x="#{v - 6}" y="#{(y + 4).round(1)}" text-anchor="end">#{tal(k * ystep)}</text>)
      end
      (Math.log10(lo).round..Math.log10(hi).round).each do |e|
        x = sx.(10.0**e).round(1)
        s << %(<line class="rutnat-fin" x1="#{x}" y1="#{sy.(ymax).round(1)}" x2="#{x}" y2="#{sy.(0).round(1)}"/>)
        next if (Math.log10(hi) - Math.log10(lo)) > 4 && (e - Math.log10(lo).round).odd?
        etikett = e >= 6 ? "#{tal(10.0**(e - 6))} milj." : tal(10.0**e)
        s << %(<text class="axel" x="#{x}" y="#{(sy.(0) + 15).round(1)}" text-anchor="middle">#{etikett}</text>)
      end
      s << %(<text class="axel-titel" x="#{(v + pb / 2).round(1)}" y="#{(h - 12).round(1)}" text-anchor="middle">#{xtitel} (logaritmisk)</text>)
      s << %(<rect class="fore-yta" x="#{v}" y="#{sy.(fore).round(1)}" width="#{pb}" height="#{(sy.(0) - sy.(fore)).round(1)}"/>)
      s << %(<line class="kilopris" x1="#{v}" y1="#{sy.(fore).round(1)}" x2="#{v + pb}" y2="#{sy.(fore).round(1)}"/>)
      pts = []
      fran = lo
      steg.each do |grans, kr|
        till = [grans, hi].min
        pts << "#{sx.(fran).round(1)},#{sy.(kr).round(1)}" << "#{sx.(till).round(1)},#{sy.(kr).round(1)}"
        mitt = Math.sqrt(fran * till)
        s << %(<text class="axel" x="#{sx.(mitt).round(1)}" y="#{(sy.(kr) - 6).round(1)}" text-anchor="middle">#{tal(kr)}</text>)
        fran = till
      end
      s << %(<polyline class="kurva kurva-neutral" points="#{pts.join(" ")}"/>)
      s << %(<text class="axel" x="#{(v + pb - 2).round(1)}" y="#{(sy.(fore) + 14).round(1)}" text-anchor="end">#{tal(fore)} för alla</text>)
    end
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-statsavgifter-t">) +
      %(<title id="diagram-statsavgifter-t">Statens årliga avgifter före och efter 2022: tillsynsavgiften från 500 kronor för alla till 0 eller 1 250 kronor vid 1 000 kilo, avgiften i retursystemen från 10 000 kronor för alla till 2 000–40 000 kronor i fyra klasser</title>#{s}</svg>)
  end

  # Today's annual payment for kilo fees k (kr) under price list t.
  def idag(t, k)
    fast = Array(t["fasta_avgifter"]).sum { |f| f["kr_per_ar"].to_f }
    m = t["minimiavgift"]
    golv = m ? m["kr"].to_f * (m["period"] == "kvartal" ? 4 : 1) : 0.0
    fast + [k, golv].max
  end

  # Optional fees (the Gröna Punkten licence) stay outside the kilo price:
  # a producer who has one today keeps paying it apart, so the comparison
  # carries it on both sides.
  def tillval(t) = Array(t["fasta_avgifter"]).select { |f| f["valfri"] }.sum { |f| f["kr_per_ar"].to_f }

  def andring(t, k, s) = (k * (1 + s) + tillval(t) - idag(t, k)) / idag(t, k)

  def andring_diagram(site, args)
    serier = args.map do |a|
      id, spann = a.split(":")
      lo, hi = spann.split("-").map(&:to_f)
      hi ||= lo # a single rise draws a curve with no band
      [tariffer(site, [id]).first, lo, hi]
    end
    w, h = 640.0, 380.0
    v, hm, o, u = 58.0, 150.0, 14.0, 46.0
    x0, x1 = 1.0, 7.0 # log10 kr: 10 to 10 000 000
    y0, y1 = -1.0, 0.15
    sx = ->(k) { v + (Math.log10(k) - x0) / (x1 - x0) * (w - v - hm) }
    sy = ->(a) { o + (y1 - a) / (y1 - y0) * (h - o - u) }
    pt = ->(k, a) { format("%.1f,%.1f", sx.(k), sy.(a)) }

    s = +""
    (x0.to_i...x1.to_i).each { |e| (2..9).each { |k| x = sx.(k * 10**e).round(1); s << %(<line class="rutnat-fin" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>) } }
    (x0.to_i..x1.to_i).each do |e|
      x = sx.(10**e).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - u + 18}" text-anchor="middle">#{tal(10**e)}</text>)
    end
    [-1.0, -0.75, -0.5, -0.25, 0.0].each do |a|
      y = sy.(a).round(1)
      s << %(<line class="#{a.zero? ? "nollinje" : "rutnat"}" x1="#{v}" y1="#{y}" x2="#{w - hm}" y2="#{y}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{a.zero? ? "0" : "−#{(-a * 100).round}"}#{NBSP}%</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">kiloavgifter i dag, kronor per år (varje steg är tio gånger mer)</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">ändring av vad producenten betalar</text>)

    ks = (0..300).map { |i| 10**(x0 + (x1 - x0) * i / 300.0) }
    serier.each do |t, lo, hi|
      org = t["org"]
      m = t["minimiavgift"]
      golv = m ? m["kr"].to_f * (m["period"] == "kvartal" ? 4 : 1) : nil
      xs = golv ? (ks + [golv * 0.9999, golv]).sort : ks
      upp = xs.map { |k| pt.(k, andring(t, k, hi)) }
      ned = xs.reverse.map { |k| pt.(k, andring(t, k, lo)) }
      s << %(<polygon class="band band-#{org}" points="#{(upp + ned).join(" ")}"/>)
      s << %(<polyline class="kurva kurva-#{org}" points="#{upp.join(" ")}"/>)
    end

    # Right of the chart, below the zero line where nothing else is: the change
    # for the largest producers.
    serier.each_with_index do |(t, lo, hi), i|
      org = t["org"]
      y = sy.(0) + 16 + i * 34
      pct = ->(x) { tal(x * 100, 2) }
      s << %(<text class="etikett namn namn-#{org}" x="#{w - hm + 8}" y="#{y.round(1)}">#{org.upcase}</text>)
      spann = lo == hi ? "+#{pct.(hi)}" : "+#{pct.(lo)} till +#{pct.(hi)}"
      s << %(<text class="etikett" x="#{w - hm + 8}" y="#{(y + 14).round(1)}">#{spann}#{NBSP}%</text>)
    end

    # Where each curve crosses zero, at the upper end of its range, labelled
    # above the line to the left of the point, where nothing runs; one row up
    # for each later crossing, so the labels do not run into each other.
    rad = 0
    serier.sort_by { |t, _, hi| (0..300).find { |i| andring(t, 10**(x0 + (x1 - x0) * i / 300.0), hi) >= 0 } || 301 }.each do |t, lo, hi|
      a, b = 10.0, 10**x1
      next if (andring(t, a, hi) <=> 0) == (andring(t, b, hi) <=> 0)
      60.times { mid = Math.sqrt(a * b); (andring(t, mid, hi) <=> 0) == (andring(t, a, hi) <=> 0) ? a = mid : b = mid }
      fran = a
      a, b = 10.0, 10**x1
      60.times { mid = Math.sqrt(a * b); (andring(t, mid, lo) <=> 0) == (andring(t, a, lo) <=> 0) ? a = mid : b = mid }
      till = a
      text = (till / fran - 1).abs < 0.02 ? tal(fran.round(-2)) : "#{tal(fran.round(-4))}–#{tal(till.round(-4))}"
      s << %(<circle class="punkt punkt-#{t["org"]}" cx="#{sx.(fran).round(1)}" cy="#{sy.(0).round(1)}" r="3.5"/>)
      s << %(<text class="etikett" x="#{(sx.(fran) - 8).round(1)}" y="#{(sy.(0) - 8 - 16 * rad).round(1)}" text-anchor="end">#{t["org"].upcase}: noll vid #{text}#{NBSP}kr</text>)
      rad += 1
    end

    namn = serier.map { |t, _, _| t["namn"] }.join(" och ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-andring-t">) +
      %(<title id="diagram-andring-t">Ändring av årsbeloppet med enbart kilopris, efter dagens kiloavgifter, #{namn}</title>#{s}</svg>)
  end

  # Arguments: the rises s per organisation as org:s, then the categories.
  # For each material and organisation, one bar per price in force since the
  # first list (an application's list is not one; a list that left the price
  # unchanged is skipped), each labelled with the rise from the one before,
  # then a bar for today's price raised by s, the proposal.
  def prishistorik(site, args)
    hojning = args.select { |a| a.include?(":") }.to_h { |a| o, x = a.split(":"); [o, x.to_f] }
    kategorier = site.data.dig("kategorier", "privat")
    valda = args.reject { |a| a.include?(":") }.map do |k|
      kategorier.find { |c| c["id"] == k } or raise ArgumentError, "diagram: no category #{k}"
    end
    alla = site.data["tariffer"].reject { |id, _| id.include?("ansokan") }.values
    listor = hojning.keys.to_h { |org| [org, alla.select { |t| t["org"] == org }.sort_by { |t| t["giltig_fran"].to_s }] }
    manad = %w[jan feb mar apr maj jun jul aug sep okt nov dec]
    # Rows per material and organisation: [label, price, class].
    tabell = valda.map do |k|
      [k, hojning.map do |org, hh|
        steg = []
        listor[org].each do |t|
          p = t.dig("per_kg", "privat", k["id"]).to_f
          next if steg.any? && steg.last[1] == p
          d = Date.parse(t["giltig_fran"].to_s)
          steg << ["#{manad[d.month - 1]} #{d.year}", p]
        end
        [org, steg, hh]
      end]
    end
    w = 640.0
    v, hm, o = 150.0, 120.0, 34.0
    stapel, rubrik, mellan = 12.0, 18.0, 14.0
    h = o + 24 + tabell.sum { |_, orgs| rubrik + mellan + orgs.sum { |_, steg, _| (steg.size + 1) * stapel + 8 } }
    xmax = (tabell.flat_map { |_, orgs| orgs.map { |_, steg, hh| steg.last[1] * (1 + hh) } }.max / 5.0).ceil * 5.0
    sx = ->(kr) { v + kr / xmax * (w - v - hm) }
    s = +""
    s << %(<rect class="stapel-idag" x="#{v}" y="8" width="12" height="10"/><text class="etikett" x="#{v + 17}" y="17">prislistor sedan 2024</text>)
    lx = v + 160
    hojning.each do |org, hh|
      s << %(<rect class="stapel-#{org}" x="#{lx}" y="8" width="12" height="10"/>)
      s << %(<text class="etikett" x="#{lx + 17}" y="17">#{org.upcase} förslaget, +#{tal(hh * 100, 2)}#{NBSP}%</text>)
      lx += 150
    end
    (0..(xmax / 5).to_i).each do |i|
      x = sx.(5.0 * i).round(1)
      s << %(<line class="rutnat" x1="#{x}" y1="#{o - 4}" x2="#{x}" y2="#{h - 22}"/>)
      s << %(<text class="axel" x="#{x}" y="#{h - 8}" text-anchor="middle">#{tal(5.0 * i)}</text>)
    end
    s << %(<text class="axel-titel" x="#{v - 8}" y="#{h - 8}" text-anchor="end">kronor per kilo</text>)
    y = o
    tabell.each do |k, orgs|
      s << %(<text class="etikett rubrik" x="#{v}" y="#{(y + 12).round(1)}">#{k["namn"]}</text>)
      y += rubrik
      orgs.each do |org, steg, hh|
        s << %(<text class="etikett namn namn-#{org}" x="#{v - 62}" y="#{(y + 10).round(1)}" text-anchor="end">#{org.upcase}</text>)
        rader = steg.each_with_index.map do |(etikett, p), i|
          upp = i.zero? ? nil : p / steg[i - 1][1] - 1
          [etikett, p, "stapel-idag", upp]
        end
        sist = steg.last[1]
        rader << ["förslaget", (sist * (1 + hh)).round(2), "stapel-#{org}", hh]
        rader.each do |etikett, p, klass, upp|
          s << %(<text class="axel" x="#{v - 6}" y="#{(y + 9).round(1)}" text-anchor="end">#{etikett}</text>)
          s << %(<rect class="#{klass}" x="#{v}" y="#{y + 1}" width="#{(sx.(p) - v).round(1)}" height="#{stapel - 2}"/>)
          andring = upp ? " (#{upp >= 0 ? "+" : "−"}#{tal(upp.abs * 100, upp.abs < 0.1 && klass != "stapel-idag" ? 2 : 0)}#{NBSP}%)" : ""
          s << %(<text class="axel" x="#{(sx.(p) + 6).round(1)}" y="#{(y + 9).round(1)}">#{tal(p, 2)}#{andring}</text>)
          y += stapel
        end
        y += 8
      end
      y += mellan
    end
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-prishistorik-t">) +
      %(<title id="diagram-prishistorik-t">Kilopriser i prislistorna sedan 2024 och med förslaget, för #{valda.map { |k| k["namn"] }.join(", ")}</title>#{s}</svg>)
  end

  def utfyllnad(site, ids)
    tariffer = tariffer(site, ids)
    tariffer.each { |t| brytpunkt(t) or raise ArgumentError, "diagram: #{t["namn"]} has no minimum" }
    golv = ->(t) { brytpunkt(t) * t.dig("per_kg", "privat", KATEGORI).to_f }
    w, h = 640.0, 340.0
    v, hm, o, u = 64.0, 24.0, 14.0, 46.0
    top = ((tariffer.map { |t| golv.(t) }.max / 1000.0).round(6).floor + 1) * 1000.0
    xmax = ymax = top
    sx = ->(kr) { v + kr / xmax * (w - v - hm) }
    sy = ->(kr) { o + (1 - kr / ymax) * (h - o - u) }
    pt = ->(x, y) { format("%.1f,%.1f", sx.(x), sy.(y)) }

    s = +""
    (0..(top / 1000).to_i).each do |i|
      kr = 1000.0 * i
      s << %(<line class="rutnat" x1="#{sx.(kr).round(1)}" y1="#{o}" x2="#{sx.(kr).round(1)}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{sx.(kr).round(1)}" y="#{h - u + 18}" text-anchor="middle">#{tal(kr)}</text>)
      s << %(<line class="rutnat" x1="#{v}" y1="#{sy.(kr).round(1)}" x2="#{w - hm}" y2="#{sy.(kr).round(1)}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(sy.(kr) + 4).round(1)}" text-anchor="end">#{tal(kr)}</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">kiloavgift, kronor per år</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">utfyllnad, kronor per år</text>)

    tariffer.each do |t|
      g = golv.(t)
      s << %(<polygon class="glapp glapp-#{t["org"]}" points="#{[pt.(0, g), pt.(g, 0), pt.(0, 0)].join(" ")}"/>)
    end
    tariffer.each do |t|
      org = t["org"]
      g = golv.(t)
      s << %(<polyline class="kurva kurva-#{org}" points="#{[pt.(0, g), pt.(g, 0), pt.(xmax, 0)].join(" ")}"/>)
      s << %(<circle class="punkt punkt-#{org}" cx="#{sx.(g).round(1)}" cy="#{sy.(0).round(1)}" r="3.5"/>)
      # The volume too, so the point can be found on the size curve.
      s << %(<text class="etikett" x="#{(sx.(g) + 6).round(1)}" y="#{(sy.(0) - 8).round(1)}">#{tal(brytpunkt(t))}#{NBSP}kg</text>)
      # Above where the line starts: the axis has headroom over the highest floor.
      s << %(<text class="etikett namn namn-#{org}" x="#{(sx.(0) + 8).round(1)}" y="#{(sy.(g) - 8).round(1)}">#{org.upcase}, golv #{tal(g)}#{NBSP}kr om året</text>)
    end

    namn = tariffer.map { |t| t["namn"] }.join(" och ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-utfyllnad-t">) +
      %(<title id="diagram-utfyllnad-t">Utfyllnad upp till den lägsta debiteringen mot kiloavgiften, kronor per år, #{namn}</title>#{s}</svg>)
  end

  def kr_per_ar(site, ids)
    tariffer = tariffer(site, ids)
    w, h = 640.0, 380.0
    v, hm, o, u = 64.0, 118.0, 14.0, 46.0
    xmax = 1000.0
    ymax = (tariffer.map { |t| arskostnad(t, xmax) }.max / 2000.0).ceil * 2000.0
    sx = ->(kg) { v + kg / xmax * (w - v - hm) }
    sy = ->(kr) { o + (1 - kr / ymax) * (h - o - u) }
    pt = ->(kg, kr) { format("%.1f,%.1f", sx.(kg), sy.(kr)) }

    s = +""
    (0..5).each do |i|
      kg = xmax * i / 5
      s << %(<line class="rutnat" x1="#{sx.(kg).round(1)}" y1="#{o}" x2="#{sx.(kg).round(1)}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{sx.(kg).round(1)}" y="#{h - u + 18}" text-anchor="middle">#{tal(kg)}</text>)
    end
    (0..(ymax / 2000).to_i).each do |i|
      kr = 2000.0 * i
      s << %(<line class="rutnat" x1="#{v}" y1="#{sy.(kr).round(1)}" x2="#{w - hm}" y2="#{sy.(kr).round(1)}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(sy.(kr) + 4).round(1)}" text-anchor="end">#{tal(kr)}</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">kilo förpackningar per år</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">kronor per år</text>)

    xs = (0..200).map { |i| xmax * i / 200 }
    # The gap first, so the lines are drawn over it.
    tariffer.each do |t|
      p = t.dig("per_kg", "privat", KATEGORI).to_f
      b = brytpunkt(t)
      ks = (xs + [b, b && b * 0.999].compact).select { |kg| kg <= xmax }.sort
      upp = ks.map { |kg| pt.(kg, arskostnad(t, kg)) }
      ned = ks.reverse.map { |kg| pt.(kg, p * kg) }
      s << %(<polygon class="glapp glapp-#{t["org"]}" points="#{(upp + ned).join(" ")}"/>)
    end
    priser = tariffer.map { |t| t.dig("per_kg", "privat", KATEGORI).to_f }
    priser.each { |p| s << %(<line class="kilopris" x1="#{sx.(0)}" y1="#{sy.(0)}" x2="#{sx.(xmax).round(1)}" y2="#{sy.(p * xmax).round(1)}"/>) }
    # Named under the lines in the open space at their middle, clear of the curves.
    mitt = xmax * 0.55
    s << %(<text class="etikett kilopris-text" x="#{sx.(mitt).round(1)}" y="#{(sy.(priser.min * mitt) + 22).round(1)}">Bara kilopriset</text>)
    tariffer.each do |t|
      org = t["org"]
      b = brytpunkt(t)
      ks = (xs + [b, b && b * 0.999].compact).select { |kg| kg <= xmax }.sort
      s << %(<polyline class="kurva kurva-#{org}" points="#{ks.map { |kg| pt.(kg, arskostnad(t, kg)) }.join(" ")}"/>)
      s << %(<text class="etikett namn namn-#{org}" x="#{w - hm + 6}" y="#{(sy.(arskostnad(t, xmax)) + 4).round(1)}">#{org.upcase}</text>)
      next unless b && b <= xmax
      kr = arskostnad(t, b)
      s << %(<circle class="punkt punkt-#{org}" cx="#{sx.(b).round(1)}" cy="#{sy.(kr).round(1)}" r="3.5"/>)
      # Above the point, unless the kilo-price line runs through it there.
      nara = (t.dig("per_kg", "privat", KATEGORI).to_f * b - kr).abs < 0.1 * kr
      s << %(<text class="etikett" x="#{(sx.(b) + (nara ? 8 : 0)).round(1)}" y="#{(sy.(kr) + (nara ? 20 : -9)).round(1)}" text-anchor="#{nara ? "start" : "middle"}">#{tal(b)}#{NBSP}kg</text>)
    end
    if (kg = korsning(tariffer, 1.0, xmax))
      kr = arskostnad(tariffer[0], kg)
      s << %(<circle class="punkt punkt-lika" cx="#{sx.(kg).round(1)}" cy="#{sy.(kr).round(1)}" r="3.5"/>)
      s << %(<text class="etikett" x="#{(sx.(kg) + 7).round(1)}" y="#{(sy.(kr) + 18).round(1)}">lika dyrt vid #{tal(kg)}#{NBSP}kg</text>)
    end

    namn = tariffer.map { |t| t["namn"] }.join(" och ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-kr-per-ar-t">) +
      %(<title id="diagram-kr-per-ar-t">Kronor per år för papper upp till 1 000 kilo, #{namn}, mot kilopriset ensamt</title>#{s}</svg>)
  end

  def kr_per_kilo(site, ids)
    tariffer = tariffer(site, ids)
    w, h = 640.0, 380.0
    v, hm, o, u = 58.0, 118.0, 14.0, 46.0 # margins: left, right, top, bottom
    x0, x1 = 0.0, 5.0 # log10 kg: 1 to 100 000
    y0, y1 = 0.0, 4.0 # log10 kr/kg: 1 to 10 000
    sx = ->(kg) { v + (Math.log10(kg) - x0) / (x1 - x0) * (w - v - hm) }
    sy = ->(kr) { o + (y1 - Math.log10(kr)) / (y1 - y0) * (h - o - u) }
    pt = ->(kg, kr) { format("%.1f,%.1f", sx.(kg), sy.(kr)) }

    s = +""
    # Grid and axes. Minor lines at 2–9 make the log scale visible.
    (0...5).each { |e| (2..9).each { |k| x = sx.(k * 10**e).round(1); s << %(<line class="rutnat-fin" x1="#{x}" y1="#{o}" x2="#{x}" y2="#{h - u}"/>) } }
    (0...4).each { |e| (2..9).each { |k| y = sy.(k * 10**e).round(1); s << %(<line class="rutnat-fin" x1="#{v}" y1="#{y}" x2="#{w - hm}" y2="#{y}"/>) } }
    (0..5).each do |e|
      x = sx.(10**e)
      s << %(<line class="rutnat" x1="#{x.round(1)}" y1="#{o}" x2="#{x.round(1)}" y2="#{h - u}"/>)
      s << %(<text class="axel" x="#{x.round(1)}" y="#{h - u + 18}" text-anchor="middle">#{tal(10**e)}</text>)
    end
    (0..4).each do |e|
      y = sy.(10**e)
      s << %(<line class="rutnat" x1="#{v}" y1="#{y.round(1)}" x2="#{w - hm}" y2="#{y.round(1)}"/>)
      s << %(<text class="axel" x="#{v - 8}" y="#{(y + 4).round(1)}" text-anchor="end">#{tal(10**e)}</text>)
    end
    s << %(<text class="axel-titel" x="#{((v + w - hm) / 2).round(1)}" y="#{h - 6}" text-anchor="middle">kilo förpackningar per år (varje steg är tio gånger mer)</text>)
    s << %(<text class="axel-titel" x="14" y="#{((o + h - u) / 2).round(1)}" text-anchor="middle" transform="rotate(-90 14 #{((o + h - u) / 2).round(1)})">kronor per kilo (tio gånger per steg)</text>)

    # The kilo prices on their own: what a fee that followed the volume would cost.
    priser = tariffer.map { |t| t.dig("per_kg", "privat", KATEGORI).to_f }
    priser.each do |p|
      s << %(<line class="kilopris" x1="#{v}" y1="#{sy.(p).round(1)}" x2="#{w - hm}" y2="#{sy.(p).round(1)}"/>)
    end
    s << %(<text class="etikett kilopris-text" x="#{w - hm + 6}" y="#{(sy.(priser.max) - 2).round(1)}">Bara kilopriset</text>)
    s << %(<text class="etikett kilopris-text" x="#{w - hm + 6}" y="#{(sy.(priser.max) + 11).round(1)}">#{tal(priser.min, 2)}–#{tal(priser.max, 2)}#{NBSP}kr</text>)

    # One curve per organisation, sampled on the log scale plus its kink.
    tariffer.each do |t|
      org = t["org"]
      xs = (0..250).map { |i| 10**(x0 + (x1 - x0) * i / 250.0) }
      b = brytpunkt(t)
      xs = (xs + [b, b * 0.999, b * 1.001].compact).select { |kg| kg >= 1 && kg <= 10**x1 }.sort if b
      punkter = xs.map { |kg| pt.(kg, arskostnad(t, kg) / kg) }.join(" ")
      s << %(<polyline class="kurva kurva-#{org}" points="#{punkter}"/>)
      if b
        kr = arskostnad(t, b) / b
        s << %(<circle class="punkt punkt-#{org}" cx="#{sx.(b).round(1)}" cy="#{sy.(kr).round(1)}" r="3.5"/>)
        # Below the point, which is clear of both curves: to the right where
        # the curve meets the flat kilo price, to the left where it bends.
        platt = kr < t.dig("per_kg", "privat", KATEGORI).to_f * 1.1
        s << %(<text class="etikett" x="#{(sx.(b) + (platt ? 7 : -7)).round(1)}" y="#{(sy.(kr) + 18).round(1)}" text-anchor="#{platt ? "start" : "end"}">#{tal(b)}#{NBSP}kg</text>)
      end
    end
    # Curve names at 3 kg, where the curves are apart from the kilo price:
    # the upper curve's name above and to the right of it, the lower's below
    # and to the left, both on the side the falling lines leave clear.
    vid = 3.0
    etiketter = tariffer.map { |t| [t["org"], sy.(arskostnad(t, vid) / vid)] }.sort_by { |_, y| y }
    etiketter.each_with_index do |(org, y), i|
      over = i.zero?
      s << %(<text class="etikett namn namn-#{org}" x="#{(sx.(vid) + (over ? 4 : -4)).round(1)}" y="#{(over ? y - 8 : y + 19).round(1)}" text-anchor="#{over ? "start" : "end"}">#{org.upcase}</text>)
    end

    # Where the two organisations cost the same, if they cross on the chart.
    if (kg = korsning(tariffer, 1.0, 10**x1))
      kr = arskostnad(tariffer[0], kg) / kg
      s << %(<circle class="punkt punkt-lika" cx="#{sx.(kg).round(1)}" cy="#{sy.(kr).round(1)}" r="3.5"/>)
      s << %(<text class="etikett" x="#{(sx.(kg) - 7).round(1)}" y="#{(sy.(kr) + 18).round(1)}" text-anchor="end">lika dyrt vid #{tal(kg)}#{NBSP}kg</text>)
    end

    namn = tariffer.map { |t| t["namn"] }.join(" och ")
    %(<svg class="diagram-svg" viewBox="0 0 #{w.to_i} #{h.to_i}" role="img" aria-labelledby="diagram-kr-per-kilo-t">) +
      %(<title id="diagram-kr-per-kilo-t">Kronor per kilo papper vid olika årsmängder, #{namn}</title>#{s}</svg>)
  end
end

class DiagramTag < Liquid::Tag
  def initialize(name, markup, tokens)
    super
    @typ, *@ids = markup.split
  end

  def render(context)
    site = context.registers[:site]
    case @typ
    when "kr_per_kilo" then Diagram.kr_per_kilo(site, @ids)
    when "kr_per_ar" then Diagram.kr_per_ar(site, @ids)
    when "andel" then Diagram.andel_diagram(site, @ids)
    when "andring" then Diagram.andring_diagram(site, @ids)
    when "prishistorik" then Diagram.prishistorik(site, @ids)
    when "kvartal" then Diagram.kvartal_diagram(site, @ids)
    when "sammanslagning" then Diagram.sammanslagning(site, @ids)
    when "staplar" then Diagram.staplar(site, @ids)
    when "kartong" then Diagram.kartong(site, @ids)
    when "utfyllnad" then Diagram.utfyllnad(site, @ids)
    when "storleksband" then Diagram.storleksband(site, @ids)
    when "bindning" then Diagram.bindning(site, @ids)
    when "statsavgifter" then Diagram.statsavgifter(site, @ids)
    else raise ArgumentError, "diagram: unknown type #{@typ}"
    end
  end
end

Liquid::Template.register_tag("diagram", DiagramTag)
