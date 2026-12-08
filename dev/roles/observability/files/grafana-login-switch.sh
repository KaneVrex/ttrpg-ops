#!/bin/sh
# Grafana's own login (login form and password) switched on while Grafana's tunnel is down, and off again once it is
# back (decided: the fallback over SSH forwarding; the tunnel's state comes from the observability stack's own tunnel
# check). While the tunnel is down, Grafana is reachable only on 127.0.0.1, so only over SSH.
# Run by grafana-login-switch.timer; one run decides and acts once.
set -eu

# where the tunnel check is read: Mimir, or Prometheus (http://127.0.0.1:9090) while the metrics are switched to it
METRICS_URL="${METRICS_URL:-http://127.0.0.1:9009/prometheus}"
COMPOSE_DIR="${COMPOSE_DIR:?set by grafana-login-switch.service}"
ENV_FILE="$COMPOSE_DIR/grafana-login.env"

# up: the tunnel has edge connections now and for the last 5 minutes: no failed scrape, at least 9 of the 10
# scrapes (one may still be on its way to the store). Anything else is down, the store not answering too.
T='cloudflared_tunnel_ha_connections{job="cloudflared-grafana"}'
U='up{job="cloudflared-grafana"}'
QUERY="($T > 0) and on(job, instance) (min_over_time($T[5m]) > 0) and on(job, instance) (count_over_time($T[5m]) >= 9) and on(job, instance) (min_over_time($U[5m]) == 1)"

result=$(curl -s -m 10 -G "$METRICS_URL/api/v1/query" --data-urlencode "query=$QUERY" \
  | jq -r '.data.result | length' 2>/dev/null || true)

if [ "${result:-0}" -gt 0 ] 2>/dev/null; then
  state=up
  wanted='GF_AUTH_DISABLE_LOGIN_FORM=true
GF_AUTH_BASIC_ENABLED=false'
else
  state=down
  wanted='GF_AUTH_DISABLE_LOGIN_FORM=false
GF_AUTH_BASIC_ENABLED=true'
fi

current=$(cat "$ENV_FILE" 2>/dev/null || true)
if [ "$current" = "$wanted" ]; then
  exit 0
fi

printf '%s\n' "$wanted" > "$ENV_FILE.new"
chmod 0644 "$ENV_FILE.new"
mv "$ENV_FILE.new" "$ENV_FILE"
cd "$COMPOSE_DIR"
docker compose up -d grafana >/dev/null 2>&1
if [ "$state" = up ]; then
  echo "tunnel up: Grafana's own login switched off (only Access's login remains)"
else
  echo "tunnel down: Grafana's own login switched on (reachable only over SSH forwarding to 127.0.0.1:3000)"
fi
