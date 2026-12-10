#!/usr/bin/python3
"""Brouillon Gmail depuis une adresse au choix (alias « Envoyer en tant que »), que gwscli ne permet pas.

Ce script n'envoie jamais : il dépose un brouillon que l'utilisateur relit et envoie lui-même depuis Gmail.

Usage : with-secrets google -- brouillon.py <compte> connexion
        with-secrets google -- brouillon.py <compte> alias
        with-secrets google -- brouillon.py <compte> brouillon --de A --a B [--a C] [--cc D] --objet O \
                                     --texte fichier.txt [--html fichier.html] [--pj fichier.pdf] [--sans-signature]
        with-secrets google -- brouillon.py <compte> expediteur --brouillon ID --de A [--texte fichier.txt]
                                     [--sans-signature] [--garder-citation]

<compte> : un nom de services.google.comptes, dans profile/cockpit.json.

La signature Gmail de l'adresse choisie est ajoutée au brouillon (Gmail ne le fait que dans son interface).
« expediteur » change l'expéditeur d'un brouillon existant (par exemple une réponse préparée avec
gwscli create_draft --replyToMessageId, qui garde le fil, la copie et les pièces jointes), retire
l'historique cité que gwscli recopie et y ajoute la signature. Il sert à toute réponse, adresse principale comprise.
"""
# Python du système (/usr/bin/python3) : il a les certificats TLS, celui de python.org pas toujours.
import argparse
import base64
import hashlib
import html
import http.server
import mimetypes
import json
import os
import re
import secrets
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from email import policy
from email.message import EmailMessage
from email.parser import BytesParser
from email.utils import formataddr
from html.parser import HTMLParser

API = "https://gmail.googleapis.com/gmail/v1/users/me"
TOKEN_URL = "https://oauth2.googleapis.com/token"
# Créer des brouillons, et lire la liste des alias (settings.basic est le droit le plus étroit qui le permette ;
# il autorise aussi à modifier filtres et réglages Gmail, ce que ce script ne fait pas).
# Google n'a pas de droit « brouillon seulement » : gmail.compose permettrait aussi d'envoyer.
# Le blocage est donc dans ce script, qui n'appelle que /drafts (jamais /send).
SCOPES = ("https://www.googleapis.com/auth/gmail.compose "
          "https://www.googleapis.com/auth/gmail.settings.basic")


def stop(message, code=1):
    print(message, file=sys.stderr)
    sys.exit(code)


def client():
    ident, secret = os.environ.get("GOOGLE_CLIENT_ID"), os.environ.get("GOOGLE_CLIENT_SECRET")
    if not ident or not secret:
        stop("Client OAuth absent : lance « with-secrets google -- brouillon.py … » (skill secrets).", 3)
    return {"client_id": ident, "client_secret": secret}


def verifier_compte(compte):
    """Le compte doit figurer dans services.google.comptes du profil (comme pour google.sh)."""
    dossier = os.environ.get("COCKPIT_PROFILE") or os.path.join(
        os.environ.get("COCKPIT_ROOT") or os.path.expanduser("~/Cockpit"), "profile")
    fichier = os.path.join(dossier, "cockpit.json")
    try:
        with open(fichier, encoding="utf-8") as f:
            comptes = ((json.load(f).get("services") or {}).get("google") or {}).get("comptes") or []
    except FileNotFoundError:
        stop("Profil introuvable : %s manque." % fichier, 7)
    except (ValueError, AttributeError):
        stop("%s n'est pas un profil valide." % fichier, 7)
    if not isinstance(comptes, list) or not comptes:
        stop("Réglage services.google.comptes absent de profile/cockpit.json", 7)
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", compte) or compte not in comptes:
        stop("Compte Google inconnu : « %s ». Comptes déclarés : %s" % (compte, " ".join(map(str, comptes))), 2)


def dossier_donnees():
    """Données d'applications : %APPDATA% sous Windows, ~/Library/Application Support sous macOS."""
    if os.name == "nt":
        if not os.environ.get("APPDATA"):
            stop("APPDATA absent : dossier des données d'applications introuvable.")
        return os.environ["APPDATA"]
    return os.path.expanduser("~/Library/Application Support")


