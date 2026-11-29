#!/usr/bin/env bash
# Script: docker-watchdog.sh
# Created: 2026-11-29
# Description: IntelliSense IoT / AVReporter Docker container-level watchdog.
# Monitors the status of configured Docker containers.
# Starts stopped containers and restarts containers marked unhealthy.
# Uses a shared lock with xserveriot-watchdog.sh to prevent concurrent execution.
# Logs activities to /var/log/docker-watchdog.log.
# It never removes containers or volumes.

set -u

DOCKER="/usr/bin/docker"
LOG_FILE="/var/log/docker-watchdog.log"
LOCK_FILE="/run/lock/docker-watchdog.lock"

CONTAINERS=(
  "xserveriotdocker-prod"
  "xserveriotdocker-update"
  "xserveriotdocker-update-watchtower"
  "avreporter-sql"
  "avreporter-watchover"
)

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
}

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exit 0
fi

if ! "$DOCKER" info >/dev/null 2>&1; then
  log "ERROR: Docker daemon is not available; no containers were changed."
  exit 1
fi

for container in "${CONTAINERS[@]}"; do
  if ! "$DOCKER" container inspect "$container" >/dev/null 2>&1; then
    log "WARNING: Container '$container' was not found; skipping."
    continue
  fi

  state=$("$DOCKER" inspect --format '{{.State.Status}}' "$container" 2>/dev/null || echo "unknown")

  if [[ "$state" != "running" ]]; then
    log "Container '$container' is '$state'; attempting to start it."
    if "$DOCKER" start "$container" >/dev/null 2>&1; then
      log "SUCCESS: Container '$container' start command completed."
    else
      log "ERROR: Could not start container '$container'."
    fi
    continue
  fi

  health=$("$DOCKER" inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' "$container" 2>/dev/null || echo "unknown")

  if [[ "$health" == "unhealthy" ]]; then
    log "Container '$container' is running but unhealthy; attempting restart."
    if "$DOCKER" restart "$container" >/dev/null 2>&1; then
      log "SUCCESS: Container '$container' restart command completed."
    else
      log "ERROR: Could not restart container '$container'."
    fi
  elif [[ "$health" == "no-healthcheck" ]]; then
    log "INFO: Container '$container' is running; no Docker healthcheck is configured."
  elif [[ "$health" == "healthy" ]]; then
    log "OK: Container '$container' is running and healthy."
  else
    log "INFO: Container '$container' is running; health status is '$health'."
  fi
done

exit 0
