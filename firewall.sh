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

# 2. Port 80: open to all (Let's Encrypt ACME challenge + HTTP→HTTPS redirect)
rule80=(-p tcp -m conntrack --ctorigdstport 80 -j RETURN)
iptables -C DOCKER-USER "${rule80[@]}" 2>/dev/null || iptables -I DOCKER-USER "${rule80[@]}"

# 3. Ports 443 and SSH: send through the GITLAB allowlist
for port in 443 "$GITLAB_SSH_PORT"; do
  rule=(-p tcp -m conntrack --ctorigdstport "$port" -j GITLAB)
  iptables -C DOCKER-USER "${rule[@]}" 2>/dev/null || iptables -I DOCKER-USER "${rule[@]}"
done

echo "GitLab firewall (IPv4): port 80 open, ports 443/${GITLAB_SSH_PORT} restricted to ${ALLOWED_IPS}"

# IPv6: block all traffic to GitLab ports (company IPs are IPv4-only)
ip6tables -N GITLAB6 2>/dev/null || ip6tables -F GITLAB6
ip6tables -A GITLAB6 -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
ip6tables -A GITLAB6 -i br-+ -j RETURN
ip6tables -A GITLAB6 -j DROP

for port in 80 443 "$GITLAB_SSH_PORT"; do
  rule=(-p tcp -m conntrack --ctorigdstport "$port" -j GITLAB6)
  ip6tables -C DOCKER-USER "${rule[@]}" 2>/dev/null || ip6tables -I DOCKER-USER "${rule[@]}"
done

echo "GitLab firewall (IPv6): all ports blocked"
