#!/bin/bash
# Usage: notify-teams.sh "message"
source <(grep '^TEAMS_WEBHOOK_URL=' /opt/gitlab/.env)
[ -n "${TEAMS_WEBHOOK_URL:-}" ] || exit 0
MSG="$1"
curl -fsS -m 20 -H 'Content-Type: application/json' "$TEAMS_WEBHOOK_URL" -d @- <<EOF
{"type":"message","attachments":[{"contentType":"application/vnd.microsoft.card.adaptive","content":{"\$schema":"http://adaptivecards.io/schemas/adaptive-card.json","type":"AdaptiveCard","version":"1.4","body":[{"type":"TextBlock","text":"⚠️ $MSG","wrap":true,"weight":"Bolder","color":"Attention"}]}}]}
EOF
