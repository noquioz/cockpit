# Adaptateur Bitwarden Secrets Manager : machine account de cette machine (identité machine), projet
# provider.vault (identifiant du projet). Chargé par provider_load (lib/provider.sh).
# Interface décrite dans lib/provider.sh.
# Un secret Bitwarden a pour clé « <élément>/<champ> ». Le jeton d'accès du machine account
# est rangé dans le trousseau (service cockpit-bitwarden-ma, compte = agent_name). Il n'est
# placé que dans l'environnement du processus bws, jamais dans un argument, et il est retiré
# de l'environnement de la commande lancée.
# bws ne masque pas la sortie de la commande, et il recopie parfois ce qu'il a reçu dans ses
# messages d'erreur : sa sortie n'est jamais affichée, seulement un message générique.
# shellcheck shell=bash

BWS_KEYCHAIN_SERVICE="cockpit-bitwarden-ma"
# Version fixée ; empreintes SHA-256 publiées par Bitwarden
# (bws-sha256-checksums-2.1.0.txt de la release bws-v2.1.0 du dépôt bitwarden/sdk-sm).
BWS_VERSION="2.1.0"
BWS_SHA_AARCH64="9cb1c1c6e6164d83b2e339883ba02b4cbb37188ce9a484b1ce8249443163e066"
BWS_SHA_X86_64="6f626b3971368902af1b9847c02791a1b4666969d7561e2047681cded7997537"
BWS_SHA_WIN_AARCH64="ba18adeb5d123481211c47c4e4d0ad6d81a6b0139150704785542fdee542e583"
BWS_SHA_WIN_X86_64="8d6f2b51beb6f992b5b1de8b85a98bdf18de74096b724d17fa06219fc23f2bd5"
# Piste donnée quand Bitwarden refuse le jeton : le serveur par défaut est bitwarden.com.
BWS_SERVER_HINT="Compte hébergé en Europe ou auto-hébergé : règle le serveur avec BWS_SERVER_URL ou \`bws config server-base <adresse>\`."
_BWS_TOKEN=""

provider_capabilities() {
  printf 'masks_output=non\naudit_log=oui\nmulti_machine=oui\n'
}

# --- CLI et jeton -------------------------------------------------------------

_bws_dir() { printf '%s/bws/%s\n' "$COCKPIT_STATE_DIR" "$BWS_VERSION"; }

# _bws_bin : bws installé par Cockpit (version vérifiée), sinon celui du PATH.
_bws_exe() { if [ "$(os_name)" = windows ]; then echo bws.exe; else echo bws; fi; }

_bws_bin() {
  local own
  own="$(_bws_dir)/$(_bws_exe)"
  if [ -x "$own" ]; then printf '%s\n' "$own"; return 0; fi
  command -v bws
}

# _bws <args…> : bws avec le jeton du machine account dans son seul environnement.
_bws() {
  local bin
  bin="$(_bws_bin)" || return 127
  BWS_ACCESS_TOKEN="$_BWS_TOKEN" "$bin" "$@"
}

# Dans le bac à sable de Codex, le trousseau est inaccessible : on n'y touche pas.
_bws_unsandboxed() {
  if [ "${CODEX_SANDBOX:-}" = seatbelt ]; then
    say_err "Commande lancée dans le bac à sable de Codex : le jeton Bitwarden y est inaccessible. Relance-la avec un accès complet (demande d'élévation)."
    return 6
  fi
}

_bws_require_cli() {
  _bws_bin >/dev/null 2>&1 && return 0
  say_err "bws absent : lance \`cockpit setup\` pour l'installer."
  return 3
}

# _bws_load_token : lit le jeton dans le trousseau (code 3 si absent ou trousseau verrouillé).
_bws_load_token() {
  local rc=0 agent
  agent="$(agent_name)" || return 3
  _BWS_TOKEN="$(keychain_get "$BWS_KEYCHAIN_SERVICE" "$agent")" || rc=$?
  case "$rc" in
    0) [ -n "$_BWS_TOKEN" ] && return 0 ;;
    36) _BWS_TOKEN=""; return 3 ;;
  esac
  _BWS_TOKEN=""
  say_err "Machine non initialisée : aucun jeton de machine account pour $agent dans le coffre local ($(os_secret_label)). Lance \`cockpit setup\`."
  return 3
}

