# cockpit setup --questions : prochaine question à poser, en JSON sur une ligne, d'après l'état
# de cette machine et les réponses déjà données (options de setup, lues par _setup_parse).
# Lecture seule : aucun fichier écrit, aucune commande d'un fournisseur qui change un état.
# Les seuls appels à un fournisseur sont les vérifications que fait déjà setup (session
# personnelle, jeton du trousseau), jamais dans le bac à sable de Codex.
# shellcheck shell=bash

# _sq_opt <valeur> <libellé> <description> <recommandé true|false> : une option, en JSON.
_sq_opt() {
  jq -cn --arg v "$1" --arg l "$2" --arg d "$3" --argjson r "$4" \
    '{valeur: $v, libelle: $l, description: $d, recommande: $r}'
}

# _sq_emit <id> <type> <option> <question> <défaut> <options JSON> : la question, sur une ligne.
# Défaut vide : null. Options recommandées en premier.
_sq_emit() {
  jq -cn --arg id "$1" --arg type "$2" --arg opt "$3" --arg q "$4" --arg d "$5" --argjson o "$6" \
    '{id: $id, type: $type, question: $q,
      options: ($o | sort_by(.recommande | not)),
      defaut: (if $d == "" then null else $d end), option: $opt}'
}

_sq_fini() { jq -cn '{fini: true}'; }

# _sq_connexion <libellé du fournisseur> <enregistré> <où valider> : la personne valide une
# connexion (lien dans le navigateur pour Proton Pass, app pour 1Password). La commande installe
# aussi le CLI s'il manque. Fournisseur pas encore enregistré dans le profil : la commande le
# reçoit en option (--fournisseur, réponse déjà donnée).
_sq_connexion() {
  local cmd
  cmd="$(_setup_engine)/bin/cockpit connexion"
  [ -n "$2" ] || cmd="$cmd --fournisseur $SETUP_A_FOURNISSEUR"
  jq -cn --arg q "Connexion à $1 : $3" --arg c "$cmd" \
    '{id: "connexion", type: "connexion", question: $q, commande: $c, option: null}'
}

# _sq_full_name : nom complet du compte macOS, sinon son identifiant.
_sq_full_name() {
  local name
  name="$(id -F 2>/dev/null)" || name=""
  [ -n "$name" ] || name="$(id -un 2>/dev/null)" || name=""
  printf '%s\n' "$name"
}

# _sq_oui_non <id> <option> <question> <description oui> <description non> <recommandé : oui|non>
_sq_oui_non() {
  local oui=false non=false
  if [ "$6" = oui ]; then oui=true; else non=true; fi
  _sq_emit "$1" choix "$2" "$3" "$6" "$(
    { _sq_opt oui Oui "$4" "$oui"; _sq_opt non Non "$5" "$non"; } | jq -cs .)"
}

_sq_profil() {
  _sq_emit profil choix --profil "Tu crées ton profil Cockpit ou tu reprends celui d'une autre machine ?" nouveau "$(
    { _sq_opt nouveau "Créer un profil" "Première machine avec Cockpit : un profil neuf est créé dans $(profile_dir)." true
      _sq_opt cloner "Cloner un profil existant" "Cockpit est déjà installé sur une autre machine : son dépôt git est cloné ici." false
    } | jq -cs .)"
}

_sq_depot_github() {
  local name="$SETUP_REPO_NAME" account target
  ! _setup_has nom-depot || name="$SETUP_A_NOM_DEPOT"
  # Compte lu dans la configuration locale de gh, sans appel réseau.
  account="$(gh config get -h github.com user 2>/dev/null </dev/null)" || account=""
  case "$account" in
    ""|*[!A-Za-z0-9-]*) target="$name" ;;
    *) target="$account/$name" ;;
  esac
  _sq_oui_non depot_github --depot-github \
    "Sauvegarder ton profil sur GitHub ? Crée le dépôt privé $target sur GitHub et y pousse ton profil." \
    "Avant : profil seulement sur cette machine. Après : dépôt privé $target sur GitHub, profil poussé." \
    "Rien n'est créé sur GitHub. cockpit doctor reste rouge tant que le profil n'est pas sauvegardé." \
    oui
}

