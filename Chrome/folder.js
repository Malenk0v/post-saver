async function transaction(mode, operation) {
    const database = await new Promise((resolve, reject) => {
        const open = indexedDB.open("post-saver", 1);
        open.onupgradeneeded = () => open.result.createObjectStore("settings");
        open.onerror = () => reject(open.error);
        open.onsuccess = () => resolve(open.result);
    });
    try {
        return await new Promise((resolve, reject) => {
            const tx = database.transaction("settings", mode);
            const request = operation(tx.objectStore("settings"));
            tx.oncomplete = () => resolve(request.result);
            tx.onabort = () => reject(tx.error || new Error("Folder settings could not be saved."));
        });
    } finally { database.close(); }
}
export const readFolder = () => transaction("readonly", store => store.get("folder"));
export const storeFolder = folder => transaction("readwrite", store => store.put(folder, "folder"));

// The interface language is chosen in the tour. English unless the person picks another.
export const LANGUAGES = ["en", "ru"];
export const readLanguage = async () => {
    const value = await transaction("readonly", store => store.get("language"));
    return LANGUAGES.includes(value) ? value : "en";
};
export const storeLanguage = language => transaction("readwrite", store => store.put(LANGUAGES.includes(language) ? language : "en", "language"));
