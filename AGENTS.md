# The download is always the latest release

Portly is downloaded from this fork's GitHub Releases. Link `https://github.com/yishu-ziyu/what-the-port/releases/latest` (or the site's `/download` redirect), never a versioned archive. Never commit app builds, DMGs or `public/updates/`.

# Branding and attribution

The product is 清快 (Chinese) / Portly (English), an independent fork of Tom John's WhatThePort under MIT. Keep the upstream credit in the site footer, the app's About pane, `NOTICE.md`, `LICENSES/MIT.txt` and `UPSTREAM_README.md`. Internal names (the `WhatThePort/` folder, executable, bundle id `com.whattheport.app.local.zh`, `wtp`) stay unchanged so granted macOS permissions and scripts keep working.

# Keep the marketing demo in sync with the product

The native macOS app is the source of truth for product UI and behavior. Whenever a change affects a screen, control, label, visual style, or interaction represented on the marketing website, update the website in the **same change**. Do not leave the marketing demo showing an older version of the product.

- Compare `WhatThePort/Sources/WhatThePort/UI/` (especially `ServersView.swift`, `ServerDetailView.swift`, `Components.swift`, and `Theme.swift`) with `app/components/App.tsx`, `icons.tsx`, `servers.ts`, and `landing.module.css`.
- Mirror layout, typography, colors, formatting, states, and interactions. Keep demo data deterministic and external/destructive actions simulated; never operate on the visitor's real processes or sessions.
- The site is bilingual: Chinese at `/`, English at `/en`. Copy is written as `t('中文', 'English')` pairs (`app/components/i18n.tsx`); add both every time. Demo text mirrors the zh-Hans and en app strings. Terminal/`wtp` output stays English in both.
- Update affected marketing copy in `Copy.tsx` and `README.md`, the product overview agents read in `content/whattheport.md` (served as `/index.md` and in `/llms.txt`), and any guide in `content/guides/` that describes the changed behavior. Refresh affected product screenshots in `docs/images/` and any referenced product images in `public/` when their depicted UI changes. Do not replace unrelated artwork or rebuild the downloadable app for a demo-only change.
- Verify every affected demo view and interaction in a browser on desktop and mobile, check for console errors, and run `npm run build`. Save review screenshots in `.context/`.
- If a product change has no marketing equivalent, state that briefly in the change description instead of inventing a new marketing screen.

# Guides and agent-readable pages

Articles live in `content/guides/*.md` (frontmatter: `title`, `description`, `published`, `updated`, `order`, `keywords`) and render at `/guides/<slug>`. Every page is also served as Markdown (`/index.md`, `/guides.md`, `/guides/<slug>.md`, or any page with `Accept: text/markdown`), and listed in `/llms.txt`, `/llms-full.txt` and `/sitemap.xml`, all generated from `content/`. Test every shell command in a guide on a Mac before publishing it, and keep claims about WhatThePort in line with the app's defaults in `Preferences.swift` and `ServerMonitor.swift`.
