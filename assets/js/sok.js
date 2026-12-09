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
    // Line breaks inside a paragraph are not part of the source; a phrase
    // must match across them.
    if (r.x) r.x = r.x.replace(/\s+/g, " ");
    if (r.c) r.c = r.c.replace(/\s+/g, " ");
    r.f = {
      t: fold(r.t), p: fold(r.p), a: fold(r.a),
      st: fold(r.st), c: fold(r.c), x: fold(r.x)
    };
    return r;
  }

  var VIKT = { t: 4, p: 2, a: 3, st: 2, c: 3, x: 1 };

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

  // About 240 characters of the text around the first match.
  function snippet(text, ts) {
    text = (text || "").replace(/\s+/g, " ");
    var f = fold(text), first = -1;
    ts.forEach(function (w) {
      var i = f.indexOf(w);
      if (i !== -1 && (first === -1 || i < first)) first = i;
    });
    if (text.length <= 240) return text;
    // Cut at spaces, so the snippet neither starts nor ends mid-word.
    var start = Math.max(0, (first === -1 ? 0 : first) - 80);
    if (start > 0) start = text.lastIndexOf(" ", start) + 1;
    var end = start + 240;
    if (end < text.length) { var sp = text.lastIndexOf(" ", end); if (sp > start) end = sp; }
    var s = text.slice(start, end);
    return (start > 0 ? "… " : "") + s + (end < text.length ? " …" : "");
  }

  function el(tag, cls, text) {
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

    out.appendChild(el("p", "sok-antal",
      u.length + " utdrag och " +
      k.length + (k.length === 1 ? " källa" : " källor") + " matchar."));

    if (k.length) {
      out.appendChild(el("h2", null, "Källor (" + k.length + ")"));
      var ul = el("ul", "sok-kallor");
      k.slice(0, 10).forEach(function (h) {
        var li = el("li"), a = el("a");
        a.href = h.r.s;
        mark(a, h.r.t, ts);
        li.appendChild(a);
        li.appendChild(el("span", "muted", " · " + meta(h.r)));
        ul.appendChild(li);
      });
      out.appendChild(ul);
      if (k.length > 10) out.appendChild(el("p", "muted", "Visar de tio första källorna. Lägg till ett ord för att smalna av."));
    }

    if (u.length) {
      out.appendChild(el("h2", null, "Utdrag (" + u.length + ")"));
      var ol = el("ol", "sok-utdrag");
      u.slice(0, shown).forEach(function (h) {
        var r = h.r, li = el("li"), a = el("a");
        a.href = r.s;
        mark(a, r.t + (r.st ? ", " + r.st : ""), ts);
        li.appendChild(el("p", "sok-titel")).appendChild(a);
        li.appendChild(el("p", "muted sok-meta", meta(r)));
        if (r.c) {
          // The context line is written by Claude: label it as the source
          // pages do, with the mark from _includes/ai.html.
          var c = li.appendChild(el("p", "sok-sammanhang"));
          if (ai) c.appendChild(ai.content.cloneNode(true));
          mark(c, r.c, ts);
        }
        mark(li.appendChild(el("blockquote")), snippet(r.x, ts), ts);
        ol.appendChild(li);
      });
      out.appendChild(ol);
      if (u.length > shown) {
        var b = el("button", "sok-fler", "Visa fler (" + (u.length - shown) + " till)");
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
