#!/usr/bin/env python3
"""Produit une page HTML autonome à partir d'un gabarit et de données JSON.

Usage : rendre.py <gabarit> <données.json | -> [--cible t3|navigateur] [--ouvrir] [--sortie <fichier>]
Codes de sortie : 0 page écrite (chemin sur la sortie standard), 2 usage ou données refusées.
"""
import sys

sys.dont_write_bytecode = True

import argparse
import importlib
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

ICI = Path(__file__).resolve().parent
sys.path.insert(0, str(ICI))

from gabarits.commun import Erreur, e, texte  # noqa: E402

# Nom en ligne de commande → module de gabarits/.
GABARITS = {
    "comparaison": "comparaison",
    "avant-apres": "avant_apres",
    "etat": "etat",
    "etapes": "etapes",
    "graphique": "graphique",
    "schema": "schema",
    "illustration": "illustration",
    "libre": "libre",
}
JOURS_GARDES = 7


class Arguments(argparse.ArgumentParser):
    def error(self, message):
        raise Erreur(
            "Usage : visuel.sh <gabarit> <données.json | -> [--cible t3|navigateur] [--ouvrir] "
            f"[--sortie <fichier>]\nGabarits : {', '.join(GABARITS)}\n({message})"
        )


def lire_donnees(source):
    if source == "-":
        brut = sys.stdin.read()
    else:
        try:
            brut = Path(source).read_text(encoding="utf-8-sig")
        except (OSError, UnicodeDecodeError):
            raise Erreur(f"Fichier de données introuvable ou illisible (UTF-8 attendu) : {source}")
    try:
        d = json.loads(brut)
    except ValueError as err:
        raise Erreur(f"JSON invalide : {err}")
    if not isinstance(d, dict):
        raise Erreur("Les données doivent être un objet JSON, par exemple {\"titre\": …}.")
    return d


def page(gabarit, d, cible):
    if gabarit not in GABARITS:
        raise Erreur(f"Gabarit inconnu : {gabarit}. Gabarits : {', '.join(GABARITS)}")
    titre = texte(d, "titre", facultatif=True)
    note = texte(d, "note", facultatif=True)
    module = importlib.import_module(f"gabarits.{GABARITS[gabarit]}")
    fragment = module.rendre(d, cible) if gabarit == "illustration" else module.rendre(d)
    css = (ICI / "socle.css").read_text(encoding="utf-8")
    entete = f'<h1 class="v-titre">{e(titre)}</h1>\n' if titre and cible == "navigateur" else ""
    pied = f'\n<p class="v-note">{e(note)}</p>' if note else ""
    return (
        "<!doctype html>\n"
        f'<html lang="fr" class="cible-{cible}">\n<head>\n<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
        f"<title>{e(titre or 'Visuel')}</title>\n<style>\n{css}</style>\n</head>\n<body>\n"
        f'<main class="v v-{gabarit}">\n{entete}{fragment}{pied}\n</main>\n</body>\n</html>\n'
    )


def dossier_de_sortie():
    dossier = Path(tempfile.gettempdir()) / "cockpit-visuel"
    dossier.mkdir(parents=True, exist_ok=True)
    limite = time.time() - JOURS_GARDES * 86400
    for ancien in [*dossier.glob("*.html"), *dossier.glob("*.png")]:
        try:
            if ancien.stat().st_mtime < limite:
                ancien.unlink()
        except OSError:
            pass
    return dossier


def chemin_de_sortie(gabarit):
    dossier = dossier_de_sortie()
    base = f"{time.strftime('%Y%m%d-%H%M%S')}-{gabarit}"
    sortie = dossier / f"{base}.html"
    n = 2
    while sortie.exists():
        sortie = dossier / f"{base}-{n}.html"
        n += 1
    return sortie


def ouvrir(sortie):
    systeme = os.environ.get("COCKPIT_OS") or sys.platform
    if systeme in ("macos", "darwin"):
        subprocess.run(["open", str(sortie)], check=False)
    elif systeme in ("windows", "win32"):
        os.startfile(str(sortie))  # noqa: présent sous Windows seulement
    else:
        import webbrowser

        webbrowser.open(sortie.as_uri())


def main(argv):
    p = Arguments(add_help=False)
    p.add_argument("gabarit")
    p.add_argument("donnees")
    p.add_argument("--cible", choices=["t3", "navigateur"])
    p.add_argument("--ouvrir", action="store_true")
    p.add_argument("--sortie")
    a = p.parse_args(argv)
    cible = a.cible or ("navigateur" if a.ouvrir else "t3")
    if a.gabarit not in GABARITS:
        raise Erreur(f"Gabarit inconnu : {a.gabarit}. Gabarits : {', '.join(GABARITS)}")
    contenu = page(a.gabarit, lire_donnees(a.donnees), cible)
    sortie = Path(a.sortie) if a.sortie else chemin_de_sortie(a.gabarit)
    try:
        sortie.write_text(contenu, encoding="utf-8")
    except OSError as err:
        raise Erreur(f"Écriture impossible : {sortie} ({err.strerror})")
    if a.ouvrir:
        ouvrir(sortie)
    print(sortie)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Erreur as err:
        print(err, file=sys.stderr)
        sys.exit(2)
