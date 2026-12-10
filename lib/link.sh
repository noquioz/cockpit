# cockpit link : expose les skills actifs et les instructions générées à Claude Code et Codex.
# shellcheck shell=bash

_BACKUP_STAMP=""

# Déplace un fichier, dossier ou lien existant dans la sauvegarde du jour.
_backup() {
  local path="$1" rel dest
  [ -n "$_BACKUP_STAMP" ] || _BACKUP_STAMP="$(date +%Y%m%d-%H%M%S)"
  rel="${path#"$HOME"/}"
  rel="${rel#.}"
  dest="$BACKUP_ROOT/$_BACKUP_STAMP/$rel"
  mkdir -p "$(dirname "$dest")"
  mv "$path" "$dest"
  say_warn "Sauvegardé : $path → $dest"
}

# Copie (sans déplacer) un fichier dans la sauvegarde du jour.
_backup_copy() {
  local path="$1" rel dest
  [ -n "$_BACKUP_STAMP" ] || _BACKUP_STAMP="$(date +%Y%m%d-%H%M%S)"
  rel="${path#"$HOME"/}"
  rel="${rel#.}"
  dest="$BACKUP_ROOT/$_BACKUP_STAMP/$rel"
  mkdir -p "$(dirname "$dest")"
  cp -p "$path" "$dest"
}

# Cible créée par Cockpit : moteur, profil ou fichier généré. Remplacée sans sauvegarde.
_owned_target() {
  case "$1" in
    "$(cockpit_root)/"*|"$(profile_dir)/"*|"$COCKPIT_STATE_DIR/"*) return 0 ;;
  esac
  return 1
}

# _link_one <cible> <lien> : crée ou corrige un lien, sans rien perdre.
_link_one() {
  local target="$1" dest="$2" old="" cur
  cur="$(os_link_target "$dest" 2>/dev/null)" || cur=""
  if [ -n "$cur" ] && [ "$cur" = "$target" ]; then
    # Sous Windows sans liens, une copie suit la cible : intacte, elle est remplacée, éditée à
    # la main, elle est d'abord sauvegardée.
    case "$(os_link_state "$dest" "$target")" in
      ok) return 0 ;;
      stale) os_link_remove "$dest" ;;
      *) _backup "$dest"
         say_warn "$(basename "$dest") avait été modifié à la main (voir la sauvegarde ci-dessus) : modifie plutôt profile/instructions.md." ;;
    esac
    os_link "$target" "$dest"
    return
  fi
  if [ -n "$cur" ] && _owned_target "$cur"; then
    os_link_remove "$dest"
  elif [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ -L "$dest" ]; then
      old="$(readlink "$dest")"
      case "$old" in /*) ;; *) old="$(dirname "$dest")/$old" ;; esac
    fi
    _backup "$dest"
    case "$dest" in
      */CLAUDE.md|*/AGENTS.md)
        if [ -z "$old" ]; then
          say_warn "Ton ancien $(basename "$dest") est sauvegardé (voir ci-dessus) : lance /cockpit onboard pour que l'agent en reprenne le contenu."
        elif [ -f "$old" ]; then
          say_warn "Ton ancien $(basename "$dest") était un lien vers $old, sauvegardé (voir ci-dessus) : lance /cockpit onboard pour que l'agent en reprenne le contenu."
        fi ;;
    esac
  fi
  mkdir -p "$(dirname "$dest")"
  os_link "$target" "$dest"
}

# Noms activés dans profile/cockpit.json, tels quels. Rien si le profil est illisible.
_enabled_skills() {
  jq -e 'type == "object"' "$(profile_dir)/cockpit.json" >/dev/null 2>&1 || return 0
  profile_skills 2>/dev/null || true
}

# catalog_supports_os <nom> : le skill du catalogue tourne-t-il sur ce système ? Champ « os »
# de catalog/index.json (absent : partout).
catalog_supports_os() {
  local index
  index="$(cockpit_root)/catalog/index.json"
  [ -f "$index" ] || return 0
  jq -e --arg n "$1" --arg os "$(os_name)" \
    '([.[] | select(.id == $n) | .os // null][0]) as $o | $o == null or ($o | index($os) != null)' \
    "$index" >/dev/null 2>&1
}

# _os_label : nom du système pour les messages.
_os_label() { if [ "$(os_name)" = windows ]; then echo Windows; else echo macOS; fi; }

