#!/usr/bin/env bash
# Script: xserveriot-watchdog.sh
# Created: 2026-11-29
# Xserver.IoT.Docker application-level watchdog (CORE, COM, DATA).

set -uo pipefail
umask 077

# Ensure a consistent working directory for xserveriotctl
cd /root || exit 1

CTL=/usr/local/bin/xserveriotctl
DOCKER=/usr/bin/docker
CONTAINER=xserveriotdocker-prod
STATE=/run/xserveriot-watchdog
LOG=/var/log/xserveriot-watchdog.log
GRACE=180
SERVICES=(core com data)

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
mkdir -p "$STATE" || exit 1
exec 9>"/run/lock/docker-watchdog.lock" || exit 1
flock -n 9 || exit 0

for cmd in "$CTL" "$DOCKER" jq timeout; do
    command -v "$cmd" >/dev/null 2>&1 || { log "ERROR: Missing command: $cmd"; exit 1; }
done

now=$(date +%s)
if [[ -f "$STATE/grace" ]]; then
    read -r until < "$STATE/grace"
    if [[ "$until" =~ ^[0-9]+$ ]] && (( now < until )); then exit 0; fi
fi

info=$(timeout -k 2s 10s "$DOCKER" inspect --format '{{.State.Running}} {{.State.StartedAt}}' "$CONTAINER" 2>/dev/null) || { log 'ERROR: Docker or container unavailable.'; exit 1; }
read -r running started <<< "$info"

restart_container() {
    log "ERROR: $1; restarting $CONTAINER."
    printf '%s\n' "$(( $(date +%s) + GRACE ))" > "$STATE/grace"
    rm -f "$STATE/"*.counter
    if timeout -k 5s 60s "$DOCKER" restart "$CONTAINER" >> "$LOG" 2>&1; then
        log 'SUCCESS: Container restart completed.'
        printf '%s\n' "$(( $(date +%s) + GRACE ))" > "$STATE/grace"
        exit 0
    fi
    log 'ERROR: Container restart failed.'
    exit 1
}

[[ "$running" == true ]] || restart_container 'Container is not running'
start_epoch=$(date -d "$started" +%s 2>/dev/null) || { log 'ERROR: Invalid container startup timestamp.'; exit 1; }
if [[ ! -f "$STATE/started" ]] || [[ $(cat "$STATE/started") != "$started" ]]; then
    rm -f "$STATE/"*.counter
    printf '%s\n' "$started" > "$STATE/started"
fi
(( now - start_epoch >= GRACE )) || exit 0

for service in "${SERVICES[@]}"; do
    counter=$(timeout -k 2s 10s "$CTL" "$service" status 2>/dev/null | jq -ers 'if length == 1 then .[0].LifeCycleCounter | select(type == "number" and . >= 0 and floor == .) else empty end') || restart_container "$service status request failed or invalid counter"
    file="$STATE/$service.counter"
    if [[ -f "$file" ]] && [[ $(cat "$file") == "$counter" ]]; then
        restart_container "$service LifeCycleCounter unchanged ($counter)"
    fi
    printf '%s\n' "$counter" > "$file" || { log 'ERROR: Cannot save counter.'; exit 1; }
done
exit 0
