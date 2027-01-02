#!/bin/bash
set -euo pipefail
set +ax

unset api_key
api_key=${PGYER_API_KEY:-}
unset PGYER_API_KEY

function usage() {
  cat <<'HELP'
用法：upload.sh [--no-open] [--key-stdin] <安装包.ipa|安装包.apk>

默认从 PGYER_API_KEY 环境变量读取密钥。
  --key-stdin  从标准输入读取一行密钥
  --no-open    发布成功后只显示链接
  -h, --help   显示帮助
需要 curl 和 jq。
HELP
}

open_browser=true
read_key_from_stdin=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help) usage; exit 0 ;;
    --no-open) open_browser=false; shift ;;
    --key-stdin) read_key_from_stdin=true; shift ;;
    --) shift; break ;;
    -*) usage >&2; exit 1 ;;
    *) break ;;
  esac
done

if [[ $# -ne 1 ]]; then
  usage >&2
  exit 1
fi

readonly file=$1
readonly pgyer_api_base="https://www.pgyer.com/apiv2/app"
readonly dashboard_url="https://www.pgyer.com/manager/dashboard/app/"

if [[ ! -f "$file" || ! -s "$file" || -L "$file" ]]; then
  echo "上传文件不存在、为空或为符号链接"
  exit 1
fi

case "$file" in
  *.[iI][pP][aA]) app_type=ios ;;
  *.[aA][pP][kK]) app_type=android ;;
  *) echo "只支持 IPA 或 APK 安装包"; exit 1 ;;
esac

for dependency in curl jq; do
  if ! command -v "$dependency" >/dev/null 2>&1; then
    echo "缺少 $dependency"
    exit 1
  fi
done

if "$read_key_from_stdin"; then
  IFS= read -r api_key || :
fi
readonly api_key
if [[ -z "$api_key" ]]; then
  echo "缺少蒲公英 API Key"
  exit 1
fi

function log() {
  printf '[%s] %s\n' "$(date +'%Y-%m-%d %H:%M:%S')" "$*"
}

