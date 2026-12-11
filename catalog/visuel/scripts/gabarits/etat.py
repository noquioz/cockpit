"""État d'une liste d'éléments, avec un résumé par statut en tête."""
from .commun import badge, choix, e, liste, objet, texte

# statut → (ton, symbole, libellé, libellé du résumé au singulier, au pluriel)
STATUTS = {
    "erreur": ("erreur", "✕", "Erreur", "erreur", "erreurs"),
    "alerte": ("alerte", "!", "Alerte", "alerte", "alertes"),
    "ok": ("ok", "✓", "OK", "OK", "OK"),
    "inconnu": ("neutre", "?", "Inconnu", "inconnu", "inconnus"),
}


def rendre(d):
    lignes, compte = [], {}
    for i, el in enumerate(liste(d, "elements")):
        ou = f"elements[{i}]"
        objet(el, ou)
        statut = choix(el, "statut", list(STATUTS), ou=ou)
        compte[statut] = compte.get(statut, 0) + 1
        ton, symbole, libelle = STATUTS[statut][:3]
        detail = texte(el, "detail", facultatif=True, ou=ou)
        valeur = texte(el, "valeur", facultatif=True, ou=ou)
        lignes.append(
            '<div class="v-etat-ligne">'
            f"<div>{badge(ton, symbole, libelle)}</div>"
            f'<div class="v-etat-nom">{e(texte(el, "nom", ou=ou))}'
            + (f'<span class="v-etat-detail">{e(detail)}</span>' if detail else "")
            + f'</div><div class="v-etat-valeur">{e(valeur)}</div></div>'
        )
    resume = "".join(
        badge(STATUTS[s][0], STATUTS[s][1], f"{compte[s]} {STATUTS[s][3] if compte[s] == 1 else STATUTS[s][4]}")
        for s in STATUTS
        if s in compte
    )
    return f'<div class="v-resume">{resume}</div>\n<div class="v-etat-liste">\n' + "\n".join(lignes) + "\n</div>"
