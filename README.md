# GitLab Self-Hosted — Architecture & Operations Guide

## Overview

A single-server GitLab Community Edition instance running inside Docker on a Linux VPS.
Sized for **4 GB RAM / 5 developers**. HTTPS enabled via Let's Encrypt on DuckDNS domain.

---

## Server & Network

| Item | Value |
|---|---|
| GitLab web URL | `https://gitlab-ablenet.duckdns.org` |
| GitLab SSH (git clone) | port `2222` |
| Server SSH (admin) | port `22` |
| Timezone | Asia/Tokyo |

---

## Architecture Diagram

```
Internet
    │
    ▼
[ UFW firewall ]  ← allows port 22 only from office IPs
    │
[ Linux host ]
    │
    ├─ systemd: gitlab-firewall.service
    │       └─ runs firewall.sh on boot
    │               └─ inserts iptables rules into DOCKER-USER chain
    │                       └─ restricts ports 80 / 443 / 2222 to ALLOWED_IPS
    │
    └─ Docker Engine
            └─ container: gitlab  (gitlab/gitlab-ce:19.4.2-ce.0)
                    ├─ port 80   → HTTP web UI
                    ├─ port 443  → HTTPS (Let's Encrypt)
                    ├─ port 2222 → Git over SSH
                    └─ volumes
                            ├─ /srv/gitlab/config  → GitLab config & secrets
                            ├─ /srv/gitlab/logs    → GitLab logs
                            └─ /srv/gitlab/data    → repositories & uploads
```

---

## Files & What Each Does

```
gitlab-setup/
├── .env                    # Runtime secrets & settings (NOT committed — see .env.example)
├── .env.example            # Template — copy to .env and fill in values
├── docker-compose.yml      # Defines the GitLab container (image, ports, volumes, memory cap)
├── omnibus_config.rb       # GitLab internals: perf tuning, security, backups
├── firewall.sh             # Applies iptables rules to restrict GitLab ports
├── backup.sh               # Daily backup: GitLab data + config archive
├── healthcheck.sh          # 15-min health probe → reports to Healthchecks.io
└── system/                 # Snapshot of host OS config files (copied by backup.sh)
    ├── 99-gitlab.conf                    → /etc/sysctl.d/ (kernel + network hardening)
    ├── gitlab-firewall.service           → /etc/systemd/system/
    ├── ufw-rules.txt                     → UFW status snapshot (runtime, gitignored)
    └── etc/
        ├── cron.d/
        │   ├── gitlab-backup-cron        → runs backup.sh at 02:00 daily
        │   └── gitlab-healthcheck-cron   → runs healthcheck.sh every 15 min
        ├── logrotate.d/
        │   └── gitlab-scripts            → rotates cron log files (14-day retention)
        └── ssh/sshd_config.d/
            └── 01-hardening.conf         → SSH hardening (key-only, no root, AllowUsers)
```

---

## Container Configuration (`docker-compose.yml` + `omnibus_config.rb`)

- Image is **pinned** to `19.4.2-ce.0`. Upgrade intentionally by changing `GITLAB_VERSION` in `.env`.
- Memory is **hard-capped** at `3500M` (leave ~500 MB headroom for the OS).
- Omnibus performance tuning for a 4 GB server:
  - `puma workers = 0` — single web process (saves ~1 GB vs default)
  - `sidekiq concurrency = 10` — background job workers
  - `postgresql shared_buffers = 256 MB`
  - Prometheus monitoring, Kubernetes agent, and Docker registry all **disabled** (unused, save RAM)
- Backups retained on disk for **7 days** (`backup_keep_time = 604800`).
- Rack Attack brute-force protection enabled (5 failed logins → 1 hour ban).

---

## Firewall (Two Layers)

### Layer 1 — UFW (host SSH access)
Managed manually with `ufw`. Only two IPs may SSH into the server on port 22:
- `203.181.13.149` — office network
- `58.191.153.6` — secondary access

### Layer 2 — iptables `DOCKER-USER` chain (GitLab ports)
UFW does **not** control Docker-exposed ports by default (Docker bypasses UFW).
`firewall.sh` creates a custom `GITLAB` iptables chain and injects it into `DOCKER-USER`:

```
Incoming TCP → port 80 / 443 / 2222
        │
        ▼
    GITLAB chain
        ├── ESTABLISHED/RELATED → RETURN (allow replies)
        ├── from docker0 / br-* → RETURN (internal Docker traffic)
        ├── from ALLOWED_IPS    → RETURN (permitted visitors)
        └── everything else     → DROP
```

