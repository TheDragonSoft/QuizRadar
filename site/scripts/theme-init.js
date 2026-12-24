/* Synchronous anti-FOUC 3-theme bootstrap (Obsidian Night / Solar Dawn / Pitch Black). */
(function () {
  var param = null;
  try {
    param = new URLSearchParams(window.location.search).get("theme");
  } catch (_) {}
  var saved = null;
  try {
    saved = window.localStorage.getItem("quizradar_theme");
  } catch (_) {}
  function isValid(t) {
    return t === "dawn" || t === "night" || t === "pitch";
  }
  var theme = isValid(param)
    ? param
    : isValid(saved)
      ? saved
      : window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches
        ? "dawn"
        : "night";
  document.documentElement.setAttribute("data-theme", theme);
})();