# provider_session : CLI présent et jeton rangé, sans appel réseau. Le premier appel de
# provider_run (bws secret list) vérifie le reste : un lancement réussi ne coûte qu'un appel.
provider_session() {
  _bws_unsandboxed || return 6
  [ -n "$_BWS_TOKEN" ] && return 0
  _bws_require_cli || return 3
  _bws_load_token || return 3
}

# _bws_check_token : le jeton est-il accepté par Bitwarden ? (bws project list, code 4 sinon)
_bws_check_token() {
  if ! _bws project list --output json >/dev/null 2>&1 </dev/null; then
    say_err "Connexion à Bitwarden du machine account $(agent_name) refusée : jeton expiré ou révoqué (lance \`cockpit renew\`), ou réseau indisponible. $BWS_SERVER_HINT"
    return 4
  fi
}

# --- Lecture des secrets du projet --------------------------------------------

# _bws_secrets <projet> <clé…> : pour chaque secret du projet dont la clé est demandée, trois
# champs terminés par un octet nul : clé, état (ok, ou ko si la valeur n'est pas un texte
# utilisable dans l'environnement), valeur. Rien n'est affiché si bws échoue (code 1).
_bws_secrets() {
  local project="$1" json wanted
  shift
  json="$(_bws secret list "$project" --output json </dev/null 2>/dev/null)" || return 1
  # Clés passées en une seule chaîne (une par ligne) : aucune ne peut être prise pour une option.
  wanted="$(printf '%s\n' "$@")"
  printf '%s' "$json" | jq -j --arg w "$wanted" '
      ($w | split("\n") | map(select(. != ""))) as $want
      | if type != "array" then error("format") else . end
      | .[] | select((.key | type) == "string" and (.key | IN($want[])))
      | if (.value | type) == "string" and ((.value | contains("\u0000")) | not)
        then .key + "\u0000ok\u0000" + .value + "\u0000"
        else .key + "\u0000ko\u0000\u0000" end' 2>/dev/null || return 1
}

# _bws_count <projet> <clé> : nombre de secrets de cette clé (seules les clés sont lues).
_bws_count() {
  local json
  json="$(_bws secret list "$1" --output json </dev/null 2>/dev/null)" || return 1
  printf '%s' "$json" | jq --arg k "$2" 'if type != "array" then error("format") else . end
      | map(select(.key == $k)) | length' 2>/dev/null
}

# _bws_read_failed <projet> : après un échec de bws secret list, distingue le jeton refusé
# (code 4) du projet inaccessible (code 1). Second appel réseau seulement dans ce cas.
_bws_read_failed() {
  _bws_check_token || return 4
  say_err "Lecture du projet Bitwarden « $1 » impossible : projet inaccessible pour le machine account $(agent_name). Vérifie provider.vault et l'accès du machine account au projet dans l'app web Bitwarden."
  return 1
}

_bws_dup_msg() {
  say_err "Plusieurs secrets ont la clé « $1 » dans le projet Bitwarden : supprime les doublons dans l'app web Bitwarden."
}

