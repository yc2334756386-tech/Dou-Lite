#!/usr/bin/env bash
set -euo pipefail

site="$RUNNER_TEMP/douglass-pages"
origin="https://$NEWS_DOMAIN"
mkdir -p "$site/releases" "$site/downloads"
if [[ -f docs/announcement.md ]]; then
  jq -n --rawfile body docs/announcement.md '{body:$body}' > "$site/announcement.json"
else
  printf '{"body":""}\n' > "$site/announcement.json"
fi

releases=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/releases?per_page=100")
latest=$(gh api "repos/$GITHUB_REPOSITORY/releases/latest" --jq '.tag_name')
while IFS= read -r release; do
  tag=$(jq -r '.tag_name' <<< "$release")
  if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    continue
  fi
  package="DouGlass-${tag#v}-unsigned.ipa"
  download=$(jq -r '.html_url' <<< "$release")
  if jq -e --arg package "$package" '.assets | any(.name == $package and .size <= 26214400)' <<< "$release" >/dev/null; then
    folder="$site/downloads/$tag"
    mkdir -p "$folder"
    gh release download "$tag" --repo "$GITHUB_REPOSITORY" --pattern "$package" --dir "$folder"
    if jq -e '.assets | any(.name == "SHA256.txt")' <<< "$release" >/dev/null; then
      gh release download "$tag" --repo "$GITHUB_REPOSITORY" --pattern SHA256.txt --dir "$folder"
      expected=$(awk 'NR == 1 {print $1}' "$folder/SHA256.txt")
      actual=$(sha256sum "$folder/$package")
      if [[ "${actual%% *}" != "$expected" ]]; then
        echo "::error::IPA checksum mismatch for $tag."
        exit 1
      fi
    fi
    download="$origin/downloads/$tag/$package"
  fi
  jq --arg download "$download" '{tag:.tag_name,notes:(.body // ""),download:$download}' \
    <<< "$release" > "$site/releases/$tag.json"
done < <(jq -c '.[][] | select(.draft == false and .prerelease == false)' <<< "$releases")

cp "$site/releases/$latest.json" "$site/releases/latest.json"
download=$(jq -r '.download | @html' "$site/releases/latest.json")
tag=$(jq -r '.tag | @html' "$site/releases/latest.json")
cat > "$site/index.html" <<EOF
<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Dou Lite 下载</title>
<style>
  :root { color-scheme: light dark }
  body { font: 1rem/1.6 system-ui,sans-serif; margin: 14vh auto 0; padding: 0 1.5rem; max-width: 32rem }
</style>
<main>
<h1>Dou Lite</h1>
<p>$tag</p>
<p><a href="$download">下载 IPA</a></p>
<p><a href="https://github.com/$GITHUB_REPOSITORY">GitHub 项目主页</a></p>
</main>
</html>
EOF
printf '未找到此文件\n' > "$site/404.html"
