import { readFolder, storeFolder } from "./folder.js";

const t = chrome.i18n.getMessage;
const el = id => document.getElementById(id);
document.documentElement.lang = chrome.i18n.getUILanguage();
for (const id of ["intro", "destination", "choose", "restore"]) el(id).textContent = t(id);
let folder;

async function refresh() {
    folder = await readFolder();
    el("folder").textContent = folder?.name || t("none");
    el("restore").hidden = !folder || await folder.queryPermission({mode: "readwrite"}) === "granted";
}

el("choose").onclick = async () => {
    try {
        const chosen = await window.showDirectoryPicker({id: "post-saver", mode: "readwrite", startIn: folder || "documents"});
        await storeFolder(chosen);
        await refresh();
        el("status").textContent = t("ready");
    } catch (error) {
        if (error.name !== "AbortError") el("status").textContent = error.message;
    }
};

el("restore").onclick = async () => {
    try {
        const granted = await folder.requestPermission({mode: "readwrite"});
        await refresh();
        el("status").textContent = granted === "granted" ? t("ready") : t("needFolder");
    } catch (error) { el("status").textContent = error.message; }
};
refresh().catch(error => { el("status").textContent = error.message; });
