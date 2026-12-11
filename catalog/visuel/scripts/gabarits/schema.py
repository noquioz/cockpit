"""Boîtes rangées par niveau, de haut en bas, reliées par des flèches. SVG à taille fixe."""
from .commun import Erreur, e, liste, objet, texte

L, H, ECART_X, ECART_Y, MARGE = 156, 60, 32, 64, 14
PAR_LIGNE = 18


def _couper(libelle):
    """Trois lignes au plus, coupées entre les mots, « … » au-delà."""
    lignes, courante = [], ""
    for mot in libelle.split():
        essai = f"{courante} {mot}".strip()
        if len(essai) <= PAR_LIGNE or not courante:
            courante = essai
        else:
            lignes.append(courante)
            courante = mot
    lignes.append(courante)
    if len(lignes) > 3:
        lignes = lignes[:2] + [" ".join(lignes[2:])]
    return [l if len(l) <= PAR_LIGNE else l[: PAR_LIGNE - 1].rstrip() + "…" for l in lignes]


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
        noeuds[ident] = {"libelle": texte(n, "libelle", ou=ou), "niveau": niveau, "groupe": groupe}
    return noeuds, groupes


def _trace(a, b):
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
    if abs(bx - ax) <= L + ECART_X:
        x1, x2 = (ax + L, bx - 2) if bx > ax else (ax, bx + L + 2)
        y = ay + H / 2
        return f"M{x1},{y} L{x2},{y}", ((x1 + x2) / 2, ay - 12)
    x1, x2, y = ax + L / 2, bx + L / 2, ay + H
    creux = y + ECART_Y * 0.6
    return f"M{x1},{y} C{x1},{creux} {x2},{creux} {x2},{y + 2}", ((x1 + x2) / 2, y + ECART_Y * 0.45 + 4)


def rendre(d):
    noeuds, groupes = _noeuds(d)
    niveaux = sorted({n["niveau"] for n in noeuds.values()})
    rangs = [[i for i, n in noeuds.items() if n["niveau"] == niveau] for niveau in niveaux]
    large = max(len(r) for r in rangs)
    largeur = 2 * MARGE + large * L + (large - 1) * ECART_X
    hauteur = 2 * MARGE + len(rangs) * H + (len(rangs) - 1) * ECART_Y
    for r, rang in enumerate(rangs):
        depart = (largeur - (len(rang) * L + (len(rang) - 1) * ECART_X)) / 2
        for c, ident in enumerate(rang):
            noeuds[ident]["x"] = depart + c * (L + ECART_X)
            noeuds[ident]["y"] = MARGE + r * (H + ECART_Y)

    liens, etiquettes = [], []
    for i, lien in enumerate(liste(d, "liens", mini=0) if d.get("liens") is not None else []):
        ou = f"liens[{i}]"
        objet(lien, ou)
        de, vers = texte(lien, "de", ou=ou), texte(lien, "vers", ou=ou)
        for cle, ident in (("de", de), ("vers", vers)):
            if ident not in noeuds:
                raise Erreur(f"{ou}.{cle} : aucun nœud n'a l'id « {ident} »")
        if de == vers:
            raise Erreur(f"{ou} : un lien ne peut pas relier « {de} » à lui-même")
        chemin, (lx, ly) = _trace(noeuds[de], noeuds[vers])
        liens.append(f'<path class="v-s-lien" d="{chemin}" marker-end="url(#v-pointe)"/>')
        libelle = texte(lien, "libelle", facultatif=True, ou=ou)
        if libelle:
            etiquettes.append(f'<text class="v-s-etiquette" x="{lx:.1f}" y="{ly + 4:.1f}">{e(libelle)}</text>')

    boites = []
    for n in noeuds.values():
        couleur = f' c{groupes.index(n["groupe"]) % 6 + 1}' if n["groupe"] else ""
        lignes = _couper(n["libelle"])
        cx, haut = n["x"] + L / 2, n["y"] + H / 2 - (len(lignes) - 1) * 8 + 4.5
        textes = "".join(f'<text class="v-s-texte" x="{cx:.1f}" y="{haut + k * 16:.1f}">{e(l)}</text>' for k, l in enumerate(lignes))
        boites.append(
            f'<g><title>{e(n["libelle"])}</title>'
            f'<rect class="v-s-boite{couleur}" x="{n["x"]:.1f}" y="{n["y"]:.1f}" width="{L}" height="{H}" rx="8"/>{textes}</g>'
        )

    legende = ""
    if groupes:
        legende = '\n<div class="v-legende">' + "".join(
            f'<span class="c{i % 6 + 1}"><i></i>{e(g)}</span>' for i, g in enumerate(groupes)
        ) + "</div>"
    return (
        f'<div class="v-defile"><svg class="v-schema-svg" width="{largeur}" height="{hauteur}" viewBox="0 0 {largeur} {hauteur}" role="img">\n'
        '<defs><marker id="v-pointe" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" '
        'markerUnits="userSpaceOnUse" orient="auto"><path class="v-s-pointe" d="M0,1 L10,5 L0,9 z"/></marker></defs>\n'
        + "\n".join(liens) + "\n" + "\n".join(boites) + "\n" + "\n".join(etiquettes)
        + f"\n</svg></div>{legende}"
    )