# _sq_fournisseur_options <type recommandé> : les quatre fournisseurs, en JSON.
_sq_fournisseur_options() {
  local value type label desc r
  for value in 1password proton bitwarden trousseau; do
    type="$(_setup_provider_type "$value")"
    case "$type" in
      onepassword) label="1Password" desc="Service account limité au coffre de Cockpit, journal d'audit." ;;
      proton) label="Proton Pass" desc="Agent limité au coffre de Cockpit, connexion validée dans le navigateur." ;;
      bitwarden) label="Bitwarden Secrets Manager" desc="Machine account créé dans l'app web Bitwarden, jeton d'accès à saisir." ;;
      *) label="$(os_secret_label)" desc="Une seule machine et sans journal d'audit." ;;
    esac
    r=false
    [ "$type" != "$1" ] || r=true
    _sq_opt "$value" "$label" "$desc" "$r"
  done | jq -cs .
}

_sq_fournisseur() {
  local reco
  reco="$(_setup_recommend_provider)"
  _sq_emit fournisseur choix --fournisseur "Quel gestionnaire de secrets garde les accès de Cockpit ?" \
    "$(_setup_provider_value "$reco")" "$(_sq_fournisseur_options "$reco")"
}

_sq_bws_jeton() {
  local agent
  agent="$(agent_name 2>/dev/null)" || agent="de cette machine"
  _sq_emit bws_jeton secret --bws-jeton-fichier \
    "Jeton d'accès du machine account $agent (app web Bitwarden, Secrets Manager, Machine accounts, Access tokens). Fais-le saisir par la saisie sécurisée ou par cockpit secret --dialogue --vers-fichier <fichier>, puis passe ce fichier." \
    "" "[]"
}

# _sq_probes : les vérifications auprès du fournisseur sont-elles permises ?
_sq_probes() { [ "${CODEX_SANDBOX:-}" != seatbelt ]; }

# _sq_provider_lib <type> : charge l'adaptateur (fonctions seulement, rien n'est lancé).
_sq_provider_lib() {
  # shellcheck source=/dev/null
  . "$PROVIDER_LIB/providers/$1.sh"
  PROVIDER_TYPE="$1"
  PROVIDER_VAULT="$(jq -r '.provider.vault // "" | strings' "$(profile_dir)/cockpit.json" 2>/dev/null)" || PROVIDER_VAULT=""
  [ -n "$PROVIDER_VAULT" ] || PROVIDER_VAULT="Cockpit"
}

# _sq_onepassword <enregistré> : droit d'écriture, puis connexion personnelle si le service
# account de cette machine est à créer.
_sq_onepassword() {
  local agent
  _sq_provider_lib onepassword
  if _sq_probes && command -v op >/dev/null 2>&1 && agent="$(agent_name 2>/dev/null)" \
      && keychain_has "$OP_KEYCHAIN_SERVICE" "$agent" && provider_session >/dev/null 2>&1; then
    _sq_fini
    return
  fi
  if ! _setup_has op-ecriture; then
    _sq_oui_non op_ecriture --op-ecriture \
      "Autoriser Cockpit à ranger des secrets dans le coffre 1Password (droit write_items) ?" \
      "Les jetons saisis pendant l'onboarding sont rangés par Cockpit." \
      "Lecture seule : les nouveaux secrets se saisiront dans l'app 1Password." \
      oui
    return
  fi
  # CLI absent (Mac neuf) : cockpit connexion l'installe, puis demande la connexion.
  if _sq_probes && { ! command -v op >/dev/null 2>&1 || ! _op_perso whoami >/dev/null 2>&1 </dev/null; }; then
    _sq_connexion 1Password "$1" "valide dans l'app 1Password (Touch ID ou mot de passe)"
    return
  fi
  _sq_fini
}

# _sq_proton <enregistré> : CLI et connexion personnelle (setup renouvelle l'agent à chaque passage).
_sq_proton() {
  _sq_provider_lib proton
  # CLI absent (Mac neuf) : cockpit connexion l'installe, puis affiche le lien.
  if _sq_probes && { ! command -v pass-cli >/dev/null 2>&1 || ! _pass_perso info >/dev/null 2>&1 </dev/null; }; then
    _sq_connexion "Proton Pass" "$1" "ouvre le lien affiché et valide dans ton navigateur"
    return
  fi
  _sq_fini
}

