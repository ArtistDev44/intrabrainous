import { en } from './en.ts';
import { fr, type Dictionary } from './fr.ts';

export type Locale = 'fr' | 'en';
export const locales: Locale[] = ['fr', 'en'];
export const defaultLocale: Locale = 'fr';

export const dictionaries: Record<Locale, Dictionary> = { fr, en };

export function getDictionary(locale: Locale): Dictionary {
  return dictionaries[locale] ?? fr;
}

/** Base normalisée : '' ou '/repo' (sans slash final). */
function basePrefix(base: string): string {
  if (!base || base === '/') return '';
  return base.endsWith('/') ? base.slice(0, -1) : base;
}

/**
 * Chemin de la même page dans une autre langue.
 * Convention du site : FR à la racine, EN préfixé par /en/.
 * TODO : si le site gagne des pages internes, étendre ce mapping.
 */
export function alternatePathname(pathname: string, base: string, target: Locale): string {
  const b = basePrefix(base);
  let rest = pathname.startsWith(b) ? pathname.slice(b.length) : pathname;
  if (!rest.startsWith('/')) rest = `/${rest}`;
  const isEn = rest === '/en' || rest.startsWith('/en/');
  const bare = isEn ? rest.replace(/^\/en(?=\/|$)/, '') || '/' : rest;
  if (target === 'en') return `${b}/en${bare === '/' ? '/' : bare}`;
  return `${b}${bare}`;
}

export interface Alternate {
  hreflang: string;
  href: string;
}

/** Alternates hreflang (fr, en, x-default) pour la page courante. */
export function getAlternates(site: URL, base: string, pathname: string): Alternate[] {
  const frHref = new URL(alternatePathname(pathname, base, 'fr'), site).href;
  const enHref = new URL(alternatePathname(pathname, base, 'en'), site).href;
  return [
    { hreflang: 'fr', href: frHref },
    { hreflang: 'en', href: enHref },
    { hreflang: 'x-default', href: frHref },
  ];
}

export const ogLocales: Record<Locale, string> = { fr: 'fr_FR', en: 'en_US' };