`ALLOWED_IPS` is set in `.env`. Set to office IP CIDR (e.g. `203.181.13.149/32`) for production.

> **Note on UFW + Docker:** UFW rules for ports 80/443 have **no effect** on Docker-exposed ports — Docker writes DNAT rules that bypass UFW entirely. Access control for GitLab ports is enforced exclusively by the `DOCKER-USER` / `GITLAB` iptables chain above, not by UFW.

`firewall.sh` is run automatically on boot by the systemd unit `gitlab-firewall.service`
(which is tied to `docker.service` so it fires after Docker starts).

---

## Backup (`backup.sh` — runs daily at 02:00)

Two things are backed up every night:

1. **GitLab data** (`gitlab-backup create`) — all repos, issues, MRs, users, CI pipelines.
   Stored in `/srv/gitlab/data/backups/`. Auto-deleted after 7 days.

2. **Config + secrets archive** (`config-YYYY-MM-DD_HHMM.tgz`) — `/srv/gitlab/config` (contains
   `gitlab.rb`, `gitlab-secrets.json`) plus the `/opt/gitlab` folder (scripts, system snapshots).
   Stored in the same backups directory. Permissions set to `600`. Auto-deleted after 7 days.

> **Important:** the secrets file (`gitlab-secrets.json`) is required to restore encrypted data
> (CI variables, 2FA keys, etc.). Keep at least one copy of the config archive off-server.

---

## Health Monitoring (`healthcheck.sh` — runs every 15 min)

Checks six conditions and reports to **Healthchecks.io** (`GITLAB_LIVENESS_URL` in `.env`):

| Check | Failure condition |
|---|---|
| Container health | Docker health status is not `healthy` |
| OOM kill | Container was killed by the kernel for lack of memory |
| Disk usage | Root filesystem > 80% full |
| Free memory | Available RAM < 300 MB |
| Firewall | `GITLAB` chain missing from `DOCKER-USER` (GitLab would be open) |
| Recent backup | No `*_gitlab_backup.tar` file newer than 26 hours |

- On success → pings `GITLAB_LIVENESS_URL` (Healthchecks.io marks service as alive).
- On failure → POSTs the problem description to `GITLAB_LIVENESS_URL/fail` (triggers an alert).

---

## CI/CD Setup (Phase 2)

Automates code flow: `developer push → CI tests → auto-deploy to dev/staging → manual deploy to production`.

### Architecture

Two GitLab Runners are used:

| Runner tag | Where it runs | Purpose |
|---|---|---|
| `ci` | GitLab VPS | Lint and test jobs |
| `deploy` | App Server (ablenet.co.jp) | Deploy jobs — runs git + docker commands directly |

Both use **shell executor** — no Docker-in-Docker, no extra SSH hop from the Runner.

### Step 1 — Register a CI Runner on the GitLab VPS

```bash
# On the GitLab VPS:
curl -fsSL https://packages.gitlab.com/install/repositories/runner/gitlab-runner/script.deb.sh | sudo bash
sudo apt-get install -y gitlab-runner

# Get the token: GitLab → Project → Settings → CI/CD → Runners → New project runner
# Set tag: ci
sudo gitlab-runner register \
  --non-interactive \
  --url "https://gitlab-ablenet.duckdns.org" \
  --token "<PASTE_TOKEN_HERE>" \
  --executor shell \
  --description "gitlab-vps-ci" \
  --tag-list ci \
  --run-untagged false
```

### Step 2 — Set up the Deploy Runner on the App Server

```bash
# Copy runner-setup.sh to the App Server, then:
sudo bash runner-setup.sh
```

The script installs GitLab Runner, creates the `deploy` Linux user, generates an SSH key for git clone, creates app directories, and prints the exact `gitlab-runner register` command to run with your token.

After running the script, follow the printed steps:
1. Add the deploy public key to GitLab → Project → Settings → Repository → Deploy keys
2. Pre-clone the app repo into `/opt/myapp`, `/opt/myapp-staging`, `/opt/myapp-dev`
3. Register the Runner using the printed command
4. Edit `/etc/gitlab-runner/config.toml` and set `user = "deploy"` in the `[[runners]]` block
5. `sudo systemctl restart gitlab-runner`

### Step 3 — Add CI/CD Variables

