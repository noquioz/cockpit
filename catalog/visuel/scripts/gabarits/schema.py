"""Boîtes rangées par niveau, de haut en bas, reliées par des flèches. SVG à taille fixe."""
from .commun import Erreur, choix, e, equivalent, liste, objet, texte
from .icones import ICONES, icone

L, H, ECART_Y, MARGE, MARGE_Y = 160, 66, 62, 6, 20
PAR_LIGNE, PAR_LIGNE_ICONE = 18, 13


def _couper(libelle, par_ligne=PAR_LIGNE, maxi=3):
    """Trois lignes au plus, coupées entre les mots, « … » au-delà."""
    lignes, courante = [], ""
    for mot in libelle.split():
        essai = f"{courante} {mot}".strip()
        if len(essai) <= par_ligne or not courante:
            courante = essai
        else:
            lignes.append(courante)
            courante = mot
    lignes.append(courante)
    if len(lignes) > maxi:
        lignes = lignes[: maxi - 1] + [" ".join(lignes[maxi - 1 :])]
    return [l if len(l) <= par_ligne else l[: par_ligne - 1].rstrip() + "…" for l in lignes]


def _noeuds(d):
    noeuds, groupes = {}, []
    for i, n in enumerate(liste(d, "noeuds", maxi=30)):
        ou = f"noeuds[{i}]"
        objet(n, ou)
        ident = texte(n, "id", ou=ou)
        if ident in noeuds:
            raise Erreur(f"{ou}.id : « {ident} » déjà utilisé")
        niveau = n.get("niveau", 0)
        if isinstance(niveau, bool) or not isinstance(niveau, int) or niveau < 0:
            raise Erreur(f"{ou}.niveau : entier positif attendu pour « {ident} »")
        groupe = texte(n, "groupe", facultatif=True, ou=ou)
        if groupe and groupe not in groupes:
            groupes.append(groupe)
        noeuds[ident] = {
            "libelle": texte(n, "libelle", ou=ou), "niveau": niveau, "groupe": groupe,
            "detail": texte(n, "detail", facultatif=True, ou=ou),
            "icone": choix(n, "icone", list(ICONES), defaut="", ou=ou),
        }
    return noeuds, groupes


def _trace(a, b, ecart_x):
    """Chemin SVG de la boîte a vers la boîte b, et position du libellé."""
    ax, ay, bx, by = a["x"], a["y"], b["x"], b["y"]
    if by > ay:
        x1, y1, x2, y2 = ax + L / 2, ay + H, bx + L / 2, by - 2
        m = (y1 + y2) / 2
        return f"M{x1},{y1} C{x1},{m} {x2},{m} {x2},{y2}", ((x1 + x2) / 2, m)
    if by < ay:
        x1, y1, x2, y2 = ax + L / 2, ay, bx + L / 2, by + H + 2
        m = (y1 + y2) / 2
        return f"M{x1},{y1} C{x1},{m} {x2},{m} {x2},{y2}", ((x1 + x2) / 2, m)
    if abs(bx - ax) <= L + ecart_x:
        x1, x2 = (ax + L, bx - 2) if bx > ax else (ax, bx + L + 2)
        y = ay + H / 2
        return f"M{x1},{y} L{x2},{y}", ((x1 + x2) / 2, ay - 12)
    x1, x2, y = ax + L / 2, bx + L / 2, ay + H
    creux = y + ECART_Y * 0.6
    return f"M{x1},{y} C{x1},{creux} {x2},{creux} {x2},{y + 2}", ((x1 + x2) / 2, y + ECART_Y * 0.45 + 4)


def _couleur(n, groupes):
    return f"c{groupes.index(n['groupe']) % 6 + 1}" if n["groupe"] else "t-neutre"