# active_skills : une ligne « nom<TAB>chemin » par skill à lier, dans l'ordre skills/
# du moteur, catalog/ (noms activés dans le profil), profile/skills/. Un nom activé
# invalide ou absent du catalogue est ignoré (link l'annonce, doctor le signale).
active_skills() {
  local root pdir dir name
  root="$(cockpit_root)"
  pdir="$(profile_dir)"
  for dir in "$root"/skills/*/; do
    [ -f "${dir}SKILL.md" ] || continue
    name="$(basename "$dir")"
    printf '%s\t%s\n' "$name" "$root/skills/$name"
  done
  while IFS= read -r name; do
    skill_name_ok "$name" || continue
    [ -f "$root/catalog/$name/SKILL.md" ] || continue
    catalog_supports_os "$name" || continue
    printf '%s\t%s\n' "$name" "$root/catalog/$name"
  done < <(_enabled_skills)
  for dir in "$pdir"/skills/*/; do
    [ -f "${dir}SKILL.md" ] || continue
    name="$(basename "$dir")"
    printf '%s\t%s\n' "$name" "$pdir/skills/$name"
  done
}

# render_instructions : $COCKPIT_STATE_DIR/AGENTS.md = instructions/base.md, une ligne
# vide, instructions/<système>.md s'il existe (et une ligne vide), profile/instructions.md, puis (ligne vide) profile/machines/<appareil>.md s'il existe.
# Réécrit seulement si le contenu change.
render_instructions() {
  local out="$COCKPIT_STATE_DIR/AGENTS.md" extra tmp machine local_file="" sep=""
  extra="$(profile_dir)/instructions.md"
  # Le nom de l'appareil sert de nom de fichier : on refuse tout ce qui ressemble à un chemin.
  if machine="$(cockpit_machine 2>/dev/null)" && skill_name_ok "$machine"; then
    local_file="$(profile_dir)/machines/$machine.md"
  fi
  mkdir -p "$COCKPIT_STATE_DIR"
  tmp="$(mktemp "$COCKPIT_STATE_DIR/AGENTS.md.XXXXXX")"
  {
    cat "$(cockpit_root)/instructions/base.md"
    printf '\n'
    if [ -f "$(cockpit_root)/instructions/$(os_name).md" ]; then
      cat "$(cockpit_root)/instructions/$(os_name).md"
      printf '\n'
    fi
    if [ -f "$extra" ]; then cat "$extra"; sep=1; fi
    if [ -n "$local_file" ] && [ -f "$local_file" ]; then
      if [ -n "$sep" ]; then printf '\n'; fi
      cat "$local_file"
    fi
  } > "$tmp"
  if [ -f "$out" ] && cmp -s "$tmp" "$out"; then
    rm -f "$tmp"
    return 0
  fi
  chmod 644 "$tmp"
  mv "$tmp" "$out"
}

# Profil lisible ou code 3, avant toute modification.
_link_profile_ready() {
  local file
  file="$(profile_dir)/cockpit.json"
  if [ ! -f "$file" ]; then
    say_err "Profil absent ($file manque) : lance \`cockpit setup\`. Rien n'a été modifié."
    return 3
  fi
  if ! command -v jq >/dev/null 2>&1; then
    say_err "jq absent : lance \`$(os_pkg_hint jq)\`. Rien n'a été modifié."
    return 3
  fi
  if ! jq -e 'type == "object" and ((.skills // []) | type == "array")' "$file" >/dev/null 2>&1; then
    say_err "profile/cockpit.json est illisible (JSON invalide ou skills mal formé) : corrige-le ou lance \`cockpit doctor\`. Rien n'a été modifié."
    return 3
  fi
}

# Inscrit l'appareil courant : un fichier vide profile/machines/<appareil>.connu, jamais une
# clé de cockpit.json (deux Macs n'écrivent pas au même endroit, pas de conflit). Si le profil
# est son propre dépôt git, seul ce fichier est commité (le reste du profil n'est pas touché),
# puis poussé au mieux si le profil a un distant et n'a pas divergé.
_link_register_machine() {
  local machine p marker rel
  if ! machine="$(cockpit_machine 2>/dev/null)" || ! skill_name_ok "$machine"; then
    say_warn "Nom de cette machine illisible : appareil non enregistré, instructions propres à l'appareil ignorées."
    return 0
  fi
  p="$(profile_dir)"
  rel="machines/$machine.connu"
  marker="$p/$rel"
  [ -e "$marker" ] && return 0
  mkdir -p "$p/machines"
  : > "$marker"
  if ! profile_commit_path "$rel" "chore(profil): appareil $machine"; then
    # Le profil ne doit pas rester sale : marqueur retiré, il sera recréé au prochain link.
    rm -f "$marker"
    say_warn "Appareil non enregistré : le commit a échoué dans le profil. Relance \`cockpit link\` après avoir réglé git."
    return 0
  fi
  profile_push_quiet "Appareil enregistré localement, publie avec \`cockpit sync\`."
  return 0
}

