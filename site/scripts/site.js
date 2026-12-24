/* Progressive enhancement for QuizRadar static site (strict CSP, textContent-only DOM). */
(function () {
  "use strict";

  var RELEASE_DL_PREFIX = "https://github.com/TheDragonSoft/QuizRadar/releases/download/";
  var RELEASE_API = "https://api.github.com/repos/TheDragonSoft/QuizRadar/releases/latest";

  function currentTheme() {
    var attr = document.documentElement.getAttribute("data-theme");
    return attr === "dawn" ? "dawn" : "night";
  }

  function applyTheme(theme, persist) {
    var next = theme === "dawn" ? "dawn" : "night";
    document.documentElement.setAttribute("data-theme", next);
    if (persist) {
      try {
        window.localStorage.setItem("quizradar_theme", next);
      } catch (_) {}
    }
    document.querySelectorAll("[data-theme-choice]").forEach(function (btn) {
      var val = btn.getAttribute("data-theme-choice");
      btn.setAttribute("aria-pressed", val === next ? "true" : "false");
    });
    var stageLabel = document.querySelector("[data-stage-theme]");
    if (stageLabel) {
      stageLabel.textContent = next === "dawn" ? "Solar Dawn" : "Obsidian Night";
    }
  }

  function initThemeSwitcher() {
    applyTheme(currentTheme(), false);
    document.querySelectorAll("[data-theme-choice]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        applyTheme(btn.getAttribute("data-theme-choice") || "night", true);
      });
    });
  }

  function initTablists() {
    document.querySelectorAll('[role="tablist"]').forEach(function (tablist) {
      var tabs = Array.prototype.slice.call(tablist.querySelectorAll('[role="tab"]'));
      function selectTab(tab) {
        tabs.forEach(function (t) {
          var active = t === tab;
          t.setAttribute("aria-selected", active ? "true" : "false");
          t.setAttribute("tabindex", active ? "0" : "-1");
          var panelId = t.getAttribute("aria-controls");
          var panel = panelId ? document.getElementById(panelId) : null;
          if (panel) panel.hidden = !active;
        });
      }
      tabs.forEach(function (tab, idx) {
        tab.addEventListener("click", function () {
          selectTab(tab);
        });
        tab.addEventListener("keydown", function (ev) {
          var nextIdx = null;
          if (ev.key === "ArrowRight") nextIdx = (idx + 1) % tabs.length;
          else if (ev.key === "ArrowLeft") nextIdx = (idx - 1 + tabs.length) % tabs.length;
          else if (ev.key === "Home") nextIdx = 0;
          else if (ev.key === "End") nextIdx = tabs.length - 1;
          if (nextIdx !== null) {
            ev.preventDefault();
            selectTab(tabs[nextIdx]);
            tabs[nextIdx].focus();
          }
        });
      });
    });
  }

  function initEscapeMenus() {
    document.addEventListener("keydown", function (ev) {
      if (ev.key !== "Escape") return;
      var active = document.activeElement;
      document.querySelectorAll("details[open]").forEach(function (el) {
        var hadFocus = active && el.contains(active);
        el.removeAttribute("open");
        if (hadFocus) {
          var summary = el.querySelector(":scope > summary");
          if (summary && typeof summary.focus === "function") summary.focus();
        }
      });
    });
  }

  function detectOs() {
    var ua = (navigator.userAgent || "").toLowerCase();
    if (ua.indexOf("android") !== -1) return "android";
    if (ua.indexOf("windows") !== -1) return "windows";
    return "other";
  }

  function initOsHighlight() {
    var os = detectOs();
    var heroCta = document.querySelector("[data-hero-download]");
    if (heroCta) {
      if (os === "windows") heroCta.textContent = "Download for Windows x64";
      else if (os === "android") heroCta.textContent = "Download Android APK";
    }
    if (os === "windows" || os === "android") {
      var card = document.querySelector('[data-platform-card="' + os + '"]');
      var badge = document.querySelector('[data-platform-badge="' + os + '"]');
      if (card) card.classList.add("panel-highlight");
      if (badge) badge.hidden = false;
    }
  }

  function formatBytes(bytes) {
    if (typeof bytes !== "number" || !isFinite(bytes) || bytes <= 0) return "\u2014";
    return (bytes / (1024 * 1024)).toFixed(1) + " MB";
  }

  function safeReleaseUrl(url) {
    if (typeof url !== "string") return null;
    if (url.indexOf(RELEASE_DL_PREFIX) !== 0) return null;
    if (url.indexOf("..") !== -1) return null;
    return url;
  }

  function initReleaseMetadata() {
    var versionEls = document.querySelectorAll("[data-release-version]");
    if (!versionEls.length || typeof window.fetch !== "function") return;

    window
      .fetch(RELEASE_API, { headers: { Accept: "application/vnd.github+json" } })
      .then(function (res) {
        return res.ok ? res.json() : null;
      })
      .then(function (data) {
        if (!data || typeof data.tag_name !== "string") return;
        var tag = data.tag_name.trim();
        versionEls.forEach(function (el) {
          el.textContent = tag;
        });
        var dateEl = document.querySelector("[data-release-date]");
        if (dateEl && typeof data.published_at === "string") {
          var parsedDate = new Date(data.published_at);
          if (!isNaN(parsedDate.getTime())) {
            dateEl.textContent = new Intl.DateTimeFormat("en-US", {
              month: "short",
              day: "numeric",
              year: "numeric",
              timeZone: "UTC"
            }).format(parsedDate);
          } else {
            dateEl.textContent = "\u2014";
          }
        }
        var assets = Array.isArray(data.assets) ? data.assets : [];
        var hasWinInstaller = false;
        assets.forEach(function (asset) {
          if (!asset || typeof asset.name !== "string") return;
          var href = safeReleaseUrl(asset.browser_download_url);
          if (/^QuizRadar-[A-Za-z0-9._-]+-windows-x64-setup\.exe$/i.test(asset.name)) {
            hasWinInstaller = true;
            var winLink = document.querySelector("[data-download-windows]");
            var winSize = document.querySelector("[data-size-windows]");
            var winFile = document.querySelector("[data-file-windows]");
            var winCmd = document.getElementById("cmd-win-sha");
            if (winLink && href) winLink.setAttribute("href", href);
            if (winSize) winSize.textContent = formatBytes(asset.size);
            if (winFile) winFile.textContent = asset.name;
            if (winCmd) winCmd.textContent = "Get-FileHash .\\" + asset.name + " -Algorithm SHA256";
          } else if (/^QuizRadar-[A-Za-z0-9._-]+-windows-x64\.zip$/i.test(asset.name)) {
            var zipLink = document.querySelector("[data-download-windows-zip]");
            if (zipLink && href) zipLink.setAttribute("href", href);
            if (!hasWinInstaller) {
              var fbLink = document.querySelector("[data-download-windows]");
              var fbSize = document.querySelector("[data-size-windows]");
              var fbFile = document.querySelector("[data-file-windows]");
              var fbCmd = document.getElementById("cmd-win-sha");
              if (fbLink && href) fbLink.setAttribute("href", href);
              if (fbSize) fbSize.textContent = formatBytes(asset.size);
              if (fbFile) fbFile.textContent = asset.name;
              if (fbCmd) fbCmd.textContent = "Get-FileHash .\\" + asset.name + " -Algorithm SHA256";
            }
          } else if (/^QuizRadar-[A-Za-z0-9._-]+-android-arm64\.apk$/i.test(asset.name)) {
            var apkLink = document.querySelector("[data-download-android]");
            var apkSize = document.querySelector("[data-size-android]");
            var apkFile = document.querySelector("[data-file-android]");
            if (apkLink && href) apkLink.setAttribute("href", href);
            if (apkSize) apkSize.textContent = formatBytes(asset.size);
            if (apkFile) apkFile.textContent = asset.name;
          } else if (asset.name === "SHA256SUMS.txt") {
            var sumLink = document.querySelector("[data-download-checksums]");
            if (sumLink && href) sumLink.setAttribute("href", href);
          }
        });
      })
      .catch(function () {});
  }

  function initCopyButtons() {
    var live = document.querySelector("[data-copy-live]");
    document.querySelectorAll("[data-copy-target]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var id = btn.getAttribute("data-copy-target");
        var target = id ? document.getElementById(id) : null;
        if (!target || !navigator.clipboard) return;
        navigator.clipboard
          .writeText((target.textContent || "").trim())
          .then(function () {
            var prev = btn.textContent;
            btn.textContent = "Copied";
            if (live) live.textContent = "Command copied to clipboard.";
            window.setTimeout(function () {
              btn.textContent = prev || "Copy";
            }, 1800);
          })
          .catch(function () {});
      });
    });
  }

  initThemeSwitcher();
  initTablists();
  initEscapeMenus();
  initOsHighlight();
  initReleaseMetadata();
  initCopyButtons();
})();
