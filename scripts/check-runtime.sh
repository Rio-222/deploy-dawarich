#!/bin/sh
set -eu

fail=0

ok() {
  printf '[OK] %s\n' "$*"
}

ng() {
  printf '[NG] %s\n' "$*"
  fail=1
}

check_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    ok "$1 found"
  else
    ng "$1 not found"
  fi
}

check_container() {
  name="$1"

  if ! podman container exists "$name"; then
    ng "$name container does not exist"
    return
  fi

  state="$(podman inspect "$name" --format '{{.State.Status}}' 2>/dev/null || true)"
  health="$(podman inspect "$name" --format '{{.State.Health.Status}}' 2>/dev/null || true)"

  if [ "$state" = "running" ]; then
    ok "$name is running"
  else
    ng "$name is not running: $state"
  fi

  if [ "$health" = "healthy" ]; then
    ok "$name is healthy"
  else
    ng "$name is not healthy: $health"
  fi
}

check_cmd podman
check_cmd podman-compose
check_cmd systemctl
check_cmd curl

if [ -x ./scripts/check-prereq.sh ]; then
  ./scripts/check-prereq.sh
else
  ng "./scripts/check-prereq.sh is not executable"
fi

if podman-compose config >/dev/null 2>&1; then
  ok "podman-compose config is valid"
else
  ng "podman-compose config failed"
fi

if systemctl --user is-enabled --quiet dawarich.service; then
  ok "dawarich.service is enabled"
else
  ng "dawarich.service is not enabled"
fi

if systemctl --user is-active --quiet dawarich.service; then
  ok "dawarich.service is active"
else
  ng "dawarich.service is not active"
fi

check_container dawarich_redis
check_container dawarich_db
check_container dawarich_app
check_container dawarich_sidekiq

if health_body="$(curl -fsS --max-time 10 http://127.0.0.1:3000/api/v1/health 2>/dev/null)"; then
  case "$health_body" in
    *'"status":"ok"'*)
      ok "Dawarich health API returned ok"
      ;;
    *)
      ng "Dawarich health API returned unexpected body: $health_body"
      ;;
  esac
else
  ng "Dawarich health API request failed"
fi

exit "$fail"
