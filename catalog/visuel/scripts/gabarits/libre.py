"""Fragment HTML écrit par l'agent, posé sur le socle."""
from .commun import Erreur


def rendre(d):
    fragment = d.get("html")
    if not isinstance(fragment, str) or not fragment.strip():
        raise Erreur("html : fragment HTML obligatoire, en texte")
    return fragment
