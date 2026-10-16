#!/usr/bin/env bash
# Checks GitLab's health every 15 min; reports to Healthchecks.io
set -euo pipefail
source /opt/gitlab/.env
: "${PING_URL:?PING_URL is not set in /opt/gitlab/.env}"
problems=""

# 1. GitLab container healthy?
status=$(docker inspect --format '{{.State.Health.Status}}' gitlab 2>/dev/null || echo missing)
[ "$status" = "healthy" ] || problems+="GitLab container: $status\n"

# 2. Killed for lack of memory?
[ "$(docker inspect --format '{{.State.OOMKilled}}' gitlab 2>/dev/null)" = "false" ] || problems+="GitLab was OOM-killed\n"

# 3. Disk over 80%? (check both OS root and GitLab data partition)
disk=$(df --output=pcent / | tail -1 | tr -dc '0-9')
[ "$disk" -lt 80 ] || problems+="Root disk ${disk}% full\n"
data_disk=$(df --output=pcent "${DATA_DIR:-/srv/gitlab}" | tail -1 | tr -dc '0-9')
[ "$data_disk" -lt 80 ] || problems+="Data disk ${data_disk}% full (${DATA_DIR:-/srv/gitlab})\n"

# 4. Free memory under 300 MB?
mem=$(awk '/MemAvailable/ {print int($2/1024)}' /proc/meminfo)
[ "$mem" -gt 300 ] || problems+="Only ${mem} MB memory available\n"

# 5. Firewall DROP rule present? (chain name alone doesn't prove restriction is active)
iptables -L GITLAB -n 2>/dev/null | grep -q DROP || problems+="GitLab firewall DROP rule MISSING\n"

# 6. Backup from the last 26 hours exists?
find /srv/gitlab/data/backups -name '*_gitlab_backup.tar' -mmin -1560 | grep -q . || problems+="No backup in last 26h\n"

if [ -z "$problems" ]; then
  curl -fsS -m 10 --retry 3 "${PING_URL}" > /dev/null
else
  printf '%b' "$problems" | curl -fsS -m 10 --retry 3 --data-binary @- "${PING_URL}/fail" > /dev/null
fi
