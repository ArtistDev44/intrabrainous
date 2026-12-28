// @ts-check
import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';
import { siteValidation } from './src/integrations/site.ts';
import { socialImages } from './src/integrations/social-images.ts';
import { createIndexing } from './src/integrations/indexing.ts';

const indexing = createIndexing();

// Déploiement GitHub Pages depuis le repo « intrabrainous » (le site vit dans site/).
// URL publique : https://ArtistDev44.github.io/intrabrainous/
// `base` doit correspondre au nom du repo GitHub : Pages sert le site sous /<repo>/.
export default defineConfig({
  site: 'https://ArtistDev44.github.io',
  base: '/intrabrainous',
  trailingSlash: 'always',
  i18n: {
    defaultLocale: 'fr',
    locales: ['fr', 'en'],
    routing: { prefixDefaultLocale: false },
  },
  integrations: [
    siteValidation(),
    indexing.collect,
    socialImages(),
    sitemap({
      filter: indexing.filter,
      customPages: indexing.sitemapPages,
      // Codes hreflang alignés sur le <head> HTML (fr / en / x-default) :
      // le site vise tous les francophones / anglophones, pas une région.
      i18n: { defaultLocale: 'fr', locales: { fr: 'fr', en: 'en' } },
      // @astrojs/sitemap ne génère pas x-default : on l'ajoute ici, pointant
      // vers l'alternate FR (locale par défaut), comme dans le <head> HTML.
      serialize: (item) => {
        const links = item.links;
        if (!links || links.some((link) => link.lang === 'x-default')) return item;
        const fr = links.find((link) => link.lang === 'fr');
        return fr ? { ...item, links: [...links, { url: fr.url, lang: 'x-default' }] } : item;
      },
    }),
    indexing.finalize,
  ],
});
