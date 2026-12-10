# cockpit doctor : état de Cockpit sur cette machine.
# shellcheck shell=bash

_DOCTOR_FAILED=0
_red() { say_err "$*" 2>&1; _DOCTOR_FAILED=1; }

_check_links() {
  local name path tool missing="" generated
  generated="$COCKPIT_STATE_DIR/AGENTS.md"
  while IFS="$(printf '\t')" read -r name path; do
    [ -n "$name" ] || continue
    for tool in .claude .codex; do
      [ "$(os_link_target "$HOME/$tool/skills/$name" 2>/dev/null)" = "$path" ] \
        || missing="$missing $tool/skills/$name"
    done
  done < <(active_skills)
  [ -f "$generated" ] || missing="$missing $generated"
  for tool in .claude/CLAUDE.md .codex/AGENTS.md; do
    { [ "$(os_link_target "$HOME/$tool" 2>/dev/null)" = "$generated" ] \
      && [ "$(os_link_state "$HOME/$tool" "$generated")" = ok ]; } || missing="$missing $tool"
  done
  if [ -n "$missing" ]; then
    _red "Liens manquants ou incorrects :$missing. Lance \`cockpit link\`."
  else
    say_ok "Liens des skills et des instructions"
  fi
}

# _check_sync_log <libellé> : dernière ligne de ce libellé dans pull.log.
_check_sync_log() {
  local label="$1" title last when log="$LOG_DIR/pull.log"
  title="$(_sync_title "$label")"
  last=""
  # Les passages suspendus ne disent rien de la dernière synchronisation.
  [ -f "$log" ] && last="$(awk -v l="$label" '$2 == l && $3 != "SUSPENDU"' "$log" | tail -n 1)"
  case "$last" in
    "") say_warn "$title : aucune synchronisation enregistrée pour l'instant." 2>&1 ;;
    *" $label ERREUR "*) _red "$title : dernière synchronisation en échec : ${last#* ERREUR }" ;;
    *)
      when="$(os_epoch %Y-%m-%dT%H:%M:%S "${last%% *}" || echo 0)"
      if [ $(( $(date +%s) - when )) -gt 86400 ]; then
        say_warn "$title : aucune synchronisation réussie depuis plus de 24 h (dernière : ${last%% *}). Lance \`cockpit pull\`." 2>&1
      else
        say_ok "$title : dernière synchronisation ${last%% *}"
      fi ;;
  esac
}

# _check_eol <racine> <libellé> : fichiers en CRLF dans le dépôt ou sur le disque (bash refuse
# les « \r », la synchronisation entre macOS et Windows doit rester en LF).
_check_eol() {
  local root="$1" label="$2" bad
  own_repo "$root" || return 0
  bad="$(git -C "$root" ls-files --eol 2>/dev/null \
    | awk -F'\t' '$1 ~ /^i\/crlf/ || ($1 ~ /w\/crlf/ && $1 !~ /eol=crlf/) { n++ } END { print n + 0 }')"
  [ "$bad" -eq 0 ] || _red "$(_sync_title "$label") : $bad fichier(s) avec des fins de ligne Windows. Lance \`cockpit setup\`, puis \`$(_sync_cmd "$label") \"fins de ligne\"\`."
}

# _check_repo_state <racine> <libellé> : changements ou commits locaux non publiés.
_check_repo_state() {
  local root="$1" label="$2" title
  title="$(_sync_title "$label")"
  own_repo "$root" || return 0
  if [ -n "$(git -C "$root" status --porcelain 2>/dev/null)" ]; then
    say_warn "$title : changements locaux non publiés. Lance \`$(_sync_cmd "$label") \"<message>\"\`." 2>&1
  elif git -C "$root" rev-parse '@{u}' >/dev/null 2>&1 \
    && [ "$(git -C "$root" rev-list --count '@{u}..HEAD')" -gt 0 ]; then
    say_warn "$title : commits locaux non publiés. Lance \`$(_sync_cmd "$label")\`." 2>&1
  else
    say_ok "$title : dépôt propre"
  fi
}

_check_sync() {
  # launchd ne connaît pas le HOME : en essai isolé, une tâche chargée est celle de la
  # vraie installation, pas celle de l'essai.
  local skip
  if skip="$(schedule_skipped)"; then
    say_warn "Synchronisation horaire non installée ($skip)." 2>&1
  elif os_schedule_status; then
    say_ok "Synchronisation horaire ($(os_schedule_label))"
  else
    _red "$(os_schedule_missing_msg)"
  fi
  if [ -e "$PULL_SUSPENDED" ]; then
    say_warn "Mises à jour suspendues depuis un retour arrière : cockpit pull --reprendre" 2>&1
  fi
  _check_sync_log moteur
  _check_sync_log profil
  _check_eol "$(cockpit_root)" moteur
  _check_eol "$(profile_dir)" profil
  _check_repo_state "$(cockpit_root)" moteur
  _check_repo_state "$(profile_dir)" profil
}

