# Lecture du profil privé (profile/cockpit.json) : fournisseur, skills, réglages des services.
# shellcheck shell=bash

profile_dir() { printf '%s\n' "${COCKPIT_PROFILE:-$(cockpit_root)/profile}"; }

# profile_get <filtre jq> : valeur brute, code 7 si cockpit.json manque.
profile_get() {
  local file
  file="$(profile_dir)/cockpit.json"
  if [ ! -f "$file" ]; then
    say_err "Profil introuvable : $file manque."
    return 7
  fi
  jq -r "$1" "$file"
}

# cockpit_setting <service> <clé> : .services[service][clé], code 7 si absente.
cockpit_setting() {
  local value file
  file="$(profile_dir)/cockpit.json"
  if [ ! -f "$file" ]; then
    say_err "Profil introuvable : $file manque."
    return 7
  fi
  value="$(jq -r --arg s "$1" --arg k "$2" '.services[$s][$k] // empty' "$file")"
  if [ -z "$value" ]; then
    say_err "Réglage services.$1.$2 absent de profile/cockpit.json"
    return 7
  fi
  printf '%s\n' "$value"
}

profile_skills() { profile_get '.skills[]?'; }

# profile_update <filtre jq> [options jq…] : réécrit cockpit.json par le filtre, autres clés
# et permissions conservées. Fichier temporaire à côté puis mv : jamais de fichier à moitié écrit.
profile_update() {
  local file tmp filter="$1"
  shift
  file="$(profile_dir)/cockpit.json"
  [ -f "$file" ] || { say_err "Profil introuvable : $file manque."; return 7; }
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  # cp -p d'abord : le fichier temporaire prend les permissions de l'original.
  if cp -p "$file" "$tmp" && jq "$@" "$filter" "$file" > "$tmp"; then
    mv "$tmp" "$file"
  else
    rm -f "$tmp"
    say_err "Écriture de $file impossible : rien n'a été modifié."
    return 1
  fi
}

# profile_commit_path <chemin relatif> <message> : si le profil est son propre dépôt git,
# commite ce seul chemin (le reste du profil n'est pas touché). Sans identité git, une
# identité neutre. Code 0 si commité, sans changement ou profil hors git. Code 1 si le commit
# échoue : le chemin est retiré de l'index, le fichier reste tel quel.
profile_commit_path() {
  local p rel="$1" msg="$2" rc=0
  p="$(profile_dir)"
  own_repo "$p" || return 0
  git -C "$p" add -- "$rel" >/dev/null 2>&1 || rc=1
  if [ "$rc" -eq 0 ] && git -C "$p" diff --cached --quiet -- "$rel" 2>/dev/null; then
    return 0
  fi
  # Deux branches plutôt qu'un tableau d'options vide (« "${t[@]}" » plante sous set -u en bash 3.2).
  if [ "$rc" -eq 0 ] && [ -n "$(git -C "$p" config user.email 2>/dev/null)" ]; then
    git -C "$p" commit -q -m "$msg" -- "$rel" >/dev/null 2>&1 || rc=1
  elif [ "$rc" -eq 0 ]; then
    git -C "$p" -c user.name=Cockpit -c user.email=cockpit@localhost commit -q -m "$msg" -- "$rel" >/dev/null 2>&1 || rc=1
  fi
  if [ "$rc" -ne 0 ]; then
    git -C "$p" reset -q -- "$rel" >/dev/null 2>&1 || true
    return 1
  fi
}

# profile_push_quiet <avertissement> : pousse le profil au mieux, seulement s'il est son propre
# dépôt (sinon git agirait sur le moteur qui le contient), a un distant et n'a pas divergé.
# Un échec n'affiche que l'avertissement donné, sans faire échouer.
profile_push_quiet() {
  local p
  p="$(profile_dir)"
  own_repo "$p" || return 0
  if git -C "$p" rev-parse '@{u}' >/dev/null 2>&1 \
    && git -C "$p" merge-base --is-ancestor '@{u}' HEAD 2>/dev/null; then
    GIT_TERMINAL_PROMPT=0 git -C "$p" push -q >/dev/null 2>&1 || say_warn "$1"
  fi
  return 0
}

