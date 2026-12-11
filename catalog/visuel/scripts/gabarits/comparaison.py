"""Options en colonnes, critères en lignes, option recommandée mise en avant."""
from .commun import Erreur, badge, choix, e, en_texte, liste, objet, texte

TONS = {"bon": ("ok", "✓"), "moyen": ("alerte", "~"), "mauvais": ("erreur", "✕")}


def _cellule(valeur, ou):
    if isinstance(valeur, dict):
        ton = choix(valeur, "ton", list(TONS), defaut="", ou=ou)
        contenu = e(texte(valeur, "texte", ou=ou))
        if ton:
            classe, symbole = TONS[ton]
            contenu = f'<span class="v-ton t-{classe}" aria-hidden="true">{symbole}</span>{contenu}'
        return contenu
    return e(en_texte(valeur, ou))


def rendre(d):
    options = []
    for i, o in enumerate(liste(d, "options", mini=2, maxi=5)):
        ou = f"options[{i}]"
        if isinstance(o, dict):
            options.append((texte(o, "nom", ou=ou), bool(o.get("recommandee"))))
        else:
            options.append((en_texte(o, ou), False))
    lignes = []
    for i, c in enumerate(liste(d, "criteres")):
        ou = f"criteres[{i}]"
        objet(c, ou)
        valeurs = liste(c, "valeurs", ou=ou)
        if len(valeurs) != len(options):
            raise Erreur(f"{ou}.valeurs : {len(options)} valeurs attendues (une par option), {len(valeurs)} reçues")
        cellules = "".join(
            ('<td class="reco">' if options[j][1] else "<td>") + _cellule(v, f"{ou}.valeurs[{j}]") + "</td>"
            for j, v in enumerate(valeurs)
        )
        lignes.append(f'<tr><th scope="row">{e(texte(c, "nom", ou=ou))}</th>{cellules}</tr>')
    entetes = "".join(
        f'<th scope="col" class="reco">{badge("accent", "★", "Recommandée")}{e(nom)}</th>' if reco
        else f'<th scope="col">{e(nom)}</th>'
        for nom, reco in options
    )
    return (
        '<div class="v-defile"><table class="v-table">\n'
        f"<thead><tr><td></td>{entetes}</tr></thead>\n<tbody>\n" + "\n".join(lignes) + "\n</tbody>\n</table></div>"
    )
