/**
 * Intégration Astro : génère les images Open Graph depuis JSON + SVG.
 *
 * - Textes : src/data/og-images.json (une entrée par langue)
 * - Template : src/lib/og-image.ts (design system du site)
 * - Sortie : dist/og-image-{locale}.png (1200×630)
 *
 * Les polices Press Start 2P et VT323 sont embarquées en base64 dans le SVG
 * pour un rendu autonome via sharp/librsvg.
 */
import type { AstroIntegration } from 'astro';
import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { generateOgSvg, loadFonts, loadOgData, loadBackgroundImage, type OgLocale } from '../lib/og-image.ts';

const LOCALES: OgLocale[] = ['fr', 'en'];

export function ogImages(): AstroIntegration {
  return {
    name: 'intrabrainous:og-images',
    hooks: {
      'astro:build:done': async ({ dir }) => {
        const fonts = loadFonts();
        const backgroundImage = loadBackgroundImage();
        const outDir = join(dir.pathname, '');

        for (const locale of LOCALES) {
          const data = await loadOgData(locale);
          const svg = generateOgSvg(data, fonts, { backgroundImage });

          const { default: sharp } = await import('sharp');
          const png = await sharp(Buffer.from(svg, 'utf8'))
            .png()
            .toBuffer();

          // Vérification du format
          const meta = await sharp(png).metadata();
          if (meta.width !== 1200 || meta.height !== 630) {
            throw new Error(`OG image ${locale}: expected 1200x630, got ${meta.width}x${meta.height}`);
          }

          const filename = `og-image-${locale}.png`;
          const filepath = join(outDir, filename);
          await mkdir(outDir, { recursive: true });
          await writeFile(filepath, png);
          console.log(`  ✅ OG image: ${filename} (${png.length} bytes)`);
        }
      },
    },
  };
}
