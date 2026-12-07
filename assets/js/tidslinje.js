// Progressive enhancement for the timeline filter. Without JavaScript the
// filter links lead to the static page for each track. With it, a click
// filters the list in place and updates the address, so the view can be
// shared and the back button works.
(function () {
  "use strict";
  var nav = document.querySelector(".filter");
  var list = document.querySelector(".tidslinje");
  if (!nav || !list || !window.history || !history.pushState) return;

  var links = nav.querySelectorAll("a[data-spar]");
  var base = links[0].getAttribute("href");

  function show(spar) {
    list.querySelectorAll(":scope > li").forEach(function (li) {
      var tracks = (li.getAttribute("data-spar") || "").split(" ");
      li.hidden = spar !== "" && tracks.indexOf(spar) === -1;
    });
    links.forEach(function (a) {
      if (a.getAttribute("data-spar") === spar) a.setAttribute("aria-current", "page");
      else a.removeAttribute("aria-current");
    });
  }

  // Only the full timeline page holds every entry; on a track page the links
  // keep their ordinary behaviour.
  if (location.pathname.replace(/\/$/, "") !== base.replace(/\/$/, "")) return;

  var initial = new URLSearchParams(location.search).get("spar") || "";
  show(initial);

  nav.addEventListener("click", function (ev) {
    var a = ev.target.closest("a[data-spar]");
    if (!a) return;
    ev.preventDefault();
    var spar = a.getAttribute("data-spar");
    show(spar);
    history.pushState({ spar: spar }, "", spar ? base + "?spar=" + spar : base);
  });

  window.addEventListener("popstate", function () {
    show(new URLSearchParams(location.search).get("spar") || "");
  });
})();
