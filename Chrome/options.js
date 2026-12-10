import { readFolder, storeFolder, readLanguage, storeLanguage } from "./folder.js";
import { messages } from "./i18n.js";

let translate = key => key;
const t = (key, fallback = "") => translate(key) || fallback;
const el = id => document.getElementById(id);
const DONE_KEY = "post-saver-tour-done";

async function applyLanguage(language) {
    translate = await messages(language);
    document.documentElement.lang = language;
    for (const node of document.querySelectorAll("[data-i18n]")) node.textContent = t(node.dataset.i18n);
    for (const node of document.querySelectorAll("[data-i18n-label]")) node.setAttribute("aria-label", t(node.dataset.i18nLabel));
    for (const button of document.querySelectorAll("[data-lang]")) {
        button.setAttribute("aria-checked", String(button.dataset.lang === language));
    }
    el("restore").textContent = t("restore");
    if (folder !== undefined) {
        el("folder").textContent = folder?.name || t("none");
        el("choose").textContent = t(folder ? "change" : "choose");
        if (el("status").textContent) el("status").textContent = permitted ? t("ready") : "";
        updateNav();
    }
}

for (const button of document.querySelectorAll("[data-lang]")) {
    button.onclick = async () => {
        await storeLanguage(button.dataset.lang);
        await applyLanguage(button.dataset.lang);
        chrome.runtime.sendMessage({name: "language-changed"}).catch(() => {});
    };
}

let folder;
let permitted = false;

async function refresh() {
    folder = await readFolder();
    permitted = !!folder && await folder.queryPermission({mode: "readwrite"}) === "granted";
    el("folder").textContent = folder?.name || t("none");
    el("folderCard").classList.toggle("ready", permitted);
    el("choose").textContent = t(folder ? "change" : "choose", t("choose"));
    el("restore").hidden = !folder || permitted;
    updateNav();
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

// ---------- Tour ----------

const steps = [...document.querySelectorAll(".step")];
let index = 0;

for (let i = 0; i < steps.length; i++) el("dots").append(document.createElement("li"));

function updateNav() {
    const step = steps[index].dataset.step;
    el("back").style.visibility = index === 0 ? "hidden" : "visible";
    el("skip").hidden = step === "done" || step === "folder";
    el("next").textContent = t(index === 0 ? "start" : step === "done" ? "finish" : step === "folder" && !permitted ? "chooseFirst" : "next");
    el("next").disabled = step === "folder" && !permitted;
    [...el("dots").children].forEach((dot, i) => dot.classList.toggle("on", i <= index));
}

function show(next, direction = 1) {
    index = Math.max(0, Math.min(steps.length - 1, next));
    if (steps[index].dataset.step === "folder") el("folderSlot").append(el("folderCard"));
    steps.forEach((step, i) => {
        step.classList.toggle("active", i === index);
        step.classList.toggle("before", i < index);
        step.setAttribute("aria-hidden", String(i !== index));
        step.inert = i !== index;
    });
    document.body.dataset.direction = direction > 0 ? "forward" : "back";
    updateNav();
    if (steps[index].dataset.step === "folder" && !permitted) el("choose").focus({preventScroll: true});
}

function finishTour() {
    localStorage.setItem(DONE_KEY, "1");
    openSettings();
}

function openSettings() {
    el("tour").hidden = true;
    el("dots").hidden = true;
    el("settings").hidden = false;
    el("settings").insertBefore(el("folderCard"), el("tourAgain").parentElement);
}

function openTour() {
    el("settings").hidden = true;
    el("tour").hidden = false;
    el("dots").hidden = false;
    show(0);
}

el("next").onclick = () => steps[index].dataset.step === "done" ? finishTour() : show(index + 1);
el("back").onclick = () => show(index - 1, -1);
el("skip").onclick = () => show(steps.findIndex(step => step.dataset.step === "folder"));
el("tourAgain").onclick = openTour;

document.addEventListener("keydown", event => {
    if (el("tour").hidden || event.target.closest?.("button") && event.key === "Enter") return;
    if (event.key === "ArrowRight" && !el("next").disabled) el("next").click();
    if (event.key === "ArrowLeft" && index > 0) el("back").click();
});

applyLanguage("en").then(readLanguage).then(applyLanguage).then(refresh).then(() => {
    // Show the tour on first run, and again whenever no usable folder is set.
    if (localStorage.getItem(DONE_KEY) && folder) openSettings();
    else show(0);
}).catch(error => {
    show(0);
    el("status").textContent = error.message;
});
