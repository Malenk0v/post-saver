// Run with Node 22+ and a disposable desktop Chrome profile. The picker is stubbed
// with real OPFS directory handles so the test never needs access to personal files.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {createServer} from "node:http";
import {mkdtemp, rm} from "node:fs/promises";
import {tmpdir} from "node:os";
import {join, resolve} from "node:path";
import {once} from "node:events";
import {setTimeout as delay} from "node:timers/promises";

const [browser, extension] = process.argv.slice(2);
if (!browser || !extension) throw new Error("Usage: node Tests/chrome-smoke.mjs CHROME_EXECUTABLE UNPACKED_EXTENSION");
const profile = await mkdtemp(join(tmpdir(), "post-saver-chrome-"));
const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==", "base64");
const server = createServer((request, response) => {
    if (request.url === "/pic.png") {
        response.writeHead(200, {"content-type": "image/png"});
        return response.end(png);
    }
    response.writeHead(200, {"content-type": "text/html; charset=utf-8"});
    response.end('<article>Another post</article><article><h2><a href="/note">Folder test</a></h2><p id="target">Keep this text.</p>' +
        '<img src="/pic.png" width="300" height="200"></article>');
});
server.listen(0, "127.0.0.1");
await once(server, "listening");
const url = "http://127.0.0.1:" + server.address().port + "/feed";
const proc = spawn(browser, ["--headless", "--no-first-run", "--disable-background-networking", "--remote-debugging-pipe",
    "--enable-unsafe-extension-debugging", "--user-data-dir=" + profile, "about:blank"], {stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"]});
const pending = new Map();
let next = 0, buffer = "";
proc.stdio[4].setEncoding("utf8");
proc.stdio[4].on("data", chunk => {
    buffer += chunk;
    const messages = buffer.split("\0");
    buffer = messages.pop();
    for (const text of messages) {
        const event = JSON.parse(text);
        pending.get(event.id)?.(event);
    }
});
function call(method, params = {}, sessionId) {
    const id = ++next;
    return new Promise((yes, no) => {
        const timer = setTimeout(() => { pending.delete(id); no(new Error("Timeout: " + method)); }, 15000);
        pending.set(id, event => {
            clearTimeout(timer);
            pending.delete(id);
            event.error ? no(new Error(event.error.message)) : yes(event.result);
        });
        proc.stdio[3].write(JSON.stringify({id, method, params, sessionId}) + "\0");
    });
}
async function evaluate(session, expression) {
    const result = await call("Runtime.evaluate", {expression, returnByValue: true, awaitPromise: true, userGesture: true}, session);
    if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description || result.exceptionDetails.text);
    return result.result.value;
}
async function page(address) {
    for (let i = 0; i < 100; i++) {
        const {targetInfos} = await call("Target.getTargets");
        const target = targetInfos.find(t => t.type === "page" && t.url === address);
        if (target) {
            const {sessionId} = await call("Target.attachToTarget", {targetId: target.targetId, flatten: true});
            for (let j = 0; j < 100; j++) {
                if (await evaluate(sessionId, "document.readyState === 'complete'")) return sessionId;
                await delay(50);
            }
        }
        await delay(50);
    }
    throw new Error("Page did not load: " + address);
}
try {
    const {id} = await call("Extensions.loadUnpacked", {path: resolve(extension)});
    const options = await page("chrome-extension://" + id + "/options.html");
    const tabId = await evaluate(options, "chrome.tabs.create({url:" + JSON.stringify(url) + "}).then(t => t.id)");
    const fixture = await page(url);
    async function clickMenu() {
        await evaluate(fixture, "document.getElementById('target').dispatchEvent(new MouseEvent('contextmenu', {bubbles:true}))");
        return evaluate(options, "chrome.tabs.sendMessage(" + tabId + ", {name:'capture'}, {frameId:0})");
    }
    assert.equal((await clickMenu()).failed, true);
    for (const folder of ["First folder", "Second folder"]) {
        await evaluate(options, `(async () => {
            window.showDirectoryPicker = async () => (await navigator.storage.getDirectory()).getDirectoryHandle(${JSON.stringify(folder)}, {create:true});
            await document.getElementById('choose').onclick();
        })()`);
        assert.equal(await evaluate(options, "document.getElementById('folder').textContent"), folder);
        assert.equal((await clickMenu()).failed, false);
        assert.equal((await clickMenu()).failed, false);
        const file = await evaluate(options, `(async () => {
            const root = await (await navigator.storage.getDirectory()).getDirectoryHandle(${JSON.stringify(folder)});
            const site = await root.getDirectoryHandle('127.0.0.1');
            const names = []; for await (const key of site.keys()) names.push(key);
            const media = []; for await (const key of (await site.getDirectoryHandle('attachments')).keys()) media.push(key);
            return [names.sort(), await (await (await site.getFileHandle('Folder test.md')).getFile()).text(), media];
        })()`);
        assert.deepEqual(file[0], ["Folder test.md", "attachments"]);
        assert.ok(file[1].includes("/note>") && file[1].includes("Keep this text.") && !file[1].includes("Another post"));
        assert.equal(file[2].length, 1);
        assert.ok(file[2][0].endsWith(".png") && file[1].includes("![](attachments/" + file[2][0] + ")"), file[1]);
    }
    // Switching the language in settings changes the extension's own messages.
    await evaluate(options, "document.querySelector('[data-lang=ru]').click()");
    await delay(300);
    assert.equal(await evaluate(options, "document.documentElement.lang"), "ru");
    const russian = await clickMenu();
    assert.ok(russian.text.startsWith("Уже сохранено"), russian.text);
    console.log("OK — installed Chrome extension, settings UI, capture, service worker, real file handles, photo download, duplicate, destination change, language switch");
} finally {
    await call("Browser.close").catch(() => proc.kill());
    if (proc.exitCode === null && proc.signalCode === null) await once(proc, "exit");
    server.close();
    await rm(profile, {recursive:true, force:true, maxRetries:3});
}
