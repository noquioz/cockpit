#!/usr/bin/env bash
# Fichiers du moteur publiés dans le dépôt public : ceux suivis par git, sans les specs et
# plans de conception (docs/superpowers/) ni les notes de travail (.superpowers/).
set -euo pipefail

racine="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
git -C "$racine" ls-files | { grep -vE '^(docs/superpowers|\.superpowers)/' || true; }