def chemin(compte):
    return os.path.join(dossier_donnees(), "cockpit", "google-brouillon", "%s.json" % compte)


def ouvrir(url):
    if os.name == "nt":
        os.startfile(url)
    else:
        subprocess.run(["open", url], check=True)


def appel(url, data=None, headers=None, methode=None):
    if urllib.parse.urlparse(url).path.rstrip("/").endswith("/send"):
        stop("Envoi interdit : ce script ne crée que des brouillons, l'utilisateur les envoie depuis Gmail.", 2)
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=headers or {}, method=methode), timeout=30) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        corps = e.read().decode(errors="replace")[:800]
        aide = "\nAccès expiré ou révoqué : relance la commande « connexion »." if "invalid_grant" in corps else ""
        stop("Google refuse (%s) : %s%s" % (e.code, corps, aide))
    except OSError as e:  # réseau, délai dépassé
        suite = (" Le brouillon a peut-être été créé : vérifie les « Brouillons » avant de relancer."
                 if url.endswith("/drafts") else "")
        stop("Google injoignable : %s.%s" % (e, suite))


def jeton(**champs):
    return appel(TOKEN_URL, urllib.parse.urlencode(dict(client(), **champs)).encode())


def acces(compte):
    client()  # vérifie les secrets avant de lire le disque
    try:
        with open(chemin(compte)) as f:
            refresh = json.load(f)["refresh_token"]
    except FileNotFoundError:
        stop("Pas d'accès pour « %s » : lance d'abord la commande « connexion »." % compte, 3)
    return jeton(grant_type="refresh_token", refresh_token=refresh)["access_token"]


def verifier_droits(reponse):
    # L'écran de consentement permet de décocher un droit.
    if "refresh_token" not in reponse or set(SCOPES.split()) - set(reponse.get("scope", "").split()):
        stop("Autorisation incomplète : relance « connexion » et coche tous les droits.")


