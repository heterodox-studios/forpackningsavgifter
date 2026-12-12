// The /kalkylator/faktura/ page: from what a producer pays today to what it
// would pay with the proposal. Above the minimum, everything but the fixed
// fees is kilo fee, so the proposal is that kilo fee with the mark-up. At the
// minimum the amount says nothing about the volume, so the page says so and
// points to the main calculator. Nothing is sent anywhere.

(function () {
  "use strict";
  var K = window.Kalkylator;
  var el = document.getElementById("kalkylator-data");
  var form = document.getElementById("faktura");
  if (!K || !el || !form) return;

  var data = JSON.parse(el.textContent);
  var tariffer = Object.keys(data.tariffer).map(function (k) { return data.tariffer[k]; });
  var ORG = {
    npa: { namn: "NPA", full: "Näringslivets Producentansvar i Sverige AB" },
    tmr: { namn: "TMR", full: "TMResponsibility AB" }
  };
  // Amounts within a krona of the minimum count as the minimum.
  var MARGINAL = 100;

  function esc(s) {
    return String(s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c];
    });
  }
  function abbr(o) {
    return "<abbr title=\"" + esc(ORG[o].full) + "\">" + ORG[o].namn + "</abbr>";
  }
  function idag() {
    var d = new Date();
    var p = function (n) { return (n < 10 ? "0" : "") + n; };
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
  }
  // Whole kronor, rounded, not cut off.
  function kr(ore) { return K.kr(Math.round(ore / 100) * 100).replace(/,\d\d(?=\s*kr)/, ""); }
  function ore(id) {
    var n = parseFloat(String(document.getElementById(id).value).replace(/\s/g, "").replace(",", "."));
    return n > 0 ? Math.round(n * 100) : 0;
  }
  function procent(x) { return String(Math.round(x * 100)).replace("-", "−") + " %"; }
  function ganger(g) {
    return (g < 10 ? String(Math.round(g * 10) / 10).replace(".", ",") : String(Math.round(g))) + " gånger";
  }

  function vald() { return form.querySelector("input[name=org]:checked").value; }
  function tariff(o) { return K.valjTariff(tariffer, o, idag()); }

  // Today's fixed fees at NPA, with or without the licence.
  var LICENS = 50000; // Gröna Punkten, 500 kr a year

  function fastaOre(t, licens) {
    return (t.fasta_avgifter || []).reduce(function (s, f) {
      return s + (!f.valfri || (licens && f.id === "licens_grona_punkten") ? Math.round(f.kr_per_ar * 100) : 0);
    }, 0);
  }

  function stapel(namn, not, klass, total, max, radKlass) {
    return "<div class=\"stapel-rad" + (radKlass ? " " + radKlass : "") + "\"><span class=\"stapel-namn\">" + namn + (not ? "<small>" + esc(not) + "</small>" : "") +
      "</span><span class=\"stapel\" aria-hidden=\"true\"><span class=\"stapel-del " + klass + "\" style=\"width:" +
      (max > 0 ? (100 * total / max).toFixed(3) : 0) + "%\"></span></span><span class=\"stapel-summa\">" + kr(total) + "</span></div>";
  }

  // Whole kronor, so every line of the calculation adds up as shown.
  function hel(x) { return Math.round(x / 100) * 100; }
  function pct(p) { return String(Math.round(p * 10000) / 100).replace(".", ",") + "\u00a0%"; }

  // The calculation, line by line: today's amount, less the fixed fees, is
  // the kilo fee; with the mark-up, the proposal.
  function berakning(o, t, idagOre, licens, kvartal, behall, osaker) {
    var r = [];
    var rad = function (namn, ore, klass) {
      r.push("<tr" + (klass ? " class=\"" + klass + "\"" : "") + "><th scope=\"row\">" + namn + "</th><td class=\"num\">" + ore + "</td></tr>");
    };
    var idag = hel(idagOre), kilo = idag;
    rad(kvartal ? "Det ni betalar i dag, fyra kvartal" : "Det ni betalar i dag", kr(idag));
    if (o === "npa") {
      (t.fasta_avgifter || []).forEach(function (f) {
        if (f.valfri && !(licens && f.id === "licens_grona_punkten")) return;
        var x = Math.round(f.kr_per_ar * 100);
        kilo -= x;
        rad("− " + (f.id === "arsavgift" ? "Årsavgift" : f.id === "licens_grona_punkten" ? "Licens för Gröna Punkten" : esc(f.namn)), "−" + kr(x));
      });
    } else {
      rad("− Fasta avgifter", "inga");
    }
    rad(osaker ? "= Kiloavgift, om den var lika stor som den lägsta debiteringen" : "= Kiloavgift", kr(kilo), "summa-rad");
    var perKilo = hel(kilo * (1 + data.paslag[o]));
    rad("+ Påslag på kilopriserna, " + pct(data.paslag[o]), "+" + kr(perKilo - kilo));
    var forslag = perKilo;
    if (behall) {
      forslag += LICENS;
      rad("+ Licens för Gröna Punkten, som ni vill behålla", "+" + kr(LICENS));
    }
    rad("= <span class=\"tagg\">Förslag</span>" + (behall ? " med licensen" : " allt per kilo"), kr(forslag), "summa-rad rad-forslag");
    var h = "<h3>Så är det räknat</h3><div class=\"tabell\"><table class=\"berakning\"><tbody>" + r.join("") + "</tbody></table></div>";
    h += "<p class=\"muted\">" + (o === "npa"
      ? "Årsavgiften" + (licens ? " och licensen" : "") + " är desamma för alla och följer inte mängden. Resten av beloppet är kiloavgift. "
      : osaker ? "TMR har inga fasta avgifter. Kvartalen vid den lägsta debiteringen är räknade som om kiloavgiften var lika stor som den. "
      : "TMR har inga fasta avgifter, och inget kvartal ligger vid den lägsta debiteringen, så hela beloppet är kiloavgift. ") +
      "Påslaget är så mycket kilopriserna behöver höjas för att " + ORG[o].namn + " ska få in lika mycket totalt när de fasta delarna tas bort." +
      (behall ? " Licensen för Gröna Punkten är ett val, inte en avgift för förpackningarna, så den betalas för sig också med förslaget." : "") + "</p>";
    return { html: h, forslag: forslag };
  }

  var golvLank = "";

  // What the at-minimum figure assumes, in kilos of paper, the commonest
  // material: as much as the minimum pays for.
  function golvMangd(t, golvKvartal) {
    var m = t.minimiavgift;
    var kg = Math.round(m.kr / t.per_kg.privat.papper_forenlig);
    if (m.period !== "kvartal") return kg + " kilo papper om året";
    if (golvKvartal >= 4) return kg + " kilo papper per kvartal, " + 4 * kg + " kilo om året";
    return kg + " kilo papper under " + (golvKvartal === 1 ? "det kvartal" : "vart och ett av de " + golvKvartal + " kvartal") + " där ni betalade " + kr(Math.round(m.kr * 100));
  }

  function resultat(o, idagOre, forslagOre, licens, steg, varning) {
    var max = Math.max(idagOre, forslagOre);
    var h = "<h2>Resultat</h2>" + (varning || "");
    h += "<p class=\"forslag-forklaring\"><span class=\"tagg\">Förslag</span> är det vi menar att <a href=\"" + esc(data.analys) + "lagen/\">lagen kräver</a>: allt per kilo, utan fasta avgifter, med kilopriset höjt med " + pct(data.paslag[o]) + " så att " + ORG[o].namn + " får in lika mycket totalt från alla sina producenter. Det är inget PRO:erna erbjuder i dag. <a href=\"#om-faktura\">Om beräkningen</a></p>";
    h += "<div class=\"staplar\"><div class=\"stapel-grupp\"><p class=\"stapel-org\">" + abbr(o) + ", per år</p>" +
      stapel("Det ni betalar i dag", "", "stapel-nu", idagOre, max) +
      (o === "npa" && document.getElementById("npa-behall").checked
        ? stapel("<span class=\"tagg\">Förslag</span> allt per kilo", "", "stapel-forslag", forslagOre - LICENS, max) +
          stapel("Licens för Gröna Punkten", "som ni vill behålla", "stapel-licens", LICENS, max) +
          stapel("<span class=\"tagg\">Förslag</span> totalt", "", "stapel-forslag", forslagOre, max, "stapel-totalt")
        : stapel("<span class=\"tagg\">Förslag</span> allt per kilo", "", "stapel-forslag", forslagOre, max)) +
      "</div></div>";
    var d = hel(idagOre) - forslagOre;
    if (d > 0) {
      h += "<p>Med förslaget skulle ni betala " + (varning ? "<strong>högst " : "<strong>") + kr(forslagOre) + "</strong> om året, <strong>" + (varning ? "minst " : "") + kr(d) + " mindre</strong> än i dag (" +
        procent(-d / idagOre) + ")." + (forslagOre > 0 && idagOre / forslagOre >= 1.95 ? " I dag betalar ni " + (varning ? "minst " : "") + ganger(idagOre / forslagOre) + " så mycket." : "") +
        (varning ? " Sätter ni ut mindre än den lägsta debiteringen motsvarar blir förslaget lägre och skillnaden större." : "") + "</p>";
    } else {
      h += varning
        ? "<p>Med förslaget skulle ni betala <strong>högst " + kr(forslagOre) + "</strong> om året, lika mycket som i dag och påslaget på kilopriset. Sätter ni ut mindre än den lägsta debiteringen motsvarar blir förslaget lägre än det ni betalar i dag.</p>"
        : "<p>Med förslaget skulle ni betala <strong>" + kr(forslagOre) + "</strong> om året, " + kr(-d) + " mer än i dag. Det är påslaget på kilopriset, som ersätter de fasta avgifterna för alla.</p>";
    }
    if (varning) h += "<p class=\"till-kalkylator\">" + golvLank + "</p>";
    if (steg) h += steg;
    h += "<p class=\"till-analys\">Varför den som sätter ut lite betalar mest per kilo: <a href=\"" + esc(data.analys) + "kostnad/\">Vad det kostar att vara liten</a>. Om det går ihop med lagen: <a href=\"" + esc(data.analys) + "lagen/\">Vad lagen säger</a>.</p>";
    return h;
  }

  function fel(text) { return "<p class=\"notis\">" + text + "</p>"; }

  // At the minimum the amount says nothing about the volume. The page shows
  // what the proposal would be if the kilo fee were as large as the minimum,
  // which is the most it can be, under a warning that says so.
  function varningGolv(o, t, golvKvartal) {
    golvLank = "<strong>Beräkningen gäller för " + golvMangd(t, golvKvartal) + ".</strong> Har ni mindre, gå till <a href=\"" + esc(form.getAttribute("data-kalkylator")) + "\">Vad kostar det?</a> för en exakt siffra. Den räknar ut både vad ni betalar i dag och vad ni skulle betala med förslaget.";
    var m = t.minimiavgift;
    var golv = Math.round(m.kr * 100);
    var period = m.period === "kvartal" ? "kvartal" : "år";
    var kgPapper = Math.round(m.kr / t.per_kg.privat.papper_forenlig);
    var delar = golvKvartal > 0 && golvKvartal < 4;
    return "<div class=\"varning\"><p class=\"varning-rubrik\">Siffrorna nedan är osäkra</p>" +
      "<p>Ni betalar den lägsta debiteringen" + (delar ? " under " + (golvKvartal === 1 ? "ett kvartal" : golvKvartal + " kvartal") : "") + ". Hos " + abbr(o) +
      " är den " + kr(golv) + " per " + period + ", och den är densamma om ni sätter ut ett kilo eller " + kgPapper + " kilo papper under ett " + period +
      ". Därför säger beloppet inget om hur mycket ni sätter ut. Det är en följd av den lägsta debiteringen: med en avgift enbart per kilo skulle beloppet följa mängden. Vad den lägsta debiteringen betyder för den som sätter ut lite: <a href=\"" + esc(data.analys) + "kostnad/\">Vad det kostar att vara liten</a>.</p>" +
      "<p>Siffrorna nedan är räknade för den som sätter ut <strong>" + golvMangd(t, golvKvartal) + "</strong>, eller andra förpackningar som kostar lika mycket. Det är så mycket den lägsta debiteringen räcker till, och det mesta ni kan betala med förslaget. " +
      "Har ni mindre, gå till <a href=\"" + esc(form.getAttribute("data-kalkylator")) + "\">Vad kostar det?</a> för en exakt siffra.</p></div>";
  }

  // A too-low amount is shown beside the box it was typed in, not in the
  // result, so it is seen where it can be corrected.
  var FALTFEL = { "npa-fel": "npa-ar", "tmr-fel": "tmr-ar", "tmr-q-fel": null };
  function faltFel(id, text) {
    Object.keys(FALTFEL).forEach(function (k) {
      var e = document.getElementById(k), visa = k === id;
      e.hidden = !visa;
      e.innerHTML = visa ? text + " <a href=\"#for-lagt\">Varför?</a> Vet ni hur mycket ni sätter ut, räkna från mängden i <a href=\"" + esc(form.getAttribute("data-kalkylator")) + "\">Vad kostar det?</a>" : "";
      if (FALTFEL[k]) document.getElementById(FALTFEL[k]).setAttribute("aria-invalid", visa ? "true" : "false");
    });
  }

  function rakna() {
    var o = vald();
    faltFel(null);
    var t = tariff(o);
    document.getElementById("belopp-npa").hidden = o !== "npa";
    document.getElementById("belopp-tmr").hidden = o !== "tmr";
    var ut = document.getElementById("resultat");
    var p = data.paslag[o];
    var golv = Math.round(t.minimiavgift.kr * 100);

    if (o === "npa") {
      var ar = ore("npa-ar");
      var licens = document.getElementById("npa-licens").checked;
      if (!ar) { ut.innerHTML = ""; return; }
      var fast = fastaOre(t, licens);
      var kilo = ar - fast;
      if (kilo < golv - MARGINAL) {
        ut.innerHTML = "";
        faltFel("npa-fel", "Lägre än " + kr(fast + golv) + ", det minsta NPA tar ut för ett år" + (licens ? " med licensen" : "") + ".");
        return;
      }
      var osaker = kilo <= golv + MARGINAL;
      var b = berakning(o, t, ar, licens, false, document.getElementById("npa-behall").checked, osaker);
      ut.innerHTML = resultat(o, ar, b.forslag, licens, b.html, osaker ? varningGolv(o, t, 0) : "");
      return;
    }

    var q = ["tmr-q1", "tmr-q2", "tmr-q3", "tmr-q4"].map(ore);
    if (!q[0] && !q[1] && !q[2] && !q[3]) { ut.innerHTML = ""; return; }
    if (q.some(function (x) { return x < golv - MARGINAL; })) {
      ut.innerHTML = "";
      var oppen = document.getElementById("tmr-kvartal").open;
      faltFel(oppen ? "tmr-q-fel" : "tmr-fel", oppen
        ? "Ett kvartal är lägre än " + kr(golv) + ", det minsta TMR tar ut per kvartal."
        : "Lägre än " + kr(4 * golv) + ", det minsta TMR tar ut för ett år.");
      return;
    }
    var summa = q.reduce(function (s, x) { return s + x; }, 0);
    var vidGolv = q.filter(function (x) { return x <= golv + MARGINAL; }).length;
    var b = berakning(o, t, summa, false, true, false, vidGolv > 0);
    ut.innerHTML = resultat(o, summa, b.forslag, false, b.html, vidGolv ? varningGolv(o, t, vidGolv) : "");
  }

  form.hidden = false;
  document.getElementById("om-faktura").hidden = false;
  // TMR: the year box fills the quarters evenly; a changed quarter changes
  // the year. The calculation always runs on the quarters.
  var KVARTAL = ["tmr-q1", "tmr-q2", "tmr-q3", "tmr-q4"];
  function synka(e) {
    var id = e.target && e.target.id;
    if (id === "tmr-ar") {
      var ar = ore("tmr-ar");
      KVARTAL.forEach(function (k) { document.getElementById(k).value = ar ? String(Math.round(ar / 4) / 100) : ""; });
    } else if (KVARTAL.indexOf(id) >= 0) {
      var summa = KVARTAL.map(ore).reduce(function (a, b) { return a + b; }, 0);
      document.getElementById("tmr-ar").value = summa ? String(summa / 100) : "";
    }
  }
  form.addEventListener("input", function (e) { synka(e); rakna(); });

  // Switching PRO carries the year's amount across.
  Array.prototype.forEach.call(form.querySelectorAll("input[name=org]"), function (r) {
    r.addEventListener("change", function () {
      var fran = r.value === "npa" ? "tmr-ar" : "npa-ar", till = r.value === "npa" ? "npa-ar" : "tmr-ar";
      var v = document.getElementById(fran).value;
      if (!v) return;
      document.getElementById(till).value = v;
      if (till === "tmr-ar") synka({ target: document.getElementById("tmr-ar") });
    });
  });

  // Start from the least anyone pays: the minimum, plus NPA's annual fee and
  // licence. Taken from today's price lists, so it follows them.
  (function () {
    var n = tariff("npa"), t = tariff("tmr");
    var golvT = Math.round(t.minimiavgift.kr * 100);
    document.getElementById("npa-ar").value = String((fastaOre(n, true) + Math.round(n.minimiavgift.kr * 100)) / 100);
    document.getElementById("tmr-ar").value = String(4 * golvT / 100);
    KVARTAL.forEach(function (k) { document.getElementById(k).value = String(golvT / 100); });
  }());
  form.addEventListener("change", rakna);
  form.addEventListener("submit", function (e) { e.preventDefault(); });
  rakna();
}());
