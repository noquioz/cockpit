# cockpit secret : range dans le coffre un secret reçu par une saisie sécurisée.
# shellcheck shell=bash

_secret_usage() {
  say_err "Usage : cockpit secret <élément> --file <fichier> [--field <champ>] [--replace]"
  return 2
}

# La valeur ne passe jamais par un argument ni par une sortie, et le fichier reçu est effacé.
cmd_secret() {
  local item="" file="" field=token replace="" value="" bad="" owner vault rc=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --file) [ $# -ge 2 ] || { _secret_usage; return; }; file="$2"; shift 2 ;;
      --field) [ $# -ge 2 ] || { _secret_usage; return; }; field="$2"; shift 2 ;;
      --replace) replace=1; shift ;;
      -*) bad=1; shift ;;
      *) item="$1"; shift ;;
    esac
  done
  { [ -n "$file" ] && [ -f "$file" ]; } || { _secret_usage; return; }
  # Option inconnue : on refuse, sans laisser le secret sur le disque.
  [ -z "$bad" ] || { rm -f "$file"; _secret_usage; return; }
  value="$(cat "$file")"
  rm -f "$file"
  # Espaces et retours à la ligne collés par mégarde.
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  case "$item" in
    ""|-*|*[!a-z0-9-]*) say_err "Nom d'élément invalide : « $item » (minuscules, chiffres, tirets)."; return 2 ;;
  esac
  case "$field" in
    ""|*[!A-Za-z0-9_]*) say_err "Nom de champ invalide : « $field »."; return 2 ;;
  esac
  [ -n "$value" ] || { say_err "Saisie vide : rien n'a été enregistré."; return 2; }

  provider_load || return
  provider_session || return
  owner="$(profile_get '.owner.name // empty | strings' 2>/dev/null)" || owner=""
  [ -n "$owner" ] || owner="l'utilisateur"
  COCKPIT_REASON="Saisie de $item par $owner"
  # Entrée standard par substitution de processus : printf est interne au shell et
  # provider_store reste dans ce shell (il voit COCKPIT_REASON).
  provider_store "$item" "$field" ${replace:+--replace} < <(printf '%s' "$value") || rc=$?
  # 10 : rangé, mais l'ancien exemplaire est resté (avertissement déjà affiché) : code 1 à la fin.
  # 2, 3, 4 et 6 (usage, profil ou session, jeton expiré, bac à sable) : propagés tels quels.
  case "$rc" in
    0) ;;
    10) rc=1 ;;
    2|3|4|6) return "$rc" ;;
    *) return 1 ;;
  esac
  provider_verify "$item" "$field" || return 1
  if vault="$(provider_vault 2>/dev/null)"; then
    say_ok "« $item » enregistré dans le coffre « $vault » (champ $field)."
  else
    say_ok "« $item » enregistré (champ $field)."
  fi
  return "$rc"
}