# curl 只从匿名管道接收敏感参数，配置字段按 curl 的引号规则转义。
function curl_config() {
  local value
  while (( $# )); do
    value=${2//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//$'\n'/\\n}
    value=${value//$'\r'/\\r}
    value=${value//$'\t'/\\t}
    printf '%s = "%s"\n' "$1" "$value"
    shift 2
  done
}

function json_value() {
  printf '%s' "$2" | jq -r "$1"
}

function open_result_url() {
  local url="$1"
  if ! command -v open >/dev/null 2>&1 || ! open "$url"; then
    log "发布已成功，无法自动打开链接，请手动访问：$url"
  fi
}

function show_upload_time() {
  local seconds
  seconds=$(( $(date +%s) - start_time ))
  if (( seconds >= 60 )); then
    log "上传用时 $(( seconds / 60 ))分$(( seconds % 60 ))秒"
  else
    log "上传用时 ${seconds}秒"
  fi
}

function fetch_cos_token() {
  set -- 10 20 30 60
  local max_attempts=$(( $# + 1 )) attempt=1 response http_code

  while (( attempt <= max_attempts )); do
    log "获取上传凭证 ${attempt}/${max_attempts}"
    response=$(curl_config form-string "_api_key=$api_key" |
      curl -q -s --config - -w '\n%{http_code}' --proto '=https' \
        --connect-timeout 30 --max-time 60 -F "buildType=${app_type}" \
        "${pgyer_api_base}/getCOSToken") || response=$'\n000'
    http_code=${response##*$'\n'}
    [[ "$http_code" =~ ^[0-9]{3}$ ]] || http_code=000
    result=${response%$'\n'*}

    log "HTTP ${http_code}"
    if [[ "$http_code" =~ ^2[0-9][0-9]$ ]] && printf '%s' "$result" | jq -e 'type == "object"' >/dev/null 2>&1; then
      return 0
    fi

    if (( attempt < max_attempts )); then
      log "${1} 秒后重试"
      sleep "$1"
      shift
    fi
    attempt=$((attempt + 1))
  done

  log "获取上传凭证失败（HTTP ${http_code}）"
  return 1
}

function upload_file() {
  local max_attempts=3 attempt=1 file_form_path
  # curl 的 multipart 解析把逗号和分号视为分隔符，引号覆盖完整文件路径。
  file_form_path=${file//\\/\\\\}
  file_form_path=${file_form_path//\"/\\\"}

  while (( attempt <= max_attempts )); do
    log "上传文件 ${attempt}/${max_attempts}"
    result=$(curl_config form-string "key=$key" form-string "signature=$signature" \
      form-string "x-cos-security-token=$x_cos_security_token" url "$endpoint" |
      curl -q -s --config - --proto '=https' -o /dev/null -w '%{http_code}' -H "Expect:" \
        --connect-timeout 120 --max-time 1200 --form "file=@\"${file_form_path}\"") || result=000
    [[ "$result" =~ ^[0-9]{3}$ ]] || result=000
    log "HTTP ${result}"

    if [[ "$result" == 204 || "$result" == 200 ]]; then
      return 0
    fi
    if (( attempt < max_attempts )); then
      log "10 秒后重试"
      sleep 10
    fi
    attempt=$((attempt + 1))
  done

  log "上传失败（HTTP ${result}）"
  return 1
}

function show_published_result() {
  local qr_url shortcut install_url=
  # 回执只输出发布链接。其他 API 字段可能包含敏感信息。
  qr_url=$(json_value '[.data.buildQRCodeURL, .buildQRCodeURL] | map(select(type == "string")) | first // empty' "$result" 2>/dev/null) || qr_url=
  shortcut=$(json_value '[.data.buildShortcutUrl, .buildShortcutUrl] | map(select(type == "string")) | first // empty' "$result" 2>/dev/null) || shortcut=
  if [[ "$shortcut" =~ ^[a-zA-Z0-9_-]+$ && "$shortcut" != *"$api_key"* &&
        "$shortcut" != *"$signature"* && "$shortcut" != *"$x_cos_security_token"* ]]; then
    install_url="https://www.pgyer.com/$shortcut"
  fi
  local qr_pattern='^https://([a-zA-Z0-9-]+\.)*pgyer\.com/[^[:space:]]+$'
  if [[ ! "$qr_url" =~ $qr_pattern || "$qr_url" == *"$api_key"* ||
        "$qr_url" == *"$signature"* || "$qr_url" == *"$x_cos_security_token"* ]]; then
    qr_url=
  fi

  log "发布成功"
  show_upload_time
  printf '蒲公英后台 %s\n' "$dashboard_url"
  if [[ -n "$install_url" ]]; then printf '安装链接 %s\n' "$install_url"; fi
  if [[ -n "$qr_url" ]]; then printf '二维码链接 %s\n' "$qr_url"; fi

  if "$open_browser"; then
    open_result_url "$dashboard_url"
    if [[ -n "$install_url" ]]; then open_result_url "$install_url"; fi
    if [[ -n "$qr_url" ]]; then open_result_url "$qr_url"; fi
  fi
}

start_time=$(date +%s)
if ! fetch_cos_token; then
  exit 1
fi

endpoint=$(json_value '.data.endpoint // .endpoint // empty | strings' "$result")
key=$(json_value '.data.key // .key // empty | strings' "$result")
signature=$(json_value '.data.params.signature // .signature // empty | strings' "$result")
x_cos_security_token=$(json_value '.data.params."x-cos-security-token" // ."x-cos-security-token" // empty | strings' "$result")

if [[ -z "$key" || -z "$signature" || -z "$x_cos_security_token" || "$endpoint" != https://* ]]; then
  log "上传凭证无效"
  exit 1
fi

if ! upload_file; then
  exit 1
fi

log "等待蒲公英确认发布"
build_info_deadline=$(( $(date +%s) + 60 ))
for i in {1..60}; do
  remaining=$((build_info_deadline - $(date +%s)))
  [[ "$remaining" -gt 0 ]] || break
  if result=$(curl_config data-urlencode "_api_key=$api_key" data-urlencode "buildKey=$key" |
    curl -q -fs --get --config - --proto '=https' --connect-timeout 10 --max-time "$remaining" \
      "${pgyer_api_base}/buildInfo") &&
    printf '%s' "$result" | jq -e '(.code | tostring) == "0"' >/dev/null 2>&1; then
    show_published_result
    exit 0
  fi
  sleep 1
done

log "文件已上传，但 60 秒内未能确认发布结果。请到蒲公英后台核查，避免重复上传"
exit 2
