import type { ModInfo, Person } from './lib/seo.ts';

export interface SiteConfig {
  /** Nom du site : suffixe les titres des pages internes et ouvre le titre de l'accueil. */
  name: string;
  /** Crédité dans les données structurées (JSON-LD). */
  author?: Person | undefined;
  /** Génère une carte 1200×630 pour chaque page sans image manuelle. */
  socialImages: boolean;
  /** Le mod présenté par le site (données structurées SoftwareApplication). */
  mod?: ModInfo | undefined;
  /** TODO : URL de la page Steam Workshop quand le mod sera publié ('#' = pas encore publié). */
  workshopUrl: string;
  /** Page où signaler un bug (issues GitHub, discussion Steam) ; '#' = pas encore de lien. */
  feedbackUrl: string;
  /** Adresse du dépôt GitHub (icône du header) ; '#' = pas encore de lien. */
  githubUrl: string;
}

export const siteConfig: SiteConfig = {
  name: 'Zombie Mode - Intrabrainous',
  author: { name: 'Guillaume', url: 'https://github.com/ArtistDev44' },
  socialImages: false,
  mod: {
    name: 'Zombie Mode - Intrabrainous',
    version: '0.10.0',
    category: 'Game modification',
    os: 'Intravenous 2 (Steam)',
  },
  workshopUrl: '#',
  feedbackUrl: 'https://github.com/ArtistDev44/intrabrainous/issues',
  githubUrl: 'https://github.com/ArtistDev44/intrabrainous',
};
