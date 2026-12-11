"""Processus ou plan en étapes, avec l'avancement de chacune."""
from .commun import badge, choix, e, liste, objet, texte

STATUTS = {
    "fait": ("ok", "✓", "Fait"),
    "en-cours": ("info", "●", "En cours"),
    "a-faire": ("neutre", "○", "À faire"),
    "bloque": ("erreur", "!", "Bloqué"),
}


def rendre(d):
    lignes = []
    for i, et in enumerate(liste(d, "etapes")):
        ou = f"etapes[{i}]"
        objet(et, ou)
        statut = choix(et, "statut", list(STATUTS), defaut="a-faire", ou=ou)
        ton, symbole, libelle = STATUTS[statut]
        detail = texte(et, "detail", facultatif=True, ou=ou)
        lignes.append(
            f'<li class="v-etape {statut}"><div class="v-etape-puce t-{ton}" aria-hidden="true">{symbole}</div>'
            f'<div><div class="v-etape-titre"><span>{e(texte(et, "titre", ou=ou))}</span>{badge(ton, symbole, libelle)}</div>'
            + (f'<div class="v-etape-detail">{e(detail)}</div>' if detail else "")
            + "</div></li>"
        )
    return '<ol class="v-etapes-liste">\n' + "\n".join(lignes) + "\n</ol>"
