import {readFolder, readLanguage} from "./folder.js";
import {messages} from "./i18n.js";
import {writePost} from "./writer.js";

const translator = async () => messages(await readLanguage());

async function createMenu() {
    const t = await translator();
    await chrome.contextMenus.removeAll();
    chrome.contextMenus.create({
        id: "save-post", title: t("menu"), contexts: ["page", "selection", "link", "image", "video", "frame"],
        documentUrlPatterns: ["http://*/*", "https://*/*"]
    });
}

chrome.runtime.onInstalled.addListener(({reason}) => {
    createMenu();
    if (reason === "install") chrome.runtime.openOptionsPage();
});
chrome.runtime.onStartup.addListener(createMenu);
chrome.action.onClicked.addListener(() => chrome.runtime.openOptionsPage());
chrome.contextMenus.onClicked.addListener(async (info, tab) => {
    if (info.menuItemId !== "save-post" || tab?.id == null) return;
    const lang = await readLanguage();
    chrome.tabs.sendMessage(tab.id, {name: "capture", srcUrl: info.srcUrl, lang}, {frameId: info.frameId ?? 0}).catch(async () => {
        const t = await messages(lang);
        await chrome.action.setBadgeText({tabId: tab.id, text: "!"});
        await chrome.action.setTitle({tabId: tab.id, title: t("reload")});
    });
});

chrome.runtime.onMessage.addListener((message, sender, reply) => {
    if (sender.id !== chrome.runtime.id) return;
    // The settings page announces a new language so the menu follows it at once.
    if (message.name === "language-changed" && sender.url?.startsWith(chrome.runtime.getURL(""))) {
        createMenu().then(() => reply(true));
        return true;
    }
    if (!sender.tab || message.name !== "write-post") return;
    save(message.post).then(result => {
        if (!result.failed) {
            chrome.action.setBadgeText({tabId: sender.tab.id, text: ""}).catch(() => {});
            chrome.action.setTitle({tabId: sender.tab.id, title: result.title}).catch(() => {});
        }
        reply(result);
    });
    return true;
});

async function save(post) {
    const t = await translator();
    try {
        const root = await readFolder();
        if (!root || await root.queryPermission({mode: "readwrite"}) !== "granted") {
            await chrome.runtime.openOptionsPage();
            throw new Error(t("needFolder"));
        }
        const result = await writePost(root, post, {video: t("videoLink"), stream: t("streamVideo")});
        const text = t(result.created ? "saved" : "duplicate") + " · " + root.name + "/" + result.path;
        return {failed: false, title: t("options"), text: result.failed ? text + " · " + t("mediaFailed", [String(result.failed)]) : text};
    } catch (error) {
        return {failed: true, text: t("failed") + " · " + error.message};
    }
}
