const origin = "https://yuyunapi.online";
const base = "/dou-lite-install";
const maxBytes = 64 * 1024 * 1024;
const kvMaxBytes = 25 * 1024 * 1024;
const lifetime = 15 * 60 * 1000;
const noStore = { "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" };

function reply(status) {
    return new Response(null, { status, headers: noStore });
}

async function authenticated(request, env) {
    const value = request.headers.get("Authorization") ?? "";
    if (!env.UPLOAD_CODE || value.length > 256) return false;
    const encoder = new TextEncoder();
    const [actual, expected] = await Promise.all([
        crypto.subtle.digest("SHA-256", encoder.encode(value)),
        crypto.subtle.digest("SHA-256", encoder.encode("Bearer " + env.UPLOAD_CODE)),
    ]);
    let difference = 0;
    const a = new Uint8Array(actual), b = new Uint8Array(expected);
    for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
    return difference === 0;
}

async function upload(request, env) {
    if (!await authenticated(request, env)) return reply(401);
    const length = Number(request.headers.get("Content-Length"));
    if (!request.body || !Number.isSafeInteger(length) || length < 4) return reply(411);
    if (length > (env.INSTALL_PACKAGES ? maxBytes : kvMaxBytes)) return reply(413);

    const bundle = request.headers.get("X-App-Bundle") ?? "";
    const build = request.headers.get("X-App-Build") ?? "";
    if (!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundle) || bundle.length > 255 ||
        !/^\d{1,4}(?:\.\d{1,2}){0,2}$/.test(build)) return reply(400);
    if (request.headers.get("Content-Type") !== "application/octet-stream") return reply(415);

    const id = crypto.randomUUID().replaceAll("-", "");
    const stream = new FixedLengthStream(length);
    const transfer = request.body.pipeTo(stream.writable);
    const stored = env.INSTALL_PACKAGES
        ? env.INSTALL_PACKAGES.put(id, stream.readable, {
            customMetadata: { bundle, build },
            httpMetadata: { contentType: "application/octet-stream" },
        })
        : env.INSTALL_KV.put(id, stream.readable, {
            expirationTtl: lifetime / 1000,
            metadata: { bundle, build, size: length },
        });
    await Promise.all([transfer, stored]);
    return Response.json({ manifest: origin + base + "/" + id + "/manifest.plist" },
        { status: 201, headers: noStore });
}

function manifest(id, metadata) {
    const packageURL = origin + base + "/" + id + "/app.ipa";
    return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
<key>assets</key><array><dict><key>kind</key><string>software-package</string>
<key>url</key><string>${packageURL}</string></dict></array>
<key>metadata</key><dict>
<key>bundle-identifier</key><string>${metadata.bundle}</string>
<key>bundle-version</key><string>${metadata.build}</string>
<key>kind</key><string>software</string><key>title</key><string>Dou Lite</string>
</dict></dict></array></dict></plist>`;
}

async function asset(request, env, match) {
    const [, id, name] = match;
    if (request.method === "DELETE") {
        if (!await authenticated(request, env)) return reply(401);
        await (env.INSTALL_PACKAGES ?? env.INSTALL_KV).delete(id);
        return reply(204);
    }
    if (request.method !== "HEAD" && request.method !== "GET") return reply(405);
    let metadata, size, contents;
    if (env.INSTALL_PACKAGES) {
        const object = await env.INSTALL_PACKAGES.head(id);
        if (!object || Date.now() - object.uploaded.getTime() >= lifetime) return reply(404);
        metadata = object.customMetadata;
        size = object.size;
    } else {
        const file = await env.INSTALL_KV.getWithMetadata(id, "arrayBuffer");
        if (!file.value || !file.metadata) return reply(404);
        contents = file.value;
        metadata = file.metadata;
        size = metadata.size;
    }
    if (name === "manifest.plist") {
        const xml = manifest(id, metadata);
        return new Response(request.method === "HEAD" ? null : xml, {
            headers: { ...noStore, "Content-Type": "text/xml; charset=utf-8" },
        });
    }

    const headers = new Headers({
        ...noStore, "Content-Type": "application/octet-stream", "Accept-Ranges": "bytes",
        "Content-Length": String(size),
    });
    if (request.method === "HEAD") return new Response(null, { headers });
    const range = request.headers.get("Range");
    if (!range) {
        if (contents) return new Response(contents, { headers });
        const file = await env.INSTALL_PACKAGES.get(id);
        return file ? new Response(file.body, { headers }) : reply(404);
    }
    const bytes = /^bytes=(\d*)-(\d*)$/.exec(range);
    if (!bytes || (!bytes[1] && !bytes[2])) {
        return new Response(null, { status: 416, headers: { ...noStore, "Content-Range": "bytes */" + size } });
    }
    const start = bytes[1] ? Number(bytes[1]) : Math.max(0, size - Number(bytes[2]));
    const end = bytes[1] && bytes[2] ? Math.min(Number(bytes[2]), size - 1) : size - 1;
    if (start >= size || end < start) {
        return new Response(null, { status: 416, headers: { ...noStore, "Content-Range": "bytes */" + size } });
    }
    const length = end - start + 1;
    headers.set("Content-Length", String(length));
    headers.set("Content-Range", `bytes ${start}-${end}/${size}`);
    if (contents) return new Response(contents.slice(start, end + 1), { status: 206, headers });
    const file = await env.INSTALL_PACKAGES.get(id, { range: { offset: start, length } });
    if (!file) return reply(404);
    return new Response(file.body, { status: 206, headers });
}

export default {
    async fetch(request, env) {
        const path = new URL(request.url).pathname;
        try {
            if (path === base + "/health" && request.method === "GET") return reply(204);
            if (path === base + "/upload" && request.method === "POST") return await upload(request, env);
            const match = /^\/dou-lite-install\/([a-f0-9]{32})\/(manifest\.plist|app\.ipa)$/.exec(path);
            return match ? await asset(request, env, match) : reply(404);
        } catch {
            return reply(503);
        }
    },
};
