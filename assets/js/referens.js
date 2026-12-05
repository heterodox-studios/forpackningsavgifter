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
