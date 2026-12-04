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

  // Inline SVG; every slice carries its own label, so colour is never the
  // only cue.
  function paj(rader) {
    var tot = rader.reduce(function (s, r) { return s + r.ore; }, 0);
    if (tot <= 0) return "";
    var a0 = -Math.PI / 2, delar = [], etiketter = [];
    rader.forEach(function (r, i) {
      if (r.ore <= 0) return;
      var andel = r.ore / tot;
      var a1 = a0 + andel * 2 * Math.PI;
      var klass = "paj-" + ((i % 5) + 1);
      if (andel >= 0.9999) {
        delar.push("<circle class=\"" + klass + "\" r=\"1\"/>");
      } else {
        var stor = andel > 0.5 ? 1 : 0;
        delar.push("<path class=\"" + klass + "\" d=\"M0 0 L" + Math.cos(a0).toFixed(4) + " " +
          Math.sin(a0).toFixed(4) + " A1 1 0 " + stor + " 1 " + Math.cos(a1).toFixed(4) + " " +
          Math.sin(a1).toFixed(4) + " Z\"/>");
      }
      var mitt = (a0 + a1) / 2;
      var procent = Math.round(andel * 100) + " %";
      var x = Math.cos(mitt) * 1.18, y = Math.sin(mitt) * 1.18;
      var ankare = Math.abs(Math.cos(mitt)) < 0.2 ? "middle" : (Math.cos(mitt) > 0 ? "start" : "end");
      etiketter.push("<text x=\"" + x.toFixed(3) + "\" y=\"" + (y + 0.04).toFixed(3) + "\" text-anchor=\"" +
        ankare + "\">" + esc(r.kort) + " " + procent + "</text>");
      a0 = a1;
    });
    return "<svg class=\"paj\" viewBox=\"-2.4 -1.45 4.8 2.9\" role=\"img\" aria-label=\"Fördelning av årskostnaden\">" +
      delar.join("") + "<g class=\"paj-text\">" + etiketter.join("") + "</g></svg>";
  }

  // ------------------------------------------------------------ result

  function rader(r) {
    var ut = [{ namn: "Förpackningsavgift per kilo", kort: "Per kilo", ore: r.perKiloOre }];
    r.fasta.forEach(function (f) { ut.push({ namn: f.namn, kort: f.id === "arsavgift" ? "Årsavgift" : "Licens", ore: f.ore }); });
    if (r.minimiOre > 0) ut.push({ namn: "Tillägg upp till lägsta avgift", kort: "Lägsta avgift", ore: r.minimiOre });
    return ut;
  }

  function tabell(ut, total) {
    return "<table class=\"uppdelning\"><tbody>" + ut.map(function (x) {
      return "<tr><td>" + esc(x.namn) + "</td><td class=\"num\">" + K.kr(x.ore) + "</td></tr>";
    }).join("") + "</tbody><tfoot><tr><th scope=\"row\">Per år</th><td class=\"num\"><strong>" +
      K.kr(total) + "</strong></td></tr></tfoot></table>";
  }

  function organisation(o, v, s, val) {
    var t = vald(o.id);
    var r = K.arskostnad(t, v, { val: val });
    var ut = rader(r);
    var b = K.bindning(t, s);
    var l = K.livstid(t, v, s, { val: val });
    var giltig = datum(t.giltig_fran) + (t.giltig_till ? " – " + datum(t.giltig_till) : " och tills vidare");
    var h = "<section class=\"org\"><h2>" + abbr(o) + "</h2>";
    h += "<p class=\"summa\">" + K.kr(r.totalOre) + " <span class=\"muted\">per år</span></p>";
    h += "<p class=\"muted\">Priser: " + esc(t.namn) + ", gäller " + giltig + ". Källa: " + kalla(t.source_id) + ".</p>";
    h += "<div class=\"org-rad\">" + tabell(ut, r.totalOre) + paj(ut) + "</div>";
    if (r.perKilo.length) {
      h += "<details><summary>Avgift per kilo, material för material</summary><table><thead><tr><th>Material</th>" +
        "<th class=\"num\">kg</th><th class=\"num\">kr/kg</th><th class=\"num\">Belopp</th></tr></thead><tbody>" +
        r.perKilo.map(function (p) {
          var kat = data.kategorier[p.bruk].filter(function (k) { return k.id === p.kategori; })[0];
          return "<tr><td>" + esc(kat ? kat.namn : p.kategori) + (p.bruk === "ej_privat" ? " <span class=\"muted\">(ej privat)</span>" : "") +
            "</td><td class=\"num\">" + K.kg(p.kg) + "</td><td class=\"num\">" +
            String(p.kr_kg.toFixed(2)).replace(".", ",") + "</td><td class=\"num\">" + K.kr(p.ore) + "</td></tr>";
        }).join("") + "</tbody></table></details>";
    }
    h += "<p>Bunden till och med <strong>" + datum(b.bundenTill) + "</strong> om ni ansluter " + datum(s) +
      ". " + lank(b.utdrag, "Avtalsvillkoret") + ".</p>";
    h += "<p>Kostnad från " + datum(s) + " till och med " + datum(l.till) + ": <strong>" + K.kr(l.totalOre) +
      "</strong>.</p>";
    h += "<table class=\"livstid\"><thead><tr><th>År</th><th>Period</th><th class=\"num\">Belopp</th></tr></thead><tbody>" +
      l.ar.map(function (a) {
        return "<tr><td>" + a.ar + "</td><td>" + datum(a.fran) + " – " + datum(a.till) + "</td><td class=\"num\">" +
          K.kr(a.totalOre) + "</td></tr>";
      }).join("") + "</tbody></table>";
    h += "</section>";
    return h;
  }

  function perKilo(v) {
    return "<table><thead><tr><th></th><th class=\"num\">Med dagens avgifter</th><th class=\"num\">Enbart per kilo</th></tr></thead><tbody>" +
      ORG.map(function (o) {
        var t = vald(o.id);
        var nu = K.arskostnad(t, v, { val: { licens_grona_punkten: document.getElementById("grona-punkten").checked } });
        var kilo = K.arskostnad(t, v, { endastPerKilo: true, paslag: data.paslag[o.id] });
        return "<tr><th scope=\"row\">" + abbr(o) + " <span class=\"muted\">(+" +
          String(data.paslag[o.id] * 100).replace(".", ",") + " %)</span></th><td class=\"num\">" + K.kr(nu.totalOre) +
          "</td><td class=\"num\">" + K.kr(kilo.totalOre) + "</td></tr>";
      }).join("") + "</tbody></table>";
  }

  function rakna() {
    var v = volymer();
    var s = start.value || idag();
    var val = { licens_grona_punkten: document.getElementById("grona-punkten").checked };
    var ut;
    try {
      ut = ORG.map(function (o) { return organisation(o, v, s, val); }).join("");
      var statlig = (data.statliga || []).map(function (a) {
        var ore = K.statligAvgiftOre(a, v);
        return "<p class=\"statlig\">Därutöver: " + esc(a.namn) + ", " +
          (ore > 0 ? "<strong>" + K.kr(ore) + "</strong> per år" : "ingenting vid " + K.kg(K.kgTotal(v)) + " per år") +
          ". Den tas ut när en producent tillhandahåller mer än " + K.kg(a.grans_kg) +
          " per år och betalas direkt till Naturvårdsverket, inte till organisationen. " + lank(a.utdrag, "Bestämmelsen") + ".</p>";
      }).join("");
      ut += statlig;
    } catch (e) {
      ut = "<p class=\"notis\">" + esc(e.message) + "</p>";
    }
    document.getElementById("resultat").innerHTML = ut;
    document.getElementById("per-kilo-resultat").innerHTML = perKilo(v);
  }

  form.hidden = false;
  document.getElementById("antaganden").hidden = false;
  document.getElementById("per-kilo").hidden = false;
  document.getElementById("visa-per-kilo").addEventListener("change", function (e) {
    document.getElementById("per-kilo-innehall").hidden = !e.target.checked;
  });
  form.addEventListener("input", rakna);
  form.addEventListener("change", rakna);
  form.addEventListener("submit", function (e) { e.preventDefault(); });
  rakna();
}());
