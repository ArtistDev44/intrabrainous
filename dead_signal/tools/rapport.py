#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""DEAD SIGNAL — affiche en clair les dernières parties et les derniers plantages.

Le mod résume chaque partie dans mod_settings.cfg, le fichier du jeu pour les
préférences de mods (files/scripts/run_report.lua). Le jeu écrit ses rapports de
plantage dans crashlogs/, au même endroit. Lecture seule : rien n'est modifié.

Usage : python3 tools/rapport.py [-n PARTIES] [-p PLANTAGES] [--dossier CHEMIN]
CHEMIN : le dossier « intravenous2 » du jeu, ou un préfixe Proton (« pfx »).
Variable : DS_SAVE_DIR remplace le chemin par défaut.
"""
import argparse
import glob
import os
import re
import sys
import time

DEFAULT_PREFIX = '~/.steam/steam/steamapps/compatdata/2608270/pfx'
IN_PREFIX = 'drive_c/users/*/AppData/Roaming/intravenous2'
FIELD = re.compile(r'^dead_signal\.r(\d)_([a-z]+)(\d*)=(.*)$')
ENDS = {
    'en cours': 'partie non refermée : elle continue, ou le jeu s\'est arrêté net',
    'pause': 'en pause, ou jeu quitté depuis la pause',
    'rechargement': 'carte rechargée ou changée',
    'menu': 'retour au menu',
}
CAUSES = {
    'normal': 'zombie normal', 'sprinter': 'coureur', 'tank': 'tank', 'spitter': 'acide d\'un cracheur',
    'exploder': 'explosif', 'screamer': 'hurleur', 'infection': 'infection', 'inconnue': 'cause inconnue',
}


def find_folder(path):
    """Dossier du jeu, à partir de ce dossier lui-même ou d'un préfixe Proton."""
    path = os.path.expanduser(path)
    for pattern in ('', IN_PREFIX, os.path.join('pfx', IN_PREFIX)):
        for found in sorted(glob.glob(os.path.join(glob.escape(path), pattern))):
            if os.path.isfile(os.path.join(found, 'mod_settings.cfg')) or \
                    os.path.isdir(os.path.join(found, 'crashlogs')):
                return found
    return None


def pairs(text):
    """« clé:valeur; clé:valeur » → dictionnaire. Un morceau abîmé est ignoré."""
    result = {}
    for part in text.split(';'):
        key, sep, value = part.partition(':')
        if sep and key.strip():
            result[key.strip()] = value.strip()
    return result


def number(text, default=0.0):
    try:
        value = float(text)
    except (TypeError, ValueError):
        return default
    return value if abs(value) < 1e12 else default


def read_runs(path):
    """Parties du fichier, de la plus ancienne à la plus récente."""
    try:
        with open(path, encoding='utf-8', errors='replace') as handle:
            lines = handle.read().splitlines()
    except OSError:
        return []
    slots = {}
    for line in lines:
        match = FIELD.match(line)
        if match:
            slot, kind, rank, value = match.groups()
            slots.setdefault(slot, {}).setdefault(kind, []).append((rank, value))
    runs = []
    for fields in slots.values():
        info = pairs(fields.get('info', [('', '')])[0][1])
        if not number(info.get('partie')):
            continue
        run = {'info': info, 'number': int(number(info['partie']))}
        run['bands'] = {k: v.split('/') for k, v in pairs(fields.get('fps', [('', '')])[0][1]).items()}
        run['spent'] = pairs(fields.get('mod', [('', '')])[0][1])
        run['perf'] = [value for _, value in sorted(fields.get('perf', []))]
        run['memory'] = pairs(fields.get('mem', [('', '')])[0][1])
        run['errors'] = [value for _, value in sorted(fields.get('e', []))]
        # infectés qui ont changé de place d'un coup ; None : version du mod qui ne le relève pas
        jumps = pairs(fields.get('sauts', [('', '')])[0][1]).get('total')
        run['jumps'] = None if jumps is None else int(number(jumps))
        run['moves'] = [value for _, value in sorted(fields.get('s', []))]
        run['answers'] = [value.split(' | ') for _, value in sorted(fields.get('b', []))]
        runs.append(run)
    return sorted(runs, key=lambda run: run['number'])


