(() => {
    "use strict";

    const isX = host => /(^|\.)(x|twitter)\.com$/i.test(host);
    const clean = text => (text || "").replace(/\r\n?/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
    const normalizeTitle = text => clean(text).replace(/\s+/g, " ").slice(0, 160);
    const russian = navigator.language.toLowerCase().startsWith("ru");
    const ui = (english, ru) => russian ? ru : english;
    const safariAPI = globalThis.safari?.extension ? globalThis.safari : null;
    let click;
    let notice;

    function webURL(raw) {
        if (!raw) return null;
        try {
            const url = new URL(raw, document.baseURI);
            return /^https?:$/.test(url.protocol) && !url.username && !url.password ? url : null;
        } catch {
            return null;
        }
    }

    function statusURL(raw) {
        const url = webURL(raw);
        const match = url && isX(url.hostname) && url.pathname.match(/^\/([\w]+|i\/web)\/status\/(\d+)(?:\/|$)/);
        return match ? "https://x.com/" + match[1] + "/status/" + match[2] : null;
    }

    function tweetURL(article) {
        for (const time of article.querySelectorAll("a[href] time")) {
            if (time.closest("article") !== article) continue;
            const url = statusURL(time.closest("a").href);
            if (url) return url;
        }
        return null;
    }

    function captureTweet(target, selected) {
        const detailURL = statusURL(location.href);
        const clicked = target.closest("article");
        const article = clicked || (detailURL && [...document.querySelectorAll("article")].find(node => tweetURL(node) === detailURL));
        const source = article ? tweetURL(article) : statusURL(target.closest("a[href]")?.href);
        if (!source) throw new Error(ui("Right-click inside an X post or on its timestamp.", "Нажмите правой кнопкой внутри нужного поста в X или на его дату."));

        const author = source.split("/")[3];
        const textNode = article?.querySelector('[data-testid="tweetText"]');
        let body = selected || "";
        if (!body && textNode && textNode.closest("article") === article) {
            // X renders emoji as images alongside ordinary text nodes.
            const copy = textNode.cloneNode(true);
            for (const img of copy.querySelectorAll("img[alt]")) img.replaceWith(img.alt);
            for (const br of copy.querySelectorAll("br")) br.replaceWith("\n");
            body = clean(copy.textContent);
        }
        const images = [];
        if (article && !selected) {
            for (const img of article.querySelectorAll('[data-testid="tweetPhoto"] img')) {
                const url = webURL(img.currentSrc || img.src);
                if (img.closest("article") === article && url?.hostname === "pbs.twimg.com") images.push(url.href);
            }
        }
        const title = normalizeTitle(body.split("\n")[0]) || ui("Post ", "Пост ") + (author === "i" ? "X" : "@" + author) + " " + source.split("/").pop();
        return { source, title, body, images: [...new Set(images)] };
    }

    function capturePage(target, selected) {
        const article = target.closest("article, [role=article], .h-entry, [itemtype$='/BlogPosting']");
        let source = webURL(location.href);
        const ownLink = article?.querySelector("a[rel~=bookmark], a.u-url") ||
            article?.querySelector("time")?.closest("a[href]") ||
            article?.querySelector("h1 a[href], h2 a[href], h3 a[href]");
        const canonical = webURL(ownLink?.href) || webURL(document.querySelector("link[rel~=canonical]")?.href);
        if (canonical?.origin === source.origin) source = canonical;
        const heading = article?.querySelector("h1, h2, h3, .p-name")?.innerText;
        const root = article || document.querySelector("main, [role=main]") || document.body;
        const content = root?.querySelector("[itemprop=articleBody], .entry-content, .e-content, .post-content") || root;
        const body = selected || clean(content?.innerText);
        const title = normalizeTitle(heading || (article && body.split("\n")[0]) || document.title || source.hostname);
        return { source: source.href, title, body, images: [] };
    }

    function showNotice(message, failed) {
        notice?.remove();
        const host = document.createElement("div");
        const box = document.createElement("div");
        box.textContent = message;
        box.setAttribute("role", failed ? "alert" : "status");
        box.style.cssText = "font: 14px/1.45 -apple-system, sans-serif;color:white;background:#262626;padding:12px 16px;border-radius:10px;box-shadow:0 4px 16px #0004;overflow-wrap:anywhere;";
        host.style.cssText = "all:initial;position:fixed;z-index:2147483647;bottom:20px;right:20px;max-width:min(380px,90vw);pointer-events:none;";
        host.attachShadow({ mode: "closed" }).append(box);
        document.documentElement.append(host);
        notice = host;
        setTimeout(() => host.remove(), failed ? 8500 : 4500);
    }

    document.addEventListener("contextmenu", event => {
        click = null;
        const target = event.composedPath().find(node => node instanceof Element);
        if (!target || !webURL(location.href) || target.closest("input, textarea") || target.isContentEditable) return;
        const selection = window.getSelection();
        const selected = selection?.rangeCount && selection.getRangeAt(0).intersectsNode(target) ? clean(selection.toString()) : "";
        const token = Array.from(crypto.getRandomValues(new Uint32Array(4))).join("-");
        click = { target, selected, token, href: location.href };
        safariAPI?.extension.setContextMenuEventUserInfo(event, { token });
    }, true);

    function capture() {
        if (!click) throw new Error(ui("Right-click the post again.", "Нажмите на пост правой кнопкой ещё раз."));
        const { target, selected, href } = click;
        click = null;
        if (!target.isConnected || href !== location.href) {
            throw new Error(ui("The page changed. Select the post again.", "Страница изменилась. Выберите пост ещё раз."));
        }
        const post = isX(location.hostname) ? captureTweet(target, selected) : capturePage(target, selected);
        if (post.body.length > 500000) throw new Error(ui("Select a shorter passage to save.", "Выделите более короткий фрагмент."));
        return post;
    }

    if (safariAPI) {
        safariAPI.self.addEventListener("message", event => {
            if (event.name === "save-result" && window === window.top) showNotice(event.message.text, event.message.failed);
            if (event.name !== "capture" || !click || click.token !== event.message.token) return;
            try { safariAPI.extension.dispatchMessage("write-post", capture()); }
            catch (error) { showNotice(error.message, true); }
        });
    } else {
        chrome.runtime.onMessage.addListener((message, sender, reply) => {
            if (sender.id !== chrome.runtime.id) return;
            if (message.name === "save-result") showNotice(message.text, message.failed);
            if (message.name === "capture") {
                try {
                    const post = capture();
                    chrome.runtime.sendMessage({name: "write-post", post}).then(result => {
                        showNotice(result.text, result.failed);
                        reply(result);
                    }).catch(error => { showNotice(error.message, true); reply({failed: true}); });
                } catch (error) {
                    showNotice(error.message, true);
                    reply({failed: true, text: error.message});
                }
                return true;
            }
        });
    }
})();
