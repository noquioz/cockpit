#!/usr/bin/env bats
load helpers

E="$REPO/catalog/google/scripts/brouillon.py"

setup() {
  setup_sandbox
  unset COCKPIT_PROFILE
  add_profile
  f="$COCKPIT_ROOT/profile/cockpit.json"
  jq '.services.google = {comptes: ["pro", "famille"], principal: "pro"}' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  printf 'Bonjour é\n' > "$BATS_TEST_TMPDIR/texte.txt"
}

# Exécute du Python avec le script chargé sous le nom « e ».
py() {
  /usr/bin/python3 -B -c 'import sys, importlib.util
s = importlib.util.spec_from_file_location("e", sys.argv[1]); e = importlib.util.module_from_spec(s); s.loader.exec_module(e)
exec(sys.argv[2])' "$E" "$1"
}

@test "le message porte l'alias, le destinataire, l'objet et le texte accentué" {
  run py '
import base64, email, email.policy
alias = {"sendAsEmail": "moi@alias.test", "displayName": "Moi É"}
m = email.message_from_bytes(base64.urlsafe_b64decode(e.message(alias, ["a@x.test"], [], "Fusée", "Bonjour é\n", None, [], True)), policy=email.policy.default)
print(m["From"]); print(m["To"]); print(m["Subject"]); print(m.get_content())'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Moi É <moi@alias.test>"* ]]
  [[ "$output" == *"a@x.test"* ]]
  [[ "$output" == *"Fusée"* ]]
  [[ "$output" == *"Bonjour é"* ]]
}

@test "un expéditeur absent ou non vérifié est refusé" {
  # Gmail remplacerait sinon l'expéditeur par l'adresse principale, sans le dire.
  run py '
l = [{"sendAsEmail": "a@x.test", "isPrimary": True}, {"sendAsEmail": "b@x.test", "verificationStatus": "pending"}]
print(e.choisir(l, "A@X.test")["sendAsEmail"])
for adresse in ("b@x.test", "c@x.test"):
    try: e.choisir(l, adresse); print("accepté", adresse)
    except SystemExit as x: print("refus", x)'
  [ "$status" -eq 0 ]
  [[ "$output" == a@x.test* ]]
  [[ "$output" != *"accepté"* ]]
}

@test "brouillon sans client OAuth renvoie vers with-secrets" {
  run "$E" pro alias
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets google"* ]]
}

@test "brouillon sans connexion préalable demande la connexion" {
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$E" pro alias
  [ "$status" -eq 3 ]
  [[ "$output" == *"connexion"* ]]
}

@test "compte inconnu refusé, avec la liste des comptes" {
  for compte in autre ../pro ''; do
    run "$E" "$compte" alias
    [ "$status" -eq 2 ] || { echo "accepté : $compte"; return 1; }
  done
  run "$E" autre alias
  [[ "$output" == *"pro"*"famille"* ]]
}

@test "compte non principal accepté" {
  run "$E" famille alias
  [ "$status" -eq 3 ]
  [[ "$output" == *"with-secrets google"* ]]
}

@test "comptes absents du profil : code 7" {
  f="$COCKPIT_ROOT/profile/cockpit.json"
  jq 'del(.services.google)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  run "$E" pro alias
  [ "$status" -eq 7 ]
  [[ "$output" == *"services.google.comptes"* ]]
}

@test "profil lu dans COCKPIT_PROFILE s'il est défini" {
  mkdir -p "$BATS_TEST_TMPDIR/ailleurs"
  echo '{"version":1,"services":{"google":{"comptes":["loin"]}}}' > "$BATS_TEST_TMPDIR/ailleurs/cockpit.json"
  COCKPIT_PROFILE="$BATS_TEST_TMPDIR/ailleurs" run "$E" loin alias
  [ "$status" -eq 3 ]
  COCKPIT_PROFILE="$BATS_TEST_TMPDIR/ailleurs" run "$E" pro alias
  [ "$status" -eq 2 ]
}

# Lance main() avec Google simulé : « envois » liste les POST, « l » les adresses du compte.
simule() {
  py '
envois = []
l = [{"sendAsEmail": "a@x.test", "isPrimary": True}, {"sendAsEmail": "b@x.test", "verificationStatus": "accepted"}]
e.acces = lambda compte: "jeton"
def faux(url, data=None, headers=None):
    if url.endswith("/sendAs"): return {"sendAs": l}
    envois.append(url); return {"id": "1", "message": {"id": "m1"}}
e.appel = faux
def lance(de):
    sys.argv = ["brouillon.py", "pro", "brouillon", "--de", de, "--a", "c@x.test", "--objet", "O", "--texte", "'"$BATS_TEST_TMPDIR/texte.txt"'"]
    try: e.main()
    except SystemExit as x: print("refus", x)
    print("envois", len(envois))
'"$1"
}

@test "brouillon : rien depuis un expéditeur inconnu, un seul brouillon (jamais d'envoi) depuis un alias vérifié" {
  run simule 'lance("z@x.test"); lance("b@x.test"); print("urls", envois)'
  [ "$status" -eq 0 ]
  [[ "$output" == *"envois 0"*"Brouillon créé depuis b@x.test"*"envois 1"* ]]
  [[ "$output" == *"/drafts']"* ]]
  [[ "$output" == *"#drafts?compose=m1"* ]]
}

@test "la commande « envoyer » n'existe plus" {
  GOOGLE_CLIENT_ID=a GOOGLE_CLIENT_SECRET=b run "$E" pro envoyer --de a@x.test --a b@x.test --objet O --texte "$BATS_TEST_TMPDIR/texte.txt"
  [ "$status" -eq 2 ]
}

