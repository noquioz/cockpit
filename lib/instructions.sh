# Instructions globales existantes de l'utilisateur : détection (discover), avertissement (doctor).
# Aucune fonction n'affiche jamais le contenu d'un fichier.
# shellcheck shell=bash

# Jetons génériques en plus de _SCAN_RE (lib/scan.sh).
_INSTR_EXTRA_RE='sk-[A-Za-z0-9_-]{16}|ghp_[A-Za-z0-9]{20}|xox[bp]-|AKIA[0-9A-Z]{12}|(token|password|secret)[[:space:]]*[=:][[:space:]]*[^[:space:]]{8}'

# instr_secret_probable <fichier> : code 0 si le fichier ressemble à un secret. Rien n'est affiché.
instr_secret_probable() {
  grep -qiE -e "$_SCAN_RE|$_INSTR_EXTRA_RE" -- "$1" 2>/dev/null
}

# instr_lecture <copie> : fichier à lire pour une copie sauvegardée. Une copie qui est un
# lien (CLAUDE.md d'origine géré par stow, chezmoi…) se lit dans sa cible, un chemin relatif
# étant résolu depuis l'emplacement d'origine (~/.claude ou ~/.codex). Code 1 si la cible
# n'existe pas ou appartient à Cockpit.
instr_lecture() {
  local f="$1" t
  if [ ! -L "$f" ]; then
    [ -f "$f" ] || return 1
    printf '%s\n' "$f"
    return 0
  fi
  t="$(readlink "$f")"
  case "$t" in
    /*) ;;
    *) case "$f" in
         */CLAUDE.md) t="$HOME/.claude/$t" ;;
         *) t="$HOME/.codex/$t" ;;
       esac ;;
  esac
  [ -f "$t" ] || return 1
  ! _owned_target "$t" || return 1
  printf '%s\n' "$t"
}

# _instr_copie_cockpit <instantané> <chemin d'origine> <copie> : code 0 si la copie est un
# fichier que Cockpit avait lui-même copié (Windows sans liens), resté intact. copies.list de
# l'instantané le dit : « lien TAB cible TAB cksum » (voir lib/os/windows.sh).
_instr_copie_cockpit() {
  local list="$1/fichiers$COCKPIT_STATE_DIR/copies.list" sum
  [ -f "$list" ] || return 1
  sum="$(awk -F'\t' -v l="$2" '$1 == l { v = $3 } END { print v }' "$list")"
  [ -n "$sum" ] && [ "$sum" = "$(cksum < "$3" | awk '{ print $1 "-" $2 }')" ]
}

# instr_copies : copies sauvegardées de CLAUDE.md et AGENTS.md, vrais fichiers ou liens dont
# la cible existe (jamais un lien vers Cockpit). Format de _backup d'abord, puis instantanés.
instr_copies() {
  local d f
  for d in "$BACKUP_ROOT"/*; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    for f in "$d/claude/CLAUDE.md" "$d/codex/AGENTS.md"; do
      if instr_lecture "$f" >/dev/null; then printf '%s\n' "$f"; fi
    done
  done
  for d in "$BACKUP_ROOT"/*; do
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    for f in "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"; do
      ! _instr_copie_cockpit "$d" "$f" "$d/fichiers$f" || continue
      if instr_lecture "$d/fichiers$f" >/dev/null; then printf '%s\n' "$d/fichiers$f"; fi
    done
  done
}

# instr_copies_distinctes [chemin traité…] : une copie par contenu distinct, sans celles dont
# le contenu est déjà celui d'un chemin traité ou d'une copie déjà listée.
instr_copies_distinctes() {
  local p q dup lp lq
  local -a known=()
  for p in "$@"; do
    if [ -f "$p" ] || [ -L "$p" ]; then known+=("$p"); fi
  done
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    lp="$(instr_lecture "$p")" || continue
    dup=""
    if [ "${#known[@]}" -gt 0 ]; then
      for q in "${known[@]}"; do
        [ "$q" != "$p" ] || { dup=1; break; }
        lq="$(instr_lecture "$q")" || continue
        if cmp -s "$lp" "$lq"; then dup=1; break; fi
      done
    fi
    [ -z "$dup" ] || continue
    known+=("$p")
    printf '%s\n' "$p"
  done < <(instr_copies)
  return 0
}

# instr_reprises : chemins de profile/cockpit.json → instructions_reprises, un par ligne.
instr_reprises() {
  jq -r '(.instructions_reprises // []) | if type == "array" then .[] | strings else empty end' \
    "$(profile_dir)/cockpit.json" 2>/dev/null || true
}

# instr_non_reprises : copies distinctes encore à reprendre, un chemin par ligne.
instr_non_reprises() {
  local -a done_list=()
  local p
  while IFS= read -r p; do
    [ -n "$p" ] && done_list+=("$p")
  done < <(instr_reprises)
  if [ "${#done_list[@]}" -gt 0 ]; then
    instr_copies_distinctes "${done_list[@]}"
  else
    instr_copies_distinctes
  fi
}

# _instr_ligne <fichier> <agent> <sauvegarde> :
# « chemin TAB agent TAB lignes TAB cockpit TAB secret TAB sauvegarde TAB cible ».
# Une copie sauvegardée qui est un lien est lue dans sa cible (instr_lecture), donnée à part.
_instr_ligne() {
  local f="$1" agent="$2" sauv="$3" lire="$1" cible="" lignes cock=false sec=false
  if [ "$sauv" = true ] && [ -L "$f" ]; then
    lire="$(instr_lecture "$f")" || return 0
    cible="$lire"
  fi
  lignes="$(awk 'END { print NR }' "$lire" 2>/dev/null || echo 0)"
  if [ "$(os_link_target "$f" 2>/dev/null)" = "$COCKPIT_STATE_DIR/AGENTS.md" ]; then
    cock=true
  elif instr_secret_probable "$lire"; then
    sec=true
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$f" "$agent" "$lignes" "$cock" "$sec" "$sauv" "$cible"
}

# instr_inventaire : tableau JSON de la section instructions de discover.
instr_inventaire() {
  local f d
  {
    for f in "$HOME/.claude/CLAUDE.md:claude" "$HOME/.codex/AGENTS.md:codex" "$HOME/.gemini/GEMINI.md:gemini"; do
      [ -e "${f%:*}" ] && _instr_ligne "${f%:*}" "${f##*:}" false
    done
    for f in "$HOME"/.cursor/rules/*.mdc; do
      [ -f "$f" ] && _instr_ligne "$f" cursor false
    done
    instr_copies_distinctes | while IFS= read -r f; do
      case "$f" in
        */claude/CLAUDE.md|*/.claude/CLAUDE.md) _instr_ligne "$f" claude true ;;
        *) _instr_ligne "$f" codex true ;;
      esac
    done
  } | jq -R -s 'split("\n") | map(select(. != "") | split("\t")
      | {chemin: .[0], agent: .[1], lignes: (.[2] | tonumber), cockpit: (.[3] == "true"),
         secret_probable: (.[4] == "true"), sauvegarde: (.[5] == "true")}
      + (if (.[6] // "") != "" then {cible: .[6]} else {} end))'
}
