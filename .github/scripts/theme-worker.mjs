const headers = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff"
};
const defaults = {theme: "christmas", hat: true, snow: 2};

export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/theme.json") {
      return new Response(null, {status: 404});
    }
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response(null, {status: 405, headers: {"allow": "GET, HEAD"}});
    }
    const stored = await env.THEMES.get("theme.json");
    let config = defaults;
    if (stored !== null) {
      try {
        const {theme, hat = true, snow = 2} = JSON.parse(stored);
        if ((theme === "christmas" || theme === "default") &&
            typeof hat === "boolean" && Number.isInteger(snow) && snow >= 0 && snow <= 3) {
          config = {theme, hat, snow};
        } else {
          return new Response(null, {status: 503, headers});
        }
      } catch {
        return new Response(null, {status: 503, headers});
      }
    }
    return new Response(request.method === "HEAD" ? null : JSON.stringify(config), {headers});
  }
};
