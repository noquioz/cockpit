# Coffre local de cette machine : jetons machine des fournisseurs et secrets du fournisseur
# « keychain ». Trousseau sous macOS, Gestionnaire d'identifiants sous Windows (os_secret_*).
# shellcheck shell=bash

# keychain_put <service> <compte> : range la valeur lue sur l'entrée standard.
keychain_put() { os_secret_put "$@"; }

# keychain_get <service> <compte> : affiche la valeur. Code 3 si absente, 36 si verrouillé.
keychain_get() { os_secret_get "$@"; }

# keychain_has <service> <compte> : l'entrée existe-t-elle ? (sans lire la valeur)
keychain_has() { os_secret_has "$@"; }

# keychain_del <service> <compte> : retire l'entrée.
keychain_del() { os_secret_del "$@"; }
