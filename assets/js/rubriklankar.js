// Copy-link buttons after the headings of analysis pages: a small "#" that
// copies the address of the heading. Added only
// where the clipboard is available; without it the headings keep their ids
// and can still be linked to by hand.
(function () {
  "use strict";
  if (!navigator.clipboard) return;
  document.querySelectorAll("article.analys h2[id], article.analys h3[id]").forEach(function (h) {
    var b = document.createElement("button");
    b.type = "button";
    b.className = "rubriklank";
    b.textContent = "#";
    b.title = "Kopiera länk till rubriken";
    b.setAttribute("aria-label", "Kopiera länk till rubriken");
    b.addEventListener("click", function () {
      var url = location.origin + location.pathname + "#" + h.id;
      navigator.clipboard.writeText(url).then(function () {
        b.textContent = "✓";
        b.title = "Länken är kopierad";
        setTimeout(function () { b.textContent = "#"; b.title = "Kopiera länk till rubriken"; }, 2000);
      });
    });
    h.appendChild(document.createTextNode(" "));
    h.appendChild(b);
  });
})();
