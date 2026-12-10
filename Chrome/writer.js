const encoder = new TextEncoder();
const MAX_MEDIA = 30;
const LIMIT = {image: 40 * 2 ** 20, video: 500 * 2 ** 20};
const TYPES = {
    "image/jpeg": "jpg", "image/jpg": "jpg", "image/png": "png", "image/gif": "gif", "image/webp": "webp",
    "image/avif": "avif", "image/heic": "heic", "video/mp4": "mp4", "video/webm": "webm", "video/quicktime": "mov"
};
const EXTENSIONS = [...new Set(Object.values(TYPES))];
const SITES = [
    [/(^|\.)(x|twitter)\.com$/i, "X"], [/(^|\.)instagram\.com$/i, "Instagram"], [/(^|\.)reddit\.com$/i, "Reddit"],
    [/(^|\.)linkedin\.com$/i, "LinkedIn"], [/(^|\.)(facebook\.com|fb\.com|fb\.watch)$/i, "Facebook"],
    [/(^|\.)(youtube\.com|youtu\.be)$/i, "YouTube"], [/(^|\.)threads\.(net|com)$/i, "Threads"], [/(^|\.)bsky\.app$/i, "Bluesky"],
    [/(^|\.)tiktok\.com$/i, "TikTok"], [/(^|\.)vk\.com$/i, "VK"], [/(^|\.)t\.me$/i, "Telegram"]
];
const label = (key, fallback) => globalThis.chrome?.i18n?.getMessage(key) || fallback;

