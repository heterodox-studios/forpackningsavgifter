// Consent for visitor statistics (_includes/samtycke.html). The choice is
// kept in localStorage as "ja" or "nej". Google Tag Manager is loaded only
// after "ja", and only when the script tag names a container (the production
// build). Choosing "nej" after "ja" stops analytics storage, removes the
// Google Analytics cookies and takes effect fully on the next page.
(function () {
  "use strict";
  var KEY = "samtycke-statistik";
  var me = document.currentScript;
  var gtmId = me && me.getAttribute("data-gtm");
  var banner = document.getElementById("samtycke");
  if (!banner) return;

  window.dataLayer = window.dataLayer || [];
  function gtag() { window.dataLayer.push(arguments); }
  var loaded = false;

  function get() { try { return localStorage.getItem(KEY); } catch (e) { return null; } }
  function set(v) { try { localStorage.setItem(KEY, v); } catch (e) {} }

  function load() {
    if (loaded || !gtmId) return;
    loaded = true;
    gtag("consent", "default", { analytics_storage: "granted", ad_storage: "denied", ad_user_data: "denied", ad_personalization: "denied" });
    window.dataLayer.push({ "gtm.start": new Date().getTime(), event: "gtm.js" });
    var s = document.createElement("script");
    s.async = true;
    s.src = "https://www.googletagmanager.com/gtm.js?id=" + encodeURIComponent(gtmId);
    document.head.appendChild(s);
  }

  function clearCookies() {
    document.cookie.split(";").forEach(function (c) {
      var name = c.split("=")[0].trim();
      if (!/^_ga/.test(name)) return;
      var host = location.hostname.split(".");
      for (var i = 0; i < host.length - 1; i++) {
        var domain = host.slice(i).join(".");
        document.cookie = name + "=; Max-Age=0; path=/; domain=" + domain;
      }
      document.cookie = name + "=; Max-Age=0; path=/";
    });
  }

  function choose(v) {
    set(v);
    banner.hidden = true;
    if (v === "ja") load();
    else {
      if (loaded) gtag("consent", "update", { analytics_storage: "denied" });
      clearCookies();
    }
  }

  banner.addEventListener("click", function (e) {
    var b = e.target.closest("button[data-val]");
    if (b) choose(b.getAttribute("data-val"));
  });

  // The footer link "Kakor" opens the banner again; without JavaScript it
  // leads to the explanation on /om/.
  var link = document.getElementById("kakval");
  if (link) link.addEventListener("click", function (e) {
    e.preventDefault();
    banner.hidden = false;
    var first = banner.querySelector("button");
    if (first) first.focus();
  });

  var v = get();
  if (v === "ja") load();
  else if (v !== "nej") banner.hidden = false;
})();
