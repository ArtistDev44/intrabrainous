import type { Dictionary } from './fr.ts';

/** English dictionary — same shape as fr.ts (type Dictionary). */
export const en: Dictionary = {
  locale: 'en',
  meta: {
    title: 'Zombie mod for Intravenous 2',
    description:
      'Zombie Mode - Intrabrainous: Intravenous 2 zombie mod. Endless waves (QUARANTAINE), story (ANTIDOTE), 6 zombie classes. Coming soon to the Steam Workshop.',
  },
  a11y: {
    language: 'Language',
    skip: 'Skip to content',
    menu: 'Menu',
    closeLightbox: 'Close',
  },
  nav: {
    faq: 'FAQ',
    maps: 'Maps',
    zombies: 'Zombies',
    gallery: 'Gallery',
    install: 'Installation',
  },
  hero: {
    title: 'Zombie Mode - Intrabrainous',
    tagline:
      'A zombie survival mod for Intravenous 2: endless waves in a locked-down crossroads, and a race against time to bring back the antidote.',
    ctaMaps: 'Explore the maps',
    ctaInstall: 'Installation guide',
    badgeMod: 'Mod v0.10.0',
    badgeGame: 'Game 1.4.12HF3',
    badgeSoon: 'Coming soon',
  },
  maps: {
    heading: 'The maps',
    items: [
      {
        id: 'quarantaine',
        name: 'QUARANTAINE',
        tag: 'Arena · endless waves',
        desc: 'This Intravenous 2 zombie mod locks you in a city crossroads at night. A pharmacy, garage, supermarket and bar surround a lit square; zombies pour in from all four streets and the back alley. Barricade the doors, manage your ammo, hold out wave after wave. Add night vision to play in complete darkness.',
      },
      {
        id: 'antidote',
        name: 'ANTIDOTE',
        tag: 'Story · race against time',
        desc: 'A story: Steve has been bitten. Cross the city to find the antidote and, once in hand, you have 20 minutes to bring it back to him.',
      },
    ],
  },
  zombies: {
    bossText: 'And three bosses in the Far supplies mode: the Brood Mother, the Armoured One and the Flayed One. Each leaves loot on its corpse.',
    heading: 'The zombies',
    items: [
      { name: 'Classic', desc: 'The bulk of the horde.', wave: 'From wave 1', icon: 'icon-normal.png' },
      { name: 'Sprinter', desc: 'Fragile and fast.', wave: 'Wave 1', icon: 'icon-sprinter.png' },
      { name: 'Thrower', desc: 'Tears off its arm or a clump of fungus and hurls it at you. The clump leaves a toxic patch.', wave: 'Wave 1', icon: 'icon-spitter.png' },
      { name: 'Bomber', desc: 'It bursts into spores and mushrooms. Shoot it from afar, or defuse it in melee first.', wave: 'Wave 2', icon: 'icon-exploder.png' },
      { name: 'Howler', desc: "It doesn't hit, but its scream draws the horde: kill it first.", wave: 'Wave 3', icon: 'icon-screamer.png' },
      { name: 'Tank', desc: 'Slow, very tough, sometimes explodes on death.', wave: 'Wave 4', icon: 'icon-tank.png' },
    ],
  },
  features: {
    heading: 'Features',
    items: [
      { title: 'Gas mask', desc: 'The air is toxic. No HUD: the mask glass shows your air, the blood at the edges your health. Pick up filters and masks.', icon: 'icon-mask.png' },
      { title: 'Crossbow', desc: 'Silent, one bolt at a time, slow to reload. Retrieve your fired bolts.', icon: 'xbow.png' },
      { title: 'Barricades', desc: 'Board up doors: zombies eventually break through. A zombie blocked by a door smashes it.', icon: 'icon-barricade.png' },
      { title: 'Night vision', desc: 'Battery-powered goggles. Make them last.', icon: 'icon-nvg.png' },
      { title: 'Scarce ammo', desc: 'P320 at start, Remington 870 at wave 2, resupply at each lull.', icon: 'icon-ammo.png' },
      { title: 'Game modes', desc: 'Breakthrough, Infection, Rising Dead: cross an infested route ahead of the horde, beware scratches, finish zombies off.', icon: 'icon-modes.png' },
      { title: 'Special waves', desc: 'And a bonus to pick after each wave.', icon: 'icon-drop.png' },
      { title: 'Stealth', desc: 'On other maps, the infected react to noise and light. In the campaign and ANTIDOTE, the nearest ones hunt you (menu option).', icon: 'icon-stealth.png' },
      { title: 'Surrounded', desc: 'Three or more will try to surround you.', icon: 'icon-coop.png' },
    ],
  },
  gallery: {
    heading: 'Gallery',
    hint: 'In-game shots and map views — select an image to enlarge.',
  },
  install: {
    heading: 'Installation',
    steps: [
      'Launch Intravenous 2, main menu.',
      'Load map → "Zombie" group → pick "QUARANTAINE" or "ANTIDOTE".',
      'Recommended mutators are pre-checked (Zombie, Waves…). You can uncheck them.',
      'START LEVEL: 15 seconds before the first wave.',
    ],
    modsTitle: 'Recommended mods',
    mods: [
      { name: 'Katana', id: '3489887638', desc: 'In zombie mode, check the “Katana” mutator to start with it as your third weapon. It tires you out and the blade chips.' },
      { name: 'Minigun', id: '3474052846', desc: 'On ANTIDOTE, Sean goes down to the sewers with it.' },
    ],
  },
  controls: {
    heading: 'Controls',
    action: 'Action',
    key: 'Keyboard and mouse',
    items: [
      { action: 'Aim', key: 'Right click' },
      { action: 'Shoot, crossbow included', key: 'Left click' },
      { action: 'Reload', key: 'R' },
      { action: 'Melee', key: 'C' },
      { action: 'Open or bash a door', key: 'Space' },
      { action: 'Nail a plank on a closed door', key: 'E' },
      { action: 'Night vision goggles', key: 'Tab' },
      { action: 'Katana (Katana mutator)', key: '3' },
    ],
    note: 'These are the game’s default keys; change them in Options > Controls. With a gamepad, on-screen prompts show the button for each action, following your settings.',
  },
  faq: {
    heading: 'FAQ',
    items: [
      { q: 'Which game version do I need?', a: 'The mod targets Intravenous 2 version 1.4.12HF3.' },
      { q: 'Where are my health and ammo?', a: 'Zombie mode has no HUD. Red blood at the screen edges shows your health, the mask glass your air: it cracks when you get hit. The filter wears out; swap it with the interact key.' },
      { q: 'Is there multiplayer?', a: 'No, the mod is single-player.' },
      { q: 'Which languages?', a: 'Menus and messages are in English and French. The ANTIDOTE story, the countdown and combat shouts come in all twelve game languages.' },
      { q: 'Does it work with other mods?', a: 'It does not change game files, campaigns or other mods. Katana and Minigun are recommended but optional. Other combinations have not been tested.' },
      { q: 'What happens to my saves if I remove it?', a: 'Since 0.7.1, a waves game saved with the mod loads without it: zombies become regular enemies again.' },
      { q: 'How do I play in pitch black?', a: 'Tick “Night vision” in the QUARANTAINE mutators. It is already ticked on ANTIDOTE.' },
    ],
  },
  versions: {
    heading: 'Changelog',
    items: [
      { version: 'In progress', date: 'not yet tested in game', notes: [
        'Three bosses instead of seven: the Brood Mother, the Armoured One and the Flayed One',
        '“Escape” becomes “Breakthrough”: a crossing under pressure',
        'Campaign in zombie mode: no mission markers while a zombie is left',
        'Mushrooms reveal a downed infected that is still alive',
        'The dead stuck in the walls now come out in several stages',
        'Visor: shattered glass, running blood, night vision and the mask dial reworked',
        'New arena map, QUARANTAINE — USINE (iv1_campaign_remaster DLC required)',
      ] },
      { version: '0.10.0', date: 'December 25, 2026', notes: ['ANTIDOTE no longer pauses at every step', 'An illustrated intro you can skip', 'Recommended modes are ticked for you'] },
      { version: '0.9.1', date: 'December 25, 2026', notes: ['Night vision stays on through cutscenes'] },
      { version: '0.9.0', date: 'December 25, 2026', notes: ['QUARANTAINE rebuilt from scratch', 'Zombies now break barricades plank by plank'] },
    ],
  },
  cta: {
    feedback: 'Report a bug (link coming)',
    feedbackReady: 'Report a bug',
    heading: 'Coming soon to the Steam Workshop',
    text: 'The mod is not published yet. This page will be updated with the download link.',
    button: 'Workshop page (coming soon)',
  },
  footer: {
    name: 'Zombie Mode - Intrabrainous',
    version: 'v0.10.0',
    line: 'Unofficial mod for Intravenous 2. Images from the game and the mod; Intravenous 2 belongs to its authors.',
    portfolio: 'My portfolio',
    base: 'Built on:',
  },
  images: {
    placeholder: 'Screenshot coming soon',
  },
};
