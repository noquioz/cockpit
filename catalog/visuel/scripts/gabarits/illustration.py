"""Scène animée qui explique une idée (acteurs et flux), ou image générée avec sa réponse."""
from pathlib import Path

from .commun import Erreur, choix, e, equivalent, liste, objet, texte
from .icones import ICONES, icone

COTE, ETAGE, SOMMET = 96, 46, 34
TONS = {"bon": "t-ok", "moyen": "t-alerte", "mauvais": "t-erreur", "neutre": "t-neutre"}
DUREES = {"rapide": 0.9, "normal": 2.0, "lent": 4.5}


def _court(d, cle, maxi, ou="", facultatif=False):
    valeur = texte(d, cle, facultatif=facultatif, ou=ou)
    if len(valeur) > maxi:
        raise Erreur(f"{ou + '.' if ou else ''}{cle} : {maxi} caractères au plus, {len(valeur)} reçus")
    return valeur


def _image(d, cible):
    brut = texte(d, "image")
    fichier = Path(brut)
    if not fichier.is_absolute():
        raise Erreur(f"image : chemin absolu attendu, reçu « {brut} »")
    if not fichier.is_file():
        raise Erreur(f"image : fichier introuvable, « {brut} »")
    source = fichier.as_uri() if cible == "navigateur" else brut
    alt = texte(d, "titre", facultatif=True) or texte(d, "reponse", facultatif=True) or "Illustration"
    return f'<img class="v-image" src="{e(source)}" alt="{e(alt)}">'


def _acteurs(d):
    acteurs = {}
    for i, a in enumerate(liste(d, "acteurs", mini=2, maxi=5)):
        ou = f"acteurs[{i}]"
        objet(a, ou)
        ident = texte(a, "id", ou=ou)
        if ident in acteurs:
            raise Erreur(f"{ou}.id : « {ident} » déjà utilisé")
        ton = choix(a, "ton", list(TONS), defaut="", ou=ou)
        acteurs[ident] = {
            "rang": i,
            "icone": choix(a, "icone", list(ICONES), ou=ou),
            "nom": _court(a, "nom", 18, ou),
            "detail": _court(a, "detail", 22, ou, facultatif=True),
            "couleur": TONS[ton] if ton else f"c{i % 6 + 1}",
        }
    return acteurs


def _flux(d, acteurs):
    flux = []
    for i, f in enumerate(liste(d, "flux", mini=0, maxi=8) if d.get("flux") is not None else []):
        ou = f"flux[{i}]"
        objet(f, ou)
        de, vers = texte(f, "de", ou=ou), texte(f, "vers", ou=ou)
        for cle, ident in (("de", de), ("vers", vers)):
            if ident not in acteurs:
                raise Erreur(f"{ou}.{cle} : aucun acteur n'a l'id « {ident} »")
        if de == vers:
            raise Erreur(f"{ou} : un flux ne peut pas relier « {de} » à lui-même")
        ton = choix(f, "ton", list(TONS), defaut="", ou=ou)
        flux.append({
            "a": acteurs[de]["rang"], "b": acteurs[vers]["rang"],
            "texte": _court(f, "texte", 30, ou, facultatif=True),
            "couleur": TONS[ton] if ton else acteurs[de]["couleur"],
            "duree": DUREES[choix(f, "vitesse", list(DUREES), defaut="normal", ou=ou)],
        })
    return flux


def _placer(flux, pas, largeur):
    """Flux droit entre deux voisins si la place suffit, sinon arc : aller au-dessus, retour en dessous."""
    droits, arcs = set(), {"haut": [], "bas": []}
    for f in flux:
        a, b = f["a"], f["b"]
        f["demi"] = len(f["texte"]) * 3.8
        if abs(a - b) == 1 and (a, b) not in droits and f["demi"] * 2 <= pas - COTE - 12:
            droits.add((a, b))
            f["cote"] = "droit"
        else:
            f["cote"] = "haut" if a < b else "bas"
            arcs[f["cote"]].append(f)
    for f in flux:
        if f["cote"] == "droit":
            f["ecart"] = 0 if (f["b"], f["a"]) not in droits else -20 if f["a"] < f["b"] else 20
    etages = {}
    for cote, groupe in arcs.items():
        occupes = []
        for f in sorted(groupe, key=lambda f: abs(f["a"] - f["b"])):
            x1, x2 = sorted((pas * (f["a"] + 0.5), pas * (f["b"] + 0.5)))
            f["lx"] = min(max((x1 + x2) / 2, f["demi"] + 4), largeur - f["demi"] - 4)
            debut, fin = min(x1, f["lx"] - f["demi"]), max(x2, f["lx"] + f["demi"])
            f["etage"] = 0
            while any(k == f["etage"] and debut < z and fin > y for k, y, z in occupes):
                f["etage"] += 1
            occupes.append((f["etage"], debut, fin))
        etages[cote] = max((f["etage"] + 1 for f in groupe), default=0)
    return etages


