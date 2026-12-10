# cockpit uninstall : retire Cockpit de ce Mac, de façon réversible (cockpit restore).
# shellcheck shell=bash

# _uninstall_latest_backup <nom> : sauvegarde la plus récente au format de link (_backup),
# soit ~/.cockpit-backup/<AAAAMMJJ-HHMMSS>/<claude|codex>/<nom>, fichier régulier ou lien
# (CLAUDE.md d'origine géré par stow, chezmoi…). Les dossiers d'instantané (avec
# manifest.json) ne sont pas de ce format.
_uninstall_latest_backup() {
  local name="$1" dir sub found=""
  case "$name" in CLAUDE.md) sub=claude ;; *) sub=codex ;; esac
  for dir in "$BACKUP_ROOT"/[0-9]*-[0-9]*; do
    [ -d "$dir" ] && [ ! -L "$dir" ] || continue
    [ ! -e "$dir/manifest.json" ] || continue
    [ -f "$dir/$sub/$name" ] || [ -L "$dir/$sub/$name" ] || continue
    found="$dir/$sub/$name"
  done
  [ -z "$found" ] || printf '%s\n' "$found"
}

# _uninstall_skill_links : liens de skills qui pointent vers le moteur, le profil ou l'état.
_uninstall_skill_links() {
  local link
  for link in "$HOME"/.claude/skills/* "$HOME"/.codex/skills/*; do
    _owned_target "$(os_link_target "$link" 2>/dev/null)" || continue
    printf '%s\n' "$link"
  done
}

# _uninstall_instruction <lien> : remet l'ancien fichier (copie) ou supprime le lien Cockpit.
_uninstall_instruction() {
  local dest="$1" name backup
  _owned_target "$(os_link_target "$dest" 2>/dev/null)" || return 0
  name="$(basename "$dest")"
  backup="$(_uninstall_latest_backup "$name")"
  os_link_remove "$dest"
  if [ -n "$backup" ]; then
    cp -pP "$backup" "$dest"
    say_ok "$name remis depuis $backup"
  else
    say_ok "Lien $dest supprimé (aucune ancienne version à remettre)."
  fi
}

cmd_uninstall() {
  local oui="" link plist domain answer root pdir
  while [ $# -gt 0 ]; do
    case "$1" in
      --oui) oui=1 ;;
      *) say_err "Usage : cockpit uninstall [--oui]"; return 2 ;;
    esac
    shift
  done
  root="$(cockpit_root)"
  pdir="$(profile_dir)"
  plist="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
  domain="gui/$(id -u)"
  echo "Cockpit va être retiré de ce Mac :"
  echo "  - la synchronisation horaire (launchd) et son plist"
  echo "  - les liens de skills vers Cockpit dans ~/.claude/skills et ~/.codex/skills"
  echo "  - les MCP rendus par Cockpit (config.toml de Codex, Claude Code)"
  echo "  - les liens CLAUDE.md et AGENTS.md (l'ancienne version est remise si elle existe)"
  echo "Un instantané est gardé avant : cockpit restore revient en arrière."
  echo "Le profil, le coffre, le trousseau et les dépôts ne sont pas touchés."
  if [ -z "$oui" ]; then
    answer="$(_setup_ask "Désinstaller Cockpit ? [o/N] ")"
    if ! _setup_yes "$answer"; then
      say_ok "Rien n'a été modifié."
      return 0
    fi
  fi
  backup_take uninstall --garder || return
  if [ -z "${COCKPIT_SKIP_LAUNCHD:-}" ]; then
    launchctl bootout "$domain/ch.cockpit.pull" >/dev/null 2>&1 || true
  fi
  rm -f "$plist"
  while IFS= read -r link; do
    [ -n "$link" ] || continue
    os_link_remove "$link"
  done < <(_uninstall_skill_links)
  mcp_remove_owned
  _uninstall_instruction "$HOME/.claude/CLAUDE.md"
  _uninstall_instruction "$HOME/.codex/AGENTS.md"
  say_ok "Cockpit est désinstallé."
  echo "Pour revenir en arrière : cockpit restore (ou bash ~/.cockpit-backup/dernier/restaurer.sh)."
  echo "Si tu veux aussi supprimer les dossiers, à la main :"
  echo "  moteur : $root"
  echo "  profil : $pdir"
}
