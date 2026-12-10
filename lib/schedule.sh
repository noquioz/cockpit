# Synchronisation horaire : cockpit pull toutes les heures (launchd sous macOS, Planificateur de
# tâches sous Windows, voir os_schedule_* dans lib/os/).
# shellcheck shell=bash

# install_schedule : installe ou réinstalle la tâche, sauf si COCKPIT_SKIP_SCHEDULE (ou
# l'ancien COCKPIT_SKIP_LAUNCHD) est défini, pour un essai isolé.
# schedule_skipped : nom de la variable qui suspend la tâche horaire, code 1 si aucune.
schedule_skipped() {
  if [ -n "${COCKPIT_SKIP_SCHEDULE:-}" ]; then echo COCKPIT_SKIP_SCHEDULE
  elif [ -n "${COCKPIT_SKIP_LAUNCHD:-}" ]; then echo COCKPIT_SKIP_LAUNCHD
  else return 1
  fi
}

install_schedule() {
  local var
  if var="$(schedule_skipped)"; then
    say_warn "Synchronisation horaire non installée ($var)."
    return 0
  fi
  os_schedule_install
}
