/* Synchronous anti-FOUC 2-theme bootstrap (Obsidian Night pure-black / Solar Dawn). */
(function () {
  var param = null;
  try {
    param = new URLSearchParams(window.location.search).get("theme");
  } catch (_) {}
  var saved = null;
  try {
    saved = window.localStorage.getItem("quizradar_theme");
  } catch (_) {}
  function normalize(t) {
    if (t === "dawn") return "dawn";
    if (t === "night" || t === "pitch") return "night";
    return null;
  }
  var theme =
    normalize(param) ||
    normalize(saved) ||
    (window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
      ? "dawn"
      : "night");
  document.documentElement.setAttribute("data-theme", theme);
})();
