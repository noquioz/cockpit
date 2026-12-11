"""Barres horizontales en HTML ou lignes en SVG, une à six séries."""
from .commun import Erreur, choix, e, en_texte, fmt, liste, nombre, objet, texte


def _donnees(d):
    categories = [en_texte(c, f"categories[{i}]") for i, c in enumerate(liste(d, "categories", maxi=24))]
    series = []
    for i, s in enumerate(liste(d, "series", maxi=6)):
        ou = f"series[{i}]"
        objet(s, ou)
        valeurs = liste(s, "valeurs", ou=ou)
        if len(valeurs) != len(categories):
            raise Erreur(f"{ou}.valeurs : {len(categories)} valeurs attendues (une par catégorie), {len(valeurs)} reçues")
        series.append((texte(s, "nom", ou=ou), [nombre(v, f"{ou}.valeurs[{j}]") for j, v in enumerate(valeurs)]))
    return categories, series


def _ecart(valeurs):
    """Évolution entre la première et la dernière valeur, calculée sur les données reçues."""
    if len(valeurs) < 2 or valeurs[0] <= 0 or valeurs[-1] == valeurs[0]:
        return ""
    part = (valeurs[-1] - valeurs[0]) / valeurs[0] * 100
    return f' <em>{"▲" if part > 0 else "▼"} {e(fmt(round(abs(part), 1 if abs(part) < 10 else 0)))} %</em>'


def _legende(series):
    return '<div class="v-legende">' + "".join(
        f'<span class="c{i + 1}"><i></i>{e(nom)}</span>' for i, (nom, _) in enumerate(series)
    ) + "</div>\n"


def _barres(categories, series, unite):
    toutes = [v for _, valeurs in series for v in valeurs]
    bas, haut = min(0.0, min(toutes)), max(0.0, max(toutes))
    etendue = (haut - bas) or 1.0
    # Même largeur de piste à chaque rang, sinon les longueurs ne se comparent pas.
    large = max(len(fmt(v) + unite) for v in toutes)
    zero = f'<i class="v-g-zero" style="left:{-bas / etendue * 100:.2f}%"></i>' if bas < 0 else ""

    def rang(nom, valeur, couleur):
        gauche = (min(valeur, 0.0) - bas) / etendue * 100
        return (
            f'<div class="v-g-rang" style="--v-val:{large + 1}ch"><div class="v-g-nom" title="{e(nom)}">{e(nom)}</div>'
            f'<div class="v-g-piste c{couleur}"><i class="v-g-barre" style="left:{gauche:.2f}%;width:{abs(valeur) / etendue * 100:.2f}%"></i>{zero}</div>'
            f'<div class="v-g-val">{e(fmt(valeur) + unite)}</div></div>'
        )

    if len(series) == 1:
        return "\n".join(rang(c, series[0][1][i], 1) for i, c in enumerate(categories))
    groupes = [
        f'<div class="v-g-groupe"><div class="v-g-cat">{e(c)}</div>'
        + "".join(rang(nom, valeurs[i], k + 1) for k, (nom, valeurs) in enumerate(series))
        + "</div>"
        for i, c in enumerate(categories)
    ]
    return "\n".join(groupes)


def _lignes(categories, series, unite):
    toutes = [v for _, valeurs in series for v in valeurs]
    bas, haut = min(toutes), max(toutes)
    if bas > 0 and bas < haut * 0.6:
        bas = 0.0
    if haut == bas:
        bas, haut = bas - 1, haut + 1
    n = len(categories)

    def x(i):
        return 50.0 if n == 1 else i / (n - 1) * 100

    def y(v):
        return (haut - v) / (haut - bas) * 100

    grille = "".join(f'<line x1="0" x2="100" y1="{g}" y2="{g}"/>' for g in (0, 50))
    traces = "".join(
        f'<polyline class="c{k + 1}" points="{" ".join(f"{x(i):.2f},{y(v):.2f}" for i, v in enumerate(valeurs))}"/>'
        for k, (_, valeurs) in enumerate(series)
    )
    points = ""
    if n <= 12:
        points = "".join(
            f'<i class="v-g-pt c{k + 1}" style="left:{x(i):.2f}%;top:{y(v):.2f}%" title="{e(nom)}, {e(categories[i])} : {e(fmt(v) + unite)}"></i>'
            for k, (nom, valeurs) in enumerate(series)
            for i, v in enumerate(valeurs)
        )
    pas = max(1, -(-n // 6))
    visibles = sorted(set(range(0, n, pas)) | {n - 1})
    if len(visibles) > 1 and visibles[-1] - visibles[-2] < pas:
        visibles.pop(-2)
    axe_x = "".join(
        f'<span class="{"debut" if i == 0 and n > 1 else "fin" if i == n - 1 and n > 1 else ""}" style="left:{x(i):.2f}%">{e(categories[i])}</span>'
        for i in visibles
    )
    chiffres = "".join(
        f'<div class="v-g-chiffre c{k + 1}"><b>{e(fmt(valeurs[-1]) + unite)}</b><span><i></i>{e(nom)}{_ecart(valeurs)}</span></div>'
        for k, (nom, valeurs) in enumerate(series)
    )
    aire = ""
    if len(series) == 1 and n > 1:
        points_aire = " ".join(f"{x(i):.2f},{y(v):.2f}" for i, v in enumerate(series[0][1]))
        aire = (
            '<defs><linearGradient id="v-degrade" class="c1" x1="0" x2="0" y1="0" y2="1"><stop class="v-g-plein" offset="0"/>'
            f'<stop class="v-g-vide" offset="1"/></linearGradient></defs><polygon class="v-g-aire" points="0,100 {points_aire} 100,100"/>'
        )
    return (
        f'<div class="v-g-chiffres">{chiffres}</div>'
        + '<div class="v-g-zone">'
        f'<div class="v-g-axe-y"><span>{e(fmt(haut) + unite)}</span><span>{e(fmt((haut + bas) / 2) + unite)}</span><span>{e(fmt(bas) + unite)}</span></div>'
        f'<div class="v-g-trace"><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">{aire}{grille}{traces}</svg>{points}</div>'
        f'<div class="v-g-axe-x">{axe_x}</div></div>'
    )


def rendre(d):
    genre = choix(d, "type", ["barres", "lignes"], defaut="barres")
    unite = texte(d, "unite", facultatif=True)
    unite = (" " + unite) if unite and unite != "%" else unite
    categories, series = _donnees(d)
    if genre == "lignes":
        return _lignes(categories, series, unite)
    legende = _legende(series) if len(series) > 1 else ""
    return legende + _barres(categories, series, unite)