# Retire les liens vers le moteur ou le profil dont le nom n'est plus actif.
_prune_inactive() {
  local dir="$1" names="$2" link target
  for link in "$dir"/*; do
    target="$(os_link_target "$link" 2>/dev/null)" || continue
    _owned_target "$target" || continue
    printf '%s\n' "$names" | grep -qxF -- "$(basename "$link")" || os_link_remove "$link"
  done
}

# cockpit link : contrôles d'abord (rien n'est modifié s'ils échouent, codes inchangés),
# puis _link_apply dans un instantané gardé seulement si link a changé quelque chose.
cmd_link() {
  _link_preflight || return
  backup_around link _link_apply
}

# _link_preflight : moteur complet et profil lisible, sinon message et code (1 ou 3).
_link_preflight() {
  if [ ! -f "$(cockpit_root)/instructions/base.md" ]; then
    say_err "Dépôt Cockpit introuvable ou incomplet : $(cockpit_root). Rien n'a été modifié."
    return 1
  fi
  _link_profile_ready
}

# _link_apply : le link lui-même, sans instantané. Appelé directement par pull, sync et
# setup, dont l'instantané couvre déjà ce link.
_link_apply() {
  local root skills names dups name path tool
  root="$(cockpit_root)"
  _link_preflight || return
  skills="$(active_skills)"
  names="$(printf '%s\n' "$skills" | cut -f1)"
  dups="$(printf '%s\n' "$names" | sort | uniq -d)"
  if [ -n "$dups" ]; then
    while IFS= read -r name; do
      say_err "Skill $name présent plusieurs fois : $(printf '%s\n' "$skills" \
        | awk -F '\t' -v n="$name" '$1 == n { s = s (s == "" ? "" : " et ") $2 } END { print s }')."
    done <<< "$dups"
    say_err "Rien n'a été modifié. Désactive le skill dans profile/cockpit.json ou renomme celui de profile/skills/."
    return 1
  fi
  while IFS= read -r name; do
    if ! skill_name_ok "$name" || [ ! -f "$root/catalog/$name/SKILL.md" ]; then
      say_warn "Skill activé absent du catalogue, ignoré : $name. Voir \`cockpit doctor\`."
    elif ! catalog_supports_os "$name"; then
      say_warn "Skill $name non disponible sous $(_os_label) : pas lié sur cette machine."
    fi
  done < <(_enabled_skills)
  while IFS="$(printf '\t')" read -r name path; do
    [ -n "$name" ] || continue
    for tool in .claude .codex; do
      _link_one "$path" "$HOME/$tool/skills/$name"
    done
  done <<< "$skills"
  for tool in .claude .codex; do
    _prune_inactive "$HOME/$tool/skills" "$names"
  done
  _link_register_machine || return
  render_instructions
  _link_one "$COCKPIT_STATE_DIR/AGENTS.md" "$HOME/.claude/CLAUDE.md"
  _link_one "$COCKPIT_STATE_DIR/AGENTS.md" "$HOME/.codex/AGENTS.md"
  if declare -F render_mcp >/dev/null; then render_mcp; fi
  _link_stamp
  say_ok "Skills et instructions liés pour Claude Code et Codex."
}

# Version du moteur au dernier link réussi : cmd_pull relance link si elle a changé,
# même quand un ancien code a déjà avancé le dépôt et retiré link.pending.
LINK_STAMP_NAME="link.engine"

_engine_head() { git -C "$(cockpit_root)" rev-parse HEAD 2>/dev/null || true; }

_link_stamp() {
  local head
  head="$(_engine_head)"
  [ -n "$head" ] || return 0
  printf '%s\n' "$head" > "$COCKPIT_STATE_DIR/$LINK_STAMP_NAME"
}

# link_due : link doit-il être relancé ? Oui si les instructions générées manquent, si
# CLAUDE.md ou AGENTS.md de Codex n'y pointent pas, ou si le moteur a changé depuis le
# dernier link réussi.
link_due() {
  local gen="$COCKPIT_STATE_DIR/AGENTS.md" head stamp=""
  [ -f "$gen" ] || return 0
  [ "$(os_link_target "$HOME/.claude/CLAUDE.md" 2>/dev/null)" = "$gen" ] || return 0
  [ "$(os_link_target "$HOME/.codex/AGENTS.md" 2>/dev/null)" = "$gen" ] || return 0
  head="$(_engine_head)"
  [ -n "$head" ] || return 1
  [ ! -f "$COCKPIT_STATE_DIR/$LINK_STAMP_NAME" ] || stamp="$(cat "$COCKPIT_STATE_DIR/$LINK_STAMP_NAME")"
  [ "$stamp" != "$head" ]
}
