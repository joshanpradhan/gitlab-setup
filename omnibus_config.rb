# ---------- Address (IP over HTTP, no domain) ----------
external_url ENV.fetch('EXTERNAL_URL')
gitlab_rails['gitlab_shell_ssh_port'] = ENV.fetch('GITLAB_SSH_PORT', '2222').to_i
gitlab_rails['time_zone'] = ENV.fetch('TZ', 'Asia/Tokyo')

# ---------- No HTTPS / Let's Encrypt ----------
letsencrypt['enable'] = false
nginx['listen_port'] = 80
nginx['listen_https'] = false

# ---------- Email: fully disabled ----------
gitlab_rails['gitlab_email_enabled'] = false
gitlab_rails['smtp_enable'] = false
gitlab_rails['incoming_email_enabled'] = false

# ---------- Performance: 8 GB server, 5 developers ----------
puma['worker_processes'] = 2              # web processes
sidekiq['concurrency'] = 20               # background jobs at once
postgresql['shared_buffers'] = '1GB'      # database cache
prometheus_monitoring['enable'] = false   # built-in monitoring (heavy, unused)
gitlab_kas['enable'] = false              # Kubernetes agent (unused)
registry['enable'] = false                # Docker image registry (unused for now)
gitlab_rails['env'] = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000' }
gitaly['env']       = { 'MALLOC_CONF' => 'dirty_decay_ms:1000,muzzy_decay_ms:1000' }

# ---------- Security ----------
gitlab_rails['rack_attack_git_basic_auth'] = {
  'enabled' => true, 'ip_whitelist' => ['127.0.0.1'],
  'maxretry' => 5, 'findtime' => 60, 'bantime' => 3600
}
gitlab_rails['usage_ping_enabled'] = false
gitlab_rails['gravatar_enabled'] = false
gitlab_rails['gitlab_default_can_create_group'] = false
gitlab_rails['allow_local_requests_from_web_hooks_and_services'] = false

# ---------- Two-factor authentication (authenticator app, no email needed) ----------
gitlab_rails['require_two_factor_authentication'] = true
gitlab_rails['two_factor_grace_period'] = 48

# ---------- Backups: keep 7 days on this server ----------
gitlab_rails['backup_keep_time'] = 604800

# ---------- Server hooks: commit rules for all projects ----------
gitaly['configuration'] = {
  hooks: {
    custom_hooks_dir: '/var/opt/gitlab/gitaly/custom_hooks'
  }
}