def connexion(compte):
    """Autorisation OAuth dans le navigateur, retour sur un port local (PKCE)."""
    ident = client()["client_id"]
    etat, verif = secrets.token_urlsafe(24), secrets.token_urlsafe(48)
    defi = base64.urlsafe_b64encode(hashlib.sha256(verif.encode()).digest()).decode().rstrip("=")
    recu = {}

    class Retour(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            q = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(self.path).query))
            valide = q.get("state") == etat
            if valide:
                recu.update(q)
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            ok = valide and "code" in q
            self.wfile.write(("C'est bon, tu peux fermer cet onglet." if ok else "Accès non accordé.").encode())

        def log_message(self, *a):
            pass

    serveur = http.server.HTTPServer(("127.0.0.1", 0), Retour)
    serveur.timeout = 300
    redirection = "http://localhost:%d" % serveur.server_port
    url = "https://accounts.google.com/o/oauth2/v2/auth?" + urllib.parse.urlencode({
        "client_id": ident, "redirect_uri": redirection, "response_type": "code", "scope": SCOPES,
        "access_type": "offline", "prompt": "consent select_account", "state": etat,
        "code_challenge": defi, "code_challenge_method": "S256"})
    # Ouvert directement : with-secrets masquerait le client_id dans un lien affiché.
    ouvrir(url)
    print("Valide l'accès dans le navigateur (5 minutes)…", flush=True)
    serveur.handle_timeout = lambda: stop("Pas de réponse : connexion abandonnée.")
    while not recu:
        serveur.handle_request()
    serveur.server_close()
    if "code" not in recu:
        stop("Accès refusé : %s" % recu.get("error", "?"))
    reponse = jeton(grant_type="authorization_code", code=recu["code"], code_verifier=verif, redirect_uri=redirection)
    verifier_droits(reponse)
    # Montre quel compte Google a été choisi dans le navigateur, avant d'enregistrer sous ce nom.
    principale = next(a["sendAsEmail"] for a in liste_alias(reponse["access_token"]) if a.get("isPrimary"))
    cible = chemin(compte)
    os.makedirs(os.path.dirname(cible), mode=0o700, exist_ok=True)
    with os.fdopen(os.open(cible, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump({"refresh_token": reponse["refresh_token"]}, f)
    print("Accès brouillons enregistré pour « %s » : %s (à refaire si ce n'est pas le bon compte)." % (compte, principale))


def liste_alias(token):
    return appel(API + "/settings/sendAs", headers={"Authorization": "Bearer " + token})["sendAs"]


def choisir(liste, adresse):
    # Gmail remplace un expéditeur inconnu par l'adresse principale, sans erreur : on refuse avant.
    for a in liste:
        if a["sendAsEmail"].lower() == adresse.lower() and (a.get("isPrimary") or a.get("verificationStatus") == "accepted"):
            return a
    sys.exit("« %s » n'est pas une adresse d'envoi vérifiée de ce compte (voir la commande « alias »)." % adresse)


class _Texte(HTMLParser):
    """HTML de signature → texte brut (pour la partie texte du mail)."""
    def __init__(self):
        super().__init__()
        self.morceaux = []

    def handle_starttag(self, tag, attrs):
        if tag in ("br", "p", "div", "tr", "li"):
            self.morceaux.append("\n")

    def handle_endtag(self, tag):
        if tag in ("p", "div", "tr", "li"):
            self.morceaux.append("\n")

    def handle_data(self, data):
        self.morceaux.append(data)


def en_texte(fragment):
    t = _Texte()
    t.feed(fragment)
    lignes = [" ".join(l.split()) for l in "".join(t.morceaux).splitlines()]
    return "\n".join(l for l in lignes if l)


def signature_html(alias):
    sig = alias.get("signature") or ""
    if not sig:
        return ""
    return '<div dir="ltr" class="gmail_signature" data-smartmail="gmail_signature">%s</div>' % sig


LIEN = re.compile(r"https?://[^\s<>\"]+")
PUCE = re.compile(r"^\s*[-•*]\s+")
NUMERO = re.compile(r"^\s*\d+[.)]\s+")


def _liens(echappe):
    """Adresses en clair (déjà échappées) → liens cliquables, sans la ponctuation finale."""
    def lien(m):
        url = m.group(0)
        fin = re.search(r"[.,;:!?)»]+$", url)
        reste = fin.group(0) if fin else ""
        url = url[:len(url) - len(reste)]
        return '<a href="%s">%s</a>%s' % (url, url, reste)
    return LIEN.sub(lien, echappe)


def texte_en_html(texte):
    """Texte brut → HTML : paragraphes, lignes « - » en liste à puces, « 1. » en liste numérotée, liens cliquables."""
    blocs = []
    for bloc in texte.strip().split("\n\n"):
        morceaux, liste, balise = [], [], None
        for ligne in bloc.split("\n"):
            motif = PUCE if PUCE.match(ligne) else NUMERO if NUMERO.match(ligne) else None
            if motif:
                nouvelle = "ul" if motif is PUCE else "ol"
                if liste and nouvelle != balise:
                    morceaux.append(("liste", balise, liste))
                    liste = []
                balise = nouvelle
                liste.append(_liens(html.escape(motif.sub("", ligne, count=1))))
                continue
            if liste:
                morceaux.append(("liste", balise, liste))
                liste = []
            morceaux.append(("ligne", None, _liens(html.escape(ligne))))
        if liste:
            morceaux.append(("liste", balise, liste))
        sortie, lignes = [], []
        for genre, b, contenu in morceaux:
            if genre == "ligne":
                lignes.append(contenu)
                continue
            if lignes:
                sortie.append('<p style="margin:0">%s</p>' % "<br>".join(lignes))
                lignes = []
            sortie.append('<%s style="margin:0;padding-left:24px">%s</%s>' % (
                b, "".join("<li>%s</li>" % x for x in contenu), b))
        if lignes:
            sortie.append('<p style="margin:0">%s</p>' % "<br>".join(lignes))
        blocs.append("".join(sortie))
    return '<div dir="ltr">%s</div>' % "<br>".join(blocs)


def nettoyer_liens(corps):
    """gwscli réécrit les adresses en redirections https://www.google.com/url?q=… : on remet l'adresse d'origine."""
    def adresse(m):
        return urllib.parse.unquote(m.group(1))
    return re.sub(r"https://www\.google\.com/url\?q=([^&\s\"<>]+)(?:&(?:amp;)?[^\s\"<>]*)?", adresse, corps)


def message(alias, destinataires, copies, objet, texte, corps_html, pieces, signature):
    m = EmailMessage()
    m["From"] = formataddr((alias.get("displayName", ""), alias["sendAsEmail"]))
    m["To"] = ", ".join(destinataires)
    if copies:
        m["Cc"] = ", ".join(copies)
    m["Subject"] = objet
    sig = signature_html(alias) if signature else ""
    m.set_content(texte.rstrip() + ("\n\n-- \n" + en_texte(sig) if sig else "") + "\n")
    if corps_html is not None or sig:
        m.add_alternative((corps_html if corps_html is not None else texte_en_html(texte)) + ("<br>" + sig if sig else ""),
                          subtype="html")
    for chemin_pj in pieces:
        type_mime = mimetypes.guess_type(chemin_pj)[0] or "application/octet-stream"
        principal, sous_type = type_mime.split("/", 1)
        with open(chemin_pj, "rb") as f:
            m.add_attachment(f.read(), maintype=principal, subtype=sous_type, filename=os.path.basename(chemin_pj))
    return base64.urlsafe_b64encode(m.as_bytes()).decode()


# Début de la citation dans une réponse : la signature se place juste avant.
REPERES_CITATION = ('<div class="gmail_extra"', '<div class="gmail_quote"', '<blockquote')


def debut_citation_html(corps):
    """Position où commence la citation (en-tête « On … wrote: » compris), ou None."""
    positions = [corps.find(r) for r in REPERES_CITATION if r in corps]
    if not positions:
        return None
    i = min(positions)
    # L'en-tête « On … wrote: » / « Le … a écrit : » précède la citation : remonter à son début,
    # puis aux balises <div> qui l'ouvrent.
    debut = max(corps.rfind(">On ", 0, i), corps.rfind(">Le ", 0, i))
    if debut >= 0 and re.search(r"(wrote:|a écrit\s*:)", corps[debut:i]):
        i = debut + 1
        while True:
            ouvrante = re.search(r"<div[^>]*>\s*$", corps[:i])
            if not ouvrante:
                break
            i = ouvrante.start()
    return i


def debut_citation_texte(lignes):
    for n, ligne in enumerate(lignes):
        l = ligne.strip()
        if l.endswith("wrote:") or l.endswith("a écrit :") or l.startswith(">"):
            # L'en-tête de citation (« On … wrote: », « Le … a écrit : ») est souvent coupé sur deux lignes.
            if n and lignes[n - 1].strip().startswith(("On ", "Le ")) and not l.startswith(("On ", "Le ", ">")):
                n -= 1
            return n
    return None


def retirer_citation_html(corps):
    i = debut_citation_html(corps)
    if i is None:
        return corps
    # La citation est en fin de corps : on coupe jusqu'à la fin du document, en gardant </body></html>.
    fin = corps.lower().rfind("</body>")
    reste = corps[fin:] if fin > i else ""
    return re.sub(r"(\s*<br\s*/?>)+\s*$", "", corps[:i]) + reste


def retirer_citation_texte(corps):
    lignes = corps.splitlines(keepends=True)
    n = debut_citation_texte(lignes)
    return corps if n is None else "".join(lignes[:n]).rstrip() + "\n"


def inserer_signature_html(corps, sig):
    i = debut_citation_html(corps)
    if i is not None:
        return corps[:i] + "<br>" + sig + corps[i:]
    i = corps.lower().rfind("</body>")
    return corps[:i] + "<br>" + sig + corps[i:] if i >= 0 else corps + "<br>" + sig


def inserer_signature_texte(corps, sig_texte):
    lignes = corps.splitlines(keepends=True)
    n = debut_citation_texte(lignes)
    if n is not None:
        return "".join(lignes[:n]) + "-- \n" + sig_texte + "\n\n" + "".join(lignes[n:])
    return corps.rstrip() + "\n\n-- \n" + sig_texte + "\n"


def images_internes(sig):
    """Images hébergées par Gmail (signature créée avec une image importée) : elles ne s'affichent pas
    dans un brouillon créé par l'API. Il faut une image à une adresse publique dans la signature."""
    return re.findall(r'<img[^>]+src="https://mail\.google\.com/', sig)


CID = re.compile(r'cid:([^"\'\s>)]+)', re.I)


def _cid(partie):
    return (partie.get("Content-ID") or "").strip().strip("<>").lower()


def retirer_images_orphelines(m, cids_avant, corps_html, citation):
    """Retire les images intégrées (Content-ID) que seul l'historique cité affichait.

    gwscli recopie dans la réponse les images intégrées du mail cité (logo d'une signature, photo…),
    en pièces « inline », et réécrit leur « cid: » en adresse https://mail.google.com/…&attid=…
    Une fois la citation retirée, plus rien ne les affiche et Gmail les montre comme pièces jointes
    (« image001.png », « noname »). On retire donc :
    - les images appelées par « cid: » dans l'ancien corps et plus dans le nouveau ;
    - sans citation gardée, toute image « inline » avec Content-ID que le nouveau corps n'appelle pas.
    Une vraie pièce jointe (disposition « attachment » sans appel « cid: ») reste en place."""
    appelees = {c.lower() for c in CID.findall(corps_html)}
    avant = {c.lower() for c in cids_avant}

    def orpheline(e):
        cid = _cid(e)
        if not cid or cid in appelees or e.is_multipart():
            return False
        if cid in avant:
            return True
        return not citation and e.get_content_disposition() == "inline"

    for partie in list(m.walk()):
        if not partie.is_multipart():
            continue
        enfants = partie.get_payload()
        gardes = [e for e in enfants if not orpheline(e)]
        if len(gardes) != len(enfants):
            partie.set_payload(gardes)


def changer_expediteur(token, ident, alias, signature, citation, texte=None):
    entetes = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
    actuel = appel(API + "/drafts/%s?format=raw" % urllib.parse.quote(ident), headers=entetes)
    raw = actuel["message"]["raw"]
    m = BytesParser(policy=policy.default).parsebytes(base64.urlsafe_b64decode(raw + "=" * (-len(raw) % 4)))
    del m["From"]
    m["From"] = formataddr((alias.get("displayName", ""), alias["sendAsEmail"]))
    sig = signature_html(alias) if signature else ""
    partie = m.get_body(("html",))
    if partie is not None:
        corps = nettoyer_liens(partie.get_content())
        cids_avant = CID.findall(corps)
        if texte is not None:
            # Nouveau corps mis en forme ; la citation d'origine reste derrière si on la garde.
            i = debut_citation_html(corps)
            fin = corps.lower().rfind("</body>")
            citation_html = corps[i:fin if fin > i else len(corps)] if (citation and i is not None) else ""
            corps = "<html><body>" + texte_en_html(texte) + ("<br>" + citation_html if citation_html else "") + "</body></html>"
        if not citation:
            corps = retirer_citation_html(corps)
        if sig and alias["signature"] not in corps:
            corps = inserer_signature_html(corps, sig)
        partie.set_content(corps, subtype="html")
        retirer_images_orphelines(m, cids_avant, corps, citation)
    partie = m.get_body(("plain",))
    if partie is not None:
        corps = nettoyer_liens(partie.get_content())
        if texte is not None:
            n = debut_citation_texte(corps.splitlines(keepends=True))
            ancienne = "".join(corps.splitlines(keepends=True)[n:]) if (citation and n is not None) else ""
            corps = texte.rstrip() + "\n" + ("\n" + ancienne if ancienne else "")
        if not citation:
            corps = retirer_citation_texte(corps)
        sig_texte = en_texte(sig) if sig else ""
        if sig_texte and sig_texte not in corps:
            corps = inserer_signature_texte(corps, sig_texte)
        partie.set_content(corps)
    corps = {"id": ident, "message": {"raw": base64.urlsafe_b64encode(m.as_bytes()).decode(),
                                      "threadId": actuel["message"].get("threadId")}}
    return appel(API + "/drafts/%s" % urllib.parse.quote(ident), json.dumps(corps).encode(), entetes, "PUT")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("compte", help="nom déclaré dans services.google.comptes")
    sous = p.add_subparsers(dest="commande", required=True)
    sous.add_parser("connexion")
    sous.add_parser("alias")
    e = sous.add_parser("brouillon")
    e.add_argument("--de", required=True)
    e.add_argument("--a", required=True, action="append")
    e.add_argument("--objet", required=True)
    e.add_argument("--cc", action="append", default=[])
    e.add_argument("--texte", required=True, help="fichier texte UTF-8 contenant le message")
    e.add_argument("--html", help="fichier HTML UTF-8 : version mise en forme du message (facultatif)")
    e.add_argument("--pj", action="append", default=[], help="pièce jointe (répétable)")
    e.add_argument("--sans-signature", action="store_true")
    x = sous.add_parser("expediteur")
    x.add_argument("--brouillon", required=True, help="id du brouillon (r-…), tel que rendu par create_draft")
    x.add_argument("--de", required=True)
    x.add_argument("--texte", help="fichier texte UTF-8 : remplace le corps du brouillon (listes et liens mis en forme)")
    x.add_argument("--sans-signature", action="store_true")
    x.add_argument("--garder-citation", action="store_true",
                   help="garder l'historique cité sous la réponse (retiré par défaut ; le fil Gmail le montre déjà)")
    args = p.parse_args()
    verifier_compte(args.compte)

    if args.commande == "connexion":
        return connexion(args.compte)
    token = acces(args.compte)
    liste = liste_alias(token)
    if args.commande == "alias":
        for a in liste:
            statut = "principale" if a.get("isPrimary") else a.get("verificationStatus", "?")
            print("%s\t%s\t%s%s" % (a["sendAsEmail"], a.get("displayName", ""), statut,
                                     "\tpar défaut" if a.get("isDefault") else ""))
        return
    alias = choisir(liste, args.de)
    if not args.sans_signature and images_internes(alias.get("signature") or ""):
        print("Attention : la signature de %s contient une image stockée par Gmail, qui ne s'affichera pas "
              "dans ce brouillon. Remplacer l'image de la signature par une image à une adresse publique "
              "(Gmail → Paramètres → Signature → Insérer une image → Adresse Web)." % alias["sendAsEmail"],
              file=sys.stderr)
    if args.commande == "expediteur":
        texte = None
        if args.texte:
            with open(args.texte, encoding="utf-8") as f:
                texte = f.read()
        modifie = changer_expediteur(token, args.brouillon, alias, not args.sans_signature, args.garder_citation, texte)
        print("Brouillon %s : expéditeur %s%s. À relire et envoyer depuis Gmail : %s" % (
            modifie["id"], alias["sendAsEmail"],
            ", signature ajoutée" if alias.get("signature") and not args.sans_signature else "",
            "https://mail.google.com/mail/#drafts?compose=" + modifie["message"]["id"]))
        return
    with open(args.texte, encoding="utf-8") as f:
        texte = f.read()
    corps_html = None
    if args.html:
        with open(args.html, encoding="utf-8") as f:
            corps_html = f.read()
    brut = message(alias, args.a, args.cc, args.objet, texte, corps_html, args.pj, not args.sans_signature)
    cree = appel(API + "/drafts", json.dumps({"message": {"raw": brut}}).encode(),
                 {"Authorization": "Bearer " + token, "Content-Type": "application/json"})
    print("Brouillon créé depuis %s pour %s (id %s), à relire et envoyer depuis Gmail : %s" % (
        alias["sendAsEmail"], ", ".join(args.a), cree["id"],
        "https://mail.google.com/mail/#drafts?compose=" + cree["message"]["id"]))


if __name__ == "__main__":
    main()
