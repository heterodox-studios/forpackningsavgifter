// The /kalkylator/ page: reads the form, runs assets/js/kalkylator.js and
// writes the result. Runs entirely in the browser; nothing is sent anywhere.

(function () {
  "use strict";
  var K = window.Kalkylator;
  var el = document.getElementById("kalkylator-data");
  var form = document.getElementById("kalkylator");
  if (!K || !el || !form) return;

  var data = JSON.parse(el.textContent);
  var tariffer = Object.keys(data.tariffer).map(function (k) { return data.tariffer[k]; });
  // The licence for Gröna Punkten is treated as optional under every price
  // list. Where a list has one årsavgift of 2 500 kr with the licence inside
  // it (NPA 2024 and 2025), it is split here into 2 000 kr and an optional
  // licence of 500 kr, as in the lists from 2026. An assumption, stated under
  // Antaganden.
  var LICENS_KR = 500;
  tariffer.forEach(function (t) {
    if (t.org !== "npa") return;
    var f = t.fasta_avgifter || [];
    if (f.some(function (x) { return x.id === "licens_grona_punkten"; })) return;
    var ars = f.filter(function (x) { return x.id === "arsavgift"; })[0];
    if (!ars || ars.kr_per_ar <= LICENS_KR) return;
    t.fasta_avgifter = f.map(function (x) {
      return x === ars ? { id: x.id, namn: "Årsavgift, utan licens för Gröna Punkten", kr_per_ar: x.kr_per_ar - LICENS_KR, valfri: false, utdrag: x.utdrag } : x;
    }).concat([{ id: "licens_grona_punkten", namn: "Licens för Gröna Punkten, ingår i årsavgiften", kr_per_ar: LICENS_KR, valfri: true, utdrag: ars.utdrag }]);
  });
  var ORG = [
    { id: "npa", namn: "NPA", full: "Näringslivets Producentansvar i Sverige AB" },
    { id: "tmr", namn: "TMR", full: "TMResponsibility AB" }
  ];

  function esc(s) {
    return String(s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c];
    });
  }
  function idag() {
    var d = new Date();
    var p = function (n) { return (n < 10 ? "0" : "") + n; };
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
  }
  function datum(iso) {
    var m = ["januari", "februari", "mars", "april", "maj", "juni", "juli", "augusti",
      "september", "oktober", "november", "december"];
    var p = iso.split("-");
    return Number(p[2]) + " " + m[Number(p[1]) - 1] + " " + p[0];
  }
  function lank(ref, text) {
    var p = String(ref).split("#");
    return "<a href=\"" + esc(data.bas + p[0] + "/" + (p[1] ? "#" + p[1] : "")) + "\">" + esc(text) + "</a>";
  }
  function kalla(id) {
    return lank(id, data.kallor[id] || id);
  }
  function kronor(x) {
    return (x >= 100 ? String(Math.round(x)).replace(/\B(?=(\d{3})+(?!\d))/g, "\u00a0") : x.toFixed(2).replace(".", ",")) + "\u00a0kr";
  }
  function ganger(g) {
    if (g < 1.95) return Math.round((g - 1) * 100) + "\u00a0procent mer än";
    return (g < 10 ? String(Math.round(g * 10) / 10).replace(".", ",") : String(Math.round(g))) + " gånger";
  }
  function kort(iso) {
    var m = ["jan", "feb", "mar", "apr", "maj", "jun", "jul", "aug", "sep", "okt", "nov", "dec"];
    var p = iso.split("-");
    return Number(p[2]) + "\u00a0" + m[Number(p[1]) - 1] + "\u00a0" + p[0];
  }
  function kgText(n) {
    return n >= 10 ? K.kg(n) : String(Math.round(n * 10) / 10).replace(".", ",") + " kg";
  }

  // Whole kronor, rounded, not cut off.
  function krHel(ore) { return K.kr(Math.round(ore / 100) * 100).replace(/,\d\d(?=\s*kr)/, ""); }

  function abbr(o) {
    return "<abbr title=\"" + esc(o.full) + "\">" + o.namn + "</abbr>";
  }

  // ------------------------------------------------------------ inputs

  var start = document.getElementById("start");
  start.value = idag();

  ORG.forEach(function (o) {
    var sel = document.getElementById("pris-" + o.id);
    var egna = tariffer.filter(function (t) { return t.org === o.id; })
      .sort(function (a, b) { return a.giltig_fran < b.giltig_fran ? -1 : 1; });
    var nu = K.valjTariff(tariffer, o.id, idag()) || egna[egna.length - 1];
    egna.forEach(function (t) {
      var opt = document.createElement("option");
      opt.value = t.namn;
      opt.textContent = t.namn;
      if (t === nu) opt.selected = true;
      sel.appendChild(opt);
    });
  });

  function volymer() {
    var v = { privat: {}, ej_privat: {} };
    Array.prototype.forEach.call(form.querySelectorAll("input[type=number]"), function (i) {
      var n = parseFloat(String(i.value).replace(",", "."));
      if (n > 0) {
        var p = i.name.split(".");
        v[p[0]][p[1]] = n;
      }
    });
    return v;
  }

  function vald(org) {
    var namn = document.getElementById("pris-" + org).value;
    return tariffer.filter(function (t) { return t.org === org && t.namn === namn; })[0];
  }

  // --------------------------------------------------------- pie chart

  // Inline SVG, unlabelled: the table beside it is its key, with the
  // amounts and shares in text, so colour is never the only cue.
  function paj(rader) {
    var tot = rader.reduce(function (s, r) { return s + r.ore; }, 0);
    if (tot <= 0) return "";
    var a0 = -Math.PI / 2, delar = [];
    rader.forEach(function (r, i) {
      if (r.ore <= 0) return;
      var andel = r.ore / tot;
      var a1 = a0 + andel * 2 * Math.PI;
      var klass = "slag-" + r.slag;
      if (andel >= 0.9999) {
        delar.push("<circle class=\"" + klass + "\" r=\"1\"/>");
      } else {
        var stor = andel > 0.5 ? 1 : 0;
        delar.push("<path class=\"" + klass + "\" d=\"M0 0 L" + Math.cos(a0).toFixed(4) + " " +
          Math.sin(a0).toFixed(4) + " A1 1 0 " + stor + " 1 " + Math.cos(a1).toFixed(4) + " " +
          Math.sin(a1).toFixed(4) + " Z\"/>");
      }
      a0 = a1;
    });
    return "<svg class=\"paj\" viewBox=\"-1.05 -1.05 2.1 2.1\" aria-hidden=\"true\">" + delar.join("") + "</svg>";
  }

  // --------------  // ------------------------------------------------------------ result

  function rader(r) {
    // Each kind of fee keeps one colour everywhere: pie, bars and legend.
    var ut = [{ namn: "Kiloavgift", kort: "Kiloavgift", slag: "kilo", ore: r.perKiloOre }];
    // The top-up belongs with the kilo fee it fills up, so it comes next.
    if (r.minimiOre > 0) ut.push({ namn: "Utfyllnad upp till lägsta debitering", kort: "Utfyllnad", slag: "utfyllnad", ore: r.minimiOre });
    r.fasta.forEach(function (f) {
      var ars = f.id === "arsavgift";
      ut.push({ namn: ars ? "Årsavgift" : (f.id === "licens_grona_punkten" ? "Licens för Gröna Punkten" : f.namn),
        kort: ars ? "Årsavgift" : "Licens", slag: ars ? "arsavgift" : "licens", ore: f.ore });
    });
    return ut;
  }

  // The table is the pie's key: each row carries its slice's colour.
  function procent(del, hel) {
    if (hel <= 0) return "–";
    return (100 * del / hel).toFixed(2).replace(".", ",") + "\u00a0%";
  }
  // Two decimals, so a small difference never reads as zero.
  function andel(del, hel) {
    return (100 * del / hel).toFixed(2).replace(".", ",") + "\u00a0%";
  }
  // Links a fee's name to its explanation on Avgifterna.
  var ORD = { kilo: "per-kilo", arsavgift: "arsavgift", utfyllnad: "lagsta", licens: "grona-punkten" };
  function ord(text, avsnitt) {
    return "<a class=\"ord\" href=\"" + esc(data.avgifterna) + "#" + avsnitt + "\">" + esc(text) + "</a>";
  }
  function tabell(ut, total) {
    return "<table class=\"uppdelning\"><thead><tr><th></th><th class=\"num\">Per år</th><th class=\"num\">Andel</th></tr></thead><tbody>" +
      ut.map(function (x) {
        return "<tr><td><i class=\"nyckel slag-" + x.slag + "\" aria-hidden=\"true\"></i>" + (ORD[x.slag] ? ord(x.namn, ORD[x.slag]) : esc(x.namn)) + "</td><td class=\"num\">" +
          K.kr(x.ore) + "</td><td class=\"num\">" + procent(x.ore, total) + "</td></tr>";
      }).join("") + "</tbody><tfoot><tr><th scope=\"row\">Summa</th><td class=\"num\"><strong>" +
      K.kr(total) + "</strong></td><td class=\"num\">100,00\u00a0%</td></tr></tfoot></table>";
  }

  function materialTabell(r, oppen) {
    if (!r.perKilo.length) return "";
    return "<details" + (oppen ? " open" : "") + "><summary>Kiloavgift, material för material</summary><table><thead><tr><th>Material</th>" +
      "<th class=\"num\">kg</th><th class=\"num\">kr/kg</th><th class=\"num\">Belopp</th></tr></thead><tbody>" +
      r.perKilo.map(function (p) {
        var kat = data.kategorier[p.bruk].filter(function (k) { return k.id === p.kategori; })[0];
        return "<tr><td>" + esc(kat ? kat.namn : p.kategori) + (p.bruk === "ej_privat" ? " <span class=\"muted\">(ej privat)</span>" : "") +
          "</td><td class=\"num\">" + K.kg(p.kg) + "</td><td class=\"num\">" +
          String(p.kr_kg.toFixed(2)).replace(".", ",") + "</td><td class=\"num\">" + K.kr(p.ore) + "</td></tr>";
      }).join("") + "</tbody></table></details>";
  }

  function perKg(ore, kg) {
    return kg > 0 ? kronor(ore / 100 / kg) : "–";
  }

  // "dagens avgifter" only when the selected price list is the one in force
  // today; an older or later list is named by its year.
  function etikett(a) {
    return K.valjTariff(tariffer, a.o.id, idag()) === a.t ? "dagens avgifter" : "avgifterna " + a.t.giltig_fran.slice(0, 4);
  }
  function allaIdag(alla) {
    return alla.every(function (a) { return etikett(a) === "dagens avgifter"; });
  }

  // Both variants for one organisation.
  // val.licens_grona_punkten: the licence is in today's bill.
  // behall: the producer wants to keep it, so the proposal adds it as its own
  // line; it is an optional extra, never in the kilo price.
  function varianter(o, v, val, behall) {
    var t = vald(o.id);
    var a = {
      o: o, t: t,
      nu: K.arskostnad(t, v, { val: val }),
      forslag: K.arskostnad(t, v, { val: UTAN_LICENS, endastPerKilo: true, paslag: data.paslag[o.id] })
    };
    var lic = (t.fasta_avgifter || []).filter(function (f) { return f.id === "licens_grona_punkten" && f.valfri; })[0];
    a.licensOre = lic && behall ? Math.round(lic.kr_per_ar * 100) : 0;
    a.forslagTotalOre = a.forslag.totalOre + a.licensOre;
    return a;
  }

  var UTAN_LICENS = { licens_grona_punkten: false };

  function stor(x) { return x.charAt(0).toUpperCase() + x.slice(1); }

  // Two bars per organisation, today and the proposal, on a common scale,
  // each linking to its breakdown further down. The proposal is drawn
  // differently, so it is never read as one more price on offer.
  function staplar(alla, kg) {
    var max = Math.max.apply(null, alla.map(function (a) { return Math.max(a.nu.totalOre, a.forslagTotalOre); }));
    if (max <= 0) return "";
    function rad(r) {
      return "<a class=\"stapel-rad" + (r.radKlass ? " " + r.radKlass : "") + "\" href=\"#" + r.id + "\"><span class=\"stapel-namn\">" + r.namn +
        (r.not ? "<small>" + esc(r.not) + "</small>" : "") + "</span><span class=\"stapel\" aria-hidden=\"true\"><span class=\"stapel-del " + r.klass + "\" style=\"width:" +
        (100 * r.total / max).toFixed(3) + "%\"></span></span><span class=\"stapel-summa\">" + krHel(r.total) +
        (kg > 0 && r.kgText !== false ? "<small>" + (r.effektivt ? "effektivt " : "") + perKg(r.total, kg) + "/kg</small>" : "") + "</span></a>";
    }
    return "<div class=\"staplar\">" + alla.map(function (a) {
      return "<div class=\"stapel-grupp\"><p class=\"stapel-org\">" + abbr(a.o) + "</p>" +
        rad({ namn: esc(stor(etikett(a))), id: a.o.id + "-nu", klass: "stapel-nu", total: a.nu.totalOre, effektivt: true }) +
        rad({ namn: "<span class=\"tagg\">Förslag</span> allt per kilo", id: a.o.id + "-per-kilo", klass: "stapel-forslag", total: a.forslag.totalOre }) +
        (a.licensOre ? rad({ namn: "Licens för Gröna Punkten", not: "som ni vill behålla", id: a.o.id + "-per-kilo", klass: "stapel-licens", total: a.licensOre, kgText: false }) +
          rad({ namn: "<span class=\"tagg\">Förslag</span> totalt", id: a.o.id + "-per-kilo", klass: "stapel-forslag", total: a.forslagTotalOre, effektivt: true, radKlass: "stapel-totalt" }) : "") +
        "<p class=\"stapel-lank\"><a href=\"#uppdelning-" + a.o.id + "\">Uppdelning för " + abbr(a.o) + "</a>: avgift för avgift, och material för material</p>" +
        "</div>";
    }).join("") + "</div>";
  }

  function indata(v, kg, val) {
    var delar = [];
    ["privat", "ej_privat"].forEach(function (b) {
      data.kategorier[b].forEach(function (k) {
        var n = v[b][k.id];
        if (!(n > 0)) return;
        var namn = k.namn.charAt(0).toLowerCase() + k.namn.slice(1);
        var komma = namn.indexOf(", ");
        if (komma > 0) namn = namn.slice(0, komma) + " (" + namn.slice(komma + 2) + ")";
        delar.push(kgText(n) + " " + namn + (b === "ej_privat" ? ", ej privat" : ""));
      });
    });
    var h = "<p class=\"indata\"><strong>" + kgText(kg) + " förpackningar per år</strong>" + (delar.length ? ": " + esc(delar.join(", ")) : "") + ".";
    h += " <a href=\"#kalkylator\" class=\"smalankar\">Ändra</a></p>";
    h += "<p class=\"muted indata-pris\">Prislistor: " + esc(document.getElementById("pris-npa").value) + " och " +
      esc(document.getElementById("pris-tmr").value) + ", " + "dagens avgifter " + (val.licens_grona_punkten ? "med" : "utan") + " licens för Gröna Punkten, förslaget " + (behallVald() ? "med licensen för sig" : "utan") + ". Utan moms.</p>";
    return h;
  }

  function sammanfattning(alla, kg, v, val) {
    var h = "<section class=\"sammanfattning\"><h2 id=\"resultat-rubrik\">Resultat</h2>";
    h += indata(v, kg, val);
    h += "<h3>Ett helt år</h3>";
    h += staplar(alla, kg);
    h += "<p class=\"forslag-forklaring\"><span class=\"tagg\">Förslag</span> är det vi menar att <a href=\"" + esc(data.analys) + "lagen/\">lagen kräver</a>: allt per kilo, utan fasta avgifter, med kilopriset höjt med " + String(Math.round(data.paslag.npa * 10000) / 100).replace(".", ",") + "\u00a0% hos NPA och " + String(Math.round(data.paslag.tmr * 10000) / 100).replace(".", ",") + "\u00a0% hos TMR så att var och en får in lika mycket totalt från alla sina producenter. Det är inget PRO:erna erbjuder i dag. <a href=\"#forslaget\">Mer om förslaget</a></p>";
    (data.statliga || []).forEach(function (x) {
      var ore = K.statligAvgiftOre(x, v);
      if (ore > 0) {
        h += "<p class=\"statlig\">Därtill <strong>" + esc(x.namn) + ", " + K.kr(ore) + "</strong> per år, eftersom ni sätter ut mer än " +
          K.kg(x.grans_kg) + ". Den betalas direkt till Naturvårdsverket och är densamma vilken organisation och vilken avgiftsmodell det än gäller. " +
          "<a href=\"#statliga\" class=\"smalankar\">Mer</a></p>";
      }
    });
    if (kg > 0) {
      var storst = 0, delar = [];
      alla.forEach(function (a) {
        var g = a.nu.totalOre / a.forslagTotalOre;
        if (g > storst) storst = g;
        if (g >= 1.1) delar.push("hos " + abbr(a.o) + " " + ganger(g));
      });
      if (delar.length) {
        h += "<p>Med " + (allaIdag(alla) ? "dagens avgifter" : "avgifterna i de valda prislistorna") + " betalar ni " + delar.join(" och ") + " det ni skulle betala om allt togs ut per kilo.</p>";
      }
      if (storst >= 1.2) {
        h += "<p class=\"till-analys\">Varför den som sätter ut lite betalar mest per kilo: <a href=\"" + esc(data.analys) + "kostnad/\">Vad det kostar att vara liten</a>. Om det går ihop med lagen: <a href=\"" + esc(data.analys) + "lagen/\">Vad lagen säger</a>.</p>";
      }
    } else {
      h += "<p class=\"muted\">Utan förpackningar består " + (allaIdag(alla) ? "dagens avgifter" : "avgifterna") + " bara av det som inte beror på mängden, till exempel för ett år utan försäljning. Med förslaget blir avgiften noll.</p>";
    }
    h += "<p class=\"smalankar\"><a href=\"#uppdelning\">Uppdelning</a> · <a href=\"#avtalstid\">Från anslutning till utträde eller byte</a> · " +
      "<a href=\"#forslaget\">Vad är förslaget?</a> · <a href=\"#statliga\">Statens avgift</a> · <a href=\"#antaganden\">Antaganden</a></p>";
    return h + "</section>";
  }

  function giltig(t) {
    return datum(t.giltig_fran) + (t.giltig_till ? " – " + datum(t.giltig_till) : " och tills vidare");
  }

  function detaljNu(a, kg) {
    var o = a.o, t = a.t, r = a.nu;
    var ut = rader(r);
    var h = "<section class=\"org-del\"><h4 id=\"" + o.id + "-nu\">" + esc(stor(etikett(a))) + "</h4>";
    h += "<p class=\"summa\">" + K.kr(r.totalOre) + " <span class=\"muted\">per år, " + ord("effektivt kilopris", "effektivt") + " " + perKg(r.totalOre, kg) + " per kilo</span></p>";
    h += "<p class=\"muted\">Priser: " + esc(t.namn) + ", gäller " + giltig(t) + ". Källa: " + kalla(t.source_id) + ".</p>";
    h += "<div class=\"org-rad\">" + tabell(ut, r.totalOre) + paj(ut) + "</div>";
    h += materialTabell(r, false);
    return h + "</section>";
  }

  function detaljForslag(a, kg) {
    var o = a.o, r = a.forslag, tot = a.forslagTotalOre, d = tot - a.nu.totalOre;
    var h = "<section class=\"org-del org-forslag\"><h4 id=\"" + o.id + "-per-kilo\"><span class=\"tagg\">Förslag</span> Allt per kilo</h4>";
    h += "<p class=\"summa\">" + K.kr(tot) + " <span class=\"muted\">per år, " + (a.licensOre ? ord("effektivt kilopris", "effektivt") + " " : "") + perKg(tot, kg) + " per kilo</span></p>";
    h += "<p class=\"skillnad\"><strong>" + K.kr(Math.abs(d)) + (d <= 0 ? " mindre" : " mer") + "</strong> än " + etikett(a) +
      (a.nu.totalOre > 0 ? ", " + (d <= 0 ? "−" : "+") + andel(Math.abs(d), a.nu.totalOre) : "") + ".</p>";
    h += "<p class=\"muted\">Samma prisuppsättning, varje " + ord("kilopris", "per-kilo") + " höjt med " + String(Math.round(data.paslag[o.id] * 10000) / 100).replace(".", ",") +
      " procent. Inga " + ord("fasta avgifter", "arsavgift") + ", ingen " + ord("utfyllnad", "lagsta") + "." + (a.licensOre ? " Licensen för Gröna Punkten, som ni vill behålla, betalas för sig och räknas inte in i kilopriset." : "") + "</p>";
    if (a.licensOre) {
      h += "<table class=\"uppdelning\"><tbody><tr><td><i class=\"nyckel slag-kilo\" aria-hidden=\"true\"></i>Kiloavgift</td><td class=\"num\">" + K.kr(r.totalOre) +
        "</td></tr><tr><td><i class=\"nyckel slag-licens\" aria-hidden=\"true\"></i>Licens för Gröna Punkten</td><td class=\"num\">" + K.kr(a.licensOre) +
        "</td></tr></tbody><tfoot><tr><th scope=\"row\">Summa</th><td class=\"num\"><strong>" + K.kr(tot) + "</strong></td></tr></tfoot></table>";
    }
    h += materialTabell(r, false) || "<p class=\"muted\">Inga förpackningar, ingen avgift.</p>";
    return h + "</section>";
  }

  // Months from joining to the day after the binding ends.
  function manader(fran, till) {
    var a = fran.split("-").map(Number), b = till.split("-").map(Number);
    var slut = new Date(Date.UTC(b[0], b[1] - 1, b[2] + 1));
    var m = (slut.getUTCFullYear() - a[0]) * 12 + slut.getUTCMonth() - (a[1] - 1);
    var dagar = slut.getUTCDate() - a[2];
    if (dagar < 0) { m -= 1; dagar += 30; }
    return (dagar === 0 ? "" : "omkring ") + (m + (dagar >= 15 ? 1 : 0)) + "\u00a0månader";
  }

  // One row per calendar year, or per quarter where the minimum is charged
  // per quarter; a year's fixed fees go on its first row.
  function perioder(l) {
    var ut = [];
    l.ar.forEach(function (x) {
      if (!x.kvartal) { ut.push(x); return; }
      x.kvartal.forEach(function (q, i) {
        var f = i === 0 ? x.fastaOre : 0;
        ut.push({ kvartal: q.kvartal, fran: q.fran, till: q.till, kg: q.kg, perKiloOre: q.perKiloOre,
          fastaOre: f, minimiOre: q.minimiOre, totalOre: q.totalOre + f });
      });
    });
    return ut;
  }

  function avtalstid(alla, v, s, val) {
    var villkor = [];
    return alla.map(function (a) {
      var o = a.o, t = a.t;
      var b = K.bindning(t, s);
      var l = K.livstid(t, v, s, { val: val });
      var p = K.livstid(t, v, s, { val: { licens_grona_punkten: a.licensOre > 0 }, endastPerKilo: true, paslag: data.paslag[o.id] });
      // A column of zeros says nothing: show fixed fees only where there are some.
      var fast = l.ar.some(function (x) { return x.fastaOre > 0; });
      var h = "<section class=\"org\"><h3>" + abbr(o) + "</h3>";
      h += "<p>Bunden till och med <strong>" + datum(b.bundenTill) + "</strong>, " + manader(s, b.bundenTill) + " från anslutningen.</p>";
      h += "<div class=\"tabell\"><table class=\"livstid\"><thead><tr><th>Period</th><th class=\"num\">Mängd</th><th class=\"num\">Kiloavgift</th>" +
        (fast ? "<th class=\"num\">Fasta avgifter</th>" : "") + "<th class=\"num\">Utfyllnad</th><th class=\"num\">Summa</th></tr></thead><tbody>" +
        perioder(l).map(function (x) {
          return "<tr><td>" + (x.kvartal ? "<strong>Kvartal " + x.kvartal + " " + x.fran.slice(0, 4) + "</strong><br>" : "") +
            kort(x.fran) + " –<br>" + kort(x.till) + "</td><td class=\"num\">" + kgText(x.kg) + "</td><td class=\"num\">" +
            K.kr(x.perKiloOre) + "</td>" + (fast ? "<td class=\"num\">" + K.kr(x.fastaOre) + "</td>" : "") + "<td class=\"num\">" + K.kr(x.minimiOre) +
            "</td><td class=\"num\"><strong>" + K.kr(x.totalOre) + "</strong></td></tr>";
        }).join("") + "</tbody><tfoot><tr><th scope=\"row\" colspan=\"" + (fast ? 5 : 4) + "\">Hela perioden, " + etikett(a) + "</th><td class=\"num\"><strong>" +
        K.kr(l.totalOre) + "</strong></td></tr><tr class=\"rad-forslag\"><th scope=\"row\" colspan=\"" + (fast ? 5 : 4) + "\"><span class=\"tagg\">Förslag</span> allt per kilo" + (a.licensOre ? ", med licensen för Gröna Punkten" : "") + ", hela perioden</th><td class=\"num\">" +
        K.kr(p.totalOre) + "</td></tr></tfoot></table></div>";
      villkor.push(lank(b.utdrag, a.o.namn));
      return h + "</section>";
    }).join("") + "<p class=\"muted\">Bindningstiden står i avtalsvillkoren (" + villkor.join(", ") +
      "). Vad den betyder för den som vill byta organisation: <a href=\"" + esc(data.analys) + "inlasningen/\">Inlåsningen</a> i analysen.</p>";
  }

  function behallVald() { return document.getElementById("grona-punkten-behall").checked; }

  function rakna() {
    var v = volymer();
    var s = start.value || idag();
    var val = { licens_grona_punkten: document.getElementById("grona-punkten").checked };
    var behall = behallVald();
    var kg = K.kgTotal(v);
    var res = "", det = "";
    try {
      var alla = ORG.map(function (o) { return varianter(o, v, val, behall); });
      res = sammanfattning(alla, kg, v, val);
      document.getElementById("avtalstid-resultat").innerHTML = avtalstid(alla, v, s, val);
      det = "<h2 id=\"uppdelning\">Uppdelning för ett helt år</h2>" + alla.map(function (a) {
        return "<section class=\"org\" id=\"uppdelning-" + a.o.id + "\"><h3>" + abbr(a.o) + "</h3>" + detaljNu(a, kg) + detaljForslag(a, kg) + "</section>";
      }).join("");
    } catch (e) {
      res = "<p class=\"notis\">" + esc(e.message) + "</p>";
    }
    var ruta = document.getElementById("resultat");
    ruta.innerHTML = res;
    // A brief highlight, so a change made above shows that the figures moved.
    ruta.classList.remove("uppdaterad");
    void ruta.offsetWidth;
    ruta.classList.add("uppdaterad");
    document.getElementById("detaljer").innerHTML = det;
    document.getElementById("statliga-resultat").innerHTML = (data.statliga || []).map(function (x) {
      var ore = K.statligAvgiftOre(x, v);
      return "<p>" + esc(x.namn) + ": " + (ore > 0 ? "<strong>" + K.kr(ore) + "</strong> per år" : "ingenting vid " + K.kg(kg) + " per år") +
        ". Den tas ut när en producent tillhandahåller mer än " + K.kg(x.grans_kg) +
        " per år och betalas direkt till Naturvårdsverket, inte till PRO:n. Den ingår inte i jämförelsen ovan. " + lank(x.utdrag, "Bestämmelsen") + ".</p>";
    }).join("");
  }

  var MIX = { papper_forenlig: 0.6, plast_forenlig: 0.3, glas: 0.1 };
  document.getElementById("forval").addEventListener("click", function (e) {
    var knapp = e.target.closest && e.target.closest("button[data-kg]");
    if (!knapp) return;
    var tot = Number(knapp.getAttribute("data-kg"));
    Array.prototype.forEach.call(form.querySelectorAll("input[type=number]"), function (i) { i.value = ""; });
    Object.keys(MIX).forEach(function (k) {
      document.getElementById("privat-" + k).value = String(Math.round(tot * MIX[k] * 100) / 100);
    });
    Array.prototype.forEach.call(document.querySelectorAll("#forval button"), function (b) { b.setAttribute("aria-pressed", b === knapp ? "true" : "false"); });
    rakna();
    // A choice made by the reader takes them to what it changed.
    if (e.isTrusted) document.getElementById("resultat").scrollIntoView({ behavior: "smooth", block: "start" });
  });

  form.hidden = false;
  document.getElementById("antaganden").hidden = false;
  document.getElementById("forslaget").hidden = false;
  document.getElementById("statliga").hidden = false;
  document.getElementById("avtalstid").hidden = false;
  start.addEventListener("input", rakna);
  start.addEventListener("change", rakna);
  form.addEventListener("input", function (e) {
    if (e.target.type === "number") {
      Array.prototype.forEach.call(document.querySelectorAll("#forval button"), function (b) { b.setAttribute("aria-pressed", "false"); });
    }
    rakna();
  });
  form.addEventListener("change", rakna);
  form.addEventListener("submit", function (e) { e.preventDefault(); });
  // Start with the small example, so the page shows a result at once.
  document.querySelector("#forval button[data-kg=\"100\"]").click();
}());
