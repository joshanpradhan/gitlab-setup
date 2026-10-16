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

echo "GitLab firewall (IPv4): only ${ALLOWED_IPS} can reach ports 80, 443, ${GITLAB_SSH_PORT}"

# IPv6: block all traffic to GitLab ports (company IPs are IPv4 only)
ip6tables -N GITLAB6 2>/dev/null || ip6tables -F GITLAB6
ip6tables -A GITLAB6 -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
ip6tables -A GITLAB6 -i docker0 -j RETURN
ip6tables -A GITLAB6 -i br-+ -j RETURN
ip6tables -A GITLAB6 -j DROP

for port in 80 443 "$GITLAB_SSH_PORT"; do
  rule=(-p tcp -m conntrack --ctorigdstport "$port" -j GITLAB6)
  ip6tables -C DOCKER-USER "${rule[@]}" 2>/dev/null || ip6tables -I DOCKER-USER "${rule[@]}"
done

echo "GitLab firewall (IPv6): all traffic to ports 80, 443, ${GITLAB_SSH_PORT} blocked"