GitLab → Project → Settings → CI/CD → Variables (set Protected + Masked where shown):

| Variable | Example value | Protected |
|---|---|---|
| `DEPLOY_APP_DIR` | `/opt/myapp` | Yes |
| `STAGING_APP_DIR` | `/opt/myapp-staging` | Yes |
| `DEV_APP_DIR` | `/opt/myapp-dev` | No |

### Step 4 — Set Branch Protection Rules

GitLab → Project → Settings → Repository → Protected branches:

| Branch | Allowed to push | Allowed to merge |
|---|---|---|
| `main` | No one (MR only) | Maintainers |
| `staging` | No one (MR only) | Developers+ |

### Step 5 — Add `.gitlab-ci.yml` to the Application Repo

```bash
# In your application repository root:
cp /opt/gitlab/gitlab-ci-template.yml .gitlab-ci.yml
```

Adjust the lint/test `script:` lines to match your stack (Node, Python, PHP, etc.).
Commit and push to `develop` to trigger the first pipeline.

### Branch → Environment Mapping

| Branch | CI runs | Deploys to | Gate |
|---|---|---|---|
| `feature/*` | lint + test | — | automatic |
| `develop` | lint + test | DEV (`$DEV_APP_DIR`) | automatic |
| `staging` | lint + test | STAGING (`$STAGING_APP_DIR`) | automatic |
| `main` | lint + test | PRODUCTION (`$DEPLOY_APP_DIR`) | **manual click** |
| `hotfix/*` | lint + test | — | MR → main → manual |

### Emergency Hotfix Procedure

```bash
# 1. Branch from main (NOT develop)
git checkout -b hotfix/fix-name main

# 2. Apply the fix, commit, push
git push origin hotfix/fix-name

# 3. Open MR → main in GitLab (quick review, skip staging)
# 4. After merge → pipeline runs → click ▶ deploy:prod in GitLab UI
# 5. Verify the fix on production

# 6. CRITICAL: merge hotfix back to develop within 24 hours
git checkout develop
git merge hotfix/fix-name
git push origin develop
# or open a second MR: hotfix/fix-name → develop
```

> **Warning:** Skipping step 6 causes `main` and `develop` to permanently diverge.

---

## Day-to-Day Operations

### Start / stop GitLab
```bash
cd /opt/gitlab
docker compose up -d      # start
docker compose down       # stop (data is safe in /srv/gitlab)
```

### Check logs
```bash
docker compose logs -f --tail=100
```

### Run a manual backup
```bash
/opt/gitlab/backup.sh
```

### Restore from backup

> **Before you start:** you need both the GitLab data backup (`*_gitlab_backup.tar`) AND the config archive (`config-*.tgz`). The config archive contains `gitlab-secrets.json` which is required to decrypt CI variables and 2FA keys — without it the data backup alone is not enough.

```bash
# 1. Bring up a clean GitLab container (same version as the backup)
docker compose up -d
docker exec -it gitlab gitlab-ctl stop puma
docker exec -it gitlab gitlab-ctl stop sidekiq

# 2. Copy the data backup into the container's backup directory
cp /path/to/TIMESTAMP_gitlab_backup.tar /srv/gitlab/data/backups/
chmod 600 /srv/gitlab/data/backups/TIMESTAMP_gitlab_backup.tar

# 3. Restore the config archive (contains secrets)
# The archive stores paths as relative (config/... and gitlab/...) so extract each separately:
tar -xzf /path/to/config-YYYY-MM-DD_HHMM.tgz -C /srv/gitlab config
tar -xzf /path/to/config-YYYY-MM-DD_HHMM.tgz -C /opt gitlab

# 4. Run the restore (replace TIMESTAMP with the actual backup filename prefix)
docker exec -it gitlab gitlab-backup restore BACKUP=TIMESTAMP

# 5. Reconfigure and restart
docker exec -it gitlab gitlab-ctl reconfigure
docker exec -it gitlab gitlab-ctl restart

# 6. Verify
docker exec -it gitlab gitlab-rake gitlab:check
```

### Re-apply firewall rules (e.g. after reboot without systemd)
```bash
/opt/gitlab/firewall.sh
```

### Upgrade GitLab

> **Warning:** GitLab cannot skip major versions. You must upgrade sequentially:
> 15.x → 16.x → 17.x → 18.x → 19.x. Check the required path at:
> https://gitlab-com.gitlab.io/support/toolbox/upgrade-path/

