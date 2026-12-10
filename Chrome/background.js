import {readFolder} from "./folder.js";
import {writePost} from "./writer.js";

const t = chrome.i18n.getMessage;
chrome.runtime.onInstalled.addListener(({reason}) => {
    chrome.contextMenus.removeAll(() => chrome.contextMenus.create({
        id: "save-post", title: t("menu"), contexts: ["page", "selection", "link", "image", "video", "frame"],
        documentUrlPatterns: ["http://*/*", "https://*/*"]
    }));
    if (reason === "install") chrome.runtime.openOptionsPage();
});
chrome.action.onClicked.addListener(() => chrome.runtime.openOptionsPage());
chrome.contextMenus.onClicked.addListener((info, tab) => {
    if (info.menuItemId !== "save-post" || tab?.id == null) return;
    chrome.tabs.sendMessage(tab.id, {name: "capture", srcUrl: info.srcUrl}, {frameId: info.frameId ?? 0}).catch(async () => {
        await chrome.action.setBadgeText({tabId: tab.id, text: "!"});
        await chrome.action.setTitle({tabId: tab.id, title: t("reload")});
    });
});

chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (sender.id !== chrome.runtime.id || !sender.tab || message.name !== "write-post") return;
    save(message.post).then(result => {
        if (!result.failed) {
            chrome.action.setBadgeText({tabId: sender.tab.id, text: ""}).catch(() => {});
            chrome.action.setTitle({tabId: sender.tab.id, title: t("options")}).catch(() => {});
        }
        reply(result);
    });
    return true;
});

async function save(post) {
    try {
        const root = await readFolder();
        if (!root || await root.queryPermission({mode: "readwrite"}) !== "granted") {
            await chrome.runtime.openOptionsPage();
            throw new Error(t("needFolder"));
        }
        const result = await writePost(root, post);
        const text = t(result.created ? "saved" : "duplicate") + " · " + root.name + "/" + result.path;
        return {failed: false, text: result.failed ? text + " · " + t("mediaFailed", [String(result.failed)]) : text};
    } catch (error) {
        return {failed: true, text: t("failed") + " · " + error.message};
    }
}