# profile_commit_json <message> <sujet> : commite cockpit.json seul, puis le pousse au mieux.
# Un échec avertit sans faire échouer : cockpit sync reprendra le changement.
profile_commit_json() {
  if profile_commit_path cockpit.json "$1"; then
    profile_push_quiet "$2 committé localement, publie avec \`cockpit sync\`."
  else
    say_warn "$2 gardé dans profile/cockpit.json sans commit : publie-le avec \`cockpit sync\`."
  fi
  return 0
}

# Nom de skill utilisable comme nom de dossier : ni vide, ni chemin, ni caché.
skill_name_ok() {
  case "$1" in
    ""|.*|*[!A-Za-z0-9._-]*) return 1 ;;
  esac
}

# Chemin du fichier de références d'un service, sans vérifier qu'il existe.
profile_secrets_env() { printf '%s/secrets/%s.env\n' "$(profile_dir)" "$1"; }

# profile_check : affiche les erreurs, code 1 s'il y en a.
profile_check() {
  local file errors=0 type version name root
  file="$(profile_dir)/cockpit.json"
  root="$(cockpit_root)"
  if [ ! -f "$file" ]; then
    say_err "Profil introuvable : $file manque."
    return 1
  fi
  if ! jq -e . "$file" >/dev/null 2>&1; then
    say_err "profile/cockpit.json n'est pas un JSON valide."
    return 1
  fi
  version="$(jq -r '.version // empty' "$file")"
  if [ "$version" != "1" ]; then
    say_err "Version de profil inconnue : ${version:-absente} (attendu 1)."
    errors=1
  fi
  type="$(jq -r '.provider.type // empty' "$file")"
  case "$type" in
    proton|onepassword|bitwarden|keychain) ;;
    "") say_err "Aucun fournisseur de secrets choisi (provider.type : proton, onepassword, bitwarden ou keychain)."; errors=1 ;;
    *)  say_err "Fournisseur inconnu : $type (attendu : proton, onepassword, bitwarden ou keychain)."; errors=1 ;;
  esac
  while IFS= read -r name; do
    if ! skill_name_ok "$name"; then
      say_err "Nom de skill invalide dans profile/cockpit.json : $name."
      errors=1
    elif [ ! -f "$root/catalog/$name/SKILL.md" ]; then
      say_err "Skill activé absent du catalogue : $name."
      errors=1
    elif [ -d "$(profile_dir)/skills/$name" ]; then
      say_err "Skill $name présent à la fois dans le catalogue et dans profile/skills/."
      errors=1
    elif declare -F catalog_supports_os >/dev/null && ! catalog_supports_os "$name"; then
      say_warn "Skill $name non disponible sous $(_os_label) : pas lié sur cette machine."
    fi
  done < <(jq -r '.skills[]?' "$file")
  [ "$errors" -eq 0 ]
}

# profile_gitattributes_ensure : le profil impose les fins de ligne Unix (partagé entre macOS et
# Windows). Ajouté s'il manque, avec renormalisation, à publier par cockpit sync.
profile_gitattributes_ensure() {
  local dir src
  dir="$(profile_dir)"
  src="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/templates/profile/.gitattributes"
  [ -d "$dir" ] && [ ! -f "$dir/.gitattributes" ] || return 0
  cp "$src" "$dir/.gitattributes"
  if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    # Seuls les fichiers enregistrés en CRLF sont renormalisés : les autres changements en cours
    # ne doivent pas partir dans le commit « fins de ligne ».
    git -C "$dir" -c core.quotePath=false ls-files --eol 2>/dev/null \
      | awk -F'\t' '$1 ~ /^i\/crlf/ { print $2 }' \
      | while IFS= read -r f; do git -C "$dir" add --renormalize -- "$f" >/dev/null 2>&1 || true; done
    git -C "$dir" add .gitattributes >/dev/null 2>&1 || true
  fi
  say_warn "Fins de ligne Unix imposées au profil (.gitattributes) : publie-le avec cockpit sync \"fins de ligne\"."
}
