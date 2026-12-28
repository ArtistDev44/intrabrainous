import type { ImageMetadata } from 'astro';
import type { ImageSpec } from '../data/images.ts';

/**
 * Captures présentes dans src/assets/screenshots/, détectées au build.
 * Déposer un fichier dont le nom correspond au manifeste (src/data/images.ts)
 * suffit à remplacer le placeholder correspondant.
 */
const modules = import.meta.glob<{ default: ImageMetadata }>(
  '/src/assets/screenshots/*.{png,jpg,jpeg,webp,avif}',
  { eager: true },
);

export function getScreenshot(file: string): ImageMetadata | undefined {
  return modules[`/src/assets/screenshots/${file}`]?.default;
}

/** Contexte d'affichage d'une capture (champ `display` de ImageSpec). */
export type Display = ImageSpec['display'];

export interface DisplayPreset {
  /**
   * Largeurs générées pour le srcset (astro:assets ignore celles qui dépassent
   * la largeur du fichier source et ajoute la largeur originale).
   */
  widths: number[];
  /** Attribut `sizes` : largeur réelle d'affichage dans chaque grille. */
  sizes: string;
}

/**
 * Correspondance contexte → srcset, calibrée sur src/styles/pixel.css
 * (.conteneur : max 1100 px, padding 1.25 rem ; captures en 16:9) :
 * - hero    : capture du héros (.hero-figure), grille 2 colonnes ≥ 900 px
 *   → ~456 px de large, pleine largeur en dessous ;
 * - full    : figure large (.figure-large, ex. zombies-01), pleine
 *   largeur du conteneur → 1060 px max, 100vw - 2.5rem sur mobile ;
 * - card    : .cartes-maps minmax(320px, 1fr), 2 cartes → image ~468 px max
 *   (carte - padding 1.25 rem - bordure 3 px), pleine largeur sous ~712 px ;
 * - gallery : .galerie minmax(260px, 1fr) → 1 colonne < 600 px, 2 colonnes
 *   < 860 px, 3 colonnes (~340 px) au-delà.
 * Les valeurs `sizes` surestiment légèrement la largeur réelle : le navigateur
 * choisit ainsi un candidat au-dessus, jamais en dessous (pas de flou).
 */
export const displayPresets: Record<Display, DisplayPreset> = {
  hero: {
    widths: [480, 640, 960, 1280],
    sizes: '(max-width: 899px) calc(100vw - 2.5rem), (max-width: 1100px) calc(45vw - 2.5rem), 456px',
  },
  full: {
    widths: [640, 960, 1280, 1920],
    sizes: '(max-width: 1100px) calc(100vw - 2.5rem), 1060px',
  },
  card: {
    widths: [320, 480, 640, 960],
    sizes: '(max-width: 711px) calc(100vw - 5rem), (max-width: 1100px) 50vw, 470px',
  },
  gallery: {
    widths: [340, 540, 720, 1080],
    sizes: '(max-width: 599px) calc(100vw - 2.5rem), (max-width: 899px) calc(100vw - 2.5rem), (max-width: 1100px) 50vw, 540px',
  },
};

/** Dimensions par défaut des captures en jeu (1920×1080, voir PROMPT.md §8). */
export const DEFAULT_SCREENSHOT_WIDTH = 1920;
export const DEFAULT_SCREENSHOT_HEIGHT = 1080;
