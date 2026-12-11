"""Une carte par option, la recommandée en grand. Le premier critère sert de chiffre vedette."""
from .commun import Erreur, choix, e, en_texte, liste, objet, texte

TONS = {"bon": ("ok", "✓"), "moyen": ("alerte", "~"), "mauvais": ("erreur", "✕")}


def _valeur(valeur, ou):
    """Texte et ton (vide si aucun) d'une valeur."""
    if isinstance(valeur, dict):
        return texte(valeur, "texte", ou=ou), choix(valeur, "ton", list(TONS), defaut="", ou=ou)
    return en_texte(valeur, ou), ""


def _critere(nom, valeur, ton, vedette, longue):
    classe, symbole = TONS.get(ton, ("neutre", "•"))
    if vedette:
        return f'<div class="v-vedette{" long" if longue else ""}"><dt>{e(nom)}</dt><dd>{e(valeur)}</dd></div>'
    return (
        f'<div class="v-critere t-{classe}"><i aria-hidden="true">{symbole}</i>'
        f"<dt>{e(nom)}</dt><dd>{e(valeur)}</dd></div>"
    )


def rendre(d):
    options = []
    for i, o in enumerate(liste(d, "options", mini=2, maxi=5)):
        ou = f"options[{i}]"
        if isinstance(o, dict):
            options.append((texte(o, "nom", ou=ou), bool(o.get("recommandee"))))
        else:
            options.append((en_texte(o, ou), False))
    contenus = [[] for _ in options]
    for i, c in enumerate(liste(d, "criteres")):
        ou = f"criteres[{i}]"
        objet(c, ou)
        nom = texte(c, "nom", ou=ou)
        valeurs = liste(c, "valeurs", ou=ou)
        if len(valeurs) != len(options):
            raise Erreur(f"{ou}.valeurs : {len(options)} valeurs attendues (une par option), {len(valeurs)} reçues")
        lues = [_valeur(v, f"{ou}.valeurs[{j}]") for j, v in enumerate(valeurs)]
        # Même taille sur toutes les cartes : la plus longue valeur décide.
        longue = max(len(v) for v, _ in lues) > 13
        for contenu, (valeur, ton) in zip(contenus, lues):
            contenu.append(_critere(nom, valeur, ton, i == 0, longue))
    cartes = [
        f'<section class="v-carte{" reco" if reco else ""}">'
        + ('<div class="v-sceau">★ Recommandée</div>' if reco else "")
        + f'<h2>{e(nom)}</h2><dl>{"".join(contenu)}</dl></section>'
        for (nom, reco), contenu in zip(options, contenus)
    ]
    return '<div class="v-cartes">\n' + "\n".join(cartes) + "\n</div>"
