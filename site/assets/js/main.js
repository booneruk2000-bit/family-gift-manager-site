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
})();
