// Loads the extension's own message files so the language can be switched without
// changing Chrome's UI language (chrome.i18n always follows the browser).
const cache = new Map();

export async function messages(language) {
    if (!cache.has(language)) {
        cache.set(language, fetch(chrome.runtime.getURL(`_locales/${language}/messages.json`))
            .then(response => response.json()).catch(() => ({})));
    }
    const table = await cache.get(language);
    return (key, substitutions = []) => {
        const entry = table[key];
        if (!entry) return chrome.i18n.getMessage(key, substitutions) || "";
        let text = entry.message;
        for (const [name, placeholder] of Object.entries(entry.placeholders || {})) {
            const index = Number(placeholder.content.replace("$", "")) - 1;
            text = text.replaceAll("$" + name.toUpperCase() + "$", substitutions[index] ?? "");
        }
        return text;
    };
}
