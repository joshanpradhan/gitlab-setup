#!/usr/bin/env bash
# Only ALLOWED_IPS (from .env) can reach GitLab's ports.
# Docker skips ufw, so these rules go in Docker's own DOCKER-USER chain.
set -euo pipefail
source /opt/gitlab/.env

# 1. The "guest list": a chain called GITLAB
iptables -N GITLAB 2>/dev/null || iptables -F GITLAB
# replies to connections that were already allowed
iptables -A GITLAB -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
# traffic from inside Docker (GitLab's own outgoing connections) is not filtered
iptables -A GITLAB -i docker0 -j RETURN
iptables -A GITLAB -i br-+ -j RETURN
# allowed visitors
for ip in ${ALLOWED_IPS//,/ }; do
  iptables -A GITLAB -s "$ip" -j RETURN
done
# everyone else
iptables -A GITLAB -j DROP

# 2. Send traffic for GitLab's 3 ports through the guest list
for port in 80 443 "$GITLAB_SSH_PORT"; do
  rule=(-p tcp -m conntrack --ctorigdstport "$port" -j GITLAB)
  iptables -C DOCKER-USER "${rule[@]}" 2>/dev/null || iptables -I DOCKER-USER "${rule[@]}"
done

echo "GitLab firewall: only ${ALLOWED_IPS} can reach ports 80, 443, ${GITLAB_SSH_PORT}"