provider_run() {
  local env_file="$1" project var item field key k st v rc=0 a i j n found
  local -a unset_args=() vars=() keys=() got_k=() got_s=() got_v=() values=()
  shift
  [ "${1:-}" = "--" ] && shift
  [ $# -ge 1 ] || { say_err "provider_run : commande manquante."; return 2; }
  refs_check "$env_file" || return 2
  provider_session || return
  project="$(provider_vault)" || return
  while read -r var item field; do
    vars+=("$var")
    keys+=("$item/$field")
  done < <(refs_each "$env_file")
  # Toutes les valeurs sont lues avant de lancer la commande : une référence absente ou
  # ambiguë ne laisse rien d'exporté ni de lancé.
  if [ "${#keys[@]}" -gt 0 ]; then
    while IFS= read -r -d '' k && IFS= read -r -d '' st && IFS= read -r -d '' v; do
      got_k+=("$k")
      got_s+=("$st")
      got_v+=("$v")
    done < <(_bws_secrets "$project" "${keys[@]}" || printf 'ÉCHEC\0ko\0\0')
  fi
  # « ÉCHEC » ne peut pas être une clé demandée (refs_check n'admet que des minuscules ASCII).
  for k in ${got_k[@]+"${got_k[@]}"}; do
    if [ "$k" = ÉCHEC ]; then
      _bws_read_failed "$project" || return
    fi
  done
  i=0
  while [ "$i" -lt "${#keys[@]}" ]; do
    key="${keys[$i]}"
    n=0
    found=""
    j=0
    while [ "$j" -lt "${#got_k[@]}" ]; do
      if [ "${got_k[$j]}" = "$key" ]; then
        n=$((n + 1))
        found="$j"
      fi
      j=$((j + 1))
    done
    if [ "$n" -eq 0 ]; then
      say_err "Référence absente du projet Bitwarden « $project » : $key. Crée le secret de clé « $key » dans l'app web Bitwarden."
      return 1
    fi
    if [ "$n" -gt 1 ]; then
      _bws_dup_msg "$key"
      return 1
    fi
    if [ "${got_s[$found]}" != ok ]; then
      say_err "Valeur illisible dans Bitwarden pour $key (texte attendu, sans octet nul)."
      return 1
    fi
    values+=("${got_v[$found]}")
    i=$((i + 1))
  done
  i=0
  while [ "$i" -lt "${#vars[@]}" ]; do
    export "${vars[$i]}=${values[$i]}"
    i=$((i + 1))
  done
  # Jeton du machine account et jetons des autres fournisseurs retirés (lib/provider.sh).
  unset_args=()
  while IFS= read -r a; do unset_args+=("$a"); done < <(provider_unset_args)
  # provider_spawn : entrée standard conservée, signaux relayés. Aucune valeur en argument.
  rc=0
  provider_spawn env "${unset_args[@]}" "$@" || rc=$?
  return "$rc"
}

# provider_verify <élément> <champ> : la clé existe-t-elle une seule fois ? (rien affiché)
provider_verify() {
  local project key n
  provider_session || return
  project="$(provider_vault)" || return
  key="$1/$2"
  if ! n="$(_bws_count "$project" "$key")"; then
    _bws_read_failed "$project" || return
  fi
  case "$n" in
    1) return 0 ;;
    0) say_err "Référence absente du projet Bitwarden « $project » : $key."; return 1 ;;
    *) _bws_dup_msg "$key"; return 1 ;;
  esac
}

# --- Écriture -----------------------------------------------------------------

# provider_store : refus systématique. « bws secret create » et « bws secret edit » ne
# reçoivent la valeur qu'en argument (visible dans ps) : aucun appel à bws.
provider_store() {
  local key="$1/$2" project
  project="$(provider_vault 2>/dev/null)" || project="indiqué dans provider.vault"
  say_err "Cockpit ne range pas de secret dans Bitwarden, même avec --replace : bws ne reçoit la valeur qu'en argument de commande, visible par les autres processus. Crée ou modifie le secret dans l'app web Bitwarden : projet « $project », clé « $key »."
  return 1
}

# --- Installation, jeton et projet --------------------------------------------

provider_install() {
  local arch sha tmp dir target exe
  if _bws_bin >/dev/null 2>&1; then
    say_ok "bws déjà installé."
    return 0
  fi
  exe="$(_bws_exe)"
  case "$(os_name):$(uname -m)" in
    macos:arm64|macos:aarch64) arch=aarch64 target=apple-darwin sha="$BWS_SHA_AARCH64" ;;
    macos:x86_64) arch=x86_64 target=apple-darwin sha="$BWS_SHA_X86_64" ;;
    windows:arm64|windows:aarch64) arch=aarch64 target=pc-windows-msvc sha="$BWS_SHA_WIN_AARCH64" ;;
    windows:x86_64) arch=x86_64 target=pc-windows-msvc sha="$BWS_SHA_WIN_X86_64" ;;
    *) say_err "Architecture non prise en charge pour bws : $(uname -m)."; return 1 ;;
  esac
  tmp="$(mktemp -d)" || return 1
  if ! env -u BWS_ACCESS_TOKEN curl -fsSL -o "$tmp/bws.zip" \
      "https://github.com/bitwarden/sdk-sm/releases/download/bws-v$BWS_VERSION/bws-$arch-$target-$BWS_VERSION.zip"; then
    rm -rf "$tmp"
    say_err "Téléchargement de bws $BWS_VERSION impossible (réseau indisponible ?)."
    return 1
  fi
  if [ "$(os_sha256 "$tmp/bws.zip")" != "$sha" ]; then
    rm -rf "$tmp"
    say_err "Archive bws refusée : empreinte différente de celle attendue."
    return 1
  fi
  dir="$(_bws_dir)"
  if ! unzip -o -q "$tmp/bws.zip" "$exe" -d "$tmp" || [ ! -f "$tmp/$exe" ]; then
    rm -rf "$tmp"
    say_err "Archive bws illisible : rien n'a été installé."
    return 1
  fi
  mkdir -p "$dir" && install -m 755 "$tmp/$exe" "$dir/$exe" || { rm -rf "$tmp"; say_err "Installation de bws dans $dir impossible."; return 1; }
  rm -rf "$tmp"
  say_ok "bws $BWS_VERSION installé (empreinte vérifiée)."
}

