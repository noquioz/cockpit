# Détection de secrets dans les fichiers suivis par Git (moteur et profil).
# shellcheck shell=bash

# Jetons reconnus : Proton (pst_), Service Account 1Password (ops_eyJ…), jeton d'accès
# Bitwarden (0.<uuid>.…), clé privée. Les crochets évitent que ce fichier se signale lui-même.
_SCAN_RE='pst_[A-Za-z0-9]|ops_ey[J][A-Za-z0-9]|0\.[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.|-----BEGIN [A-Z ]*PRIVATE KEY-----'

# scan_secrets <racine> : liste les fichiers suivis qui contiennent un jeton connu
# ou une clé privée ; code 1 s'il y en a.
scan_secrets() {
  local root="$1" hits
  hits="$(git -C "$root" grep --text -lE "$_SCAN_RE" -- . 2>/dev/null || true)"
  [ -z "$hits" ] && return 0
  printf '%s\n' "$hits"
  return 1
}

# _scan_added <racine> <plage> : une ligne « chemin<TAB>ligne ajoutée » par ligne qu'un commit
# de la plage AJOUTE (fusions comprises). Lecture indépendante des réglages de l'utilisateur
# (préfixes, chemins cités, diff externe, fichiers binaires ou marqués -diff, textconv). Un chemin illisible devient « (chemin inconnu) » :
# un contrôle ne réussit jamais à tort. Code 2 si git log échoue.
_scan_added() {
  local root="$1" range="$2" log
  log="$(git -C "$root" -c core.quotepath=off log -m -p --no-color --no-ext-diff \
    --text --no-textconv --src-prefix=a/ --dst-prefix=b/ --format= "$range")" || return 2
  printf '%s\n' "$log" | awk '
    /^diff / { hdr = 1; f = ""; next }
    /^@@/ { hdr = 0; next }
    hdr && /^\+\+\+ / {
      p = substr($0, 5)
      if (substr(p, 1, 3) == "\"b/") { f = substr(p, 4); sub(/"[ \t]*$/, "", f) }
      else if (substr(p, 1, 2) == "b/") { f = substr(p, 3); sub(/\t$/, "", f) }
      else f = ""
      next
    }
    hdr || !/^\+/ { next }
    { print (f == "" ? "(chemin inconnu)" : f) "\t" substr($0, 2) }'
}

# scan_outgoing <racine> <plage> : fichiers où un des commits de la plage AJOUTE un
# secret (même retiré ensuite : il partirait dans l'historique) ; code 1 s'il y en a,
# 2 en cas d'erreur. Dans secrets/*.env (profil), toute ligne ajoutée qui n'est ni vide,
# ni commentaire, ni référence cockpit:// compte comme un secret. Jamais la ligne trouvée.
scan_outgoing() {
  local root="$1" range="$2" added hits
  added="$(_scan_added "$root" "$range")" || {
    say_err "Contrôle des secrets impossible : git log a échoué dans $root."
    return 2
  }
  hits="$(printf '%s\n' "$added" | SCAN_RE="$_SCAN_RE" awk '
        { i = index($0, "\t"); if (!i) next; f = substr($0, 1, i - 1); line = substr($0, i + 1) }
        line ~ ENVIRON["SCAN_RE"] {print f; next}
        f ~ /^secrets\/[^\/]+\.env$/ \
          && line !~ /^[[:space:]]*$/ && line !~ /^[[:space:]]*#/ \
          && line !~ /^[A-Z][A-Z0-9_]*=cockpit:\/\/[a-z0-9-]+\/[A-Za-z0-9_]+$/ {print f}' \
    | sort -u)" || return 2
  [ -z "$hits" ] && return 0
  printf '%s\n' "$hits"
  return 1
}

# scan_secret_envs <profil> : liste les secrets/*.env qui contiennent une ligne qui
# n'est ni vide, ni commentaire, ni référence cockpit:// ; code 1 s'il y en a.
# Seul le nom du fichier est affiché, jamais la ligne.
scan_secret_envs() {
  local dir="$1" f line trimmed found=1
  for f in "$dir"/secrets/*.env; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      trimmed="${line#"${line%%[![:space:]]*}"}"
      case "$trimmed" in
        ""|"#"*) continue ;;
      esac
      [[ "$line" =~ ^[A-Z][A-Z0-9_]*=cockpit://[a-z0-9-]+/[A-Za-z0-9_]+$ ]] && continue
      printf 'secrets/%s\n' "${f##*/}"
      found=0
      break
    done < "$f"
  done
  [ "$found" -eq 1 ]
}

# neutral_regex <fichier> : ERE combinée des motifs personnels (lignes ni vides ni
# commentaires, jointes par |). Espaces de bord et fins de ligne CRLF ignorés.
# Rien et code 1 s'il n'y en a aucune.
neutral_regex() {
  local file="$1" line re=""
  [ -f "$file" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    case "$line" in
      ""|"#"*) continue ;;
    esac
    re="${re:+$re|}$line"
  done < "$file"
  [ -n "$re" ] || return 1
  printf '%s\n' "$re"
}

# _neutral_load <fichier> : place la regex dans _NEUTRAL_RE.
# Code 1 (avec avertissement) si le fichier est absent ou sans motif, 2 si un motif est invalide.
_neutral_load() {
  local file="$1" rc=0
  if ! _NEUTRAL_RE="$(neutral_regex "$file")"; then
    say_warn "Aucun motif personnel dans $file, contrôle de neutralité ignoré. Crée ce fichier (modèle : templates/profile/neutralite.txt)."
    return 1
  fi
  printf '' | grep -E -- "$_NEUTRAL_RE" >/dev/null 2>&1 || rc=$?
  if [ "$rc" -gt 1 ]; then
    say_err "motif invalide dans neutralite.txt ($file), corrige ou retire la ligne fautive."
    return 2
  fi
}

# scan_personal <racine> [fichier] : liste les fichiers suivis qui contiennent un motif
# personnel (insensible à la casse) ; code 1 s'il y en a, 2 en cas d'erreur (motif invalide).
# Jamais la ligne trouvée.
scan_personal() {
  local root="$1" file="${2:-$(profile_dir)/neutralite.txt}" hits rc=0 lrc=0
  _neutral_load "$file" || lrc=$?
  [ "$lrc" -eq 0 ] || { [ "$lrc" -eq 1 ] && return 0; return 2; }
  hits="$(git -C "$root" grep --text -liE -e "$_NEUTRAL_RE" -- . 2>/dev/null)" || rc=$?
  if [ "$rc" -gt 1 ]; then
    say_err "Contrôle de neutralité impossible : git grep a échoué dans $root."
    return 2
  fi
  [ -z "$hits" ] && return 0
  printf '%s\n' "$hits"
  return 1
}

# scan_personal_outgoing <racine> <plage> [fichier] : fichiers où un commit de la plage
# AJOUTE une ligne qui contient un motif personnel (même retirée ensuite) ; code 1 s'il y en a,
# 2 en cas d'erreur. Les motifs sont comparés en minuscules. Un chemin illisible est
# signalé sous le nom « (chemin inconnu) » : le contrôle ne réussit jamais à tort.
scan_personal_outgoing() {
  local root="$1" range="$2" file="${3:-$(profile_dir)/neutralite.txt}" added hits lrc=0
  _neutral_load "$file" || lrc=$?
  [ "$lrc" -eq 0 ] || { [ "$lrc" -eq 1 ] && return 0; return 2; }
  added="$(_scan_added "$root" "$range")" || {
    say_err "Contrôle de neutralité impossible : git log a échoué dans $root."
    return 2
  }
  hits="$(printf '%s\n' "$added" | SCAN_RE="$_NEUTRAL_RE" awk '
        BEGIN { re = tolower(ENVIRON["SCAN_RE"]) }
        { i = index($0, "\t"); if (!i) next; f = substr($0, 1, i - 1) }
        tolower(substr($0, i + 1)) ~ re { print f }' \
    | sort -u)" || {
    say_err "Contrôle de neutralité impossible : lecture de l'historique en échec."
    return 2
  }
  [ -z "$hits" ] && return 0
  printf '%s\n' "$hits"
  return 1
}
