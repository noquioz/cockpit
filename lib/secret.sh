# cockpit secret : range dans le coffre un secret reçu par une saisie sécurisée.
# shellcheck shell=bash

_secret_usage() {
  say_err "Usage : cockpit secret <élément> (--file <fichier> | --dialogue [--titre <texte>] [--lien <url>]) [--field <champ>] [--replace]"
  say_err "        cockpit secret --dialogue --vers-fichier <fichier> [--titre <texte>] [--lien <url>]"
  return 2
}

# Script AppleScript fixe : titre et lien arrivent en arguments (argv), jamais interpolés dans
# le code. Les arguments gardent l'UTF-8 (accents, guillemets), contrairement à system attribute
# qui le lit comme du MacRoman. Ils ne sont ni secrets ni interprétés.
# Renvoie « T » suivi de la valeur saisie, ou « L » si on a cliqué sur Ouvrir la page.
_SECRET_APPLESCRIPT='on run argv
set titre to item 1 of argv
set lien to item 2 of argv
if lien is "" then
  set boutons to {"Annuler", "Enregistrer"}
else
  set boutons to {"Annuler", "Ouvrir la page", "Enregistrer"}
end if
set reponse to display dialog titre default answer "" with hidden answer buttons boutons default button "Enregistrer" cancel button "Annuler"
if button returned of reponse is "Ouvrir la page" then return "L"
return "T" & (text returned of reponse)
end run'

# _secret_dialogue <titre> <lien> : met la valeur saisie dans SECRET_VALUE (variable du shell,
# jamais un argument). Codes : 0 saisie, 1 annulée ou fenêtre impossible (message déjà affiché).
_secret_dialogue() {
  local titre="$1" lien="$2" out="" errf rc err
  errf="$(mktemp)" || { say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."; return 1; }
  command -v osascript >/dev/null 2>&1 || {
    rm -f "$errf"
    say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."
    return 1
  }
  while :; do
    rc=0
    # « -- » : un titre qui commence par un tiret reste un argument, pas une option d'osascript.
    out="$(osascript -e "$_SECRET_APPLESCRIPT" -- "$titre" "$lien" 2>"$errf")" || rc=$?
    if [ "$rc" -ne 0 ]; then
      err="$(cat "$errf")"
      rm -f "$errf"
      case "$err" in
        *"User canceled"*|*"-128"*) say_err "Saisie annulée : rien n'a été enregistré." ;;
        *) say_err "Fenêtre de saisie impossible (pas de session graphique ?) : crée plutôt l'élément dans l'app du gestionnaire de secrets." ;;
      esac
      return 1
    fi
    case "$out" in
      L*) open "$lien" >/dev/null 2>&1 || say_warn "Impossible d'ouvrir la page : $lien" ;;
      T*) rm -f "$errf"; SECRET_VALUE="${out#T}"; out=""; return 0 ;;
      *) rm -f "$errf"; say_err "Fenêtre de saisie impossible : crée plutôt l'élément dans l'app du gestionnaire de secrets."; return 1 ;;
    esac
  done
}

# La valeur ne passe jamais par un argument ni par une sortie, et le fichier reçu est effacé.
cmd_secret() {
  local item="" file="" field=token replace="" value="" bad="" owner vault rc=0
  local dialogue="" tofile="" titre="" lien="" SECRET_VALUE=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --file) [ $# -ge 2 ] || { _secret_usage; return; }; file="$2"; shift 2 ;;
      --field) [ $# -ge 2 ] || { _secret_usage; return; }; field="$2"; shift 2 ;;
      --replace) replace=1; shift ;;
      --dialogue) dialogue=1; shift ;;
      --vers-fichier) [ $# -ge 2 ] || { _secret_usage; return; }; tofile="$2"; shift 2 ;;
      --titre) [ $# -ge 2 ] || { _secret_usage; return; }; titre="$2"; shift 2 ;;
      --lien) [ $# -ge 2 ] || { _secret_usage; return; }; lien="$2"; shift 2 ;;
      -*) bad=1; shift ;;
      *) item="$1"; shift ;;
    esac
  done
  if [ -n "$dialogue" ]; then
    # La saisie vient de la fenêtre : ni --file, ni élément en plus de --vers-fichier. Un fichier
    # reçu quand même est effacé, comme pour une option inconnue.
    [ -z "$file" ] && [ -z "$bad" ] || { [ -z "$file" ] || rm -f "$file"; _secret_usage; return; }
    if [ -n "$tofile" ]; then
      [ -z "$item" ] || { _secret_usage; return; }
      if [ -e "$tofile" ] || [ -L "$tofile" ]; then
        say_err "Le fichier existe déjà : « $tofile » (rien n'a été modifié)."
        return 2
      fi
      [ -d "$(dirname "$tofile")" ] || { say_err "Dossier introuvable pour « $tofile »."; return 2; }
    fi
    case "$lien" in
      ""|https://*) ;;
      *) say_err "Lien invalide : seul un lien https:// est accepté."; return 2 ;;
    esac
  else
    [ -z "$tofile" ] && [ -z "$titre" ] && [ -z "$lien" ] || { rm -f "$file" 2>/dev/null || true; _secret_usage; return; }
    { [ -n "$file" ] && [ -f "$file" ]; } || { _secret_usage; return; }
    # Option inconnue : on refuse, sans laisser le secret sur le disque.
    [ -z "$bad" ] || { rm -f "$file"; _secret_usage; return; }
    value="$(cat "$file")"
    rm -f "$file"
  fi
  if [ -z "$tofile" ]; then
    case "$item" in
      ""|-*|*[!a-z0-9-]*) say_err "Nom d'élément invalide : « $item » (minuscules, chiffres, tirets)."; return 2 ;;
    esac
    case "$field" in
      ""|*[!A-Za-z0-9_]*) say_err "Nom de champ invalide : « $field »."; return 2 ;;
    esac
  fi
  if [ -z "$tofile" ]; then
    # Profil et session vérifiés avant la fenêtre : un jeton souvent visible une seule fois ne
    # se perd pas sur une session expirée (4), le bac à sable de Codex (6) ou un profil absent (3).
    provider_load || return
    provider_session || return
  fi
  if [ -n "$dialogue" ]; then
    [ -n "$titre" ] || { [ -n "$tofile" ] && titre="Cockpit : saisie d'un secret" || titre="Cockpit : saisie de « $item »"; }
    _secret_dialogue "$titre" "$lien" || return 1
    value="$SECRET_VALUE"
    SECRET_VALUE=""
  fi
  # Espaces et retours à la ligne collés par mégarde.
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  [ -n "$value" ] || { say_err "Saisie vide : rien n'a été enregistré."; return 2; }
  if [ -n "$tofile" ]; then
    # Création en 600, par une redirection du shell : la valeur n'est jamais un argument.
    ( umask 077; set -C; printf '%s' "$value" > "$tofile" ) || { say_err "Impossible d'écrire « $tofile »."; return 1; }
    say_ok "Valeur enregistrée dans « $tofile » (droits 600)."
    return 0
  fi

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
