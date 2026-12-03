#!/usr/bin/env python3
"""Generates static pre-rendered /fr/, /es/, and /de/ landing pages inside
family-gift-manager-site from site/index.html + site/assets/data/landing-content.json.

Keeps all multilingual marketing SEO 100% self-contained in family-gift-manager-site.

Usage:
    python3 scripts/build_localized_pages.py
"""
from __future__ import annotations

import html
import json
from pathlib import Path
import re

REPO_ROOT = Path(__file__).resolve().parent.parent
SITE_DIR = REPO_ROOT / "site"
INDEX_HTML = SITE_DIR / "index.html"
LANDING_JSON = SITE_DIR / "assets" / "data" / "landing-content.json"
ORIGIN = "https://familygiftregistry.app"

LANG_META = {
    "fr": {
        "og_locale": "fr_FR",
        "title": "Family Gift Lists — Listes de cadeaux en famille sans spoilers ni doublons",
        "og_alt": "Family Gift Lists — Listes de cadeaux familiales sans spoilers",
        "app_desc": (
            "Listes de cadeaux familiales privées et hébergées au Royaume-Uni, sans spoilers ni doublons. "
            "Cagnottes, tirage Secret Santa, mode Anti-Spoiler, budgets privés, liens magiques pour les grands-parents et lettres au Père Noël."
        ),
    },
    "es": {
        "og_locale": "es_ES",
        "title": "Family Gift Lists — Listas de regalos en familia sin spoilers ni duplicados",
        "og_alt": "Family Gift Lists — Listas de regalos familiares sin spoilers",
        "app_desc": (
            "Listas de regalos familiares privadas y alojadas en el Reino Unido, sin spoilers ni regalos repetidos. "
            "Regalos en grupo, Amigo Invisible, modo Anti-Spoilers, presupuestos privados, enlaces mágicos para abuelos y cartas a Papá Noel."
        ),
    },
    "de": {
        "og_locale": "de_DE",
        "title": "Family Gift Lists — Gemeinsame Familien-Wunschzettel ohne Spoiler",
        "og_alt": "Family Gift Lists — Spoilerfreie Familien-Wunschzettel",
        "app_desc": (
            "Private, im Vereinigten Königreich gehostete Familien-Wunschzettel ohne Spoiler oder doppelte Geschenke. "
            "Gruppengeschenke, Wichteln, Spoiler-Schutz, private Budgets, Gäste-Links für Großeltern und Weihnachtsbriefe."
        ),
    },
}


