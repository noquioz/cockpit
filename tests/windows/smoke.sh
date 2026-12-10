#!/usr/bin/env bash
# Essai réel de la couche Windows, sur un vrai Windows (Git Bash) : nom de la machine, outils,
# liens et Gestionnaire d'identifiants. Lancé par la CI (job windows-latest).
# Il n'écrit que dans un dossier temporaire et sous un préfixe d'entrée propre à l'essai.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
export HOME="$TMP/home" COCKPIT_ROOT="$REPO"
export COCKPIT_CREDMAN_PREFIX="cockpit-essai-$$"
mkdir -p "$HOME"
echecs=0
ok()    { printf '✅ %s\n' "$1"; }
echec() { printf '❌ %s\n' "$1"; echecs=$((echecs + 1)); }
verifie() { local nom="$1"; shift; if "$@"; then ok "$nom"; else echec "$nom"; fi; }

# shellcheck source=../../lib/common.sh
. "$REPO/lib/common.sh"
trap 'os_secret_del essai compte >/dev/null 2>&1 || true; rm -rf "$TMP"' EXIT

verifie "système détecté : windows" test "$(os_name)" = windows
verifie "nom de la machine lu" test -n "$(os_machine)"
verifie "bash de Git trouvé" test -n "$(os_bash_path)"

printf 'abc' > "$TMP/f"
verifie "sha256" test "$(os_sha256 "$TMP/f")" = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
verifie "date lue" test "$(os_epoch '%Y-%m-%d' 2026-01-01)" -gt 0
case "$(os_mtime "$TMP/f")" in [0-9]*) ok "date de modification" ;; *) echec "date de modification" ;; esac

# Liens : un dossier et un fichier, puis retrait sans toucher à la cible.
mkdir -p "$TMP/cible/sous" && printf 'x\n' > "$TMP/cible/sous/a.md" && printf 'y\n' > "$TMP/cible.md"
verifie "lien de dossier créé" os_link "$TMP/cible" "$TMP/lien"
verifie "lien de dossier lisible" test -f "$TMP/lien/sous/a.md"
verifie "cible du lien de dossier" test "$(os_link_target "$TMP/lien")" = "$TMP/cible"
verifie "lien de fichier créé" os_link "$TMP/cible.md" "$TMP/lien.md"
verifie "état du lien de fichier" test "$(os_link_state "$TMP/lien.md" "$TMP/cible.md")" = ok
os_link_remove "$TMP/lien"
os_link_remove "$TMP/lien.md"
verifie "liens retirés" test ! -e "$TMP/lien" -a ! -e "$TMP/lien.md"
verifie "cibles intactes" test -f "$TMP/cible/sous/a.md" -a -f "$TMP/cible.md"

# Gestionnaire d'identifiants : la valeur passe par l'entrée standard, jamais en argument.
verifie "PowerShell présent" os_secret_probe
verifie "entrée absente au départ" eval '! os_secret_has essai compte'
printf 'valeur-test-42' | os_secret_put essai compte && ok "entrée rangée" || echec "entrée rangée"
verifie "entrée présente" os_secret_has essai compte
verifie "valeur relue" test "$(os_secret_get essai compte)" = valeur-test-42
# Deux lectures dans une boucle « while read » : PowerShell ne doit pas avaler la suite.
printf 'valeur-test-43' | os_secret_put essai autre
lus="$(printf 'compte\nautre\n' | while read -r c; do os_secret_get essai "$c"; echo; done)"
verifie "deux lectures dans une boucle" test "$lus" = "$(printf 'valeur-test-42\nvaleur-test-43')"
os_secret_del essai autre
os_secret_del essai compte
verifie "entrée retirée" eval '! os_secret_has essai compte'

verifie "aide de cockpit" "$REPO/bin/cockpit" help

[ "$echecs" -eq 0 ] || { printf '%s échec(s)\n' "$echecs"; exit 1; }
printf 'Couche Windows : tout passe.\n'