@test "aucun appel d'envoi ne part, même en appelant directement la fonction réseau" {
  run py '
def reseau(*a, **k): print("RÉSEAU"); raise TimeoutError("x")
e.urllib.request.urlopen = reseau
for chemin in ("/messages/send", "/drafts/send", "/drafts/send/"):
    try: e.appel(e.API + chemin, b"{}")
    except SystemExit as x: print("refus", x.code)'
  [ "$status" -eq 0 ]
  [[ "$output" != *"RÉSEAU"* ]]
  [ "$(grep -c '^refus 2' <<< "$output")" -eq 3 ]
}

@test "une coupure pendant la création dit de vérifier les brouillons avant de relancer" {
  run py '
def coupe(*a, **k): raise TimeoutError("timed out")
e.urllib.request.urlopen = coupe
e.appel(e.API + "/drafts", b"{}")'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Brouillons"* ]]
  [[ "$output" != *"Traceback"* ]]
}

@test "les droits demandés n'incluent pas gmail.send" {
  run py 'print(e.SCOPES)'
  [[ "$output" == *"gmail.compose"* ]]
  [[ "$output" != *"gmail.send"* ]]
}

@test "une autorisation partielle n'est pas enregistrée" {
  run py 'e.verifier_droits({"scope": e.SCOPES.split()[0], "refresh_token": "r"})'
  [ "$status" -eq 1 ]
  [[ "$output" == *"incomplète"* ]]
  run py 'e.verifier_droits({"scope": e.SCOPES, "refresh_token": "r"}); print("ok")'
  [ "$output" = ok ]
}

@test "la signature de l'alias, la copie et la pièce jointe sont ajoutées" {
  printf '%%PDF-1.4' > "$BATS_TEST_TMPDIR/offre.pdf"
  run py '
import base64, email, email.policy, os
alias = {"sendAsEmail": "moi@alias.test", "displayName": "Moi", "signature": "<div>Prénom <b>Nom</b></div>"}
pj = os.path.join(os.environ["BATS_TEST_TMPDIR"], "offre.pdf")
m = email.message_from_bytes(base64.urlsafe_b64decode(e.message(alias, ["a@x.test"], ["c@x.test"], "O", "Bonjour", None, [pj], True)), policy=email.policy.default)
print(m["Cc"]); print(m.get_body(("plain",)).get_content()); print(m.get_body(("html",)).get_content())
print([p.get_filename() for p in m.iter_attachments()])'
  [ "$status" -eq 0 ]
  [[ "$output" == *"c@x.test"* ]]
  [[ "$output" == *"Prénom Nom"* ]]
  [[ "$output" == *"gmail_signature"* ]]
  [[ "$output" == *"offre.pdf"* ]]
}

@test "sans-signature : aucun ajout" {
  run py '
import base64, email, email.policy
alias = {"sendAsEmail": "moi@alias.test", "signature": "<div>SIG</div>"}
m = email.message_from_bytes(base64.urlsafe_b64decode(e.message(alias, ["a@x.test"], [], "O", "Bonjour", None, [], False)), policy=email.policy.default)
print(m.as_string())'
  [[ "$output" != *"SIG"* ]]
}

@test "la signature se place avant l'en-tête de citation, même coupé sur deux lignes" {
  run py '
print(e.inserer_signature_html("<div><p>Corps</p></div><br><div><div>On Mon, X &lt;<a>x</a>&gt; wrote:<br><blockquote>q</blockquote></div></div>", "<SIG>"))
print(e.inserer_signature_texte("Corps\n\nOn Mon, Nov 30 X <a@b>\nwrote:\n\n> q\n", "SIG"))'
  [[ "$output" == *"<SIG><div><div>On Mon"* ]]
  [[ "$output" == *$'SIG\n\nOn Mon'* ]]
}

@test "l'historique cité est retiré, corps de la réponse intact" {
  run py '
print(e.retirer_citation_html("<html><body><p>Réponse</p><br><div><div>On x wrote:<br><blockquote>vieux</blockquote></div></div></body></html>"))
print(repr(e.retirer_citation_texte("Réponse\n\nLe lun. 30 nov. 2026, X a écrit :\n> vieux\n")))'
  [[ "$output" == *"<p>Réponse</p></body></html>"* ]]
  [[ "$output" != *"vieux"* ]]
}

@test "une image de signature hébergée par Gmail est signalée" {
  run py 'print(len(e.images_internes("<img src=\"https://mail.google.com/mail/u/0?x\">")), len(e.images_internes("<img src=\"https://exemple.ch/a.png\">")))'
  [ "$output" = "1 0" ]
}

@test "texte en HTML : lignes « - » en puces, « 1. » en liste numérotée, adresses en liens" {
  run py 'print(e.texte_en_html("Salut,\n\nA tester :\n- le menu\n- la page https://x.test/a/.\n\n1. un\n2. deux"))'
  [ "$status" -eq 0 ]
  [[ "$output" == *"<ul"*"<li>le menu</li><li>la page <a href=\"https://x.test/a/\">https://x.test/a/</a>.</li></ul>"* ]]
  [[ "$output" == *"<ol"*"<li>un</li><li>deux</li></ol>"* ]]
}

@test "les redirections google.com/url de gwscli redeviennent l'adresse d'origine" {
  run py 'print(e.nettoyer_liens("voir https://www.google.com/url?q=https://x.test/a/&amp;source=gmail&amp;sa=E<br> et https://www.google.com/url?q=https://y.test/&source=gmail&sa=E fin"))'
  [ "$status" -eq 0 ]
  [ "$output" = "voir https://x.test/a/<br> et https://y.test/ fin" ]
}
