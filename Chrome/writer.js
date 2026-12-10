const encoder = new TextEncoder();

function filename(title) {
    const safe = title.normalize("NFC").replace(/[\\/:*?"<>|#\[\]^\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim();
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

export async function writePost(root, post) {
    const url = new URL(post.source);
    if (!["https:", "http:"].includes(url.protocol) || !url.hostname || url.username || url.password) throw new Error("Invalid source URL");
    const host = url.hostname.replace(/^www\./i, "");
    const site = /(^|\.)(x|twitter)\.com$/i.test(host) ? "X" : filename(host);
    const directory = await root.getDirectoryHandle(site, {create: true});
    const title = filename(post.title);
    const parts = ["<" + url.href + ">"];
    if (post.body.trim()) parts.push(post.body.trim());
    for (const raw of post.images) {
        const image = new URL(raw);
        if (image.protocol === "https:" && image.hostname === "pbs.twimg.com") parts.push("![Image](<" + image.href + ">)");
    }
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
                if (file.size === size && await file.text() === content) return {created: false, path};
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
            return {created: true, path};
        }
    });
}
