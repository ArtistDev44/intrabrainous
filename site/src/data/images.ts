import type { Locale } from '../i18n/index.ts';

/**
 * Manifeste des captures d'écran du site.
 *
 * Pour ajouter une image : dépose le fichier dans src/assets/screenshots/
 * avec le nom `file` ci-dessous — il remplace automatiquement le placeholder,
 * sans toucher aux composants. Affine les textes `alt` au moment de l'ajout.
 */
export interface ImageSpec {
  id: string;
  /** Nom du fichier attendu dans src/assets/screenshots/. */
  file: string;
  section: 'hero' | 'quarantaine' | 'antidote' | 'zombies' | 'galerie';
  /**
   * Contexte d'affichage : pilote les `widths`/`sizes` du srcset et la réserve
   * d'espace du placeholder (correspondance dans src/lib/screenshots.ts) :
   * - 'full'    : pleine largeur du conteneur (~1060 px) — héros, figure large ;
   * - 'card'    : carte de .cartes-maps (~470 px max, pleine largeur sur mobile) ;
   * - 'gallery' : grille .galerie (~260–340 px selon les colonnes).
   */
  display: 'hero' | 'full' | 'card' | 'gallery';
  /**
   * Dimensions attendues du fichier source, utilisées pour réserver le bon
   * ratio dans le placeholder (anti-CLS). Défaut : 1920×1080 (captures en jeu,
   * voir PROMPT.md §8) — ne renseigner que si une capture diffère.
   * Pour les images réelles, astro:assets émet width/height depuis le fichier.
   */
  width?: number;
  height?: number;
  alt: Record<Locale, string>;
  legend?: Record<Locale, string>;
}

export const images: ImageSpec[] = [
  {
    id: 'hero',
    file: 'hero.png',
    section: 'hero',
    display: 'hero',
    /** Key art carrée (1024×1024) — copie exacte de dead_signal/preview.png,
        image approuvée par l'auteur (exception de tools/provenance.py). */
    width: 1024,
    height: 1024,
    alt: {
      fr: 'Key art du mod Zombie Mode - Intrabrainous : deux survivants dos à dos dans une ville nocturne néon, face à une horde de zombies',
      en: 'Zombie Mode - Intrabrainous key art: two survivors back to back in a neon night city, facing a zombie horde',
    },
  },
  {
    id: 'quarantaine-01',
    file: 'quarantaine-01.png',
    section: 'quarantaine',
    display: 'card',
    alt: {
      fr: 'QUARANTAINE : la horde force une porte, les planches lâchent',
      en: 'QUARANTAINE: the horde forcing a door as the planks give way',
    },
  },
  {
    id: 'antidote-01',
    file: 'antidote-01.png',
    section: 'antidote',
    display: 'card',
    alt: {
      fr: 'ANTIDOTE : un barrage militaire débordé par les infectés (vue de la carte)',
      en: 'ANTIDOTE: a military roadblock overrun by the infected (map view)',
    },
  },
  {
    id: 'galerie-01',
    file: 'galerie-01.png',
    section: 'galerie',
    display: 'gallery',
    alt: {
      fr: 'La porte est tombée, les infectés entrent dans la maison',
      en: 'The door is down and the infected are pushing into the house',
    },
  },
  {
    id: 'galerie-02',
    file: 'galerie-02.png',
    section: 'galerie',
    display: 'gallery',
    alt: {
      fr: 'Une meute d’infectés pâles dans le brouillard',
      en: 'A pack of pale infected in the fog',
    },
  },
  {
    id: 'galerie-03',
    file: 'galerie-03.png',
    section: 'galerie',
    display: 'gallery',
    alt: {
      fr: 'Des infectés qui se referment de tous les côtés',
      en: 'Infected closing in from every side',
    },
  },
  {
    id: 'galerie-04',
    file: 'galerie-04.png',
    section: 'galerie',
    display: 'gallery',
    alt: {
      fr: 'ANTIDOTE : un poste de secours abandonné, ambulances et corps (vue de la carte)',
      en: 'ANTIDOTE: an abandoned aid post, ambulances and bodies (map view)',
    },
  },
];

/** Images affichées dans la galerie. */
export function galleryImages(): ImageSpec[] {
  return images.filter((i) => i.section === 'galerie');
}
