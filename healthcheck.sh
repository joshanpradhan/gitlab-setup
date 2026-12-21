#!/usr/bin/env bash
# Checks GitLab native liveness and system health every 15 min
set -euo pipefail
source /opt/gitlab/.env
: "${GITLAB_LIVENESS_URL:?GITLAB_LIVENESS_URL is not set in /opt/gitlab/.env}"
problems=""

# 1. GitLab container healthy status flag
status=$(docker inspect --format '{{.State.Health.Status}}' gitlab 2>/dev/null || echo missing)
[ "$status" = "healthy" ] || problems+="GitLab container: $status\n"

# 2. Check if container was OOM-killed
[ "$(docker inspect --format '{{.State.OOMKilled}}' gitlab 2>/dev/null)" = "false" ] || problems+="GitLab was OOM-killed\n"

# 3. Disk space over 80% check
disk=$(df --output=pcent / | tail -1 | tr -dc '0-9')
[ "$disk" -lt 80 ] || problems+="Root disk ${disk}% full\n"
data_disk=$(df --output=pcent "${DATA_DIR:-/srv/gitlab}" | tail -1 | tr -dc '0-9')
[ "$data_disk" -lt 80 ] || problems+="Data disk ${data_disk}% full (${DATA_DIR:-/srv/gitlab})\n"

# 4. Available memory under 300 MB check
mem=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
[ "$mem" -gt 300 ] || problems+="Only ${mem} MB memory available\n"

# 5. Native GitLab liveness endpoint check
if ! curl -fsS --max-time 10 "${GITLAB_LIVENESS_URL}" > /dev/null; then
    problems+="GitLab internal liveness endpoint failed (HTTP check unsuccessful)\n"
fi

# 6. Backup from the last 26 hours exists
backup_dir="${DATA_DIR:-/srv/gitlab}/data/backups"
if [ -d "$backup_dir" ]; then
    find "$backup_dir" -name '*_gitlab_backup.tar*' -mmin -1560 | grep -q . || problems+="No backup in last 26h\n"
else
    problems+="Backup directory $backup_dir does not exist\n"
fi

# Reporting: alert Teams only when problems appear or change, and once on recovery
STATE=/var/lib/gitlab-healthcheck.last
last=$(cat "$STATE" 2>/dev/null || true)
if [ -n "$problems" ]; then
    printf '%b' "$problems" >&2
    if [ "$problems" != "$last" ]; then
        printf '%s' "$problems" > "$STATE"
        /opt/gitlab/notify-teams.sh "GitLab problem on $(hostname): $(printf '%b' "$problems" | tr '\n' ' ')" || true
    fi
    exit 1
elif [ -n "$last" ]; then
    rm -f "$STATE"
    /opt/gitlab/notify-teams.sh "✅ GitLab healthy again on $(hostname)" || true
fi
