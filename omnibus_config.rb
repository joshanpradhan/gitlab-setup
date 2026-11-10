# ---------- Address ----------
external_url ENV.fetch('EXTERNAL_URL')
gitlab_rails['gitlab_shell_ssh_port'] = ENV.fetch('GITLAB_SSH_PORT', '2222').to_i
gitlab_rails['time_zone'] = ENV.fetch('TZ', 'Asia/Tokyo')

# ---------- HTTPS via Let's Encrypt (Domain) ----------
letsencrypt['enable'] = false
letsencrypt['auto_renew'] = false
letsencrypt['auto_renew_hour'] = 3
letsencrypt['auto_renew_minute'] = 30
letsencrypt['contact_emails'] = [ENV.fetch('GITLAB_ADMIN_EMAIL')]

# ---------- Performance: 8 GB server, 5 developers ----------
puma['worker_processes'] = 2              # one web process (saves ~1 GB)
sidekiq['concurrency'] = 20               # background jobs at once
postgresql['shared_buffers'] = '1GB'    # database cache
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
gitlab_rails['gitlab_signup_enabled'] = false
gitlab_rails['gitlab_default_can_create_group'] = false
gitlab_rails['allow_local_requests_from_web_hooks_and_services'] = false

# ---------- Two-factor authentication ----------
gitlab_rails['require_two_factor_authentication'] = true
gitlab_rails['two_factor_grace_period'] = 48

# ---------- TLS hardening ----------
nginx['ssl_protocols'] = 'TLSv1.2 TLSv1.3'
nginx['ssl_ciphers'] = 'ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384'
nginx['ssl_prefer_server_ciphers'] = 'on'

# ---------- Outbound mail (company SMTP) ----------
gitlab_rails['smtp_enable']               = true
gitlab_rails['smtp_address']              = ENV.fetch('SMTP_ADDRESS')
gitlab_rails['smtp_port']                 = ENV.fetch('SMTP_PORT', '587').to_i
gitlab_rails['smtp_user_name']            = ENV.fetch('SMTP_USER')
gitlab_rails['smtp_password']             = ENV.fetch('SMTP_PASSWORD')
gitlab_rails['smtp_domain']               = ENV.fetch('SMTP_DOMAIN', 'ablenet.co.jp')
gitlab_rails['smtp_authentication']       = 'login'
gitlab_rails['smtp_enable_starttls_auto'] = true
gitlab_rails['gitlab_email_from']         = ENV.fetch('GITLAB_EMAIL_FROM', 'noreply@ablenet.co.jp')
gitlab_rails['gitlab_email_reply_to']     = ENV.fetch('GITLAB_EMAIL_REPLY_TO', 'noreply@ablenet.co.jp')

# ---------- Backups: keep 7 days on this server ----------
gitlab_rails['backup_keep_time'] = 604800

# ---------- Customize UI ----------
gitlab_rails['gitlab_email_display_name'] = 'Ablenet GitLab'
gitlab_rails['gitlab_email_from'] = 'gitlab@ablenet.co.jp'
gitlab_rails['gitlab_email_reply_to'] = 'noreply@ablenet.co.jp'
gitlab_rails['time_zone'] = 'Asia/Tokyo'
                                              