#!/usr/bin/env bash
# Daily GitLab backup: data (gitlab-backup) + system files + config/secrets (tar)
set -euo pipefail
source /opt/gitlab/.env
BACKUP_DIR="${DATA_DIR}/data/backups"

# Prevent concurrent runs if a previous backup is still in progress
exec 9>/var/lock/gitlab-backup.lock
flock -n 9 || { echo "$(date '+%F %T') backup already running, skipping"; exit 1; }
SYSTEM_DIR=/opt/gitlab/system

# System files that live outside /opt/gitlab and /srv/gitlab
SYSTEM_FILES=(
  /etc/cron.d/gitlab-backup-cron
  /etc/cron.d/gitlab-healthcheck-cron
  /etc/systemd/system/gitlab-firewall.service
  /etc/sysctl.d/99-gitlab.conf
  /etc/ssh/sshd_config.d/01-hardening.conf
)

# 1. GitLab data. Old copies are deleted automatically after 7 days (backup_keep_time).
docker exec gitlab gitlab-backup create CRON=1

# 2. Copy system files into /opt/gitlab/system, mirroring their /etc paths
mkdir -p "$SYSTEM_DIR"
rm -rf "$SYSTEM_DIR/etc"
for f in "${SYSTEM_FILES[@]}"; do
  if [ -f "$f" ]; then
    cp --parents "$f" "$SYSTEM_DIR/"
  else
    echo "$(date '+%F %T') note: $f not found, skipped"
  fi
done
ufw status verbose > "$SYSTEM_DIR/ufw-rules.txt"

# 3. Config + secrets + compose files + system copies
tar -czf "$BACKUP_DIR/config-$(date +%F_%H%M).tgz" -C /srv/gitlab config -C /opt gitlab
chmod 600 "$BACKUP_DIR"/config-*.tgz

# 4. Keep config archives for 7 days too
find "$BACKUP_DIR" -name 'config-*.tgz' -mtime +7 -delete

# 5. Sync to remote server (runs only if BACKUP_REMOTE_HOST is set in .env)
if [ -n "${BACKUP_REMOTE_HOST:-}" ]; then
  rsync -az --delete \
    -e "ssh -o StrictHostKeyChecking=accept-new -i ${BACKUP_SSH_KEY:-/root/.ssh/id_rsa}" \
    "$BACKUP_DIR/" \
    "${BACKUP_REMOTE_USER:-backup}@${BACKUP_REMOTE_HOST}:${BACKUP_REMOTE_PATH:-/backup/gitlab}/"
  echo "$(date '+%F %T') remote sync OK → ${BACKUP_REMOTE_HOST}"
fi

echo "$(date '+%F %T') backup OK"