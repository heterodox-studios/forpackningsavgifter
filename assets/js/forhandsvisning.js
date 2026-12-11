// Hover previews, as on Wikipedia. Pointing at (or tabbing to) a link to an
// extract, a source page or a fee name shows a short preview beside it:
//   /referens/<id>/#<extract>   the document, where the extract sits, and its start
//   /referens/<id>/       the document's title, publisher and date
//   a.avgiftsnamn, /referens/avgifterna/#x   what the fee is
//   a glossary term (abbr from _plugins/ordlista.rb)   its full name and explanation
// The page behind a link is fetched once and cached. Without JavaScript, or
// on a touch screen, the links work as ordinary links.
(function () {
  "use strict";
  if (!window.fetch || !window.DOMParser) return;
  if (!window.matchMedia("(hover: hover)").matches) return;

  var cache = {};
  var box = null, current = null, showTimer = null, hideTimer = null;

  function page(path) {
    if (!cache[path]) {
      cache[path] = fetch(path).then(function (r) {
        if (!r.ok) throw new Error(r.status);
        return r.text();
      }).then(function (t) { return new DOMParser().parseFromString(t, "text/html"); });
    }
    return cache[path];
  }

  function text(el) { return el ? el.textContent.replace(/\s+/g, " ").trim() : ""; }
  function cut(s, n) { return s.length > n ? s.slice(0, n).replace(/\s+\S*$/, "") + " …" : s; }
  function el(tag, cls, content) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (content) e.textContent = content;
    return e;
  }
  // The EU AI-content mark, from the template in the layout. Text that Claude
  // wrote (context lines, fee descriptions) carries it in the preview as it
  // does on the page.
  function ai(p) {
    var t = document.getElementById("ai-merke-mall");
    if (t && t.content.firstElementChild) p.insertBefore(t.content.firstElementChild.cloneNode(true), p.firstChild);
    return p;
  }

  function meta(doc, label) {
    var dts = doc.querySelectorAll(".kalla-meta dt");
    for (var i = 0; i < dts.length; i++) {
      if (text(dts[i]) === label) return text(dts[i].nextElementSibling);
    }
    return "";
  }

  function build(a) {
    var ab = a.matches("abbr") ? a : a.querySelector("abbr[data-full]");
    if (ab) return Promise.resolve(term(ab));
    var url = new URL(a.href, location.href);
    if (url.origin !== location.origin) return null;
    var path = url.pathname, hash = url.hash.slice(1);

    if (a.classList.contains("avgiftsnamn") || path === "/referens/avgifterna/") {
      if (a.dataset.kort) return Promise.resolve(fee(a.dataset.namn || text(a), a.dataset.kort));
      if (!hash) return null;
      return page(path).then(function (doc) {
        var s = doc.getElementById(hash);
        if (!s) return null;
        var h = s.querySelector("h2, h3");
        var p = s.querySelector("p.vem");
        var first = s.querySelector("p:not(.vem):not(.muted)");
        return fee(text(h).replace(/\s*#$/, ""), cut(text(first), 300), text(p));
      });
    }

    if (!/^\/referens\/[^/]+\/$/.test(path) || path === location.pathname) return null;
    return page(path).then(function (doc) {
      var title = text(doc.querySelector("h1"));
      var frag = document.createDocumentFragment();
      frag.appendChild(el("p", "fv-titel", title));
      var info = [meta(doc, "Utgivare"), meta(doc, "Datum")].filter(Boolean).join(" · ");
      if (info) frag.appendChild(el("p", "fv-meta", info));
      var u = hash ? doc.getElementById(hash) : null;
      if (u && u.classList.contains("utdrag")) {
        var h3 = text(u.querySelector("h3")).replace(/Kopiera länk/, "").trim();
        frag.appendChild(el("p", "fv-meta", h3));
        var sam = text(u.querySelector(".sammanhang"));
        if (sam) frag.appendChild(ai(el("p", "fv-sammanhang", " " + sam)));
        var cit = text(u.querySelector(".citat"));
        if (cit) frag.appendChild(el("blockquote", "fv-citat", cut(cit, 320)));
      } else {
        var n = doc.querySelectorAll("section.utdrag").length;
        if (n) frag.appendChild(el("p", "fv-meta", n + " utdrag"));
      }
      return frag;
    });
  }

  function term(ab) {
    var frag = document.createDocumentFragment();
    frag.appendChild(el("p", "fv-titel", ab.dataset.full));
    var meta = [];
    if (ab.dataset.orgnr) meta.push("Org.nr " + ab.dataset.orgnr);
    if (ab.dataset.webb) meta.push(ab.dataset.webb.replace(/^https?:\/\//, "").replace(/\/$/, ""));
    if (meta.length) frag.appendChild(el("p", "fv-meta", meta.join(" · ")));
    if (ab.dataset.forklaring) frag.appendChild(ai(el("p", null, " " + ab.dataset.forklaring)));
    frag.appendChild(el("p", "fv-meta", "Förkortningen förklaras i ordlistan."));
    return frag;
  }

  function fee(name, kort, vem) {
    var frag = document.createDocumentFragment();
    frag.appendChild(el("p", "fv-titel", name));
    if (vem) frag.appendChild(el("p", "fv-meta", vem));
    frag.appendChild(ai(el("p", null, " " + kort)));
    frag.appendChild(el("p", "fv-meta", "Avgifterna förklaras på sidan Avgifterna."));
    return frag;
  }

  function place(a) {
    var r = a.getBoundingClientRect();
    var w = Math.min(416, document.documentElement.clientWidth - 16);
    box.style.width = w + "px";
    var left = Math.max(8, Math.min(r.left + window.scrollX, window.scrollX + document.documentElement.clientWidth - w - 8));
    box.style.left = left + "px";
    var below = r.bottom + window.scrollY + 6;
    box.style.top = below + "px";
    var h = box.offsetHeight;
    if (r.bottom + h + 12 > window.innerHeight && r.top > h + 12) {
      box.style.top = (r.top + window.scrollY - h - 6) + "px";
    }
  }

  function show(a) {
    clearTimeout(hideTimer);
    if (current === a) return;
    var p = build(a);
    if (!p) return;
    current = a;
    p.then(function (content) {
      if (current !== a || !content) return;
      if (!box) {
        box = el("div", "forhandsvisning");
        box.setAttribute("role", "tooltip");
        box.id = "forhandsvisning";
        box.addEventListener("mouseenter", function () { clearTimeout(hideTimer); });
        box.addEventListener("mouseleave", hideSoon);
        document.body.appendChild(box);
      }
      box.textContent = "";
      box.appendChild(content);
      box.hidden = false;
      a.setAttribute("aria-describedby", "forhandsvisning");
      place(a);
    }).catch(function () { if (current === a) current = null; });
  }

  function hide() {
    clearTimeout(showTimer);
    if (current) current.removeAttribute("aria-describedby");
    current = null;
    if (box) box.hidden = true;
  }
  function hideSoon() { clearTimeout(hideTimer); hideTimer = setTimeout(hide, 200); }

  // Glossary terms keep their title for readers without previews; here the
  // preview replaces it, so the browser's own tooltip does not show as well.
  document.querySelectorAll("main abbr[title]").forEach(function (ab) {
    ab.dataset.full = ab.title;
    ab.removeAttribute("title");
  });

  function target(e) {
    var a = e.target.closest && e.target.closest("main a[href], main abbr[data-full]");
    if (!a || a.closest(".forhandsvisning")) return null;
    return a;
  }
  document.addEventListener("mouseover", function (e) {
    var a = target(e);
    if (!a) return;
    clearTimeout(showTimer);
    showTimer = setTimeout(function () { show(a); }, 350);
  });
  document.addEventListener("mouseout", function (e) {
    if (target(e)) { clearTimeout(showTimer); hideSoon(); }
  });
  document.addEventListener("focusin", function (e) { var a = target(e); if (a) show(a); });
  document.addEventListener("focusout", function (e) { if (target(e)) hideSoon(); });
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") hide(); });
  window.addEventListener("scroll", function () { if (box && !box.hidden && current) place(current); }, { passive: true });
})();
