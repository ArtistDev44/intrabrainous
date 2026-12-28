/**
 * Générateur d'image Open Graph en SVG, fidèle au design system du site.
 *
 * Palette et typographie extraites de src/styles/pixel.css :
 * - --noir: #050805, --panneau: #0b140b
 * - --vert: #00ff41, --vert-fonce: #0e3b18, --vert-bordure: #1e7a34
 * - --texte: #d9ffdf, --texte-dim: #86b78d, --rouge: #ff3131
 * - --font-pixel: 'Press Start 2P' (titres)
 * - --font-body: 'VT323' (corps)
 *
 * Les textes sont lus depuis src/data/og-images.json (une entrée par langue).
 * Les polices sont embarquées en base64 dans le SVG pour un rendu autonome.
 * Le SVG produit est converti en PNG 1200×630 via sharp.
 */

import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

export interface OgBadge {
  text: string;
  variant: 'default' | 'red';
}

export interface OgImageData {
  title: string;
  subtitle: string;
  tagline: string;
  badges: OgBadge[];
  info: string;
  alt: string;
}

export type OgLocale = 'fr' | 'en';

// Palette exacte du site (pixel.css :root)
const NOIR = '#050805';
const PANNEAU = '#0b140b';
const VERT = '#00ff41';
const VERT_FONCE = '#0e3b18';
const VERT_BORDURE = '#1e7a34';
const TEXTE = '#d9ffdf';
const TEXTE_DIM = '#86b78d';
const ROUGE = '#ff3131';

const W = 1200;
const H = 630;

const __dirname = dirname(fileURLToPath(import.meta.url));

/** Charge un fichier binaire et le retourne en base64. */
function loadBase64(relativePath: string): string {
  const fullPath = join(__dirname, relativePath);
  return readFileSync(fullPath).toString('base64');
}

