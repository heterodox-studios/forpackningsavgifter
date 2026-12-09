// Search on /sok/. Loads /sok.json (built by _plugins/sok.rb) and searches it
// in the browser; nothing is sent anywhere. Every word must occur, as a
// substring, in the source's title, publisher, ärende, place, context or
// text. Matching ignores case and diacritics, so "forpackning" finds
// "förpackning". Ranking is by where and how often the words occur, then by
// date, newest first; nothing is boosted by hand.
(function () {
  "use strict";

  var input = document.getElementById("sok-q");
  var out = document.getElementById("sok-resultat");
  if (!input || !out) return;

  var ai = document.getElementById("sok-ai");
  var VISA = 50;          // results shown before "Visa fler"
  var data = null;
  var shown = VISA;

  // Fold case and diacritics one character at a time, so positions in the
  // folded string are positions in the original (needed for highlighting).
  function fold(s) {
    var r = "";
    s = s || "";
    for (var i = 0; i < s.length; i++) {
      r += s[i].normalize("NFD")[0].toLowerCase();
    }
    return r;
  }

  function terms(q) {
    var t = [], m, re = /"([^"]+)"|(\S+)/g;
    while ((m = re.exec(q))) {
      var w = fold((m[1] || m[2]).trim());
      if (w) t.push(w);
    }
    return t;
  }

  function prep(r, kind) {
    r.kind = kind;
    // One paragraph per line, as on the source page. Searching runs across
    // paragraph breaks, so a phrase split by a line break still matches.
    r.paras = (r.x || "").split("\n").map(function (p) { return p.trim(); })
      .filter(Boolean);
    r.f = {
      t: fold(r.t), p: fold(r.p), a: fold(r.a), st: fold(r.st),
      c: fold(r.c), n: fold(r.n), x: fold(r.paras.join(" "))
    };
    return r;
  }

  var VIKT = { t: 4, p: 2, a: 3, st: 2, c: 3, n: 1, x: 1 };

  function count(hay, w) {
    var n = 0, i = hay.indexOf(w);
    while (i !== -1 && n < 5) { n++; i = hay.indexOf(w, i + w.length); }
    return n;
  }

  function score(r, ts) {
    var total = 0;
    for (var i = 0; i < ts.length; i++) {
      var s = 0;
      for (var k in VIKT) {
        if (r.f[k]) s += VIKT[k] * count(r.f[k], ts[i]);
      }
      if (!s) return 0;
      total += s;
    }
    return total;
  }

  function search(list, ts) {
    var hits = [];
    for (var i = 0; i < list.length; i++) {
      var s = score(list[i], ts);
      if (s) hits.push({ r: list[i], s: s });
    }
    hits.sort(function (a, b) {
      return b.s - a.s || String(b.r.d || "").localeCompare(String(a.r.d || ""));
    });
    return hits;
  }

  // Append text to el with every occurrence of the terms wrapped in <mark>.
  // Built with text nodes, never innerHTML.
  function mark(el, text, ts) {
    var f = fold(text), spans = [];
    ts.forEach(function (w) {
      var i = f.indexOf(w);
      while (i !== -1) { spans.push([i, i + w.length]); i = f.indexOf(w, i + w.length); }
    });
    spans.sort(function (a, b) { return a[0] - b[0]; });
    var pos = 0;
    spans.forEach(function (sp) {
      if (sp[0] < pos) return;
      el.appendChild(document.createTextNode(text.slice(pos, sp[0])));
      var m = document.createElement("mark");
      m.textContent = text.slice(sp[0], sp[1]);
      el.appendChild(m);
      pos = sp[1];
    });
    el.appendChild(document.createTextNode(text.slice(pos)));
  }

  function has(text, ts) {
    var f = fold(text);
    return ts.some(function (w) { return f.indexOf(w) !== -1; });
  }

  // About 400 characters of a long paragraph around its first match, cut at
  // spaces so it neither starts nor ends mid-word.
  function trim(text, ts) {
    var N = 280;
    if (text.length <= N) return text;
    var f = fold(text), first = -1;
    ts.forEach(function (w) {
      var i = f.indexOf(w);
      if (i !== -1 && (first === -1 || i < first)) first = i;
    });
    var start = Math.max(0, (first === -1 ? 0 : first) - 120);
    if (start > 0) start = text.lastIndexOf(" ", start) + 1;
    var end = start + N;
    if (end < text.length) { var sp = text.lastIndexOf(" ", end); if (sp > start) end = sp; }
    return (start > 0 ? "… " : "") + text.slice(start, end) + (end < text.length ? " …" : "");
  }

  // Text with [maskerat] drawn as on the source pages (.nv-mask in
  // _layouts/kalla.html), and the search terms marked.
  function textMasked(el, text, ts) {
    text.split("[maskerat]").forEach(function (part, i) {
      if (i > 0) {
        var m = document.createElement("span");
        m.className = "nv-mask";
        m.appendChild(elm("span", "sr", "["));
        m.appendChild(document.createTextNode("maskerat"));
        m.appendChild(elm("span", "sr", "]"));
        el.appendChild(m);
      }
      mark(el, part, ts);
    });
  }

  // The quoted text: the paragraphs that contain a match (at most two),
  // or the first paragraph if the match was only in the title or context.
  // An ellipsis paragraph stands for each run of paragraphs left out.
  function citat(r, ts) {
    var bq = elm("blockquote", "citat");
    bq.lang = r.l || "sv";
    var idx = [];
    r.paras.forEach(function (p, i) { if (idx.length < 2 && has(p, ts)) idx.push(i); });
    if (!idx.length && r.paras.length) idx = [0];
    var prev = -1;
    idx.forEach(function (i) {
      if (i > prev + 1) bq.appendChild(elm("p", "muted", "…"));
      textMasked(bq.appendChild(elm("p")), trim(r.paras[i], ts), ts);
      prev = i;
    });
    if (prev < r.paras.length - 1) bq.appendChild(elm("p", "muted", "…"));
    if (r.tb) bq.appendChild(elm("p", "muted", "Utdraget innehåller en tabell, som visas på källans sida."));
    return bq;
  }

  // Where an extract sits, as _includes/sida.html writes it: bare page
  // numbers and ranges get "s.", anything else is shown as written.
  function sida(st) {
    return /^[0-9\u2013-]+$/.test(st) ? "s. " + st : st;
  }

  function elm(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text) e.textContent = text;
    return e;
  }

  function meta(r) {
    return [r.p, r.d, r.a].filter(Boolean).join(" · ");
  }

  function render() {
    var q = input.value.trim();
    var ts = terms(q);
    out.textContent = "";
    if (!ts.length) return;

    var k = search(data.kallor, ts);
    var u = search(data.utdrag, ts);

    out.appendChild(elm("p", "sok-antal",
      u.length + " utdrag och " +
      k.length + (k.length === 1 ? " källa" : " källor") + " matchar."));

    if (k.length) {
      out.appendChild(elm("h2", null, "Källor (" + k.length + ")"));
      var ul = elm("ul", "sok-kallor");
      k.slice(0, 10).forEach(function (h) {
        var li = elm("li"), a = elm("a");
        a.href = h.r.s;
        mark(a, h.r.t, ts);
        li.appendChild(a);
        li.appendChild(elm("span", "muted", " · " + meta(h.r)));
        ul.appendChild(li);
      });
      out.appendChild(ul);
      if (k.length > 10) out.appendChild(elm("p", "muted", "Visar de tio första källorna. Lägg till ett ord för att smalna av."));
    }

    if (u.length) {
      out.appendChild(elm("h2", null, "Utdrag (" + u.length + ")"));
      // Hits are grouped by document: the document once, as a heading, and
      // its matching extracts under it, each laid out as on the source page
      // (_layouts/kalla.html). Groups are ordered by their best hit.
      var list = elm("div", "sok-utdrag"), groups = {}, order = [];
      u.slice(0, shown).forEach(function (h) {
        var key = h.r.s.split("#")[0];
        if (!groups[key]) { groups[key] = []; order.push(key); }
        groups[key].push(h.r);
      });
      order.forEach(function (key) {
        var g = elm("section", "sok-grupp"), first = groups[key][0];
        var head = g.appendChild(elm("h3", "sok-kalla"));
        var a = head.appendChild(elm("a"));
        a.href = key;
        mark(a, first.t, ts);
        g.appendChild(elm("p", "muted sok-meta", meta(first)));
        groups[key].forEach(function (r) {
          var sec = g.appendChild(elm("div", "utdrag sok-traff"));
          var h4 = sec.appendChild(elm("h4"));
          // The location is the link to the extract, as on the source page.
          var id = h4.appendChild(elm("a", "ankare"));
          id.href = r.s;
          if (r.st) mark(id, sida(r.st), ts);
          else id.textContent = "Utdraget";
          if (r.c) {
            // Written by Claude: marked as on the source pages, with the
            // mark from _includes/ai.html.
            var c = sec.appendChild(elm("p", "sammanhang"));
            if (ai) c.appendChild(ai.content.cloneNode(true));
            mark(c, r.c, ts);
          }
          sec.appendChild(citat(r, ts));
          if (r.n && has(r.n, ts)) {
            var n = sec.appendChild(elm("p", "anmarkning"));
            if (ai) n.appendChild(ai.content.cloneNode(true));
            n.appendChild(elm("span", "etikett", "Anmärkning:"));
            n.appendChild(document.createTextNode(" "));
            textMasked(n, r.n, ts);
          }
        });
        list.appendChild(g);
      });
      out.appendChild(list);
      if (u.length > shown) {
        var b = elm("button", "sok-fler", "Visa fler (" + (u.length - shown) + " till)");
        b.type = "button";
        b.addEventListener("click", function () { shown += VISA; render(); });
        out.appendChild(b);
      }
    }
  }

  // The address is updated only when a search is settled: on Enter, and
  // just before a result is followed, so that Back returns to it. Never while
  // typing: analytics that watches history changes would otherwise record
  // every keystroke as a page view.
  function settle() {
    var q = input.value.trim();
    var url = location.pathname + (q ? "?q=" + encodeURIComponent(q) : "");
    if (url !== location.pathname + location.search) history.replaceState(null, "", url);
  }

  var timer;
  function update() {
    shown = VISA;
    if (data) render();
  }

  input.addEventListener("input", function () {
    clearTimeout(timer);
    timer = setTimeout(update, 150);
  });
  input.form.addEventListener("submit", function (e) { e.preventDefault(); settle(); update(); });
  out.addEventListener("click", function (e) {
    if (e.target.closest && e.target.closest("a")) settle();
  });

  input.value = new URLSearchParams(location.search).get("q") || "";
  input.focus();
  out.textContent = "Laddar sökdata …";

  fetch(out.getAttribute("data-index"))
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(function (j) {
      data = {
        kallor: j.kallor.map(function (r) { return prep(r, "kalla"); }),
        utdrag: j.utdrag.map(function (r) { return prep(r, "utdrag"); })
      };
      out.textContent = "";
      render();
    })
    .catch(function () {
      out.textContent = "Sökdata kunde inte laddas. Försök igen, eller bläddra bland källorna under Referens.";
    });
})();
