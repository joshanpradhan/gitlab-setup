# ---------- Address ----------
external_url ENV.fetch('EXTERNAL_URL')
gitlab_rails['gitlab_shell_ssh_port'] = ENV.fetch('GITLAB_SSH_PORT', '2222').to_i
gitlab_rails['time_zone'] = ENV.fetch('TZ', 'Asia/Tokyo')

# ---------- HTTPS via Let's Encrypt (DuckDNS domain) ----------
letsencrypt['enable'] = true
letsencrypt['auto_renew'] = true
letsencrypt['auto_renew_hour'] = 3
letsencrypt['auto_renew_minute'] = 30
letsencrypt['contact_emails'] = ['pradhan@ablenet.co.jp']

# ---------- Performance: 4 GB server, 5 developers ----------
puma['worker_processes'] = 0              # one web process (saves ~1 GB)
sidekiq['concurrency'] = 10               # background jobs at once
postgresql['shared_buffers'] = '256MB'    # database cache
prometheus_monitoring['enable'] = false   # built-in monitoring (heavy, unused)
gitlab_kas['enable'] = false              # Kubernetes agent (unused)
registry['enable'] = false                # Docker image registry (unused for now)
gitlab_rails['env'] = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000' }
gitaly['env']       = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000' }

# ---------- Security ----------
gitlab_rails['rack_attack_git_basic_auth'] = {
  'enabled' => true, 'ip_whitelist' => ['127.0.0.1'],
  'maxretry' => 10, 'findtime' => 60, 'bantime' => 600
}
gitlab_rails['usage_ping_enabled'] = false

# ---------- Backups: keep 7 days on this server ----------
gitlab_rails['backup_keep_time'] = 604800