/** Échappe les caractères XML dans une chaîne. */
function esc(s: string): string {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

/**
 * Génère le SVG de l'image OG pour une langue donnée.
 * Les polices Press Start 2P et VT323 sont embarquées en base64.
 * L'image de fond (bandeau.png) est également embarquée si fournie.
 */
export function generateOgSvg(
  data: OgImageData,
  fonts: { pixel: string; body: string },
  opts?: { backgroundImage?: string },
): string {
  // Badges avec largeur dynamique et positionnement cumulatif
  let badgeX = 60;
  const badges = data.badges
    .map((badge) => {
      const color = badge.variant === 'red' ? ROUGE : VERT_BORDURE;
      const textColor = badge.variant === 'red' ? ROUGE : TEXTE_DIM;
      // VT323 à 24px : environ 13px par caractère (mesuré)
      const textWidth = badge.text.length * 13;
      const badgeWidth = textWidth + 28;
      const x = badgeX;
      badgeX += badgeWidth + 16;
      return `
    <g transform="translate(${x}, 50)">
      <rect width="${badgeWidth}" height="36" fill="${PANNEAU}" stroke="${color}" stroke-width="2"/>
      <text x="14" y="26" font-family="VT323" font-size="24" fill="${textColor}">${esc(badge.text)}</text>
    </g>`;
    })
    .join('');

  // Titre avec ombre portée visible (offset 4px, vert-foncé)
  const titleLines = data.title.split(' ');
  const titleSvg = titleLines
    .map((line, i) => {
      const y = 200 + i * 70;
      return `
    <text x="65" y="${y + 5}" font-family="PressStart2P" font-size="48" fill="${VERT_FONCE}">${esc(line)}</text>
    <text x="60" y="${y}" font-family="PressStart2P" font-size="48" fill="${VERT}">${esc(line)}</text>`;
    })
    .join('');

  const lastLine = titleLines[titleLines.length - 1];
  // Press Start 2P : chaque caractère fait environ 48px de large à 48px
  const cursorX = 60 + lastLine.length * 48 + 12;
  const cursorY = 200 + (titleLines.length - 1) * 70;
  const subY = 200 + titleLines.length * 70 + 30;

  // Image de fond embarquée en base64
  const bgImage = opts?.backgroundImage
    ? `<image href="data:image/png;base64,${opts.backgroundImage}" x="0" y="0" width="${W}" height="${H}" preserveAspectRatio="xMidYMid slice" opacity="0.25"/>`
    : '';

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">
  <defs>
    <style>
      @font-face {
        font-family: 'PressStart2P';
        src: url(data:font/ttf;base64,${fonts.pixel}) format('truetype');
      }
      @font-face {
        font-family: 'VT323';
        src: url(data:font/ttf;base64,${fonts.body}) format('truetype');
      }
    </style>
    <linearGradient id="fade" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="${NOIR}" stop-opacity="0.3"/>
      <stop offset="60%" stop-color="${NOIR}" stop-opacity="0.7"/>
      <stop offset="100%" stop-color="${NOIR}" stop-opacity="0.92"/>
    </linearGradient>
    <pattern id="scanlines" width="4" height="4" patternUnits="userSpaceOnUse">
      <rect width="4" height="1" fill="#000" opacity="0.2"/>
    </pattern>
    <radialGradient id="vignette" cx="50%" cy="50%" r="75%">
      <stop offset="60%" stop-color="#000" stop-opacity="0"/>
      <stop offset="100%" stop-color="#000" stop-opacity="0.5"/>
    </radialGradient>
  </defs>

  <!-- Fond noir -->
  <rect width="${W}" height="${H}" fill="${NOIR}"/>

  <!-- Image de fond (screenshot du jeu, très assombri) -->
  ${bgImage}

  <!-- Gradient de lisibilité -->
  <rect width="${W}" height="${H}" fill="url(#fade)"/>

  <!-- Barre verte à gauche -->
  <rect x="0" y="0" width="6" height="${H}" fill="${VERT}"/>

  <!-- Badges -->
  ${badges}

  <!-- Titre principal (Press Start 2P, vert, ombre portée) -->
  ${titleSvg}

  <!-- Curseur bloc après le titre -->
  <rect x="${cursorX}" y="${cursorY}" width="28" height="48" fill="${VERT}"/>

  <!-- Sous-titre (VT323) -->
  <text x="60" y="${subY}" font-family="VT323" font-size="36" fill="${TEXTE}">${esc(data.subtitle)}</text>

  <!-- Tagline (VT323, dim) -->
  <text x="60" y="${subY + 50}" font-family="VT323" font-size="28" fill="${TEXTE_DIM}">${esc(data.tagline)}</text>

  <!-- Ligne de séparation -->
  <line x1="60" y1="${subY + 90}" x2="500" y2="${subY + 90}" stroke="${VERT_BORDURE}" stroke-width="2"/>

  <!-- Infos -->
  <text x="60" y="${subY + 125}" font-family="VT323" font-size="24" fill="${TEXTE_DIM}">${esc(data.info)}</text>

  <!-- Scanlines CRT -->
  <rect width="${W}" height="${H}" fill="url(#scanlines)"/>

  <!-- Vignette -->
  <rect width="${W}" height="${H}" fill="url(#vignette)"/>
</svg>`;
}

/** Charge les données OG pour une langue depuis le JSON. */
export async function loadOgData(locale: OgLocale): Promise<OgImageData> {
  const data = await import('../data/og-images.json', { with: { type: 'json' } });
  return data.default[locale] as OgImageData;
}

/** Charge les polices TTF en base64. */
export function loadFonts(): { pixel: string; body: string } {
  return {
    pixel: loadBase64('../assets/og-fonts/PressStart2P-Regular.ttf'),
    body: loadBase64('../assets/og-fonts/VT323-Regular.ttf'),
  };
}

/** Charge l'image de fond (bandeau) en base64. */
export function loadBackgroundImage(): string {
  return loadBase64('../assets/screenshots/bandeau.png');
}