def _scene(d):
    acteurs = _acteurs(d)
    flux = _flux(d, acteurs)
    # Peu d'acteurs : scène plus étroite, donc affichée plus grande et encore lisible sur un téléphone.
    largeur = 580 if len(acteurs) <= 3 else 712
    pas = largeur / len(acteurs)
    etages = _placer(flux, pas, largeur)

    def marge(n):
        return 26 + SOMMET + ETAGE * (n - 1) if n else 4

    haut = marge(etages["haut"])
    noms = 50 if any(a["detail"] for a in acteurs.values()) else 32
    bas = haut + COTE + noms
    hauteur = bas + marge(etages["bas"])

    traces, textes = [], []
    for k, f in enumerate(flux):
        x1, x2 = pas * (f["a"] + 0.5), pas * (f["b"] + 0.5)
        sens = 1 if x2 > x1 else -1
        if f["cote"] == "droit":
            y = haut + COTE / 2 + f["ecart"]
            chemin = f"M{x1 + sens * (COTE / 2 + 6):.1f},{y:.1f} L{x2 - sens * (COTE / 2 + 8):.1f},{y:.1f}"
            lx, ly = (x1 + x2) / 2, y + (22 if f["ecart"] > 0 else -12)
        else:
            vers_haut = f["cote"] == "haut"
            depart = haut - 6 if vers_haut else bas + 2
            sommet = SOMMET + ETAGE * f["etage"]
            y = depart + (-1 if vers_haut else 1) * sommet / 0.75
            retrait = 24 - 16 * min(f["etage"], 2)
            x1, x2 = x1 + sens * retrait, x2 - sens * retrait
            chemin = f"M{x1:.1f},{depart:.1f} C{x1:.1f},{y:.1f} {x2:.1f},{y:.1f} {x2:.1f},{depart:.1f}"
            lx, ly = f["lx"], depart - sommet - 8 if vers_haut else depart + sommet + 16
        traces.append(
            f'<g class="{f["couleur"]}"><path class="v-i-flux" d="{chemin}" marker-end="url(#v-fleche)"/>'
            f'<circle class="v-mobile" r="7"><animateMotion dur="{f["duree"]}s" begin="-{k * 0.4:.1f}s" '
            f'repeatCount="indefinite" path="{chemin}"/></circle></g>'
        )
        if f["texte"]:
            textes.append(f'<text class="v-i-texte {f["couleur"]}" x="{lx:.1f}" y="{ly:.1f}">{e(f["texte"])}</text>')

    blocs = []
    for a in acteurs.values():
        cx = pas * (a["rang"] + 0.5)
        detail = f'<text class="v-i-detail" x="{cx:.1f}" y="{haut + COTE + 42}">{e(a["detail"])}</text>' if a["detail"] else ""
        blocs.append(
            f'<g class="{a["couleur"]}"><rect class="v-i-tuile" x="{cx - COTE / 2:.1f}" y="{haut}" width="{COTE}" height="{COTE}" rx="26"/>'
            + icone(a["icone"], cx - 24, haut + COTE / 2 - 24, 48)
            + f'<text class="v-i-nom" x="{cx:.1f}" y="{haut + COTE + 24}">{e(a["nom"])}</text>{detail}</g>'
        )
    noms_acteurs = [a["nom"] for a in acteurs.values()]
    alt = equivalent(noms_acteurs, [(noms_acteurs[f["a"]], noms_acteurs[f["b"]], f["texte"]) for f in flux])
    return (
        f'<div class="v-defile"><svg class="v-scene{" large" if largeur > 580 else ""}" viewBox="0 0 {largeur} {hauteur}" role="img" aria-label="{alt}">\n'
        '<defs><marker id="v-fleche" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" '
        'markerUnits="userSpaceOnUse" orient="auto"><path class="v-i-pointe" d="M1,1 L9,5 L1,9 z"/></marker></defs>\n'
        + "\n".join(traces + blocs + textes) + "\n</svg></div>"
    )


def rendre(d, cible="t3"):
    if d.get("image") is None and d.get("acteurs") is None:
        raise Erreur("acteurs ou image : l'un des deux est obligatoire")
    reponse = _court(d, "reponse", 140, facultatif=True)
    entete = f'<p class="v-reponse">{e(reponse)}</p>\n' if reponse else ""
    return entete + (_image(d, cible) if d.get("image") is not None else _scene(d))
