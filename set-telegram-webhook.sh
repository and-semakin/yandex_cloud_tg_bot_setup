#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

load_env_file() {
  local env_file="$1"
  local line key value
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "${line:0:1}" == "#" ]] && continue
    [[ "$line" != *=* ]] && continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "${value:0:1}" == "\"" && "${value: -1}" == "\"" ]]; then
      value="${value:1:${#value}-2}"
    elif [[ "${value:0:1}" == "'" && "${value: -1}" == "'" ]]; then
      value="${value:1:${#value}-2}"
    fi
    export "$key=$value"
  done < "$env_file"
}

if [[ -f .env ]]; then
  load_env_file .env
fi

if [[ -z "${TELEGRAM_BOT_TOKEN:-}" ]]; then
  echo "Error: TELEGRAM_BOT_TOKEN is not set."
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "Error: curl is not installed."
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is not installed."
  exit 1
fi

WEBHOOK_PATH="${WEBHOOK_PATH:-/telegram/webhook}"
if [[ "$WEBHOOK_PATH" != /* ]]; then
  WEBHOOK_PATH="/$WEBHOOK_PATH"
fi

if [[ $# -ge 1 ]]; then
  WEBHOOK_URL="$1"
else
  if [[ -z "${API_GATEWAY_DOMAIN:-}" ]]; then
    echo "Error: webhook URL is not passed and API_GATEWAY_DOMAIN is not set."
    exit 1
  fi
  WEBHOOK_URL="https://${API_GATEWAY_DOMAIN}${WEBHOOK_PATH}"
fi

API_URL="https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/setWebhook"
CURL_ARGS=(
  --silent
  --show-error
  --fail
  --request POST
  "$API_URL"
  --data-urlencode "url=${WEBHOOK_URL}"
)

if [[ -n "${WEBHOOK_SECRET_TOKEN:-}" ]]; then
  CURL_ARGS+=(--data-urlencode "secret_token=${WEBHOOK_SECRET_TOKEN}")
fi

RESPONSE="$(curl "${CURL_ARGS[@]}")"

python3 - "$RESPONSE" <<'PY'
import json
import sys

payload = json.loads(sys.argv[1])
if not payload.get("ok"):
    description = payload.get("description", "unknown error")
    raise SystemExit(f"Telegram setWebhook failed: {description}")
print("Telegram webhook registered successfully.")
PY

echo "Webhook URL: ${WEBHOOK_URL}"

