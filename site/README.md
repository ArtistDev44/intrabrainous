# Zombie Mode - Intrabrainous — site vitrine

Site **one-page FR/EN** de présentation du mod **Zombie Mode - Intrabrainous** (survie zombie pour **Intravenous 2**, Steam appid 2608270). Générateur : [Astro](https://astro.build) 7, site 100 % statique. Base : [Astro Minimal Template](https://github.com/cevdetch/astro-minimal-template) de cevdet (MIT), dont le site réutilise le plumbing SEO (canonical, Open Graph, JSON-LD, sitemap, robots.txt, cartes OG générées, vérifications au build), étendu ici avec l'i18n FR/EN (hreflang, og:locale) et un nœud JSON-LD `SoftwareApplication` pour le mod.

**Emplacement** : ce dossier est `site/` du repo **intrabrainous** — le code du mod (Lua) et le site sont versionnés ensemble dans le même repo GitHub, et GitHub Pages déploie le site depuis ce repo. Cahier des charges initial : [PROMPT.md](./PROMPT.md).

## Commandes

```bash
cd ~/Perso/intrabrainous/site
npm install        # installer les dépendances (Node ≥ 24.8)
npm run dev        # serveur de dev → http://localhost:4321/intrabrainous/
npm run build      # build statique dans dist/ (+ vérifications SEO du template)
npm run preview    # prévisualiser le build → http://localhost:4321/intrabrainous/
npx tsc --noEmit   # vérification de types (voir note astro check plus bas)
```

> L'URL de dev inclut le préfixe `/intrabrainous/` parce que `base` est configuré dans
> `astro.config.mjs` pour correspondre à l'URL GitHub Pages — ce que tu vois en
> local correspond ainsi aux chemins de production.

| Page | URL locale | URL publique (après déploiement) |
| --- | --- | --- |
| FR | http://localhost:4321/intrabrainous/ | https://ArtistDev44.github.io/intrabrainous/ |
| EN | http://localhost:4321/intrabrainous/en/ | https://ArtistDev44.github.io/intrabrainous/en/ |

## Structure

- `src/i18n/fr.ts` / `src/i18n/en.ts` — **tous les textes** du site (FR à la racine, EN sur `/en/`), mêmes clés des deux côtés
- `src/data/images.ts` — manifeste des captures (noms de fichiers + textes `alt` FR/EN)
- `src/assets/screenshots/` — dépose tes captures ici (voir le README de ce dossier)
- `src/styles/pixel.css` — palette vert/noir, typographies pixel, effets CRT
- `src/config.ts` — nom du site, auteur, infos du mod (version), URL Workshop
- `src/lib/seo.ts`, `src/lib/structured-data.ts` — moteur SEO
- `astro.config.mjs` — `site`, `base: '/intrabrainous'`, i18n, sitemap
- `../.github/workflows/deploy-site.yml` — déploiement GitHub Pages (à la racine du repo)

## Ajouter tes captures d'écran

1. Prends tes captures en jeu (1920×1080).
2. Dépose-les dans `src/assets/screenshots/` avec les noms du manifeste : `hero.png`, `quarantaine-01…03.png`, `antidote-01…03.png`, `zombies-01.png`, `galerie-01…06.png`.
3. Affine les textes `alt` dans `src/data/images.ts` (génériques pour l'instant).
4. `npm run build` — les placeholders sont remplacés automatiquement et les images optimisées (AVIF/WebP) via `astro:assets`.

Tant qu'un fichier est absent, un placeholder « Screenshot à venir — nom.png » s'affiche à sa place.

## SEO

- Titres et meta descriptions par langue : `meta.title` / `meta.description` dans `src/i18n/*.ts`.
- `hreflang` fr / en / x-default et `og:locale` (+ alternate) dans le `<head>` (voir `src/layouts/Layout.astro`).
- JSON-LD : `WebSite` + `SoftwareApplication` (nom, version 0.10.0 — modifiables dans `src/config.ts`).
- Sitemap multilingue (`@astrojs/sitemap` avec option `i18n`) et `robots.txt` générés au build.
- Cartes Open Graph 1200×630 **générées au build** pour chaque page (`socialImages: true` dans `src/config.ts`). Pour utiliser une vraie capture en image OG : passe `image={{ src: '/intrabrainous/og-image.png', alt: '...' }}` au `<Layout>` de la page (fichier posé dans `public/`).

## Déploiement GitHub Pages (depuis le repo intrabrainous)

1. La configuration est déjà renseignée pour ce repo :
   - `site/astro.config.mjs` : `site: 'https://ArtistDev44.github.io'` et `base: '/intrabrainous'` (à adapter si le repo change de nom ou de compte).
   - `site/src/config.ts` : `author.url`, `feedbackUrl` et `githubUrl` pointent déjà vers le compte ArtistDev44 ; reste `workshopUrl` à renseigner quand le mod sera publié sur le Workshop.
2. Pousse le repo sur GitHub (branche `main`) — le site et le mod y sont ensemble.
3. Sur GitHub : **Settings → Pages → Source : GitHub Actions**.
4. Le workflow `.github/workflows/deploy-site.yml` build `site/` et déploie `site/dist/` à chaque push sur `main` qui touche `site/` (les commits du mod seul ne redéploient pas le site). Pour déployer depuis une autre branche, ajoute son nom dans `branches:` du workflow.
5. URL publique : `https://ArtistDev44.github.io/intrabrainous/` (FR) et `.../intrabrainous/en/` (EN).

> **Note `astro check`** : `npm run check` plante actuellement dans cet environnement à cause d'une incompatibilité de l'outillage `@astrojs/check` / `@astrojs/language-server` (erreur interne `convertToTsx is not a function`, indépendante du code du site, reproduite avec plusieurs versions d'Astro). En attendant un correctif en amont, utilise `npx tsc --noEmit` (passe sans erreur sur ce projet). Le build, lui, fonctionne et inclut les vérifications SEO du template.

## Personnalisation rapide

- **Textes** : `src/i18n/fr.ts` et `src/i18n/en.ts`.
- **Couleurs / style** : variables CSS en tête de `src/styles/pixel.css`.
- **Changelog (section Dev)** : `dev.changelog` dans les dictionnaires.
- **Icônes** : identité pixel vert/noir (`icon.svg` + PNG 192/512/apple-touch générés) ; seul `favicon.ico` reste celui du template — remplace-le si tu veux.

## Licence

Code du site (dossier `site/`) : MIT (hérité du template). La notice MIT d'origine est conservée dans `site/LICENSE` — garde-la si tu distribues le code. Textes et captures du mod : les tiennes. Le reste du repo (mod Lua) suit ses propres règles.
