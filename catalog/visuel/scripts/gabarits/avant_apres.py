"""Liste de changements, chacun avec sa valeur avant et sa valeur après."""
from .commun import Erreur, badge, choix, e, liste, objet, texte

TYPES = {
    "ajout": ("ok", "+", "Ajout"),
    "modification": ("info", "~", "Modification"),
    "suppression": ("erreur", "−", "Suppression"),
}
VIDE = '<span class="v-aa-vide">rien</span>'


def rendre(d):
    lignes = []
    for i, c in enumerate(liste(d, "changements")):
        ou = f"changements[{i}]"
        objet(c, ou)
        nom = texte(c, "libelle", ou=ou)
        avant = texte(c, "avant", facultatif=True, ou=ou)
        apres = texte(c, "apres", facultatif=True, ou=ou)
        if not avant and not apres:
            raise Erreur(f"{ou} : avant ou apres obligatoire")
        defaut = "ajout" if not avant else "suppression" if not apres else "modification"
        ton, symbole, libelle = TYPES[choix(c, "type", list(TYPES), defaut=defaut, ou=ou)]
        lignes.append(
            f'<div class="v-aa-ligne t-{ton}">'
            f'<div class="v-aa-nom"><span>{e(nom)}</span>{badge(ton, symbole, libelle)}</div>'
            f'<div class="v-aa-avant{" barre" if avant else ""}{" long" if len(avant) > 12 else ""}">{e(avant) if avant else VIDE}</div>'
            '<div class="v-aa-fleche" aria-label="devient">→</div>'
            f'<div class="v-aa-apres{" long" if len(apres) > 12 else ""}">{e(apres) if apres else VIDE}</div>'
            "</div>"
        )
    return '<div class="v-aa">\n' + "\n".join(lignes) + "\n</div>"
