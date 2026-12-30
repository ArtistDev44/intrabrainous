/**
 * Dictionnaire français — tous les textes du site se modifient ici (et dans en.ts).
 * Ne pas utiliser `as const` : le type Dictionary doit rester large pour en.ts.
 * Typographie FR soignée — insécables (U+00A0) avant ponctuation double et dans les guillemets, apostrophes typographiques (U+2019).
 */
export const fr = {
  locale: 'fr',
  meta: {
    title: 'Mod zombie pour Intravenous 2',
    description:
      'Zombie Mode - Intrabrainous : mod zombie Intravenous 2. Vagues infinies (QUARANTAINE), histoire (ANTIDOTE), 6 classes. Bientôt sur le Steam Workshop.',
  },
  a11y: {
    language: 'Langue',
    skip: 'Aller au contenu',
    menu: 'Menu',
    closeLightbox: 'Fermer',
  },
  nav: {
    faq: 'FAQ',
    maps: 'Cartes',
    zombies: 'Zombies',
    gallery: 'Galerie',
    install: 'Installation',
  },
  hero: {
    title: 'Zombie Mode - Intrabrainous',
    tagline:
      'Un mod de survie zombie pour Intravenous 2 : des vagues infinies dans un carrefour bouclé, et une course contre la montre pour rapporter l’antidote.',
    ctaMaps: 'Découvrir les cartes',
    ctaInstall: 'Guide d’installation',
    badgeMod: 'Mod v0.10.0',
    badgeGame: 'Jeu 1.4.12HF3',
    badgeSoon: 'Bientôt disponible',
  },
  maps: {
    heading: 'Les cartes',
    items: [
      {
        id: 'quarantaine',
        name: 'QUARANTAINE',
        tag: 'Arène · vagues infinies',
        desc: 'Ce mod zombie Intravenous 2 vous plonge dans un carrefour de ville bouclé, la nuit. Pharmacie, garage, supermarché et bar entourent une place éclairée ; les zombies arrivent des quatre rues et de la ruelle. Barricadez les portes, gérez vos munitions, tenez vague après vague. Ajoutez la vision nocturne pour jouer dans le noir complet.',
      },
      {
        id: 'antidote',
        name: 'ANTIDOTE',
        tag: 'Histoire · course contre la montre',
        desc: 'Une histoire : Steve a été mordu. Traversez la ville pour trouver l’antidote et, une fois en main, vous avez 20 minutes pour le lui rapporter.',
      },
    ],
  },
  zombies: {
    bossText: 'Et trois boss en Ravitaillement éloigné : la Couveuse, le Blindé et l’Écorché. Chacun laisse un butin sur son cadavre.',
    heading: 'Les zombies',
    items: [
      { name: 'Classique', desc: 'Le gros de la horde.', wave: 'Dès la vague 1', icon: 'icon-normal.png' },
      { name: 'Sprinter', desc: 'Fragile et rapide.', wave: 'Vague 1', icon: 'icon-sprinter.png' },
      { name: 'Lanceur', desc: 'Il arrache son bras ou une grappe de champignons et vous le lance. La grappe laisse un tapis toxique.', wave: 'Vague 1', icon: 'icon-spitter.png' },
      { name: 'Explosif', desc: 'Il éclate en spores et en champignons. Tirez de loin, ou désamorcez-le au corps à corps avant.', wave: 'Vague 2', icon: 'icon-exploder.png' },
      { name: 'Hurleur', desc: 'Ne frappe pas, mais son cri attire les autres : tuez-le en premier.', wave: 'Vague 3', icon: 'icon-screamer.png' },
      { name: 'Tank', desc: 'Lent, très résistant, explose parfois en mourant.', wave: 'Vague 4', icon: 'icon-tank.png' },
    ],
  },
  features: {
    heading: 'Fonctionnalités',
    items: [
      { title: 'Masque à gaz', desc: 'L’air est toxique. Aucun HUD : le verre du masque montre votre air, le sang des bords votre vie. Ramassez filtres et masques.', icon: 'icon-mask.png' },
      { title: 'Arbalète', desc: 'Silencieuse, un carreau à la fois, long à réarmer. Récupérez vos carreaux plantés.', icon: 'xbow.png' },
      { title: 'Barricades', desc: 'Planchez les portes : les zombies finissent par enfoncer les planches. Bloqués par une porte, ils la brisent.', icon: 'icon-barricade.png' },
      { title: 'Vision nocturne', desc: 'Des lunettes à batterie. Économisez-les.', icon: 'icon-nvg.png' },
      { title: 'Munitions rares', desc: 'P320 au départ, Remington 870 à la vague 2, ravitaillement à chaque accalmie.', icon: 'icon-ammo.png' },
      { title: 'Modes de jeu', desc: 'Percée, Infection, Morts qui se relèvent : traversez une route infestée avant la horde, méfiez-vous des griffures, achevez les zombies.', icon: 'icon-modes.png' },
      { title: 'Vagues spéciales', desc: 'Et un bonus à choisir après chaque vague.', icon: 'icon-drop.png' },
      { title: 'Furtivité', desc: 'Sur les autres maps, les infectés réagissent au bruit et à la lumière. En campagne et sur ANTIDOTE, les plus proches vous traquent (option au menu).', icon: 'icon-stealth.png' },
      { title: 'Encerclement', desc: 'À partir de trois, ils vous encerclent.', icon: 'icon-coop.png' },
    ],
  },
  gallery: {
    heading: 'Galerie',
    hint: 'Captures en jeu et vues des cartes — sélectionnez une image pour l’agrandir.',
  },
  install: {
    heading: 'Installation',
    steps: [
      'Lancez Intravenous 2, menu principal.',
      'Load map → groupe « Zombie » → choisissez « QUARANTAINE » ou « ANTIDOTE ».',
      'Les mutators conseillés sont cochés d’avance (Zombie, Vagues…). Vous pouvez les décocher.',
      'START LEVEL : 15 secondes avant la première vague.',
    ],
    modsTitle: 'Mods conseillés',
    mods: [
      { name: 'Katana', id: '3489887638', desc: 'En mode zombie, cochez le modificateur « Katana » pour partir avec, en troisième arme. Il essouffle et la lame s’ébrèche.' },
      { name: 'Minigun', id: '3474052846', desc: 'Sur ANTIDOTE, Sean descend aux égouts avec.' },
    ],
  },
  controls: {
    heading: 'Commandes',
    action: 'Action',
    key: 'Clavier et souris',
    items: [
      { action: 'Viser', key: 'Clic droit' },
      { action: 'Tirer, arbalète comprise', key: 'Clic gauche' },
      { action: 'Recharger', key: 'R' },
      { action: 'Corps à corps', key: 'C' },
      { action: 'Ouvrir ou enfoncer une porte', key: 'Espace' },
      { action: 'Clouer une planche sur une porte fermée', key: 'E' },
      { action: 'Lunettes de vision nocturne', key: 'Tab' },
      { action: 'Katana (modificateur Katana)', key: '3' },
    ],
    note: 'Ce sont les touches d’origine du jeu, modifiables dans Options > Commandes. À la manette, les invites à l’écran montrent le bouton de chaque action, selon vos réglages.',
  },
  faq: {
    heading: 'Questions fréquentes',
    items: [
      { q: 'Quelle version du jeu faut-il ?', a: 'Le mod vise Intravenous 2 en version 1.4.12HF3.' },
      { q: 'Où sont ma vie et mes munitions ?', a: 'En mode zombie, il n’y a plus de HUD. Le sang rouge aux bords de l’écran indique votre vie, le verre du masque votre air : il se fêle aux coups. Le filtre s’use, changez-le avec la touche d’interaction.' },
      { q: 'Peut-on jouer à plusieurs ?', a: 'Non, le mod se joue seul.' },
      { q: 'En quelles langues ?', a: 'Les menus et messages sont en français et en anglais. L’histoire d’ANTIDOTE, le compte à rebours et les cris de combat existent dans les douze langues du jeu.' },
      { q: 'Est-il compatible avec d’autres mods ?', a: 'Il ne modifie ni les fichiers du jeu, ni les campagnes, ni les autres mods. Katana et Minigun sont conseillés mais facultatifs. Les autres combinaisons n’ont pas été testées.' },
      { q: 'Et mes sauvegardes si je retire le mod ?', a: 'Depuis la 0.7.1, une partie de vagues sauvegardée avec le mod se recharge sans lui : les zombies redeviennent des ennemis ordinaires.' },
      { q: 'Comment jouer dans le noir complet ?', a: 'Cochez « Vision nocturne » dans les mutators de QUARANTAINE. Elle est déjà cochée sur ANTIDOTE.' },
    ],
  },
  versions: {
    heading: 'Journal des versions',
    items: [
      { version: 'En préparation', date: 'pas encore essayé en jeu', notes: [
        'Trois boss au lieu de sept : la Couveuse, le Blindé et l’Écorché',
        'La « Fuite » devient « Percée » : une traversée sous pression',
        'Campagne en mode zombie : plus d’indications tant qu’il reste un zombie',
        'Des champignons signalent un infecté à terre encore vivant',
        'Les morts pris au mur sortent en plusieurs temps',
        'Visière : verre brisé, sang qui coule, vision nocturne et cadran vers le masque revus',
        'Nouvelle carte d’arène, QUARANTAINE — USINE (DLC iv1_campaign_remaster requis)',
      ] },
      { version: '0.10.0', date: '25 décembre 2026', notes: ['ANTIDOTE ne s’arrête plus à chaque étape', 'Une introduction illustrée, que l’on peut passer', 'Les modes conseillés sont cochés d’avance'] },
      { version: '0.9.1', date: '25 décembre 2026', notes: ['La vision nocturne reste en place pendant les cinématiques'] },
      { version: '0.9.0', date: '25 décembre 2026', notes: ['QUARANTAINE entièrement refaite', 'Les zombies cassent les barricades planche par planche'] },
    ],
  },
  cta: {
    feedback: 'Signaler un bug (lien à venir)',
    feedbackReady: 'Signaler un bug',
    heading: 'Bientôt sur le Steam Workshop',
    text: 'Le mod n’est pas encore publié. Cette page sera mise à jour avec le lien de téléchargement.',
    button: 'Page Workshop (à venir)',
  },
  footer: {
    name: 'Zombie Mode - Intrabrainous',
    version: 'v0.10.0',
    line: 'Mod non officiel pour Intravenous 2. Images tirées du jeu et du mod ; Intravenous 2 appartient à ses auteurs.',
    portfolio: 'Mon portfolio',
    base: 'Base :',
  },
  images: {
    placeholder: 'Screenshot à venir',
  },
};

export type Dictionary = typeof fr;