# _bws_token_file : sans clavier, jeton lu dans le fichier de --bws-jeton-fichier, effacé
# aussitôt (même si le jeton est refusé ensuite). Seul un fichier ordinaire de l'utilisateur
# est lu et effacé : un lien symbolique ou le fichier d'un autre reste intact. Code 2 si
# l'option, le fichier ou le jeton manque, ou si le fichier est refusé. Le jeton est laissé
# dans _BWS_NEW_TOKEN, jamais affiché.
_BWS_NEW_TOKEN=""
_bws_token_file() {
  local file
  _BWS_NEW_TOKEN=""
  file="$(setup_answer bws-jeton-fichier)" || return 2
  if [ -L "$file" ]; then
    say_err "Fichier du jeton refusé (lien symbolique) : $file n'a pas été lu ni effacé. Passe le fichier lui-même."
    return 2
  fi
  if [ -e "$file" ] && { [ ! -f "$file" ] || [ ! -O "$file" ]; }; then
    say_err "Fichier du jeton refusé (pas un fichier ordinaire dont tu es propriétaire) : $file n'a pas été lu ni effacé."
    return 2
  fi
  if [ -f "$file" ]; then
    _BWS_NEW_TOKEN="$(cat -- "$file" 2>/dev/null)" || _BWS_NEW_TOKEN=""
    rm -f -- "$file"
  fi
  if [ -z "$_BWS_NEW_TOKEN" ]; then
    say_err "Fichier du jeton absent ou vide : rien n'a été enregistré. Refais la saisie, puis relance avec --bws-jeton-fichier."
    return 2
  fi
}

# _bws_ask_token : lit le jeton d'accès sans écho (l'utilisateur le tape ou le colle dans
# son propre terminal), ou sans clavier depuis le fichier de --bws-jeton-fichier, le vérifie
# auprès de Bitwarden, puis le range dans le trousseau.
# La liste des projets vue par le jeton est laissée dans _BWS_PROJECTS.
_BWS_PROJECTS=""
_bws_ask_token() {
  local agent token=""
  agent="$(agent_name)" || return 1
  if [ -n "${SETUP_AGENT:-}" ]; then
    _bws_token_file || return 2
    token="$_BWS_NEW_TOKEN"
    _BWS_NEW_TOKEN=""
  else
    printf '%s' "Jeton d'accès du machine account (app web Bitwarden, Secrets Manager, Machine accounts, Access tokens). La saisie reste invisible : " >&2
    IFS= read -rs token || true
    printf '\n' >&2
  fi
  case "$token" in
    "") say_err "Saisie vide : rien n'a été enregistré."; return 1 ;;
    *[\"\\[:space:]]*) say_err "Jeton au format inattendu : rien n'a été enregistré."; return 1 ;;
  esac
  _BWS_TOKEN="$token"
  # Sortie jetée en cas d'échec : un message d'erreur de bws pourrait recopier le jeton.
  if ! _BWS_PROJECTS="$(_bws project list --output json </dev/null 2>/dev/null)" \
      || ! printf '%s' "$_BWS_PROJECTS" | jq -e 'type == "array"' >/dev/null 2>&1; then
    _BWS_TOKEN=""
    _BWS_PROJECTS=""
    say_err "Jeton refusé par Bitwarden (ou réseau indisponible) : rien n'a été enregistré. $BWS_SERVER_HINT"
    return 1
  fi
  printf '%s' "$token" | keychain_put "$BWS_KEYCHAIN_SERVICE" "$agent" >/dev/null 2>&1 || {
    say_err "Le jeton de $agent n'a pas pu être enregistré dans le coffre local ($(os_secret_label))."
    return 1
  }
  say_ok "Jeton du machine account $agent rangé dans le coffre local ($(os_secret_label))."
}