def rendre(d):
    noeuds, groupes = _noeuds(d)
    niveaux = sorted({n["niveau"] for n in noeuds.values()})
    rangs = [[i for i, n in noeuds.items() if n["niveau"] == niveau] for niveau in niveaux]
    large = max(len(r) for r in rangs)
    # Quatre boîtes tiennent dans la largeur du fil, moins de boîtes respirent davantage.
    ecart_x = max(20, min(72, (700 - large * L) // max(1, large - 1)))
    largeur = 2 * MARGE + large * L + (large - 1) * ecart_x
    hauteur = 2 * MARGE_Y + len(rangs) * H + (len(rangs) - 1) * ECART_Y
    for r, rang in enumerate(rangs):
        depart = (largeur - (len(rang) * L + (len(rang) - 1) * ecart_x)) / 2
        for c, ident in enumerate(rang):
            noeuds[ident]["x"] = depart + c * (L + ecart_x)
            noeuds[ident]["y"] = MARGE_Y + r * (H + ECART_Y)

    liens, etiquettes, relations = [], [], []
    for i, lien in enumerate(liste(d, "liens", mini=0) if d.get("liens") is not None else []):
        ou = f"liens[{i}]"
        objet(lien, ou)
        de, vers = texte(lien, "de", ou=ou), texte(lien, "vers", ou=ou)
        for cle, ident in (("de", de), ("vers", vers)):
            if ident not in noeuds:
                raise Erreur(f"{ou}.{cle} : aucun nœud n'a l'id « {ident} »")
        if de == vers:
            raise Erreur(f"{ou} : un lien ne peut pas relier « {de} » à lui-même")
        chemin, (lx, ly) = _trace(noeuds[de], noeuds[vers], ecart_x)
        couleur = _couleur(noeuds[de], groupes)
        liens.append(
            f'<path class="v-s-lien" d="{chemin}" marker-end="url(#v-pointe)"/>'
            f'<circle class="v-mobile {couleur}" r="4.5"><animateMotion dur="2.2s" begin="-{i * 0.5 % 2.2:.1f}s" '
            f'repeatCount="indefinite" path="{chemin}"/></circle>'
        )
        a, b = noeuds[de], noeuds[vers]
        if a["y"] == b["y"] and abs(b["x"] - a["x"]) > L + ecart_x:
            # Ce lien passe sous la rangée : lui laisser la place, avec son libellé.
            hauteur = max(hauteur, int(a["y"] + H + ECART_Y * 0.45 + 18))
        libelle = texte(lien, "libelle", facultatif=True, ou=ou)
        relations.append((a["libelle"], b["libelle"], libelle))
        if libelle:
            etiquettes.append(f'<text class="v-s-etiquette" x="{lx:.1f}" y="{ly + 4:.1f}">{e(libelle)}</text>')

    boites = []
    for n in noeuds.values():
        couleur = _couleur(n, groupes)
        gauche = n["x"] + 48 if n["icone"] else n["x"] + L / 2
        detail = _couper(n["detail"], 17 if n["icone"] else 24, 1) if n["detail"] else []
        lignes = _couper(n["libelle"], PAR_LIGNE_ICONE if n["icone"] else PAR_LIGNE, 2 if detail else 3)
        haut = n["y"] + H / 2 - (len(lignes) + len(detail) - 1) * 8 + 4.5
        classe = " gauche" if n["icone"] else ""
        textes = "".join(
            f'<text class="{"v-s-texte" if k < len(lignes) else "v-s-detail"}{classe}" x="{gauche:.1f}" y="{haut + k * 16:.1f}">{e(l)}</text>'
            for k, l in enumerate(lignes + detail)
        )
        dessin = icone(n["icone"], n["x"] + 14, n["y"] + H / 2 - 12) if n["icone"] else ""
        boites.append(
            f'<g class="{couleur}"><title>{e(n["libelle"])}</title>'
            f'<rect class="v-s-boite" x="{n["x"]:.1f}" y="{n["y"]:.1f}" width="{L}" height="{H}" rx="16"/>{dessin}{textes}</g>'
        )

    legende = ""
    if groupes:
        legende = '\n<div class="v-legende">' + "".join(
            f'<span class="c{i % 6 + 1}"><i></i>{e(g)}</span>' for i, g in enumerate(groupes)
        ) + "</div>"
    alt = equivalent([n["libelle"] for n in noeuds.values()], relations)
    return (
        f'<div class="v-defile"><svg class="v-schema-svg" width="{largeur}" height="{hauteur}" viewBox="0 0 {largeur} {hauteur}" role="img" aria-label="{alt}">\n'
        '<defs><marker id="v-pointe" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" '
        'markerUnits="userSpaceOnUse" orient="auto"><path class="v-s-pointe" d="M0,1 L10,5 L0,9 z"/></marker></defs>\n'
        + "\n".join(liens) + "\n" + "\n".join(boites) + "\n" + "\n".join(etiquettes)
        + f"\n</svg></div>{legende}"
    )
