/* Synchronous anti-FOUC theme bootstrap (strict CSP external script). */
(function () {
  var param = null;
  try {
    param = new URLSearchParams(window.location.search).get("theme");
  } catch (_) {}
  var saved = null;
  try {
    saved = window.localStorage.getItem("quizradar_theme");
  } catch (_) {}
  var theme =
    param === "dawn" || param === "night"
      ? param
      : saved === "dawn" || saved === "night"
        ? saved
        : window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
          ? "dawn"
          : "night";
  document.documentElement.setAttribute("data-theme", theme);
})();