# _bws_set_project <id> : écrit provider.vault dans profile/cockpit.json, autres clés conservées.
_bws_set_project() {
  profile_update '.provider.vault = $v' --arg v "$1" 2>/dev/null || {
    say_err "Écriture de provider.vault dans $(profile_dir)/cockpit.json impossible."
    return 1
  }
  profile_commit_json "chore(profil): projet Bitwarden" "Projet Bitwarden"
}

# _bws_choose_project : garde le projet du profil s'il est visible par le jeton, sinon
# affiche la liste et lit le numéro choisi sur l'entrée standard (sans clavier : un seul
# projet est pris, sinon celui de --bws-projet).
_bws_choose_project() {
  local current count choice="" id name
  current="$(provider_vault 2>/dev/null)" || current=""
  if [ -n "$current" ] && printf '%s' "$_BWS_PROJECTS" \
      | jq -e --arg id "$current" 'any(.[]; .id == $id)' >/dev/null 2>&1; then
    say_ok "Projet Bitwarden « $current » conservé."
    return 0
  fi
  count="$(printf '%s' "$_BWS_PROJECTS" | jq 'length')"
  if [ "$count" -eq 0 ]; then
    say_err "Ce machine account n'a accès à aucun projet : donne-lui accès à un projet dans l'app web Bitwarden, puis relance \`cockpit setup\`."
    return 1
  fi
  if [ -n "${SETUP_AGENT:-}" ]; then
    _bws_agent_project "$count" || return
    choice="$_BWS_CHOICE"
  else
    printf '%s\n' "Projets Bitwarden accessibles :" >&2
    printf '%s' "$_BWS_PROJECTS" | jq -r 'to_entries[] | "  \(.key + 1)) \(.value.name // "sans nom") (\(.value.id))"' >&2
    printf '%s' "Numéro du projet de Cockpit : " >&2
    IFS= read -r choice || choice=""
    case "$choice" in
      ""|*[!0-9]*) choice=0 ;;
    esac
  fi
  if [ "$choice" -lt 1 ] || [ "$choice" -gt "$count" ]; then
    say_err "Choix invalide : provider.vault n'a pas été modifié."
    return 1
  fi
  id="$(printf '%s' "$_BWS_PROJECTS" | jq -r --argjson n "$choice" '.[$n - 1].id // empty | strings')"
  name="$(printf '%s' "$_BWS_PROJECTS" | jq -r --argjson n "$choice" '.[$n - 1].name // ""')"
  [ -n "$id" ] || { say_err "Projet sans identifiant : provider.vault n'a pas été modifié."; return 1; }
  _bws_set_project "$id" || return 1
  PROVIDER_VAULT="$id"
  say_ok "Projet Bitwarden « $name » ($id) écrit dans provider.vault."
}

# _bws_agent_project <nombre de projets> : sans clavier, numéro du projet dans _BWS_CHOICE.
# Un seul projet : il est pris. Sinon celui de --bws-projet, code 2 s'il manque ou est inconnu.
_BWS_CHOICE=0
_bws_agent_project() {
  local id n
  _BWS_CHOICE=0
  if [ "$1" -eq 1 ]; then
    _BWS_CHOICE=1
    return 0
  fi
  id="$(setup_answer bws-projet)" || return 2
  n="$(printf '%s' "$_BWS_PROJECTS" | jq --arg id "$id" '[.[].id] | index($id) // -1')"
  if [ "$n" -lt 0 ]; then
    say_err "Projet Bitwarden inconnu pour ce jeton : $id. provider.vault n'a pas été modifié."
    return 2
  fi
  _BWS_CHOICE=$((n + 1))
}

