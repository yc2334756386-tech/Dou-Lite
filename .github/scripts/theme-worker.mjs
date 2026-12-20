const headers = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff"
};
const disabled = {theme: "default", hat: false, snow: 0};
const themes = new Set(["default", "christmas", "spring", "custom"]);
const offValues = new Set(["", "0", "off", "false", "disabled", "关闭", "默认"]);

function time(value) {
  if (value == null) return undefined;
  if (typeof value !== "string" || !/^\d{4}-\d\d-\d\dT\d\d:\d\d(?::\d\d)?(?:Z|[+-]\d\d:\d\d)$/.test(value)) {
    return NaN;
  }
  return Date.parse(value) / 1000;
}

function glyph(value) {
  if (value == null) return undefined;
  if (typeof value !== "string" || value.length > 32 || /[\p{Cc}]/u.test(value)) return undefined;
  return value.trim() || undefined;
}

function imageURL(value) {
  if (typeof value !== "string" || value.length > 1400) return undefined;
  try {
    const url = new URL(value);
    if (url.protocol === "https:" && !url.username && !url.password && !url.hash && url.href.length <= 1400) return url.href;
  } catch {}
  return undefined;
}

function readConfig(stored) {
  if (stored === null) return disabled;
  if (stored.length > 4096) return disabled;
  const value = stored.trim();
  if (offValues.has(value.toLowerCase())) return disabled;
  let settings;
  try {
    settings = JSON.parse(value);
  } catch {
    settings = value;
  }
  if (typeof settings === "string") settings = {theme: settings.toLowerCase()};
  if (!settings || settings.enabled === false || settings.theme === "off") return disabled;
  const theme = settings.theme ?? (settings.enabled === true ? "christmas" : "default");
  if (!themes.has(theme) || theme === "default") return disabled;
  const hat = settings.hat ?? true;
  const snow = settings.density ?? settings.snow ?? 2;
  const startsAt = time(settings.startsAt), endsAt = time(settings.endsAt);
  if (typeof hat !== "boolean" || !Number.isInteger(snow) || snow < 0 || snow > 3 ||
      Number.isNaN(startsAt) || Number.isNaN(endsAt) || (startsAt != null && endsAt != null && startsAt >= endsAt)) return disabled;
  const skin = {theme, hat, snow, startsAt, endsAt, badgeURL: imageURL(settings.badgeURL),
    particleURL: imageURL(settings.particleURL)};
  if (theme === "christmas") {
    const now = Date.now() / 1000;
    const legacy = (startsAt != null && now < startsAt) || (endsAt != null && now >= endsAt)
      ? disabled : {theme, hat, snow};
    return {...legacy, skin};
  }
  const decoration = glyph(settings.badge), particle = glyph(settings.particle);
  return {
    ...disabled,
    skin: {...skin, badge: decoration, particle}
  };
}

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/theme.json") {
      return new Response(null, {status: 404});
    }
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response(null, {status: 405, headers: {"allow": "GET, HEAD"}});
    }
    const stored = await env.THEMES.get("theme.json", {cacheTtl: 30});
    const config = readConfig(stored);
    return new Response(request.method === "HEAD" ? null : JSON.stringify(config), {headers});
  }
};
