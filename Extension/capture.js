(() => {
    "use strict";

    const MAX_MEDIA = 30;
    const clean = text => (text || "").replace(/\r\n?/g, "\n").replace(/[ \t ]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
    // Slice by code points so a title never ends in half of an emoji.
    const normalizeTitle = text => Array.from(clean(text).replace(/\s+/g, " ")).slice(0, 160).join("");
    // The extension passes the language chosen in its settings with every capture request.
    let language = "en";
    const ui = (english, ru) => language === "ru" ? ru : english;
    const safariAPI = globalThis.safari?.extension ? globalThis.safari : null;
    const hostIs = (host, ...domains) => domains.some(domain => host === domain || host.endsWith("." + domain));
    let click;
    let notice;

    function platformOf(host) {
        host = host.toLowerCase();
        if (hostIs(host, "x.com", "twitter.com")) return "x";
        if (hostIs(host, "instagram.com")) return "instagram";
        if (hostIs(host, "reddit.com")) return "reddit";
        if (hostIs(host, "linkedin.com")) return "linkedin";
        if (hostIs(host, "facebook.com")) return "facebook";
        if (hostIs(host, "youtube.com")) return "youtube";
        return "web";
    }

    function webURL(raw) {
        if (!raw || typeof raw !== "string") return null;
        try {
            const url = new URL(raw.trim(), document.baseURI);
            return /^https?:$/.test(url.protocol) && !url.username && !url.password ? url : null;
        } catch {
            return null;
        }
    }

    // Removes share and tracking parameters so the same post keeps the same link.
    const TRACKING = /^(utm_\w+|fbclid|gclid|igsh|igshid|mibextid|si|ref|ref_src|ref_url|__cft__.*|__tn__|rdt|share_id|feature|pp|ebp)$/i;
    function tidy(url) {
        const copy = new URL(url.href);
        copy.hash = "";
        for (const key of [...copy.searchParams.keys()]) if (TRACKING.test(key)) copy.searchParams.delete(key);
        return copy;
    }

    const siteKey = host => host.toLowerCase().split(".").slice(-2).join(".");
    const sameSite = url => siteKey(url.hostname) === siteKey(location.hostname);

    // closest() that also climbs out of open shadow roots (Reddit, YouTube).
    function closest(node, selector) {
        for (let element = node; element;) {
            const found = element.closest?.(selector);
            if (found) return found;
            const root = element.getRootNode?.();
            element = root instanceof ShadowRoot ? root.host : null;
        }
        return null;
    }

    // Text of a post fragment that keeps emoji drawn as images and paragraph breaks.
    function textOf(node) {
        if (!node) return "";
        const copy = node.cloneNode(true);
        for (const junk of copy.querySelectorAll("script, style, noscript, button, [role=button], svg")) junk.remove();
        for (const img of copy.querySelectorAll("img[alt]")) img.replaceWith(img.alt);
        for (const br of copy.querySelectorAll("br")) br.replaceWith("\n");
        for (const block of copy.querySelectorAll("p, div, li, h1, h2, h3, h4, h5, h6, blockquote, pre")) block.append("\n");
        return clean(copy.textContent);
    }

    // Picks the largest candidate from srcset, falling back to lazy-load attributes.
    function bestImage(img) {
        let best = img.currentSrc || img.getAttribute("src") || img.getAttribute("data-src") || img.getAttribute("data-lazy-src");
        let bestSize = 0;
        for (const part of (img.getAttribute("srcset") || img.getAttribute("data-srcset") || "").split(/,\s+/)) {
            const [candidate, descriptor = ""] = part.trim().split(/\s+/);
            const size = parseFloat(descriptor) || 1;
            if (candidate && size >= bestSize) {
                best = candidate;
                bestSize = size;
            }
        }
        const url = webURL(best);
        if (!url) return null;
        if (url.hostname === "pbs.twimg.com" && url.pathname.startsWith("/media/")) url.searchParams.set("name", "orig");
        if (url.hostname === "preview.redd.it") return new URL("https://i.redd.it" + url.pathname);
        return url;
    }

    const AVATAR = /avatar|profile (picture|photo)|аватар|фото профиля/i;
    function usefulImage(img) {
        const src = img.currentSrc || img.getAttribute("src") || img.getAttribute("data-src") || "";
        if (!src || /^data:/i.test(src) || /\.svg(\?|$)/i.test(src) || /emoji/i.test(src)) return false;
        if (AVATAR.test(img.alt || "") || img.closest("[data-testid^='UserAvatar'], [class*='avatar' i], [class*='EntityPhoto' i]")) return false;
        const small = (width, height) => width < 48 && height < 48;
        const rect = img.getBoundingClientRect();
        if (rect.width || rect.height) return !small(rect.width, rect.height);
        // Hidden carousel slides have no layout box, so judge them by the decoded size.
        return !(img.naturalWidth && small(img.naturalWidth, img.naturalHeight));
    }

    function mediaCollector() {
        const media = [];
        const seen = new Set();
        let stream = false;
        return {
            media,
            get stream() { return stream; },
            add(type, raw) {
                const url = raw instanceof URL ? raw : webURL(raw);
                if (!url || seen.has(url.href) || media.length >= MAX_MEDIA) return;
                seen.add(url.href);
                media.push({type, url: url.href});
            },
            scan(container, exclude) {
                if (!container) return;
                for (const element of container.querySelectorAll("img, video")) {
                    if (exclude && element.closest(exclude)) continue;
                    if (element.tagName === "VIDEO") this.video(element);
                    else if (usefulImage(element)) {
                        this.add("image", bestImage(element));
                    }
                }
            },
            video(element) {
                const sources = [element.currentSrc, element.getAttribute("src"),
                    ...[...element.querySelectorAll("source")].map(source => source.getAttribute("src"))];
                // Streams (blob:, HLS, DASH) cannot be saved as one file; keep their poster instead.
                const direct = sources.map(webURL).find(url => url && !/\.(m3u8|mpd)$/i.test(url.pathname));
                if (direct) this.add("video", direct);
                else {
                    stream = true;
                    this.add("image", element.getAttribute("poster"));
                }
            },
            markStream() { stream = true; }
        };
    }

    const PERMALINK = /\/status(es)?\/\d+|\/p\/[\w-]+|\/reels?\/[\w-]+|\/tv\/[\w-]+|\/comments\/\w+|\/feed\/update\/urn:li:|\/posts\/|\/permalink|story_fbid=|\/videos\/\d+|\/watch\?v=|\/shorts\/[\w-]+|\/post\/[\w-]+|\/photo|\/video\/\d+/i;
    const isPermalink = url => PERMALINK.test(url.pathname + url.search);

    function findPermalink(container) {
        if (!container) return null;
        const candidates = [
            container.querySelector("a[href] time")?.closest("a"),
            container.querySelector("a[rel~=bookmark], a.u-url"),
            ...[...container.querySelectorAll("a[href]")].filter(link => {
                const url = webURL(link.href);
                return url && isPermalink(url);
            })
        ];
        for (const link of candidates) {
            const url = webURL(link?.href);
            if (url && sameSite(url) && isPermalink(url)) return tidy(url);
        }
        return null;
    }

    function pageSource() {
        const here = tidy(webURL(location.href));
        if (isPermalink(here)) return here;
        const canonical = webURL(document.querySelector("link[rel~=canonical]")?.href);
        return canonical?.origin === here.origin ? tidy(canonical) : here;
    }

    // Tab titles often start with an unread counter, e.g. "(106) YouTube".
    const pageTitle = () => document.title.replace(/^\(\d+\+?\)\s*/, "");

    // Everything under the cursor, top to bottom. Hover previews and transparent overlays
    // (YouTube, Instagram) sit above the post, so the post itself is further down this list.
    function underCursor(target, x, y) {
        if (!x && !y) return [];
        return document.elementsFromPoint(x, y).filter(element => element !== target && !element.contains(target)).slice(0, 12);
    }

    const meta = name => document.querySelector(`meta[property="${name}"], meta[name="${name}"]`)?.content || "";

    // ---------- X ----------

    function statusURL(raw) {
        const url = webURL(raw);
        const match = url && hostIs(url.hostname.toLowerCase(), "x.com", "twitter.com") &&
            url.pathname.match(/^\/([\w]+|i\/web)\/status\/(\d+)(?:\/|$)/);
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

    function captureX(target, selected, media) {
        const detailURL = statusURL(location.href);
        const clicked = target.closest("article");
        const article = clicked || (detailURL && [...document.querySelectorAll("article")].find(node => tweetURL(node) === detailURL));
        const source = article ? tweetURL(article) : statusURL(target.closest("a[href]")?.href);
        if (!source) return null;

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
        if (article && !selected) media.scan(article, "[data-testid^='UserAvatar']");
        const title = normalizeTitle(body.split("\n")[0]) || ui("Post ", "Пост ") + (author === "i" ? "X" : "@" + author) + " " + source.split("/").pop();
        return {source, title, body};
    }

    // ---------- YouTube ----------

    function youtubeID(url) {
        if (!url) return null;
        const v = url.searchParams.get("v");
        if (v) return v;
        return url.pathname.match(/^\/(?:shorts|live|embed)\/([\w-]{6,})/)?.[1] || null;
    }

    function youtubeLink(id, shorts) {
        return shorts ? "https://www.youtube.com/shorts/" + id : "https://www.youtube.com/watch?v=" + id;
    }

    // The collapsed description is cut short; the full text ships in the page's player data.
    function youtubeDescription(id) {
        const pattern = new RegExp('"videoDetails":\\{"videoId":"' + id.replace(/[^\w-]/g, "") + '".*?"shortDescription":"((?:[^"\\\\]|\\\\.)*)"');
        for (const script of document.querySelectorAll("script:not([src])")) {
            const match = script.textContent.includes("shortDescription") && script.textContent.match(pattern);
            if (match) {
                try { return clean(JSON.parse('"' + match[1] + '"')); } catch { return ""; }
            }
        }
        return "";
    }

    const YT_ITEMS = "ytd-rich-item-renderer, ytd-video-renderer, ytd-compact-video-renderer, ytd-grid-video-renderer, " +
        "ytd-playlist-video-renderer, ytd-playlist-panel-video-renderer, ytd-reel-item-renderer, ytm-shorts-lockup-view-model, " +
        "yt-lockup-view-model, ytd-end-screen-renderer .ytp-videowall-still";

    function captureYouTube(target, selected, media) {
        const item = closest(target, YT_ITEMS);
        if (item) {
            const link = item.querySelector("a#video-title-link, a#video-title, a#thumbnail[href], a[href*='/watch?v='], a[href*='/shorts/']");
            const url = webURL(link?.href);
            const id = youtubeID(url);
            if (id) {
                const shorts = url.pathname.startsWith("/shorts/");
                const heading = item.querySelector("#video-title, h3, [class*='title' i]");
                const title = clean(heading?.textContent || link.title || link.getAttribute("aria-label"));
                const channel = clean(item.querySelector("#channel-name a, ytd-channel-name a, [class*='metadata'] a")?.textContent);
                media.add("image", "https://i.ytimg.com/vi/" + id + "/hqdefault.jpg");
                media.markStream();
                return {source: youtubeLink(id, shorts), title: normalizeTitle(title), body: selected || clean([title, channel].filter(Boolean).join("\n"))};
            }
        }
        const here = webURL(location.href);
        const id = /^\/(watch|shorts|live)/.test(here.pathname) && youtubeID(here);
        if (!id) return null;
        const shorts = here.pathname.startsWith("/shorts/");
        const title = clean(document.querySelector("ytd-watch-metadata h1, h1.ytd-watch-metadata, #title h1, ytd-reel-video-renderer[is-active] h2")?.textContent) ||
            meta("og:title") || pageTitle().replace(/ - YouTube$/, "");
        const channel = clean(document.querySelector("ytd-watch-metadata #owner ytd-channel-name a, ytd-video-owner-renderer ytd-channel-name a")?.textContent);
        const description = clean(document.querySelector("ytd-watch-metadata #description-inline-expander #expanded yt-attributed-string")?.textContent) ||
            youtubeDescription(id) ||
            clean(document.querySelector("ytd-watch-metadata #description-inline-expander #snippet yt-attributed-string")?.textContent) ||
            meta("description");
        media.add("image", "https://i.ytimg.com/vi/" + id + "/hqdefault.jpg");
        media.markStream();
        const body = selected || clean([channel && ui("Channel: ", "Канал: ") + channel, description].filter(Boolean).join("\n\n"));
        return {source: youtubeLink(id, shorts), title: normalizeTitle(title), body};
    }

    // ---------- Reddit ----------

    function captureReddit(target, selected, media) {
        const post = closest(target, "shreddit-comment, shreddit-post, .thing, [data-testid=post-container]");
        if (!post) return null;
        const permalink = post.getAttribute("permalink") || post.getAttribute("data-permalink");
        const source = webURL(permalink ? "https://www.reddit.com" + permalink : "") || findPermalink(post);
        if (!source) return null;
        const comment = post.matches("shreddit-comment, .thing.comment");
        const heading = post.getAttribute("post-title") || clean(post.querySelector("[slot=title], a.title, h1, h3")?.textContent);
        const text = textOf(post.querySelector(comment
            ? ":scope > [slot=comment], :scope > div [id$='-comment-rtjson-content'], .usertext-body .md"
            : "[slot=text-body], [id$='-post-rtjson-content'], .usertext-body .md"));
        const body = selected || clean([comment ? "" : heading, text].filter(Boolean).join("\n\n"));
        if (!selected) {
            const content = webURL(post.getAttribute("content-href") || post.getAttribute("data-url"));
            if (content && /\.(jpe?g|png|gif|webp)$/i.test(content.pathname)) media.add("image", content);
            for (const player of comment ? [] : post.querySelectorAll("shreddit-player, shreddit-player-2")) {
                try {
                    // Reddit ships muxed MP4 renditions next to the HLS stream.
                    const packaged = JSON.parse(player.getAttribute("packaged-media-json") || "null");
                    const variants = packaged?.playbackMp4s?.permutations || [];
                    const best = variants[variants.length - 1]?.source?.url;
                    if (best) media.add("video", best);
                    else media.markStream();
                } catch {
                    media.markStream();
                }
                media.add("image", player.getAttribute("poster") || player.getAttribute("preview"));
            }
            media.scan(post, comment ? "" : "shreddit-comment, [slot=credit-bar], [slot=authorAvatar]");
        }
        return {source: source.href, title: normalizeTitle(heading || body.split("\n")[0]), body};
    }

    // ---------- LinkedIn ----------

    function captureLinkedIn(target, selected, media) {
        const post = closest(target, "[data-urn*='urn:li:activity:'], [data-id*='urn:li:activity:'], [data-urn*='urn:li:ugcPost:'], .feed-shared-update-v2, article");
        if (!post) return null;
        const urn = (post.getAttribute("data-urn") || post.getAttribute("data-id") || "").match(/urn:li:(activity|ugcPost|share):\d+/)?.[0];
        const source = urn ? new URL("https://www.linkedin.com/feed/update/" + urn + "/") : findPermalink(post) || pageSource();
        const author = clean(post.querySelector(".update-components-actor__title span[aria-hidden=true], .update-components-actor__name, .feed-shared-actor__name")?.textContent);
        const text = textOf(post.querySelector(".update-components-text, .feed-shared-inline-show-more-text, .feed-shared-update-v2__description, .feed-shared-text"));
        const body = selected || text;
        if (!selected) media.scan(post, ".update-components-actor, .feed-shared-actor, .comments-comments-list, .social-details-social-counts");
        const title = normalizeTitle(body.split("\n")[0]) || (author ? ui("Post by ", "Пост ") + author : "LinkedIn");
        return {source: source.href, title, body};
    }

    // ---------- Facebook ----------

    function captureFacebook(target, selected, media) {
        const post = closest(target, "[role=article], div[aria-posinset], [data-pagelet^=FeedUnit]");
        if (!post) return null;
        const source = findPermalink(post) || pageSource();
        const message = post.querySelector("[data-ad-preview=message], [data-ad-comet-preview=message], [data-ad-rendering-role=story_message]");
        const body = selected || textOf(message) || clean(post.innerText);
        if (!selected) media.scan(post, "[role=article] [role=article], svg, [role=banner]");
        return {source: source.href, title: normalizeTitle(body.split("\n")[0]) || "Facebook", body};
    }

    // ---------- Instagram ----------

    function captureInstagram(target, selected, media) {
        const here = webURL(location.href);
        const post = closest(target, "article") || (isPermalink(here) && (closest(target, "[role=dialog]") || document.querySelector("main")));
        if (!post) return null;
        const source = findPermalink(post) || pageSource();
        let caption = textOf(post.querySelector("h1"));
        if (!caption) {
            for (const span of post.querySelectorAll("span[dir=auto], div[dir=auto]")) {
                if (span.closest("a, time, button, [role=button]")) continue;
                const text = textOf(span);
                if (text.length > caption.length) caption = text;
            }
        }
        const body = selected || caption || meta("og:description");
        if (!selected) media.scan(post, "header, a[href$='/'] img[alt*='profile' i]");
        return {source: source.href, title: normalizeTitle(body.split("\n")[0]) || "Instagram", body};
    }

    // ---------- Any other site ----------

    const CONTAINERS = "article, [role=article], .h-entry, [itemtype$='/BlogPosting'], [data-testid^=feedItem], [data-testid^=postThreadItem], div[data-pressable-container]";

    function capturePage(target, selected, media) {
        const article = closest(target, CONTAINERS);
        let source = webURL(location.href);
        const ownLink = article?.querySelector("a[rel~=bookmark], a.u-url") ||
            article?.querySelector("time")?.closest("a[href]") ||
            article?.querySelector("h1 a[href], h2 a[href], h3 a[href]");
        const canonical = webURL(ownLink?.href) || findPermalink(article) || webURL(document.querySelector("link[rel~=canonical]")?.href);
        if (canonical?.origin === source.origin) source = canonical;
        source = tidy(source);
        const heading = article?.querySelector("h1, h2, h3, .p-name")?.innerText;
        const root = article || document.querySelector("main, [role=main]") || document.body;
        const content = root?.querySelector("[itemprop=articleBody], .entry-content, .e-content, .post-content") || root;
        const body = selected || clean(content?.innerText);
        if (!selected) {
            if (article) media.scan(article);
            else media.add("image", meta("og:image"));
            const video = meta("og:video:secure_url") || meta("og:video:url") || meta("og:video");
            if (!article && /\.(mp4|webm|mov)(\?|$)/i.test(video)) media.add("video", video);
        }
        const title = normalizeTitle(heading || (article && body.split("\n")[0]) || pageTitle() || source.hostname);
        return {source: source.href, title, body};
    }

    // A photo or video clicked outside of any recognised post.
    function captureMediaOnly(target, media) {
        if (!media.media.length) return null;
        const label = media.media[0].type === "video" ? ui("Video", "Видео") : ui("Photo", "Фото");
        const alt = normalizeTitle(target.closest("img")?.alt || "");
        return {source: pageSource().href, title: alt || normalizeTitle(label + " · " + (pageTitle() || location.hostname)), body: alt};
    }

    const ADAPTERS = {x: captureX, youtube: captureYouTube, reddit: captureReddit, linkedin: captureLinkedIn,
        facebook: captureFacebook, instagram: captureInstagram};

    function showNotice(message, failed, sticky) {
        notice?.remove();
        const host = document.createElement("div");
        const box = document.createElement("div");
        box.textContent = message;
        box.setAttribute("role", failed ? "alert" : "status");
        box.style.cssText = "font: 14px/1.45 -apple-system, system-ui, sans-serif;color:white;background:#262626;padding:12px 16px;border-radius:10px;box-shadow:0 4px 16px #0004;overflow-wrap:anywhere;";
        host.style.cssText = "all:initial;position:fixed;z-index:2147483647;bottom:20px;right:20px;max-width:min(380px,90vw);pointer-events:none;";
        host.attachShadow({ mode: "closed" }).append(box);
        document.documentElement.append(host);
        notice = host;
        setTimeout(() => host.remove(), sticky ? 300000 : failed ? 8500 : 4500);
    }

    document.addEventListener("contextmenu", event => {
        click = null;
        const target = event.composedPath().find(node => node instanceof Element);
        if (!target || !webURL(location.href) || target.closest("input, textarea") || target.isContentEditable) return;
        const selection = window.getSelection();
        const selected = selection?.rangeCount && selection.getRangeAt(0).intersectsNode(target) ? clean(selection.toString()) : "";
        const token = Array.from(crypto.getRandomValues(new Uint32Array(4))).join("-");
        click = { target, selected, token, href: location.href, x: event.clientX, y: event.clientY };
        safariAPI?.extension.setContextMenuEventUserInfo(event, { token });
    }, true);

    function capture(srcUrl) {
        if (!click) throw new Error(ui("Right-click the post again.", "Нажмите на пост правой кнопкой ещё раз."));
        const { target, selected, href, x, y } = click;
        click = null;
        if (!target.isConnected || href !== location.href) {
            throw new Error(ui("The page changed. Select the post again.", "Страница изменилась. Выберите пост ещё раз."));
        }
        const media = mediaCollector();
        // The exact photo or video under the cursor goes first.
        if (!selected) {
            const clicked = target.closest("img, video");
            if (clicked?.tagName === "IMG" && usefulImage(clicked)) media.add("image", bestImage(clicked));
            else if (clicked?.tagName === "VIDEO") media.video(clicked);
            else if (webURL(srcUrl)) media.add(/\.(mp4|webm|mov)(\?|$)/i.test(srcUrl) ? "video" : "image", srcUrl);
        }
        const platform = platformOf(location.hostname);
        const adapter = ADAPTERS[platform];
        let post = adapter?.(target, selected, media);
        for (const element of post || !adapter ? [] : underCursor(target, x, y)) {
            post = adapter(element, selected, media);
            if (post) break;
        }
        if (!post && adapter && !selected) {
            // On a feed, saving "the page" would dump dozens of unrelated posts into one note.
            post = captureMediaOnly(target, media);
            if (!post) throw new Error(platform === "youtube"
                ? ui("Right-click a video’s thumbnail or title, or open the video and right-click there.",
                     "Нажмите правой кнопкой на обложку или название видео — или откройте видео и нажмите там.")
                : ui("Right-click inside the post itself — its text, photo or date.",
                     "Нажмите правой кнопкой внутри самого поста — на текст, фото или дату."));
        }
        post ||= (closest(target, CONTAINERS) || selected ? null : captureMediaOnly(target, media)) ||
            capturePage(target, selected, media);
        if (post.body.length > 500000) throw new Error(ui("Select a shorter passage to save.", "Выделите более короткий фрагмент."));
        return {source: post.source, title: post.title, body: post.body, media: media.media, video: media.stream};
    }

    const savingText = () => ui("Saving with Post Saver…", "Сохраняю через Post Saver…");

    if (safariAPI) {
        safariAPI.self.addEventListener("message", event => {
            if (event.name === "save-result" && window === window.top) showNotice(event.message.text, event.message.failed);
            if (event.name !== "capture" || !click || click.token !== event.message.token) return;
            if (event.message.lang) language = event.message.lang;
            try {
                const post = capture();
                if (post.media.length && window === window.top) showNotice(savingText(), false, true);
                safariAPI.extension.dispatchMessage("write-post", post);
            } catch (error) { showNotice(error.message, true); }
        });
    } else {
        chrome.runtime.onMessage.addListener((message, sender, reply) => {
            if (sender.id !== chrome.runtime.id) return;
            if (message.name === "capture") {
                if (message.lang) language = message.lang;
                try {
                    const post = capture(message.srcUrl);
                    if (post.media.length) showNotice(savingText(), false, true);
                    chrome.runtime.sendMessage({name: "write-post", post}).then(result => {
                        showNotice(result.text, result.failed);
                        reply(result);
                    }).catch(error => { showNotice(error.message, true); reply({failed: true, text: error.message}); });
                } catch (error) {
                    showNotice(error.message, true);
                    reply({failed: true, text: error.message});
                }
                return true;
            }
        });
    }
})();