def duration(seconds):
    seconds = int(number(seconds))
    return '%d min %02d s' % (seconds // 60, seconds % 60) if seconds >= 60 else '%d s' % seconds


def describe_run(run):
    info = run['info']
    end = info.get('fin', '?')
    text = ENDS.get(end, end)
    if end == 'mort':
        text = 'mort (%s)' % CAUSES.get(info.get('cause'), info.get('cause', 'cause inconnue'))
    lines = [
        'Partie %d — carte %s, mod %s' % (run['number'], info.get('carte', '?'), info.get('version', '?')),
        '  modificateurs : ' + info.get('mutators', '?').replace('+', ', '),
        '  durée : %s ; vague : %s ; zombies tués : %s' % (
            duration(info.get('duree')), info.get('vague', '-'), info.get('tues', '?')),
        '  fin : ' + text,
    ]
    for band, values in run['bands'].items():
        fps, worst, seconds = (values + ['0', '0', '0'])[:3]
        lines.append('  fluidité, %s zombies : %.0f images/s en moyenne, pire image %.0f ms (%s mesurées)' % (
            band, number(fps), number(worst), duration(seconds)))
        if band in run['spent']:
            lines.append('    dont %.1f ms par image dans le mod' % number(run['spent'][band]))
    lines += ['  sonde : ' + text for text in run['perf']]
    memory = run['memory']
    if memory:
        kind = 'mémoire Lua' if memory.get('type') == 'lua' else 'mémoire des images'
        lines.append('  %s : %s Mo au début, %s à la fin, %s au plus' % (
            kind, memory.get('debut', '?'), memory.get('fin', '?'), memory.get('max', '?')))
    if info.get('ecriture', '0.0') != '0.0':
        lines.append('  écriture précédente du compte rendu : %s ms' % info['ecriture'])
    lines.append('  fautes du mod : ' + ('aucune' if not run['errors'] else ''))
    lines += ['    ' + text for text in run['errors']]
    if run['jumps'] is not None:
        lines.append('  infectés déplacés d\'un coup à l\'écran : ' + (str(run['jumps']) if run['jumps'] else 'aucun'))
        lines += ['    ' + text for text in run['moves']]
    if run['answers']:
        lines.append('  banc d\'essai :')
        for answer in run['answers']:
            name = answer[1] if len(answer) > 1 else '?'
            detail = ' (%s)' % ' | '.join(answer[2:]) if len(answer) > 2 else ''
            lines.append('    %s  %s%s' % ('BON     ' if answer[0] == 'bon' else 'PROBLÈME', name, detail))
    return '\n'.join(line.rstrip() for line in lines)


def describe_crash(path):
    with open(path, encoding='utf-8', errors='replace') as handle:
        lines = [line.strip() for line in handle.read(65536).splitlines()]
    kept = [line for line in lines if line and not line.startswith(('User CPU', 'GAME VERSION'))
            and line not in ('Error', 'Traceback')]
    return 'Plantage du %s\n%s' % (os.path.splitext(os.path.basename(path))[0],
                                   '\n'.join('  ' + line for line in kept[:12]))


def game_memory():
    """Mémoire du jeu s'il tourne, en Mo : le mod ne peut pas lire celle de Lua."""
    for path in glob.glob('/proc/[0-9]*/status'):
        try:
            with open(path, encoding='utf-8', errors='replace') as handle:
                status = handle.read(4096)
        except OSError:
            continue
        if status.lower().startswith('name:\tintravenous2'):
            match = re.search(r'^VmRSS:\s+(\d+) kB', status, re.M)
            if match:
                return int(match.group(1)) / 1024
    return None


def main(argv=None):
    parser = argparse.ArgumentParser(description='Dernières parties et derniers plantages de DEAD SIGNAL.')
    parser.add_argument('-n', '--parties', type=int, default=3, help='parties affichées (3)')
    parser.add_argument('-p', '--plantages', type=int, default=3, help='plantages affichés (3)')
    parser.add_argument('--dossier', default=os.environ.get('DS_SAVE_DIR') or DEFAULT_PREFIX,
                        help='dossier intravenous2 ou préfixe Proton')
    args = parser.parse_args(argv)
    folder = find_folder(args.dossier)
    if not folder:
        print('ERREUR : ni mod_settings.cfg ni crashlogs sous ' + args.dossier, file=sys.stderr)
        return 1
    settings = os.path.join(folder, 'mod_settings.cfg')
    runs = read_runs(settings)
    if runs:
        print('Fichier écrit le ' + time.strftime('%d/%m/%Y à %H:%M:%S', time.localtime(os.path.getmtime(settings))))
    else:
        print('Aucune partie enregistrée dans ' + settings)
    for run in runs[-args.parties:] if args.parties > 0 else []:
        print('\n' + describe_run(run))
    crashes = sorted(glob.glob(os.path.join(glob.escape(folder), 'crashlogs', '*.txt')))
    shown = crashes[-args.plantages:] if args.plantages > 0 else []
    print('\n%d rapport(s) de plantage en tout.' % len(crashes))
    for path in shown:
        print('\n' + describe_crash(path))
    memory = game_memory()
    if memory:
        print('\nLe jeu tourne : %.0f Mo de mémoire au total.' % memory)
    return 0


if __name__ == '__main__':
    sys.exit(main())