function filename(title) {
    const safe = String(title).normalize("NFC").replace(/[\\/:*?"<>|#\[\]^\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim();
    let result = "";
    let bytes = 0;
    for (const character of safe) {
        bytes += encoder.encode(character).length;
        if (bytes > 160) break;
        result += character;
    }
    result = result.replace(/^[. ]+|[. ]+$/g, "") || "Post";
    return /^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i.test(result) ? "_" + result : result;
}

export function siteFolder(host) {
    host = host.replace(/^www\./i, "");
    return SITES.find(([pattern]) => pattern.test(host))?.[1] || filename(host);
}

// Pages decide which URLs end up in a post, so never let them aim the extension at the local network.
export function privateHost(hostname) {
    const host = hostname.replace(/^\[|\]$/g, "").toLowerCase();
    if (host === "localhost" || /\.(localhost|local|internal|home\.arpa)$/.test(host) || (!host.includes(".") && !host.includes(":"))) return true;
    const v4 = host.match(/^(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
    if (v4) {
        const [a, b] = [Number(v4[1]), Number(v4[2])];
        return a === 0 || a === 10 || a === 127 || (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) ||
            (a === 192 && b === 168) || (a === 100 && b >= 64 && b <= 127);
    }
    return host.includes(":") && (host === "::1" || host === "::" || /^f[cd]/.test(host) || /^fe[89ab]/.test(host) || host.startsWith("::ffff:"));
}

// Text from a page is not markup: keep tags from rendering as live HTML in Obsidian.
const escapeMarkup = text => text.replace(/<(?=[A-Za-z!/?])/g, "&lt;");

async function digest(text) {
    const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(text)));
    return [...bytes.slice(0, 10)].map(byte => byte.toString(16).padStart(2, "0")).join("");
}

function extensionOf(url) {
    const match = url.pathname.match(/\.(jpe?g|png|gif|webp|avif|heic|mp4|webm|mov)$/i) || url.searchParams.get("format")?.match(/^(jpe?g|png|gif|webp)$/i);
    return match ? match[1].toLowerCase().replace("jpeg", "jpg") : null;
}

async function existing(directory, base) {
    for (const extension of EXTENSIONS) {
        try {
            const handle = await directory.getFileHandle(base + "." + extension);
            if ((await handle.getFile()).size > 0) return base + "." + extension;
        } catch {}
    }
    return null;
}

// Files are named after a hash of their URL, so saving the same post twice reuses them.
async function download(directory, url, video, source) {
    if (privateHost(url.hostname) && url.origin !== source.origin) throw new Error("Blocked address");
    const base = await digest(url.href);
    const found = await existing(directory, base);
    if (found) return found;
    const response = await fetch(url, {credentials: "omit", redirect: "follow", signal: AbortSignal.timeout(video ? 240000 : 60000)});
    if (!response.ok || !response.body) throw new Error("HTTP " + response.status);
    const final = new URL(response.url || url.href);
    if (privateHost(final.hostname) && final.origin !== source.origin) throw new Error("Blocked address");
    const type = (response.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
    if (!/^(image|video)\//.test(type) && !/^(application|binary)\/octet-stream$/.test(type) || type === "image/svg+xml") {
        throw new Error("Not a photo or video");
    }
    const limit = LIMIT[video || type.startsWith("video/") ? "video" : "image"];
    if (Number(response.headers.get("content-length")) > limit) throw new Error("Too large");
    const name = base + "." + (TYPES[type] || extensionOf(url) || (video ? "mp4" : "jpg"));
    const handle = await directory.getFileHandle(name, {create: true});
    const writable = await handle.createWritable();
    let total = 0;
    try {
        await response.body.pipeThrough(new TransformStream({
            transform(chunk, controller) {
                total += chunk.byteLength;
                if (total > limit) controller.error(new Error("Too large"));
                else controller.enqueue(chunk);
            }
        })).pipeTo(writable);
        if (!total) throw new Error("Empty file");
    } catch (error) {
        await writable.abort().catch(() => {});
        await directory.removeEntry(name).catch(() => {});
        throw error;
    }
    return name;
}

function checkPost(post) {
    if (!post || typeof post.source !== "string" || typeof post.title !== "string" || typeof post.body !== "string") {
        throw new Error("Invalid post");
    }
    if (post.body.length > 2000000) throw new Error("Post is too long");
}

export async function writePost(root, post) {
    checkPost(post);
    const url = new URL(post.source);
    if (!["https:", "http:"].includes(url.protocol) || !url.hostname || url.username || url.password) throw new Error("Invalid source URL");
    const site = siteFolder(url.hostname);
    const directory = await root.getDirectoryHandle(site, {create: true});
    const title = filename(post.title);
    const parts = ["<" + url.href + ">"];
    const body = escapeMarkup(post.body.trim());
    if (body) parts.push(body);

    const items = [];
    for (const item of Array.isArray(post.media) ? post.media.slice(0, MAX_MEDIA) : []) {
        try {
            const media = new URL(item.url);
            if (["https:", "http:"].includes(media.protocol) && !media.username && !media.password) items.push({url: media, video: item.type === "video"});
        } catch {}
    }
    let failed = 0;
    if (items.length) {
        const attachments = await directory.getDirectoryHandle("attachments", {create: true});
        const lines = await Promise.all(items.map(async ({url: media, video}) => {
            try {
                return "![](attachments/" + await download(attachments, media, video, url) + ")";
            } catch {
                failed++;
                return video ? "[▶ " + label("videoLink", "Video") + "](<" + media.href + ">)" : "![](<" + media.href + ">)";
            }
        }));
        parts.push(...lines);
    }
    if (post.video === true) parts.push("[▶ " + label("streamVideo", "Video: open the original post") + "](<" + url.href + ">)");

    const content = parts.join("\n\n") + "\n";
    const size = encoder.encode(content).byteLength;
    // All service-worker requests for this folder share a lock, including saves from different tabs.
    return navigator.locks.request("post-saver-write", async () => {
        for (let index = 1; ; index++) {
            const name = title + (index === 1 ? "" : " (" + index + ")") + ".md";
            const path = site + "/" + name;
            try {
                const existing = await directory.getFileHandle(name);
                const file = await existing.getFile();
                if (file.size === size && await file.text() === content) return {created: false, path, failed};
                continue;
            } catch (error) {
                if (error.name === "TypeMismatchError") continue;
                if (error.name !== "NotFoundError") throw error;
            }
            const handle = await directory.getFileHandle(name, {create: true});
            const stream = await handle.createWritable({mode: "exclusive"});
            try {
                if ((await handle.getFile()).size > 0) {
                    await stream.abort();
                    continue;
                }
                await stream.write(content);
                await stream.close();
            } catch (error) {
                await stream.abort().catch(() => {});
                throw error;
            }
            return {created: true, path, failed};
        }
    });
}
