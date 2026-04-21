#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

if ! command -v yc >/dev/null 2>&1; then
  echo "Error: yc CLI is not installed."
  exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "Error: uv is not installed."
  exit 1
fi

if ! command -v zip >/dev/null 2>&1; then
  echo "Error: zip is not installed."
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is not installed."
  exit 1
fi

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

required_vars=(
  TELEGRAM_BOT_TOKEN
  SERVICE_ACCOUNT_ID
)

for var in "${required_vars[@]}"; do
  if [[ -z "${!var:-}" ]]; then
    echo "Error: $var is not set."
    exit 1
  fi
done

WEBHOOK_PATH="${WEBHOOK_PATH:-/telegram/webhook}"
REGISTER_TELEGRAM_WEBHOOK="${REGISTER_TELEGRAM_WEBHOOK:-1}"
WEBHOOK_FUNCTION_NAME="${WEBHOOK_FUNCTION_NAME:-example-telegram-echo-webhook}"
API_GATEWAY_NAME="${API_GATEWAY_NAME:-example-telegram-echo-gateway}"

FUNCTION_RUNTIME="${FUNCTION_RUNTIME:-python314}"
WEBHOOK_ENTRYPOINT="${WEBHOOK_ENTRYPOINT:-functions.serverless.handle_telegram_webhook}"
WEBHOOK_TIMEOUT="${WEBHOOK_TIMEOUT:-10s}"
WEBHOOK_MEMORY="${WEBHOOK_MEMORY:-128MB}"

if [[ "$WEBHOOK_PATH" != /* ]]; then
  WEBHOOK_PATH="/$WEBHOOK_PATH"
fi

FOLDER_FLAGS=()
if [[ -n "${YC_FOLDER_ID:-}" ]]; then
  FOLDER_FLAGS=(--folder-id "$YC_FOLDER_ID")
fi

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

ARCHIVE_PATH="$WORK_DIR/function.zip"
GATEWAY_SPEC_PATH="$WORK_DIR/api-gateway.yaml"
RUNTIME_REQUIREMENTS="$WORK_DIR/runtime-requirements.txt"

uv export --format requirements.txt --no-dev --no-hashes -o "$RUNTIME_REQUIREMENTS"

mkdir -p "$WORK_DIR/functions"
cp functions/*.py "$WORK_DIR/functions/"
cp "$RUNTIME_REQUIREMENTS" "$WORK_DIR/requirements.txt"

(
  cd "$WORK_DIR"
  zip -qr "$ARCHIVE_PATH" functions requirements.txt
)

ensure_function_exists() {
  local function_name="$1"

  if yc serverless function get --name "$function_name" "${FOLDER_FLAGS[@]}" >/dev/null 2>&1; then
    echo "Function '$function_name' already exists."
    return
  fi

  echo "Creating function '$function_name'"
  yc serverless function create --name "$function_name" "${FOLDER_FLAGS[@]}"
}

deploy_function_version() {
  local function_name="$1"
  local entrypoint="$2"
  local timeout="$3"
  local memory="$4"
  shift 4

  local env_args=("$@")
  local args=(
    serverless function version create
    --function-name "$function_name"
    --runtime "$FUNCTION_RUNTIME"
    --entrypoint "$entrypoint"
    --execution-timeout "$timeout"
    --memory "$memory"
    --source-path "$ARCHIVE_PATH"
    --service-account-id "$SERVICE_ACCOUNT_ID"
  )

  args+=("${env_args[@]}")
  args+=("${FOLDER_FLAGS[@]}")

  echo "Deploying new version for '$function_name'"
  yc "${args[@]}"
}

webhook_env=(
  --environment "TELEGRAM_BOT_TOKEN=$TELEGRAM_BOT_TOKEN"
)

if [[ -n "${WEBHOOK_SECRET_TOKEN:-}" ]]; then
  webhook_env+=(--environment "WEBHOOK_SECRET_TOKEN=$WEBHOOK_SECRET_TOKEN")
fi

ensure_function_exists "$WEBHOOK_FUNCTION_NAME"
deploy_function_version \
  "$WEBHOOK_FUNCTION_NAME" \
  "$WEBHOOK_ENTRYPOINT" \
  "$WEBHOOK_TIMEOUT" \
  "$WEBHOOK_MEMORY" \
  "${webhook_env[@]}"

WEBHOOK_FUNCTION_ID="$(yc serverless function get --name "$WEBHOOK_FUNCTION_NAME" --format json "${FOLDER_FLAGS[@]}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"

cat > "$GATEWAY_SPEC_PATH" <<EOF
openapi: "3.0.0"
info:
  title: "Telegram Echo Bot Webhook"
  version: "1.0.0"
paths:
  $WEBHOOK_PATH:
    post:
      operationId: telegramWebhook
      x-yc-apigateway-integration:
        type: cloud_functions
        function_id: $WEBHOOK_FUNCTION_ID
        service_account_id: $SERVICE_ACCOUNT_ID
        payload_format_version: "1.0"
      responses:
        '200':
          description: OK
EOF

if yc serverless api-gateway get --name "$API_GATEWAY_NAME" "${FOLDER_FLAGS[@]}" >/dev/null 2>&1; then
  echo "Updating API gateway '$API_GATEWAY_NAME'"
  yc serverless api-gateway update --name "$API_GATEWAY_NAME" --spec "$GATEWAY_SPEC_PATH" "${FOLDER_FLAGS[@]}"
else
  echo "Creating API gateway '$API_GATEWAY_NAME'"
  yc serverless api-gateway create --name "$API_GATEWAY_NAME" --spec "$GATEWAY_SPEC_PATH" "${FOLDER_FLAGS[@]}"
fi

API_GATEWAY_DOMAIN="$(yc serverless api-gateway get --name "$API_GATEWAY_NAME" --format json "${FOLDER_FLAGS[@]}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("domain", ""))')"
WEBHOOK_URL="https://$API_GATEWAY_DOMAIN$WEBHOOK_PATH"

if [[ "$REGISTER_TELEGRAM_WEBHOOK" == "1" ]]; then
  API_GATEWAY_DOMAIN="$API_GATEWAY_DOMAIN" WEBHOOK_PATH="$WEBHOOK_PATH" ./set-telegram-webhook.sh "$WEBHOOK_URL"
fi

echo
echo "Deployment completed successfully."
echo "Webhook function: $WEBHOOK_FUNCTION_NAME ($WEBHOOK_FUNCTION_ID)"
echo "API Gateway: $API_GATEWAY_NAME"
echo "API Gateway domain: $API_GATEWAY_DOMAIN"
echo "Telegram webhook URL: $WEBHOOK_URL"
