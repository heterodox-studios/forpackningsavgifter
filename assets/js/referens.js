// Copy-link buttons on source pages. Without JavaScript the extract id is
// itself a link to the extract's anchor, so the button is only an addition.
(function () {
  "use strict";
  if (!navigator.clipboard) return;
  document.querySelectorAll("button.kopiera").forEach(function (b) {
    b.hidden = false;
    b.addEventListener("click", function () {
      var url = location.origin + location.pathname + "#" + b.getAttribute("data-id");
      navigator.clipboard.writeText(url).then(function () {
        var old = b.textContent;
        b.textContent = "Länken är kopierad";
        setTimeout(function () { b.textContent = old; }, 2000);
      });
    });
  });
})();

// Copy buttons for checksums. Without JavaScript the short checksum expands
// to the full value, so the button is only an addition.
(function () {
  "use strict";
  if (!navigator.clipboard) return;
  document.querySelectorAll("button.kopiera-hash").forEach(function (b) {
    b.hidden = false;
    b.addEventListener("click", function () {
      navigator.clipboard.writeText(b.getAttribute("data-hash")).then(function () {
        var old = b.textContent;
        b.textContent = "Kopierad";
        setTimeout(function () { b.textContent = old; }, 2000);
      });
    });
  });
})();

// Collapsible groups on /referens/. A link to a group (#amne-…, #arende-…) or
// to something inside one opens it, on load and on later hash changes.
(function () {
  "use strict";
  function open() {
    if (!location.hash) return;
    var t = document.getElementById(decodeURIComponent(location.hash.slice(1)));
    var d = t && t.closest("details.grupp");
    if (d) { d.open = true; t.scrollIntoView(); }
  }
  open();
  window.addEventListener("hashchange", open);
})();

// The extract list in the margin: marks the extract nearest the top of the
// screen. The list works as plain links without this.
(function () {
  "use strict";
  var links = document.querySelectorAll(".utdragslista a");
  if (!links.length || !("IntersectionObserver" in window)) return;
  var byId = {};
  links.forEach(function (a) { byId[a.getAttribute("href").slice(1)] = a; });
  var visible = {};
  function mark() {
    var first = null;
    document.querySelectorAll("section.utdrag").forEach(function (s) {
      if (!first && visible[s.id]) first = s.id;
    });
    links.forEach(function (a) { a.removeAttribute("aria-current"); });
    if (first && byId[first]) {
      byId[first].setAttribute("aria-current", "true");
      var ol = byId[first].closest("ol"), li = byId[first].parentNode;
      if (ol && (li.offsetTop < ol.scrollTop || li.offsetTop > ol.scrollTop + ol.clientHeight - 20)) ol.scrollTop = li.offsetTop - 40;
    }
  }
  var io = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) { visible[e.target.id] = e.isIntersecting; });
    mark();
  }, { rootMargin: "-56px 0px -55% 0px" });
  document.querySelectorAll("section.utdrag").forEach(function (s) { io.observe(s); });
})();
