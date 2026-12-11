"""État d'une liste d'éléments en tuiles : les erreurs en tête et en grand, le reste autour."""
from .commun import badge, choix, e, liste, objet, texte

# statut → (ton, symbole, libellé, libellé du résumé au singulier, au pluriel)
STATUTS = {
    "erreur": ("erreur", "✕", "Erreur", "erreur", "erreurs"),
    "alerte": ("alerte", "!", "Alerte", "alerte", "alertes"),
    "ok": ("ok", "✓", "OK", "OK", "OK"),
    "inconnu": ("neutre", "?", "Inconnu", "inconnu", "inconnus"),
}


def rendre(d):
    tuiles, compte = [], {}
    elements = liste(d, "elements")
    for i, el in enumerate(elements):
        ou = f"elements[{i}]"
        objet(el, ou)
        statut = choix(el, "statut", list(STATUTS), ou=ou)
        compte[statut] = compte.get(statut, 0) + 1
        ton, symbole, libelle = STATUTS[statut][:3]
        tuiles.append((statut, {
            "ton": ton, "symbole": symbole, "libelle": libelle,
            "nom": texte(el, "nom", ou=ou),
            "detail": texte(el, "detail", facultatif=True, ou=ou),
            "valeur": texte(el, "valeur", facultatif=True, ou=ou),
        }))
    ordre = list(STATUTS)
    tuiles.sort(key=lambda t: ordre.index(t[0]))
    # Une ou deux erreurs prennent la vedette. Au-delà, des tuiles égales restent plus lisibles.
    grandes = compte.get("erreur", 0) <= 2
    html = []
    for statut, t in tuiles:
        grande = " grande" if statut == "erreur" and grandes else ""
        html.append(
            f'<div class="v-tuile{grande} t-{t["ton"]}">'
            f'<div class="v-tuile-tete"><i aria-hidden="true">{t["symbole"]}</i><span>{t["libelle"]}</span></div><div>'
            + (f'<div class="v-tuile-valeur">{e(t["valeur"])}</div>' if t["valeur"] else "")
            + f'<div class="v-tuile-nom">{e(t["nom"])}</div>'
            + (f'<div class="v-tuile-detail">{e(t["detail"])}</div>' if t["detail"] else "")
            + "</div></div>"
        )
    presents = [s for s in STATUTS if s in compte]
    jauge = "".join(f'<i class="t-{STATUTS[s][0]}" style="flex:{compte[s]}"></i>' for s in presents)
    resume = "".join(
        badge(STATUTS[s][0], STATUTS[s][1], f"{compte[s]} {STATUTS[s][3] if compte[s] == 1 else STATUTS[s][4]}")
        for s in presents
    )
    return (
        f'<div class="v-jauge" aria-hidden="true">{jauge}</div><div class="v-resume">{resume}</div>\n'
        '<div class="v-tuiles">\n' + "\n".join(html) + "\n</div>"
    )
