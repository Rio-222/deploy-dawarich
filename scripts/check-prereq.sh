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

need_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    ok "$1 found: $(command -v "$1")"
  else
    ng "$1 not found"
  fi
}

USER_NAME="$(id -un)"
USER_ID="$(id -u)"

if [ "$USER_ID" -ne 0 ]; then
  ok "running as non-root user: $USER_NAME"
else
  ng "running as root is not supported"
fi

if [ -r /etc/os-release ]; then
  . /etc/os-release
  if [ "${ID:-}" = "debian" ] && [ "${VERSION_CODENAME:-}" = "trixie" ]; then
    ok "OS is Debian trixie"
  else
    ng "OS is not Debian trixie: ID=${ID:-unknown}, VERSION_CODENAME=${VERSION_CODENAME:-unknown}"
  fi
else
  ng "/etc/os-release is not readable"
fi

need_cmd git
need_cmd curl
need_cmd openssl
need_cmd podman
need_cmd podman-compose
need_cmd systemctl
need_cmd loginctl

if grep -q "^${USER_NAME}:" /etc/subuid 2>/dev/null; then
  ok "/etc/subuid has $USER_NAME entry"
else
  ng "/etc/subuid has no $USER_NAME entry"
fi

if grep -q "^${USER_NAME}:" /etc/subgid 2>/dev/null; then
  ok "/etc/subgid has $USER_NAME entry"
else
  ng "/etc/subgid has no $USER_NAME entry"
fi

if [ "${XDG_RUNTIME_DIR:-}" = "/run/user/$USER_ID" ]; then
  ok "XDG_RUNTIME_DIR is $XDG_RUNTIME_DIR"
else
  ng "XDG_RUNTIME_DIR is not /run/user/$USER_ID: ${XDG_RUNTIME_DIR:-unset}"
fi

if systemctl --user status >/dev/null 2>&1; then
  ok "systemctl --user is usable"
else
  ng "systemctl --user is not usable"
fi

if loginctl show-user "$USER_NAME" -p Linger 2>/dev/null | grep -q '^Linger=yes$'; then
  ok "linger is enabled"
else
  ng "linger is not enabled"
fi

if podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null | grep -q '^true$'; then
  ok "podman is running rootless"
else
  ng "podman rootless check failed"
fi

if git rev-parse --show-toplevel >/dev/null 2>&1; then
  ok "inside git repository: $(git rev-parse --show-toplevel)"
else
  ng "not inside git repository"
fi

if [ -f .env ]; then
  ok ".env exists"
else
  ng ".env does not exist"
fi

if [ -f .env ]; then
  env_mode="$(stat -c '%a' .env 2>/dev/null || true)"
  if [ "$env_mode" = "600" ]; then
    ok ".env mode is 600"
  else
    ng ".env mode is not 600: $env_mode"
  fi
fi

get_env_value() {
  key="$1"
  sed -n "s/^${key}=//p" .env 2>/dev/null | tail -n 1
}

postgres_password="$(get_env_value POSTGRES_PASSWORD)"
database_password="$(get_env_value DATABASE_PASSWORD)"
secret_key_base="$(get_env_value SECRET_KEY_BASE)"
dawarich_app_port="$(get_env_value DAWARICH_APP_PORT)"
redis_url="$(get_env_value REDIS_URL)"

case "$postgres_password" in
  ""|"password"|"CHANGE_ME")
    ng "POSTGRES_PASSWORD is empty or insecure default"
    ;;
  *)
    ok "POSTGRES_PASSWORD is set"
    ;;
esac

case "$database_password" in
  ""|"password"|"CHANGE_ME")
    ng "DATABASE_PASSWORD is empty or insecure default"
    ;;
  *)
    ok "DATABASE_PASSWORD is set"
    ;;
esac

if [ -n "$postgres_password" ] && [ "$postgres_password" = "$database_password" ]; then
  ok "POSTGRES_PASSWORD and DATABASE_PASSWORD match"
else
  ng "POSTGRES_PASSWORD and DATABASE_PASSWORD do not match"
fi

case "$secret_key_base" in
  ""|"CHANGE_ME")
    ng "SECRET_KEY_BASE is empty or insecure default"
    ;;
  *)
    if [ "${#secret_key_base}" -ge 64 ]; then
      ok "SECRET_KEY_BASE is set"
    else
      ng "SECRET_KEY_BASE is too short"
    fi
    ;;
esac

case "$dawarich_app_port" in
  127.0.0.1:*)
    ok "DAWARICH_APP_PORT is bound to localhost"
    ;;
  *)
    ng "DAWARICH_APP_PORT is not bound to localhost: $dawarich_app_port"
    ;;
esac

case "$redis_url" in
  redis://*)
    ok "REDIS_URL is set"
    ;;
  *)
    ng "REDIS_URL is not valid: $redis_url"
    ;;
esac

if [ "$(cat /proc/sys/vm/overcommit_memory 2>/dev/null || echo unknown)" = "1" ]; then
  ok "vm.overcommit_memory is 1"
else
  ng "vm.overcommit_memory is not 1"
fi

exit "$fail"