def render_localized_page(template_html: str, lang: str, d: dict[str, str]) -> str:
    meta = LANG_META[lang]
    canonical = f"{ORIGIN}/{lang}/"
    out = template_html

    # 1. <html lang="...">
    out = re.sub(r'<html\s+lang="[^"]*"', f'<html lang="{lang}"', out, count=1)

    # 2. <title>
    out = re.sub(
        r"<title>.*?</title>",
        f"<title>{html.escape(meta['title'])}</title>",
        out,
        count=1,
        flags=re.S,
    )

    # 3. Canonical & Open Graph URL / locale / title / alt
    out = out.replace(
        f'<link rel="canonical" href="{ORIGIN}/">',
        f'<link rel="canonical" href="{canonical}">',
        1,
    )
    out = out.replace(
        '<meta property="og:locale" content="en_GB">',
        f'<meta property="og:locale" content="{meta["og_locale"]}">',
        1,
    )
    out = out.replace(
        f'<meta property="og:locale:alternate" content="{meta["og_locale"]}">',
        '<meta property="og:locale:alternate" content="en_GB">',
        1,
    )
    out = re.sub(
        r'<meta\s+property="og:title"\s+content="[^"]*">',
        f'<meta property="og:title" content="{html.escape(meta["title"], quote=True)}">',
        out,
        count=1,
    )
    out = re.sub(
        r'<meta\s+property="og:url"\s+content="[^"]*">',
        f'<meta property="og:url" content="{canonical}">',
        out,
        count=1,
    )
    out = re.sub(
        r'<meta\s+property="og:image:alt"\s+content="[^"]*">',
        f'<meta property="og:image:alt" content="{html.escape(meta["og_alt"], quote=True)}">',
        out,
        count=1,
    )
    out = re.sub(
        r'<meta\s+name="twitter:title"\s+content="[^"]*">',
        f'<meta name="twitter:title" content="{html.escape(meta["title"], quote=True)}">',
        out,
        count=1,
    )

    # 4. Pre-bake all data-i18n leaf elements
    tag_re = re.compile(
        r'(<(?P<tag>[a-zA-Z0-9]+)\b[^>]*\bdata-i18n="(?P<key>[A-Za-z0-9_]+)"[^>]*>)(?P<body>[^<]*)(</(?P=tag)>)'
    )

    def _repl_tag(m: re.Match[str]) -> str:
        key = m.group("key")
        if key not in d:
            return m.group(0)
        return f"{m.group(1)}{html.escape(d[key], quote=False)}{m.group(5)}"

    out = tag_re.sub(_repl_tag, out)

    # 5. Pre-bake all data-i18n-content meta tags (description, og:description, twitter:description)
    meta_re = re.compile(
        r'(<meta\b[^>]*\bdata-i18n-content="(?P<key>[A-Za-z0-9_]+)"[^>]*\bcontent=")([^"]*)(")'
    )

    def _repl_meta(m: re.Match[str]) -> str:
        key = m.group("key")
        if key not in d:
            return m.group(0)
        return f"{m.group(1)}{html.escape(d[key], quote=True)}{m.group(4)}"

    out = meta_re.sub(_repl_meta, out)

    # 5b. Strip data-i18n* attributes from static localized pages so future English-only
    # cache-bust runs never overwrite French/Spanish/German pre-baked copy.
    out = re.sub(r'\s+data-i18n="[A-Za-z0-9_]+"', "", out)
    out = re.sub(r'\s+data-i18n-content="[A-Za-z0-9_]+"', "", out)

    # 6. Pre-select the active language in both <select data-lang-select> dropdowns
    out = out.replace(f'<option value="{lang}">', f'<option value="{lang}" selected>')

    # 7. Localize JSON-LD @graph (SoftwareApplication description + FAQPage Q&As + WebPage url/lang)
    def _localize_ld(m: re.Match[str]) -> str:
        try:
            data = json.loads(m.group(1).strip())
        except Exception:
            return m.group(0)
        graph = data.get("@graph")
        if not isinstance(graph, list):
            return m.group(0)
        for node in graph:
            ntype = node.get("@type")
            if ntype == "SoftwareApplication":
                node["url"] = canonical
                node["inLanguage"] = lang
                node["description"] = meta["app_desc"]
            elif ntype == "FAQPage":
                node["@id"] = f"{canonical}#faq"
                node["inLanguage"] = lang
                node["mainEntity"] = [
                    {
                        "@type": "Question",
                        "name": d.get(f"lpFaq{i}Q", ""),
                        "acceptedAnswer": {
                            "@type": "Answer",
                            "text": d.get(f"lpFaq{i}A", ""),
                        },
                    }
                    for i in (1, 2, 3, 4)
                    if d.get(f"lpFaq{i}Q") and d.get(f"lpFaq{i}A")
                ]
        return (
            '<script type="application/ld+json">\n'
            + json.dumps(data, ensure_ascii=False, indent=2)
            + "\n  </script>"
        )

    out = re.sub(
        r'<script\s+type="application/ld\+json">(.*?)</script>',
        _localize_ld,
        out,
        count=1,
        flags=re.S | re.I,
    )

    return out


def main() -> int:
    template = INDEX_HTML.read_text(encoding="utf-8")
    payload = json.loads(LANDING_JSON.read_text(encoding="utf-8"))
    locales = payload.get("locales", {})

    for lang in ("fr", "es", "de"):
        d = locales.get(lang)
        if not d:
            raise RuntimeError(f"Missing locale '{lang}' in {LANDING_JSON}")
        target_dir = SITE_DIR / lang
        target_dir.mkdir(parents=True, exist_ok=True)
        target_file = target_dir / "index.html"
        rendered = render_localized_page(template, lang, d)
        target_file.write_text(rendered, encoding="utf-8")
        print(f"Generated {target_file.relative_to(REPO_ROOT)} ({len(rendered)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
