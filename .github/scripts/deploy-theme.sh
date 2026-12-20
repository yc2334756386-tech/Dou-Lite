#!/usr/bin/env bash
set -euo pipefail

name="dou-lite-theme"
pattern="yuyunapi.online/theme.json"
account="accounts/$CLOUDFLARE_ACCOUNT_ID"
routes="zones/$CLOUDFLARE_ZONE_ID/workers/routes"
kv="$account/storage/kv/namespaces"

api() {
  local method="$1" path="$2" response code
  shift 2
  response=$(mktemp)
  code=$(curl --silent --show-error --max-time 25 --output "$response" --write-out '%{http_code}' \
    --request "$method" --header "Authorization: Bearer $CLOUDFLARE_API_TOKEN" "$@" \
    "https://api.cloudflare.com/client/v4/$path")
  if [[ ! "$code" =~ ^2 ]] || ! jq -e '.success' "$response" >/dev/null; then
    echo "Cloudflare $method $path returned HTTP $code" >&2
    jq -c '.errors' "$response" >&2
    rm -f "$response"
    return 1
  fi
  cat "$response"
  rm -f "$response"
}

route=$(api GET "$routes" | jq -r --arg pattern "$pattern" '.result[] | select(.pattern==$pattern) | .script')
if [[ -n "$route" && "$route" != "$name" ]]; then
  echo "The theme URL is already assigned to another Worker." >&2
  exit 1
fi

namespace=""
page=1
while [[ -z "$namespace" ]]; do
  result=$(api GET "$kv?per_page=100&page=$page")
  namespace=$(jq -r --arg name "$name" '.result[] | select(.title==$name) | .id' <<< "$result")
  if [[ "$page" -ge $(jq -r '.result_info.total_pages // 1' <<< "$result") ]]; then break; fi
  ((page+=1))
done
if [[ -z "$namespace" ]]; then
  namespace=$(api POST "$kv" --json "$(jq -nc --arg name "$name" '{title:$name}')" | jq -er '.result.id')
  api PUT "$kv/$namespace/values/theme.json" \
    --header 'Content-Type: text/plain' --data-binary '{"theme":"christmas","hat":true,"snow":2}' >/dev/null
fi

metadata=$(jq -nc --arg id "$namespace" \
  '{main_module:"theme-worker.mjs",compatibility_date:"2026-12-01",bindings:[{type:"kv_namespace",name:"THEMES",namespace_id:$id}]}')
api PUT "$account/workers/scripts/$name" \
  --form "metadata=$metadata;type=application/json" \
  --form 'theme-worker.mjs=@.github/scripts/theme-worker.mjs;type=application/javascript+module' >/dev/null

if [[ -z "$route" ]]; then
  api POST "$routes" --json "$(jq -nc --arg pattern "$pattern" --arg name "$name" '{pattern:$pattern,script:$name}')" >/dev/null
fi

curl --silent --show-error --fail --retry 6 --retry-all-errors --max-time 10 "https://$pattern" \
  | jq -e '(.theme=="christmas" or .theme=="default") and (.hat|type=="boolean") and (.snow|type=="number")'