# _sq_bitwarden : jeton du machine account, puis projet s'il y a un choix à faire.
_sq_bitwarden() {
  local agent projects="" count
  _sq_provider_lib bitwarden
  # Jeton neuf donné : ses projets ne se lisent qu'à l'exécution.
  if _setup_has bws-jeton-fichier; then _sq_fini; return; fi
  if _sq_probes && agent="$(agent_name 2>/dev/null)" && keychain_has "$BWS_KEYCHAIN_SERVICE" "$agent" \
      && _bws_bin >/dev/null 2>&1 && _bws_load_token 2>/dev/null; then
    projects="$(_bws project list --output json </dev/null 2>/dev/null)" || projects=""
    _BWS_TOKEN=""
    printf '%s' "$projects" | jq -e 'type == "array"' >/dev/null 2>&1 || projects=""
  fi
  if [ -z "$projects" ]; then
    _sq_probes || { _sq_fini; return; }
    _sq_bws_jeton
    return
  fi
  if printf '%s' "$projects" | jq -e --arg id "$PROVIDER_VAULT" 'any(.[]; .id == $id)' >/dev/null 2>&1; then
    _sq_fini
    return
  fi
  count="$(printf '%s' "$projects" | jq 'length')"
  if [ "$count" -le 1 ] || _setup_has bws-projet; then
    _sq_fini
    return
  fi
  _sq_emit bws_projet choix --bws-projet "Quel projet Bitwarden est celui de Cockpit ?" "" "$(
    printf '%s' "$projects" | jq -c '[.[] | {valeur: (.id | tostring), libelle: (.name // "sans nom" | tostring),
      description: ("Identifiant " + (.id | tostring)), recommande: false}]')"
}

# _setup_questions : la prochaine question, ou {"fini":true}. Code 3 si le dossier du profil
# n'est pas utilisable (comme setup).
_setup_questions() {
  local dir file type="" saved=""
  command -v jq >/dev/null 2>&1 || { say_err "jq absent : lance \`$(os_pkg_hint jq)\`."; return 3; }
  dir="$(profile_dir)"
  file="$dir/cockpit.json"
  if [ ! -f "$file" ]; then
    if [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
      say_err "$dir existe mais n'a pas de cockpit.json : range-le ailleurs, puis relance \`cockpit setup\`."
      return 3
    fi
    _setup_has profil || { _sq_profil; return; }
    if [ "$SETUP_A_PROFIL" = cloner ]; then
      if ! _setup_has url-profil; then
        _sq_emit url_profil texte --url-profil "URL du dépôt git de ton profil Cockpit (celui de ton autre machine)" "" "[]"
        return
      fi
      # Le contenu du profil cloné (fournisseur compris) n'est connu qu'après le clonage :
      # setup s'arrête alors avec le code 2 sur la réponse qui manque.
      _sq_fini
      return
    fi
    if [ -z "$(git config --get user.name 2>/dev/null)" ] && ! _setup_has git-nom; then
      _sq_emit git_nom texte --git-nom "Ton nom pour les commits git de cette machine (git config --global user.name)" "$(_sq_full_name)" "[]"
      return
    fi
    if [ -z "$(git config --get user.email 2>/dev/null)" ] && ! _setup_has git-email; then
      _sq_emit git_email texte --git-email "Ton adresse e-mail pour les commits git de cette machine (git config --global user.email)" "" "[]"
      return
    fi
    _setup_has nom || { _sq_emit nom texte --nom "Ton nom (propriétaire du profil)" "$(_sq_full_name)" "[]"; return; }
    _setup_has depot-github || { _sq_depot_github; return; }
    if [ "$SETUP_A_DEPOT_GITHUB" = oui ] && ! _setup_has nom-depot; then
      _sq_emit nom_depot texte --nom-depot "Nom du dépôt privé GitHub de ton profil" "$SETUP_REPO_NAME" "[]"
      return
    fi
  else
    type="$(jq -r '.provider.type // "" | strings' "$file" 2>/dev/null)" || type=""
  fi
  if [ -n "$type" ]; then
    saved=1
  else
    _setup_has fournisseur || { _sq_fournisseur; return; }
    type="$(_setup_provider_type "$SETUP_A_FOURNISSEUR")"
  fi
  case "$type" in
    onepassword) _sq_onepassword "$saved" ;;
    proton) _sq_proton "$saved" ;;
    bitwarden) _sq_bitwarden ;;
    *) _sq_fini ;;
  esac
}
