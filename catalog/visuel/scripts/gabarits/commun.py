"""Contrôles et aides partagés par les gabarits."""
import html
import math


class Erreur(Exception):
    """Données refusées : le message nomme le champ fautif, pour que l'agent corrige."""


def e(valeur):
    return html.escape(str(valeur), quote=True)


def chemin(ou, cle):
    return f"{ou}.{cle}" if ou else cle


def objet(valeur, ou):
    if not isinstance(valeur, dict):
        raise Erreur(f"{ou} : objet attendu")
    return valeur


def en_texte(valeur, ou):
    """Texte non vide. Un nombre est accepté et converti."""
    if isinstance(valeur, bool) or not isinstance(valeur, (str, int, float)):
        raise Erreur(f"{ou} : texte attendu")
    valeur = str(valeur).strip()
    if not valeur:
        raise Erreur(f"{ou} : texte vide")
    return valeur


def texte(d, cle, facultatif=False, ou=""):
    if d.get(cle) is None or (facultatif and d[cle] == ""):
        if facultatif:
            return ""
        raise Erreur(f"{chemin(ou, cle)} : champ obligatoire absent")
    return en_texte(d[cle], chemin(ou, cle))


def liste(d, cle, mini=1, maxi=None, ou=""):
    nom = chemin(ou, cle)
    if d.get(cle) is None:
        raise Erreur(f"{nom} : champ obligatoire absent")
    valeur = d[cle]
    if not isinstance(valeur, list):
        raise Erreur(f"{nom} : liste attendue")
    if len(valeur) < mini:
        raise Erreur(f"{nom} : au moins {mini} élément(s), {len(valeur)} reçu(s)")
    if maxi is not None and len(valeur) > maxi:
        raise Erreur(f"{nom} : {maxi} éléments au plus, {len(valeur)} reçus")
    return valeur


def choix(d, cle, valeurs, defaut=None, ou=""):
    nom = chemin(ou, cle)
    if d.get(cle) is None:
        if defaut is not None:
            return defaut
        raise Erreur(f"{nom} : champ obligatoire absent ({', '.join(valeurs)})")
    if d[cle] not in valeurs:
        raise Erreur(f"{nom} : « {d[cle]} » inconnu, valeurs possibles : {', '.join(valeurs)}")
    return d[cle]


def nombre(valeur, ou):
    if isinstance(valeur, bool) or not isinstance(valeur, (int, float)) or not math.isfinite(valeur):
        raise Erreur(f"{ou} : nombre attendu")
    return float(valeur)


def fmt(valeur):
    """Nombre lisible : entier si possible, deux décimales au plus, milliers séparés par ’, virgule décimale."""
    if float(valeur).is_integer():
        brut = f"{int(valeur):,}"
    else:
        brut = f"{valeur:,.2f}".rstrip("0").rstrip(".")
    return brut.replace(",", "’").replace(".", ",")


def badge(ton, symbole, libelle):
    return f'<span class="v-badge t-{ton}"><b aria-hidden="true">{e(symbole)}</b> {e(libelle)}</span>'


def equivalent(noms, liens):
    """Texte équivalent d'un dessin, pour les lecteurs d'écran. liens : (de, vers, libellé facultatif)."""
    phrases = [", ".join(noms)] + [f"{de} vers {vers}" + (f" : {libelle}" if libelle else "") for de, vers, libelle in liens]
    return e(". ".join(phrases) + ".")
