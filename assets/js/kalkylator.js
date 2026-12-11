// The calculator's engine: plain functions, no framework, no DOM. The same
// file runs in the browser (as window.Kalkylator) and under node for the
// tests in test/kalkylator.test.js.
//
// Money is computed in öre (integers) and shown in kronor; amounts exclude
// moms. Volumes are kilograms per year. Dates are ISO strings (YYYY-MM-DD)
// handled in UTC, so a time zone never moves a day.
//
// A tariff (one file in _data/tariffer/, schema in README) has:
//   org, namn, giltig_fran, giltig_till (absent = until further notice),
//   source_id, per_kg {privat: {kategori: kr}, ej_privat: {...}},
//   fasta_avgifter [{id, namn, kr_per_ar, valfri}],
//   minimiavgift {kr, period: "ar" | "kvartal"} (optional),
//   adminavgifter [] (charges that depend on conduct, listed not computed),
//   bindning {regel, uppsagningstid_manader, utdrag}.

(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.Kalkylator = factory();
}(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  // ------------------------------------------------------------- dates

  function parse(iso) {
    var p = String(iso).split("-").map(Number);
    return Date.UTC(p[0], p[1] - 1, p[2]);
  }
  function iso(t) {
    return new Date(t).toISOString().slice(0, 10);
  }
  var DAY = 86400000;
  function endOfMonth(y, m) { // m: 0-11, may overflow
    return Date.UTC(y, m + 1, 0);
  }

  // ---------------------------------------------------- picking a tariff

  // The tariff of `org` in force on `datum`, or null when none covers it.
  function valjTariff(tariffer, org, datum) {
    var t = parse(datum);
    var hits = tariffer.filter(function (x) {
      return x.org === org && parse(x.giltig_fran) <= t &&
        (!x.giltig_till || t <= parse(x.giltig_till));
    });
    hits.sort(function (a, b) { return parse(b.giltig_fran) - parse(a.giltig_fran); });
    return hits[0] || null;
  }

  // ------------------------------------------------------- annual cost

  // Per-kilo fees for a year's volumes: {privat: {kat: kg}, ej_privat: {...}}.
  // `paslag` (e.g. 0.01) raises every rate, for the per-kilo-only comparison.
  function perKiloOre(tariff, volymer, paslag) {
    var rader = [];
    var f = 1 + (paslag || 0);
    ["privat", "ej_privat"].forEach(function (bruk) {
      var v = (volymer && volymer[bruk]) || {};
      Object.keys(v).forEach(function (kat) {
        var kg = Number(v[kat]) || 0;
        if (kg <= 0) return;
        var kr = tariff.per_kg[bruk] && tariff.per_kg[bruk][kat];
        if (typeof kr !== "number") {
          if (tariff.saknas && (tariff.saknas[bruk] || []).indexOf(kat) >= 0) {
            throw new Error("Prislistan " + tariff.namn + " har inget pris för den kategorin (" +
              (bruk === "privat" ? "privat bruk" : "annat än privat bruk") + "). Välj en annan prislista under Prislistor och Gröna Punkten.");
          }
          throw new Error(tariff.org + ": ingen avgift för " + bruk + "/" + kat);
        }
        rader.push({ bruk: bruk, kategori: kat, kg: kg, kr_kg: kr * f,
          ore: Math.round(kr * f * kg * 100) });
      });
    });
    return rader;
  }

  function sum(rader) {
    return rader.reduce(function (s, r) { return s + r.ore; }, 0);
  }

  function kgTotal(volymer) {
    var n = 0;
    ["privat", "ej_privat"].forEach(function (b) {
      var v = (volymer && volymer[b]) || {};
      Object.keys(v).forEach(function (k) { n += Number(v[k]) || 0; });
    });
    return n;
  }

  // Fixed fees in force, honouring optional ones switched off in `val`
  // (e.g. {licens_grona_punkten: false}).
  function fasta(tariff, val) {
    return (tariff.fasta_avgifter || []).filter(function (a) {
      return !(a.valfri && val && val[a.id] === false);
    }).map(function (a) {
      return { id: a.id, namn: a.namn, valfri: !!a.valfri, ore: Math.round(a.kr_per_ar * 100) };
    });
  }

  // Under per-kilo-only pricing an optional fee is not folded into the kilo
  // rate: a producer who chooses it (the Gröna Punkten licence) pays it apart.
  function valdaTillval(tariff, val) {
    return fasta(tariff, val).filter(function (a) { return a.valfri && val && val[a.id] === true; });
  }

  // Top-up to a minimum on the per-kilo fees for one charging period.
  // Assumption, stated on the page: the minimum applies to a period with no
  // volume too.
  function paslagTillMinimum(perKgOre, min) {
    var minOre = Math.round(min.kr * 100);
    return perKgOre < minOre ? minOre - perKgOre : 0;
  }

  // A year's cost at `tariff`'s prices, volumes spread evenly over the year.
  // opts: {val: {...optional fees}, paslag: number, endastPerKilo: bool}
  function arskostnad(tariff, volymer, opts) {
    opts = opts || {};
    var kg = perKiloOre(tariff, volymer, opts.paslag);
    var perKg = sum(kg);
    var fast = opts.endastPerKilo ? valdaTillval(tariff, opts.val) : fasta(tariff, opts.val);
    var min = 0;
    var m = tariff.minimiavgift;
    if (m && !opts.endastPerKilo) {
      if (m.period === "kvartal") {
        // Each quarter carries a quarter of the year's per-kilo fees; round
        // once, at the end, so four floors sum to exactly four floors.
        var minOre = Math.round(m.kr * 100);
        min = Math.round(4 * Math.max(0, minOre - perKg / 4));
      } else {
        min = paslagTillMinimum(perKg, m);
      }
    }
    var total = perKg + sum(fast) + min;
    return { perKilo: kg, perKiloOre: perKg, fasta: fast, minimiOre: min, totalOre: total };
  }

  // A statutory fee paid to the authority, not to the organisation:
  // {grans_kg, kr_per_ar}. Charged when the year's volume exceeds the limit.
  function statligAvgiftOre(statlig, volymer) {
    if (!statlig) return 0;
    return kgTotal(volymer) > statlig.grans_kg ? Math.round(statlig.kr_per_ar * 100) : 0;
  }

  // ---------------------------------------------------------- binding

  // When an agreement signed on `start` can end at the earliest, if notice is
  // given on the first day it may be.
  //   kalenderaret_efter: runs to the end of the calendar year after the year
  //     of signing; notice before then ends it at that date.
  //   tillsvidare: notice may be given at once; it runs for
  //     uppsagningstid_manader whole calendar months after the month in which
  //     notice is given.
  function bindning(tariff, start) {
    var b = tariff.bindning;
    var s = new Date(parse(start));
    var y = s.getUTCFullYear(), m = s.getUTCMonth();
    var slut;
    if (b.regel === "kalenderaret_efter") {
      slut = Date.UTC(y + 1, 11, 31);
    } else if (b.regel === "tillsvidare") {
      slut = endOfMonth(y, m + b.uppsagningstid_manader);
    } else {
      throw new Error("okänd bindningsregel: " + b.regel);
    }
    return { start: start, bundenTill: iso(slut), utdrag: b.utdrag };
  }

  // ------------------------------------------------------ lifetime cost

  // Cost from `start` to the earliest exit, at the selected tariff's prices
  // for every year (stated on the page). Fixed fees are charged for every
  // calendar year touched, in full (assumption: no pro rata in the year of
  // joining). Per-kilo fees follow the days in each period: the year's volume
  // is spread evenly, and each year's row says how many kilos that is (kg). A minimum applies
  // per calendar year or quarter touched. With a quarterly minimum each year
  // also lists its quarters (kvartal), so the page can show where it applies.
  function livstid(tariff, volymer, start, opts) {
    opts = opts || {};
    var b = bindning(tariff, start);
    var t0 = parse(start), t1 = parse(b.bundenTill);
    var perArOre = sum(perKiloOre(tariff, volymer, opts.paslag));
    var kgAr = kgTotal(volymer);
    var fastOre = sum(opts.endastPerKilo ? valdaTillval(tariff, opts.val) : fasta(tariff, opts.val));
    var m = opts.endastPerKilo ? null : tariff.minimiavgift;
    var ar = [];
    var y0 = new Date(t0).getUTCFullYear(), y1 = new Date(t1).getUTCFullYear();
    for (var y = y0; y <= y1; y++) {
      var a = Math.max(t0, Date.UTC(y, 0, 1));
      var e = Math.min(t1, Date.UTC(y, 11, 31));
      var arsdagar = (Date.UTC(y + 1, 0, 1) - Date.UTC(y, 0, 1)) / DAY;
      var perKg = 0, min = 0, kvartal = null;
      if (m && m.period === "kvartal") {
        kvartal = [];
        for (var q = 0; q < 4; q++) {
          var qa = Math.max(a, Date.UTC(y, q * 3, 1));
          var qe = Math.min(e, endOfMonth(y, q * 3 + 2));
          if (qa > qe) continue;
          var qd = (qe - qa) / DAY + 1;
          var p = Math.round(perArOre * qd / arsdagar);
          var qm = paslagTillMinimum(p, m);
          perKg += p;
          min += qm;
          kvartal.push({ kvartal: q + 1, fran: iso(qa), till: iso(qe), dagar: qd, kg: kgAr * qd / arsdagar,
            perKiloOre: p, minimiOre: qm, totalOre: p + qm });
        }
      } else {
        perKg = Math.round(perArOre * ((e - a) / DAY + 1) / arsdagar);
        if (m) min = paslagTillMinimum(perKg, m);
      }
      var dagar = (e - a) / DAY + 1;
      ar.push({ ar: y, fran: iso(a), till: iso(e), dagar: dagar, kg: kgAr * dagar / arsdagar,
        perKiloOre: perKg, fastaOre: fastOre,
        minimiOre: min, totalOre: perKg + fastOre + min, kvartal: kvartal });
    }
    return { fran: start, till: b.bundenTill, ar: ar,
      totalOre: ar.reduce(function (s, x) { return s + x.totalOre; }, 0) };
  }

  // ---------------------------------------------------------- output

  // "1 234,50 kr", with non-breaking spaces, from öre.
  function kr(ore) {
    var neg = ore < 0;
    var n = Math.abs(Math.round(ore));
    var heltal = String(Math.floor(n / 100)).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
    var dec = String(n % 100).padStart(2, "0");
    return (neg ? "−" : "") + heltal + "," + dec + " kr";
  }

  // "1 250 kg"
  function kg(n) {
    return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, " ") + " kg";
  }

  return {
    valjTariff: valjTariff,
    arskostnad: arskostnad,
    statligAvgiftOre: statligAvgiftOre,
    bindning: bindning,
    livstid: livstid,
    kgTotal: kgTotal,
    kr: kr,
    kg: kg
  };
}));
