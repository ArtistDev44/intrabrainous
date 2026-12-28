# Captures d'écran

Dépose ici tes captures en jeu (1920×1080, PNG ou JPG). Noms attendus
définis dans le manifeste `src/data/images.ts` :

- `bandeau.png` (héros), `fin.png` (fond du bas de page)
- `quarantaine-01.png`, `antidote-01.png` : une image par carte
- `galerie-01.png` … `galerie-04.png` : galerie

Tant qu'un fichier est absent, un placeholder « Screenshot à venir »
s'affiche à sa place. Au build, les images présentes sont optimisées
automatiquement (AVIF/WebP) via `astro:assets`.

Pense à affiner les textes `alt` FR/EN dans `src/data/images.ts`
quand tu ajoutes une image.

Les images actuelles sont produites par `python3 site/tools/build_captures.py`
(recadrages depuis `diagnostics/`, hors dépôt).
