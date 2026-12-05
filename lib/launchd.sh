# Installation de la synchronisation horaire (launchd).
# shellcheck shell=bash

install_launchd() {
  local root template content plist domain
  root="$(cockpit_root)"
  template="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/launchd/ch.cockpit.pull.plist.template"
  plist="$HOME/Library/LaunchAgents/ch.cockpit.pull.plist"
  domain="gui/$(id -u)"
  content="$(cat "$template")"
  content="${content//__COCKPIT_ROOT__/$root}"
  content="${content//__LOG_DIR__/$LOG_DIR}"
  content="${content//__HOME__/$HOME}"
  mkdir -p "$(dirname "$plist")" "$LOG_DIR"
  printf '%s\n' "$content" > "$plist"
  launchctl bootout "$domain/ch.cockpit.pull" >/dev/null 2>&1 || true
  # bootout est asynchrone : bootstrap peut échouer un court instant (« Bootstrap failed: 5 »).
  local try
  for try in 1 2 3 4 5; do
    if launchctl bootstrap "$domain" "$plist" 2>/dev/null; then
      say_ok "Synchronisation horaire installée."
      return 0
    fi
    sleep 1
  done
  say_err "launchd refuse de charger ch.cockpit.pull, essaie : launchctl bootstrap $domain \"$plist\""
  return 1
}
