# Trousseau macOS : jetons machine des fournisseurs et secrets du fournisseur « keychain ».
# shellcheck shell=bash

# _security <arguments…> : unique point d'appel à « security ». Si COCKPIT_KEYCHAIN est défini
# (essai isolé), le chemin de ce trousseau est ajouté en dernier argument des commandes
# find, add et delete-generic-password, et à la ligne reçue par « security -i ». Le trousseau de la
# session n'est alors jamais touché. La ligne de « -i » peut contenir une valeur : elle ne
# transite que par l'entrée standard.
_security() {
  local kc="${COCKPIT_KEYCHAIN:-}" line=""
  if [ -n "$kc" ]; then
    case "$kc" in
      *[\"\\]*) say_err "COCKPIT_KEYCHAIN contient un guillemet ou une barre oblique inverse : chemin refusé."; return 2 ;;
    esac
    case "${1:-}" in
      -i)
        IFS= read -r line || true
        printf '%s "%s"\n' "$line" "$kc" | security -i
        return ;;
      find-generic-password|add-generic-password|delete-generic-password)
        security "$@" "$kc"
        return ;;
    esac
  fi
  security "$@"
}

# keychain_put <service> <compte> : range la valeur lue sur l'entrée standard.
# Elle passe par l'entrée standard de « security -i » (printf est interne au shell) :
# elle n'apparaît dans aucun argument de processus.
keychain_put() {
  local service="$1" account="$2" value
  value="$(cat)"
  case "$service$account" in
    *[\"\\]*|"") say_err "Nom d'entrée de trousseau invalide."; return 2 ;;
  esac
  # « security -i » lit une ligne et interprète guillemets et barres obliques.
  case "$value" in
    ""|*[\"\\]*|*$'\n'*|*$'\r'*) say_err "Valeur au format inattendu pour le trousseau : rien n'a été enregistré."; return 2 ;;
  esac
  # Sorties jetées, erreurs comprises : security pourrait recopier la ligne reçue.
  printf 'add-generic-password -U -s "%s" -a "%s" -w "%s"\n' "$service" "$account" "$value" \
    | _security -i >/dev/null 2>&1
  # « security -i » sort en 0 même en cas d'échec : on relit.
  if [ "$(_security find-generic-password -s "$service" -a "$account" -w 2>/dev/null)" != "$value" ]; then
    say_err "L'entrée $service ($account) n'a pas pu être enregistrée dans le trousseau."
    return 1
  fi
}

# keychain_get <service> <compte> : affiche la valeur. Code 3 si absente,
# 36 (avec message) si le trousseau est verrouillé.
keychain_get() {
  local rc=0
  _security find-generic-password -s "$1" -a "$2" -w 2>/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    36) say_err "Trousseau verrouillé : ouvre la session macOS (en SSH : security unlock-keychain), puis réessaie."
        return 36 ;;
    *) return 3 ;;
  esac
}

# keychain_has <service> <compte> : l'entrée existe-t-elle ? (sans lire la valeur)
keychain_has() {
  _security find-generic-password -s "$1" -a "$2" >/dev/null 2>&1
}
