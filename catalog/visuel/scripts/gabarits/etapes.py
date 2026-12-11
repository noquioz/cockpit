"""Processus ou plan en étapes : un parcours sinueux, ou une liste verticale si l'écran est étroit."""
from .commun import Erreur, choix, e, fmt, liste, nombre, objet, texte

STATUTS = {
    "fait": ("ok", "✓", "Fait"),
    "en-cours": ("info", "●", "En cours"),
    "a-faire": ("neutre", "", "À faire"),
    "bloque": ("erreur", "!", "Bloqué"),
}


ROUTE_MAXI = 6


def rendre(d):
    etapes = liste(d, "etapes")
    lignes = []
    for i, et in enumerate(etapes):
        ou = f"etapes[{i}]"
        objet(et, ou)
        statut = choix(et, "statut", list(STATUTS), defaut="a-faire", ou=ou)
        ton, symbole, libelle = STATUTS[statut]
        titre = texte(et, "titre", ou=ou)
        detail = texte(et, "detail", facultatif=True, ou=ou)
        puce, muette = symbole or str(i + 1), ' aria-hidden="true"'
        if et.get("avancement") is not None:
            avancement = nombre(et["avancement"], f"{ou}.avancement")
            if not 0 <= avancement <= 100:
                raise Erreur(f"{ou}.avancement : nombre entre 0 et 100 attendu")
            if statut == "en-cours":
                puce, muette = f"{fmt(round(avancement))}%", ""
        trait = ""
        if i < len(etapes) - 1:
            courbe = "M0,0 C50,0 50,100 100,100" if i % 2 == 0 else "M0,100 C50,100 50,0 100,0"
            trait = (
                '<svg class="v-trait" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">'
                f'<path d="{courbe}"/></svg>'
            )
        lignes.append(
            f'<li class="v-etape {statut} t-{ton}">{trait}<div class="v-etape-puce"{muette}>{puce}</div>'
            f'<div class="v-etape-corps"><div class="v-etape-titre">{e(titre)}</div>'
            f'<div class="v-etape-statut">{libelle}</div>'
            + (f'<div class="v-etape-detail">{e(detail)}</div>' if detail else "")
            + "</div></li>"
        )
    route = " v-route" if 1 < len(etapes) <= ROUTE_MAXI else ""
    return f'<ol class="v-etapes-liste{route}">\n' + "\n".join(lignes) + "\n</ol>"