# _bws_agent_setup : sans clavier, jeton neuf du fichier de --bws-jeton-fichier, sinon jeton
# déjà rangé s'il est accepté (relance après le choix du projet), puis projet.
_bws_agent_setup() {
  if _setup_has bws-jeton-fichier; then
    _bws_ask_token || return
  elif keychain_has "$BWS_KEYCHAIN_SERVICE" "$(agent_name)" && provider_session 2>/dev/null \
      && _BWS_PROJECTS="$(_bws project list --output json </dev/null 2>/dev/null)" \
      && printf '%s' "$_BWS_PROJECTS" | jq -e 'type == "array"' >/dev/null 2>&1; then
    say_ok "Jeton du machine account $(agent_name) repris du coffre local ($(os_secret_label))."
  else
    _BWS_TOKEN=""
    _BWS_PROJECTS=""
    say_err "Réponse manquante : --bws-jeton-fichier."
    return 2
  fi
  _bws_choose_project
}

provider_setup() {
  local agent
  _bws_unsandboxed || return 6
  agent="$(agent_name)" || return 1
  _bws_require_cli || return
  # Déjà initialisé, jeton valide et projet accessible : rien à refaire.
  if keychain_has "$BWS_KEYCHAIN_SERVICE" "$agent" && provider_session 2>/dev/null \
      && _bws_check_token 2>/dev/null && _bws_secrets "$(provider_vault 2>/dev/null)" >/dev/null 2>&1; then
    say_ok "Machine account $agent déjà en place (\`cockpit renew\` pour changer de jeton)."
    return 0
  fi
  _BWS_TOKEN=""
  if [ -n "${SETUP_AGENT:-}" ]; then
    _bws_agent_setup
    return
  fi
  printf '%s\n' "Crée un machine account « $agent » dans l'app web Bitwarden (Secrets Manager), donne-lui accès en lecture au projet de Cockpit, puis crée-lui un jeton d'accès." >&2
  _bws_ask_token || return 1
  _bws_choose_project
}

provider_renew() {
  _bws_unsandboxed || return 6
  _bws_require_cli || return
  _BWS_TOKEN=""
  _bws_ask_token || return 1
  _bws_choose_project || return 1
  say_warn "Révoque l'ancien jeton d'accès de $(agent_name) dans l'app web Bitwarden (Machine accounts, Access tokens)."
}

# --- Contrôles de doctor ------------------------------------------------------

_BWS_DOCTOR_FAILED=0
_bws_red() { say_err "$*" 2>&1; _BWS_DOCTOR_FAILED=1; }

# provider_doctor : lignes ✅/❌ sur la sortie standard, code 1 si l'une est rouge.
# Seules les clés des secrets sont extraites, jamais les valeurs.
provider_doctor() {
  local agent project json keys dups
  _BWS_DOCTOR_FAILED=0
  _bws_unsandboxed 2>&1 || return 1
  if ! _bws_bin >/dev/null 2>&1; then
    _bws_red "bws absent : lance \`cockpit setup\`."
    return 1
  fi
  agent="$(agent_name)"
  if ! project="$(provider_vault 2>/dev/null)"; then
    _bws_red "Réglage provider.vault absent de profile/cockpit.json : relance \`cockpit setup\` pour choisir le projet Bitwarden."
    return 1
  fi
  if provider_session 2>/dev/null && _bws_check_token 2>/dev/null; then
    say_ok "Session du machine account $agent"
  else
    _bws_red "Session du machine account $agent impossible : lance \`cockpit setup\` ou \`cockpit renew\`. $BWS_SERVER_HINT"
    return 1
  fi
  if json="$(_bws secret list "$project" --output json </dev/null 2>/dev/null)" \
      && keys="$(printf '%s' "$json" | jq -r '.[].key' 2>/dev/null)"; then
    say_ok "Projet « $project » accessible"
    dups="$(printf '%s\n' "$keys" | sort | uniq -d | tr '\n' ' ')"
    dups="${dups% }"
    if [ -n "$dups" ]; then
      _bws_red "Secrets de même clé dans le projet « $project » : ${dups}. Une référence serait ambiguë, supprime les doublons dans l'app web Bitwarden."
    else
      say_ok "Clés des secrets du projet uniques"
    fi
  else
    _bws_red "Projet « $project » inaccessible pour $agent."
  fi
  return "$_BWS_DOCTOR_FAILED"
}
