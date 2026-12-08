(() => {
  // Light / Dark theme toggle (matches app.familygiftregistry.app)
  const root = document.documentElement;
  const savedTheme = localStorage.getItem("fgl-theme");
  const prefersDark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;

  if (savedTheme === "dark" || (!savedTheme && prefersDark)) {
    root.classList.add("dark");
  }

  const themeToggle = document.querySelector("[data-theme-toggle]");
  if (themeToggle) {
    themeToggle.addEventListener("click", () => {
      const isDark = root.classList.toggle("dark");
      localStorage.setItem("fgl-theme", isDark ? "dark" : "light");
    });
  }

  // Mobile navigation toggle
  const navToggle = document.querySelector(".nav-toggle");
  const siteNav = document.getElementById("primary-nav");

  if (navToggle && siteNav) {
    navToggle.addEventListener("click", () => {
      const isOpen = siteNav.classList.toggle("open");
      navToggle.setAttribute("aria-expanded", String(isOpen));
    });

    siteNav.querySelectorAll("a").forEach((link) => {
      link.addEventListener("click", () => {
        siteNav.classList.remove("open");
        navToggle.setAttribute("aria-expanded", "false");
      });
    });
  }

  // Print / Save as PDF button on the Privacy Policy page
  const printBtn = document.querySelector("[data-print-policy]");
  if (printBtn) {
    printBtn.addEventListener("click", () => window.print());
  }

  // Highlight active Table of Contents section on scroll
  const tocLinks = Array.from(document.querySelectorAll(".toc-list a[href^='#']"));
  if (tocLinks.length > 0 && "IntersectionObserver" in window) {
    const sections = tocLinks
      .map((link) => document.querySelector(link.getAttribute("href")))
      .filter(Boolean);

    const observer = new IntersectionObserver(
      (entries) => {
        const visible = entries.find((entry) => entry.isIntersecting);
        if (!visible) return;
        const activeId = `#${visible.target.id}`;
        tocLinks.forEach((link) => {
          link.classList.toggle("active", link.getAttribute("href") === activeId);
        });
      },
      { rootMargin: "-90px 0px -70% 0px", threshold: 0 }
    );

    sections.forEach((section) => observer.observe(section));
  }

  // Highlight "Features" nav link green on homepage when selected (#features) or scrolled past hero
  const featuresNavLink = document.querySelector('.site-nav a.nav-link[href="#features"]');
  const featuresSection = document.getElementById("features");
  if (featuresNavLink && featuresSection) {
    const syncFeaturesActive = () => {
      if (window.location.hash === "#features") {
        featuresNavLink.classList.add("active");
        return;
      }
      const rect = featuresSection.getBoundingClientRect();
      const inOrPastFeatures = rect.top <= 120 && rect.bottom > 80;
      featuresNavLink.classList.toggle("active", inOrPastFeatures);
    };
    featuresNavLink.addEventListener("click", () => {
      featuresNavLink.classList.add("active");
    });
    window.addEventListener("hashchange", syncFeaturesActive);
    window.addEventListener("scroll", syncFeaturesActive, { passive: true });
    syncFeaturesActive();
  }

  // Zero-dependency EN/FR/ES/DE landing page language switcher (synced from Family-Gift-Manager)
  const SUPPORTED_LANGS = ["en", "fr", "es", "de"];
  const langSelects = Array.from(document.querySelectorAll("[data-lang-select]"));
  let cachedLocales = null;

  async function loadLandingLocales() {
    if (cachedLocales) return cachedLocales;
    const res = await fetch("/assets/data/landing-content.json", { cache: "no-cache" });
    if (!res.ok) throw new Error("Could not load landing translations");
    const json = await res.json();
    cachedLocales = json.locales || {};
    return cachedLocales;
  }

  async function applyLanguage(lang, persist) {
    const clean = SUPPORTED_LANGS.includes(lang) ? lang : "en";
    if (persist) {
      try {
        localStorage.setItem("fgl-lang", clean);
      } catch {
        // ignore storage restrictions
      }
    }
    langSelects.forEach((sel) => {
      if (sel.value !== clean) sel.value = clean;
    });
    document.documentElement.setAttribute("lang", clean);

    // Static HTML is pre-baked in English; only fetch JSON when switching away from default EN
    // (or switching back to EN after visiting another language)
    if (clean === "en" && !cachedLocales) return;

    try {
      const locales = await loadLandingLocales();
      const dict = locales[clean] || locales.en;
      if (!dict) return;
      document.querySelectorAll("[data-i18n]").forEach((el) => {
        const key = el.getAttribute("data-i18n");
        if (key && dict[key]) {
          el.textContent = dict[key];
        }
      });
      document.querySelectorAll("[data-i18n-content]").forEach((el) => {
        const key = el.getAttribute("data-i18n-content");
        if (key && dict[key]) {
          el.setAttribute("content", dict[key]);
        }
      });
    } catch {
      // Keep pre-rendered English HTML gracefully on any network error
    }
  }

  if (langSelects.length > 0) {
    const path = (window.location.pathname || "/").replace(/index\.html$/, "");
    const isLocalizedLanding =
      path === "/" || path === "/fr/" || path === "/es/" || path === "/de/" || path === "/fr" || path === "/es" || path === "/de";
    const docLang = (document.documentElement.getAttribute("lang") || "en").slice(0, 2).toLowerCase();
    const pageLang = SUPPORTED_LANGS.includes(docLang) ? docLang : "en";

    langSelects.forEach((sel) => {
      sel.value = pageLang;
      sel.addEventListener("change", (e) => {
        const nextLang = SUPPORTED_LANGS.includes(e.target.value) ? e.target.value : "en";
        try {
          localStorage.setItem("fgl-lang", nextLang);
        } catch {
          // ignore storage restrictions
        }
        if (isLocalizedLanding) {
          const targetPath = nextLang === "en" ? "/" : `/${nextLang}/`;
          if (targetPath !== path) {
            window.location.href = targetPath + (window.location.hash || "");
            return;
          }
        } else if (nextLang !== "en") {
          window.location.href = `/${nextLang}/`;
          return;
        }
        applyLanguage(nextLang, true);
      });
    });

    if (isLocalizedLanding) {
      // Keep the pre-rendered URL language intact (important for SEO & direct links to /fr/, /es/, /de/)
      try {
        localStorage.setItem("fgl-lang", pageLang);
      } catch {
        // ignore
      }
    }
  }

  // Cookie-free first-party pageview beacon (zero PII, zero cookies; covers static pages + /blog/)
  try {
    const qs = new URLSearchParams(window.location.search || "");
    const nt = qs.get("notrack");
    if (nt === "1" || nt === "true") {
      localStorage.setItem("fgl_notrack", "1");
    } else if (nt === "0" || nt === "false") {
      localStorage.removeItem("fgl_notrack");
    }
    const host = (window.location.hostname || "").toLowerCase();
    const isLocal = !host || host === "localhost" || host === "127.0.0.1" || host.endsWith(".local");
    const excluded =
      localStorage.getItem("fgl_notrack") === "1" ||
      Boolean(localStorage.getItem("superadmin_token"));
    if (!isLocal && !excluded) {
      const payload = JSON.stringify({
        site: "marketing",
        path: window.location.pathname || "/",
        referrer: document.referrer || "",
        utm_source: (qs.get("utm_source") || "").slice(0, 64),
      });
      const endpoint = "https://api.familygiftregistry.app/api/analytics/pageview";
      if (navigator.sendBeacon) {
        navigator.sendBeacon(endpoint, new Blob([payload], { type: "text/plain" }));
      } else {
        fetch(endpoint, {
          method: "POST",
          headers: { "Content-Type": "text/plain" },
          body: payload,
          keepalive: true,
        }).catch(() => {});
      }
    }
  } catch {
    // never affect page rendering
  }
})();