1. Check the upgrade path tool above for your current → target version.
2. Run a manual backup first: `/opt/gitlab/backup.sh`
3. Edit `GITLAB_VERSION` in `.env` to the **next** version in the path.
4. `docker compose pull && docker compose down && docker compose up -d`
5. Watch logs: `docker logs -f gitlab`
6. Verify: `docker exec -it gitlab gitlab-rake gitlab:check`
7. Repeat steps 3–6 for each version step until you reach the target.

---

## Environment Variables (`.env`)

Copy `.env.example` → `.env` and fill in:

| Variable | Purpose |
|---|---|
| `GITLAB_VERSION` | Pinned image tag |
| `EXTERNAL_URL` | URL GitLab uses for links in emails, clone URLs |
| `BIND_IP` | Host IP Docker binds ports to |
| `GITLAB_SSH_PORT` | External SSH port for `git clone` (default `2222`) |
| `ALLOWED_IPS` | Comma-separated CIDRs allowed to reach GitLab ports |
| `GITLAB_LIVENESS_URL` | Healthchecks.io ping URL (keep private) |
| `DATA_DIR` | Host path for persistent GitLab data |
| `TZ` | Container timezone |
| `GITLAB_MEMORY_LIMIT` | Docker memory cap for the container |
| `GITLAB_CPU_LIMIT` | Docker CPU limit (e.g. `2.0` for 2 cores) |
| `GITLAB_ROOT_PASSWORD` | Initial root password — set before first launch or GitLab generates one with a 24h expiry window |
| `GITLAB_ADMIN_EMAIL` | Admin email for Let's Encrypt expiry notices |
| `SMTP_ADDRESS` | SMTP server hostname |
| `SMTP_PORT` | SMTP port (587 for STARTTLS, 465 for SSL) |
| `SMTP_USER` | SMTP login username |
| `SMTP_PASSWORD` | SMTP login password (keep private) |
| `SMTP_DOMAIN` | Mail domain for HELO/EHLO (e.g. `ablenet.co.jp`) |
| `GITLAB_EMAIL_FROM` | From address on all GitLab emails |
| `GITLAB_EMAIL_REPLY_TO` | Reply-to address on all GitLab emails |
| `BACKUP_REMOTE_HOST` | Remote server hostname for rsync backup (leave blank to skip) |
| `BACKUP_REMOTE_USER` | SSH user on the remote backup server |
| `BACKUP_REMOTE_PATH` | Path on the remote backup server |
| `BACKUP_SSH_KEY` | Path to SSH private key for backup rsync |

---

## Planned / Future Steps

- [x] Add a domain name and enable Let's Encrypt (`letsencrypt['enable'] = true`)
- [x] Ship backup archives to off-server storage (rsync to remote server)
- [x] CI/CD pipeline template + Runner setup script (`gitlab-ci-template.yml`, `runner-setup.sh`)
- [ ] Install and register GitLab Runners (CI on VPS, deploy on App Server) — see CI/CD Setup section
- [ ] Move server to private VPS IP, set `BIND_IP=0.0.0.0`, tighten `ALLOWED_IPS`
- [ ] Switch from DuckDNS to company domain with company-issued SSL cert
- [ ] Enable Docker Registry if needed (`registry['enable'] = true`)

---

## Initial Server Setup

Run these once on a fresh VPS before starting GitLab.

### Swap (recommended for 4 GB servers)
GitLab can spike past 4 GB RAM during CI runs. Without swap the OOM killer fires.
```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

### Sysctl hardening
```bash
sudo cp /opt/gitlab/system/99-gitlab.conf /etc/sysctl.d/
sudo sysctl -p /etc/sysctl.d/99-gitlab.conf
```

### Log rotation for cron scripts
```bash
sudo cp /opt/gitlab/system/etc/logrotate.d/gitlab-scripts /etc/logrotate.d/
```

---

## SSH Hardening

Deploy `system/etc/ssh/sshd_config.d/01-hardening.conf` to `/etc/ssh/sshd_config.d/` on the server:

```bash
sudo cp /opt/gitlab/system/etc/ssh/sshd_config.d/01-hardening.conf /etc/ssh/sshd_config.d/
sudo sshd -t          # test config before reloading
sudo systemctl reload sshd
```

> **Important:** Ensure your SSH public key is in `~/.ssh/authorized_keys` before deploying.
> Setting `PasswordAuthentication no` without a key will lock you out.