# _check_backup : le profil doit avoir un distant et ne pas garder de commit non poussé
# plus de 7 jours. Avertit si le fournisseur ne garde les valeurs que sur cette machine.
_check_backup() {
  local profile oldest
  profile="$(profile_dir)"
  # Profil absent : déjà signalé par provider_load.
  [ -f "$profile/cockpit.json" ] || return 0
  if ! own_repo "$profile"; then
    _red "Profil hors de git : rien n'est sauvegardé hors de cette machine. Lance \`cockpit setup\`."
  elif ! git -C "$profile" rev-parse '@{u}' >/dev/null 2>&1; then
    _red "Profil sans dépôt distant : rien n'est sauvegardé hors de cette machine. Ajoute un dépôt privé (git -C \"$profile\" remote add origin <url>, puis git push -u origin main)."
  else
    oldest="$(git -C "$profile" log '@{u}..HEAD' --format=%ct | tail -n 1)"
    if [ -n "$oldest" ] && [ $(( $(date +%s) - oldest )) -gt 604800 ]; then
      _red "Profil : des commits ne sont pas poussés depuis plus de 7 jours, ils ne sont sauvegardés que sur cette machine. Lance \`cockpit sync\`."
    else
      say_ok "Profil sauvegardé sur son dépôt distant"
    fi
  fi
  if declare -F provider_capabilities >/dev/null \
    && provider_capabilities | grep -qx 'multi_machine=non'; then
    say_warn "Les valeurs des secrets n'existent que sur cette machine : c'est une solution de départ. En cas de perte de la machine, \`cockpit doctor --secrets\` liste les éléments à recréer." 2>&1
  fi
  return 0
}

# _check_machines : fichiers machines/*.md sans appareil lié (machines/*.connu), et trousseau partagé.
_check_machines() {
  local dir f name count=0 provider
  dir="$(profile_dir)/machines"
  for f in "$dir"/*.connu; do
    [ -f "$f" ] && count=$((count + 1))
  done
  for f in "$dir"/*.md; do
    [ -f "$f" ] || continue
    name="$(basename "$f" .md)"
    [ -f "$dir/$name.connu" ] \
      || say_warn "machines/$name.md : aucun appareil « $name » n'a lancé \`cockpit link\` (nom d'appareil à corriger ?)." 2>&1
  done
  provider="$(jq -r '.provider.type // empty' "$(profile_dir)/cockpit.json" 2>/dev/null || true)"
  if [ "$provider" = keychain ] && [ "$count" -gt 1 ]; then
    say_warn "Plusieurs appareils sont inscrits mais le trousseau ne sert qu'une seule machine : choisis un fournisseur de secrets multi-appareils (proton, onepassword ou bitwarden)." 2>&1
  fi
  return 0
}

# _check_instructions : copies sauvegardées de CLAUDE.md ou AGENTS.md pas encore reprises.
_check_instructions() {
  local list
  [ -f "$(profile_dir)/cockpit.json" ] || return 0
  list="$(instr_non_reprises | sed 's/^/  /')"
  [ -z "$list" ] || say_warn "Instructions précédentes non reprises, lance /cockpit onboard :
$list" 2>&1
  return 0
}

_check_personal() {
  local hits rc=0
  neutral_regex "$(profile_dir)/neutralite.txt" >/dev/null || {
    say_warn "Pas de motif personnel dans profile/neutralite.txt, neutralité du moteur non vérifiée." 2>&1
    return 0
  }
  hits="$(scan_personal "$(cockpit_root)")" || rc=$?
  case "$rc" in
    0) say_ok "Aucune donnée personnelle dans le moteur" ;;
    1) _red "Données personnelles dans le moteur : $(echo "$hits" | tr '\n' ' ')" ;;
    *) _red "Neutralité du moteur non vérifiable : motif invalide dans neutralite.txt ou erreur git." ;;
  esac
}

_check_secrets_in_repo() {
  local hits profile clean=1
  hits="$(scan_secrets "$(cockpit_root)" || true)"
  if [ -n "$hits" ]; then
    _red "Moteur : secret probable en clair dans : $(echo "$hits" | tr '\n' ' ')"
    clean=0
  fi
  profile="$(profile_dir)"
  if [ -d "$profile" ]; then
    hits="$( { own_repo "$profile" && scan_secrets "$profile"; } || true; scan_secret_envs "$profile" || true)"
    if [ -n "$hits" ]; then
      _red "Profil : secret probable en clair dans : $(echo "$hits" | sort -u | tr '\n' ' ')"
      clean=0
    fi
  fi
  [ "$clean" -eq 0 ] || say_ok "Aucun secret en clair dans le moteur ni dans le profil"
}

# cockpit doctor --secrets : éléments et champs référencés par le profil, par service,
# à recréer chez le fournisseur si les valeurs sont perdues. Jamais de valeur.
_doctor_secrets() {
  local profile f svc n=0 var item field
  profile="$(profile_dir)"
  if [ ! -f "$profile/cockpit.json" ]; then
    say_err "Profil absent ($profile) : lance \`cockpit setup\`."
    return 3
  fi
  echo "Éléments référencés par profile/secrets, à recréer chez le fournisseur si les valeurs sont perdues (aucune valeur affichée) :"
  for f in "$profile"/secrets/*.env; do
    [ -f "$f" ] || continue
    svc="$(basename "$f" .env)"
    n=$((n + 1))
    if ! refs_check "$f" >/dev/null 2>&1; then
      say_warn "$svc : secrets/$svc.env contient une ligne qui n'est pas une référence cockpit://, corrige-le." 2>&1
      continue
    fi
    printf '%s\n' "$svc"
    while read -r var item field; do
      printf '  %s/%s (%s)\n' "$item" "$field" "$var"
    done < <(refs_each "$f")
  done
  [ "$n" -gt 0 ] || echo "Aucun fichier de références dans profile/secrets."
}

cmd_doctor() {
  if [ "${1:-}" = "--secrets" ]; then
    _doctor_secrets
    return
  fi
  _DOCTOR_FAILED=0
  _check_links
  if ! provider_load 2>&1; then
    _DOCTOR_FAILED=1
  else
    if profile_check 2>&1; then
      say_ok "Profil (profile/cockpit.json)"
    else
      _DOCTOR_FAILED=1
    fi
    provider_doctor || _DOCTOR_FAILED=1
  fi
  _check_sync
  _check_backup
  _check_machines
  _check_instructions
  _check_secrets_in_repo
  _check_personal
  return "$_DOCTOR_FAILED"
}
