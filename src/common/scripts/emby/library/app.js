"use strict";

const $ = (id) => document.getElementById(id);
const catalog = $("workspace");
const dialog = $("detail");
const detailBody = $("detail-body");
const nav = $("navigation");
const search = $("search");
const labels = {
    home: ["Home", "首页", "首頁"], library: ["Media libraries", "媒体库", "媒體庫"],
    resume: ["Continue watching", "继续观看", "繼續觀看"], latest: ["Recently added", "最近入库", "最近入庫"],
    search: ["Search movies and shows…", "搜索片名、剧集…", "搜尋片名、劇集…"],
    searchResults: ["Search results", "搜索结果", "搜尋結果"],
    featured: ["Recently added", "最近入库", "最近入庫"],
    ready: ["Emby connected", "Emby 已连接", "Emby 已連線"], offline: ["Disconnected", "连接已断开", "連線已中斷"],
    details: ["Details", "查看详情", "查看詳情"], all: ["View all", "查看全部", "查看全部"],
    play: ["Play in mpv", "在 mpv 播放", "在 mpv 播放"], playResume: ["Continue in mpv", "在 mpv 继续播放", "在 mpv 繼續播放"],
    restart: ["From beginning", "从头播放", "從頭播放"], opening: ["Opening in mpv…", "正在启动播放…", "正在啟動播放…"],
    opened: ["Playing in mpv", "已在 mpv 开始播放", "已在 mpv 開始播放"],
    loading: ["Loading…", "正在读取…", "正在讀取…"], empty: ["No matching titles", "没有符合条件的条目", "沒有符合條件的項目"],
    retry: ["Try again", "重试", "重試"], more: ["Load more", "加载更多", "載入更多"],
    close: ["Close details", "关闭详情", "關閉詳情"], back: ["Back to series", "返回剧集详情", "返回劇集詳情"],
    previous: ["Back", "返回", "返回"],
    kind: ["All types", "所有类型", "所有類型"], movie: ["Movies", "电影", "電影"], series: ["Series", "剧集", "劇集"],
    episode: ["Episodes", "单集", "單集"], episodes: ["Episodes", "选集", "選集"],
    genre: ["All genres", "所有题材", "所有題材"], watched: ["Viewing status", "观看状态", "觀看狀態"],
    played: ["Watched", "已观看", "已觀看"], unwatched: ["Unwatched", "未观看", "未觀看"],
    name: ["By title", "按片名", "按片名"], recent: ["Newest added", "最新入库", "最新入庫"],
    year: ["By year", "按年份", "按年份"], rating: ["Highest rated", "评分最高", "評分最高"],
    defaultVersion: ["Automatic version", "自动选择版本", "自動選擇版本"],
    people: ["Cast and crew", "演职人员", "演職人員"],
    season: ["Season", "季", "季"], minute: [" min", " 分钟", " 分鐘"], itemCount: [" titles", " 部", " 部"],
    auth: ["Sign in again in mpv and reopen this window.", "请在 mpv 里重新登录，再打开海报媒体库。", "請在 mpv 重新登入，再開啟海報媒體庫。"],
    forbidden: ["The Emby account cannot access this item.", "此账号没有访问权限。", "此帳號沒有存取權限。"],
    unreachable: ["Emby or mpv is unavailable. Check the connection and retry.", "无法访问 Emby 或 mpv，请检查连接后重试。", "無法存取 Emby 或 mpv，請檢查連線後重試。"],
    playback: ["Playback failed. Check mpv and try again.", "播放失败，请检查 mpv 后重试。", "播放失敗，請檢查 mpv 後重試。"],
    no_direct_source: ["No original file is available for direct playback.", "此条目没有可用的原片直放源。", "此項目沒有可用的原檔直放來源。"],
    missing_curl: ["This mpv build needs native libcurl.", "此功能需要支持原生 libcurl 的 mpv。", "此功能需要支援原生 libcurl 的 mpv。"],
    busy: ["Another title is opening in mpv.", "mpv 正在打开另一条目。", "mpv 正在開啟另一項目。"],
    play_timeout: ["mpv did not confirm playback in time.", "mpv 未在时限内确认起播。", "mpv 未在時限內確認起播。"],
    missing: ["This item is no longer available.", "此条目已不可用。", "此項目已無法使用。"],
};

let locale = 1;
const text = (key) => labels[key][locale];
const errors = new Set(["auth", "forbidden", "unreachable", "no_direct_source", "missing_curl", "busy", "play_timeout", "missing"]);
let libraryKey = location.hash.slice(1) || sessionStorage.getItem("mpv-library-key") || "";
if (/^[\w-]{43}$/.test(libraryKey)) {
    sessionStorage.setItem("mpv-library-key", libraryKey);
    if (location.hash) history.replaceState(null, "", location.pathname);
} else {
    libraryKey = "";
}

function node(tag, className, value) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (value !== undefined && value !== null) el.textContent = value;
    return el;
}

function button(className, label, action) {
    const el = node("button", className, label);
    el.type = "button";
    el.addEventListener("click", action);
    return el;
}

async function request(resource, params = {}, {signal, body} = {}) {
    const query = new URLSearchParams(Object.entries(params).filter(([, value]) => value !== undefined && value !== ""));
    let response;
    try {
        response = await fetch("/api/" + resource + (query.size ? "?" + query : ""), {
            signal, method: body ? "POST" : "GET",
            headers: {"X-MPV-Library": libraryKey, ...(body && {"Content-Type": "application/json"})},
            body: body && JSON.stringify(body), cache: "no-store",
        });
    } catch (error) {
        if (error.name === "AbortError") throw error;
        throw Error("unreachable");
    }
    if (!response.ok) {
        const result = await response.json().catch(() => ({}));
        throw Error(result.error || "unreachable");
    }
    return resource === "image" ? response.blob() : response.json();
}

function readable(error, fallback = "unreachable") {
    return text(errors.has(error.message) ? error.message : fallback);
}

function state(message, action) {
    const el = node("div", "state");
    el.setAttribute("role", "status");
    el.append(document.createTextNode(message));
    if (action) el.append(button("secondary", text("retry"), action));
    return el;
}

const imageObserver = new IntersectionObserver((entries) => {
    for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        imageObserver.unobserve(entry.target);
        const {data, image, fallback} = pendingImages.get(entry.target) || {};
        pendingImages.delete(entry.target);
        if (!data) continue;
        request("image", data).then((blob) => {
            if (!image.isConnected) return;
            const url = URL.createObjectURL(blob);
            image.addEventListener("load", () => {
                if (fallback) fallback.hidden = true;
                image.hidden = false;
                URL.revokeObjectURL(url);
            }, {once: true});
            image.addEventListener("error", () => URL.revokeObjectURL(url), {once: true});
            image.src = url;
        }).catch(() => {});
    }
}, {rootMargin: "150px"});
const pendingImages = new WeakMap();

function image(host, className, data, fallback) {
    if (!data) return;
    const img = node("img", className);
    img.alt = "";
    img.decoding = "async";
    img.hidden = true;
    host.prepend(img);
    pendingImages.set(host, {data, image: img, fallback});
    imageObserver.observe(host);
}

function forgetImages(root) {
    for (const host of root.querySelectorAll(".cover, .hero, .detail-hero")) imageObserver.unobserve(host);
}

function cover(item, data = item.poster) {
    const el = node("span", "cover");
    const fallback = node("span", "fallback", Array.from(item.title || item.name || "Emby")[0]);
    fallback.setAttribute("aria-hidden", "true");
    el.append(fallback);
    image(el, "", data, fallback);
    return el;
}

function time(seconds) {
    const total = Math.max(0, Math.floor(seconds));
    return (total >= 3600 ? Math.floor(total / 3600) + ":" : "") +
        String(Math.floor(total / 60) % 60).padStart(total >= 3600 ? 2 : 1, "0") + ":" +
        String(total % 60).padStart(2, "0");
}

function metadata(item) {
    return [
        item.year, item.series && item.type === "Episode" ? item.series : "",
        item.type === "Episode" && item.episode != null ? `#${item.episode}` : "",
        item.type === "Series" ? text("series") : "",
        item.duration >= 60 ? Math.round(item.duration / 60) + text("minute") : "",
        item.rating ? "★ " + Number(item.rating).toFixed(1) : "",
    ].filter(Boolean).join("  ·  ");
}

function card(item) {
    const el = button("card", "", () => selectItem(item));
    el.setAttribute("aria-label", item.title);
    const poster = cover(item);
    if (item.position > 0 && item.duration > 0 && !item.played) {
        const progress = node("progress");
        progress.max = item.duration;
        progress.value = Math.min(item.position, item.duration);
        progress.setAttribute("aria-label", text("resume") + " " + time(item.position));
        poster.append(progress);
    }
    el.append(poster, node("span", "card-title", item.title), node("span", "card-meta", metadata(item)));
    return el;
}

function grid(items) {
    const el = node("div", "poster-grid");
    el.append(...items.map(card));
    el.addEventListener("keydown", (event) => {
        const cards = Array.from(el.children);
        const index = cards.indexOf(event.target);
        if (index < 0) return;
        const columns = getComputedStyle(el).gridTemplateColumns.split(" ").length;
        const amount = {ArrowRight: 1, ArrowLeft: -1, ArrowUp: -columns, ArrowDown: columns}[event.key];
        if (!amount || !cards[index + amount]) return;
        event.preventDefault();
        cards[index + amount].focus();
    });
    return el;
}

function section(title, items, target) {
    if (!items.length) return null;
    const el = node("section", "section");
    const header = node("div", "section-head");
    header.append(node("h2", "", title), button("text-button", text("all") + " →", () => navigate(target)));
    el.append(header, grid(items));
    return el;
}

const sortOptions = [["name", "name"], ["recent", "recent"], ["year", "year"], ["rating", "rating"]];
let page = {};
let pageController;
let detailController;
let seasonController;
let noticeTimer;
let playPending = false;
let playingStatus;
const savedSeasons = new Map();
const viewCache = new Map();

function toast(message) {
    $("notice").textContent = message;
    $("notice").hidden = false;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => { $("notice").hidden = true; }, 3400);
}

function selectOptions(aria, options, value, change) {
    const select = node("select");
    select.setAttribute("aria-label", aria);
    for (const [key, label] of options) {
        const option = node("option", "", label);
        option.value = key;
        select.append(option);
    }
    select.value = value || options[0][0];
    select.addEventListener("change", () => change(select.value));
    return select;
}

function selectItem(item) {
    if (item.folder && item.type !== "Series") {
        navigate({scope: "folder", parent: item.id, title: item.title});
    } else {
        showDetail(item.id);
    }
}

function pageKey(target) {
    return JSON.stringify([target.scope, target.parent, target.q, target.kind, target.genre, target.watched, target.sort]);
}

function savePage() {
    if (!page.content || page.scope === "home") return;
    if (viewCache.size >= 8) viewCache.delete(viewCache.keys().next().value);
    viewCache.set(pageKey(page), {...page.content, position: window.scrollY});
}

function setNavigation() {
    for (const el of nav.querySelectorAll("button[data-page]")) {
        const selected = el.dataset.page === (page.parent || page.scope);
        if (selected) el.setAttribute("aria-current", "page");
        else el.removeAttribute("aria-current");
    }
}

function navigate(target, historyMode = "push", restore = false) {
    savePage();
    pageController?.abort();
    pageController = new AbortController();
    page = {...target};
    search.value = page.q || "";
    setNavigation();
    if (historyMode === "push") history.pushState(target, "");
    if (historyMode === "replace") history.replaceState(target, "");
    forgetImages(catalog);
    const cached = restore && viewCache.get(pageKey(target));
    const signal = pageController.signal;
    if (cached) {
        page.content = cached;
        catalog.setAttribute("aria-busy", "false");
        renderCollection(cached);
        window.scrollTo(0, cached.position);
        return;
    }
    catalog.setAttribute("aria-busy", "true");
    catalog.replaceChildren(state(text("loading")));
    window.scrollTo(0, 0);
    if (page.scope === "home") loadHome(signal);
    else loadCollection(signal);
}

async function loadHome(signal) {
    try {
        const home = await request("home", {}, {signal});
        if (signal.aborted) return;
        catalog.setAttribute("aria-busy", "false");
        catalog.replaceChildren();
        const feature = home.latest.find((item) => item.backdrop) || home.latest[0];
        if (feature) {
            const hero = node("section", "hero");
            image(hero, "hero-image", feature.backdrop);
            const content = node("div", "hero-content");
            content.append(node("p", "eyebrow", text("featured")), node("h1", "", feature.title));
            const meta = metadata(feature);
            if (meta) content.append(node("p", "meta", meta));
            const actions = node("div", "actions");
            actions.append(button("primary", text("details") + " →", () => showDetail(feature.id)));
            content.append(actions);
            hero.append(content);
            catalog.append(hero);
            request("detail", {id: feature.id}, {signal}).then((full) => {
                if (!signal.aborted && full.overview) actions.before(node("p", "summary", full.overview));
            }).catch(() => {});
        }
        for (const group of [
            section(text("resume"), home.resume, {scope: "resume"}),
            section(text("latest"), home.latest, {scope: "latest", sort: "recent"}),
        ]) {
            if (group) catalog.append(group);
        }
        if (!catalog.children.length) catalog.append(state(text("empty")));
    } catch (error) {
        if (signal.aborted) return;
        catalog.setAttribute("aria-busy", "false");
        catalog.replaceChildren(state(readable(error), () => navigate({scope: "home"}, "replace")));
    }
}

function collectionTitle() {
    if (page.scope === "search") return text("searchResults");
    return page.title || text(page.scope);
}

function renderCollection(content) {
    forgetImages(catalog);
    const header = node("div", "page-head");
    const heading = node("div");
    if (page.scope === "folder") heading.append(button("text-button", "← " + text("previous"), () => history.back()));
    heading.append(node("h1", "", collectionTitle()));
    if (content.total > 0) heading.append(node("p", "meta", content.total + text("itemCount")));
    header.append(heading);
    if (page.scope !== "resume") {
        const filters = node("div", "filters");
        const update = (key, value) => navigate({...page, content: undefined, [key]: value}, "replace");
        filters.append(
            selectOptions(text("kind"), [["", text("kind")], ["Movie", text("movie")], ["Series", text("series")],
                ["Episode", text("episode")]], page.kind, (value) => update("kind", value)),
            selectOptions(text("genre"), [["", text("genre")], ...content.genres.map((genre) => [genre, genre])],
                page.genre, (value) => update("genre", value)),
            selectOptions(text("watched"), [["", text("watched")], ["false", text("unwatched")], ["true", text("played")]],
                page.watched, (value) => update("watched", value)),
            selectOptions(text("name"), sortOptions.map(([key, label]) => [key, text(label)]),
                page.sort, (value) => update("sort", value)),
        );
        header.append(filters);
    }
    catalog.replaceChildren(header);
    if (!content.items.length) {
        catalog.append(state(text("empty")));
        return;
    }
    const cards = grid(content.items);
    catalog.append(cards);
    if (content.total > content.items.length || (!content.total && content.added === 36)) {
        const pager = node("div", "pager");
        pager.append(button("secondary", text("more"), (event) => loadMore(event.currentTarget, cards)));
        catalog.append(pager);
    }
}

function argumentsForPage(offset) {
    return {scope: page.scope, parent: page.parent, q: page.q, kind: page.kind, genre: page.genre,
        watched: page.watched, sort: page.sort, start: offset};
}

async function loadCollection(signal) {
    try {
        const [result, genres] = await Promise.all([
            request("items", argumentsForPage(0), {signal}),
            page.scope === "resume" ? null :
                request("genres", {parent: page.parent}, {signal}).catch(() => null),
        ]);
        if (signal.aborted) return;
        page.content = {...result, genres: genres?.genres || (page.genre ? [page.genre] : []), added: result.items.length};
        catalog.setAttribute("aria-busy", "false");
        renderCollection(page.content);
    } catch (error) {
        if (signal.aborted) return;
        catalog.setAttribute("aria-busy", "false");
        catalog.replaceChildren(state(readable(error), () => navigate({...page, content: undefined}, "replace")));
    }
}

async function loadMore(toggle, cards) {
    const {signal} = pageController;
    toggle.disabled = true;
    const previous = page.content.items.length;
    try {
        const result = await request("items", argumentsForPage(previous), {signal});
        if (signal.aborted) return;
        page.content.items.push(...result.items);
        page.content.total = result.total;
        page.content.added = result.items.length;
        cards.append(...result.items.map(card));
        cards.children[previous]?.focus({preventScroll: true});
        toggle.hidden = !result.items.length || (result.total ? result.total <= page.content.items.length : result.items.length < 36);
    } catch (error) {
        if (!signal.aborted) toast(readable(error));
    } finally {
        toggle.disabled = false;
    }
}

async function play(item, restart, source, status, toggle) {
    if (playPending) {
        status.textContent = text("busy");
        return;
    }
    playPending = true;
    toggle.disabled = true;
    status.textContent = text("opening");
    try {
        await request("play", {}, {body: {id: item.id, restart, source: source || undefined}});
        status.textContent = text("opened");
    } catch (error) {
        status.textContent = readable(error, "playback");
    } finally {
        toggle.disabled = false;
        playPending = false;
    }
}

function detailsHeader(item, seriesId) {
    const hero = node("section", "detail-hero");
    image(hero, "detail-backdrop", item.backdrop);
    const poster = node("div", "detail-poster");
    poster.append(cover(item));
    const copy = node("div", "detail-copy");
    if (seriesId) copy.append(button("text-button", "← " + text("back"), () => showDetail(seriesId)));
    const title = node("h1", "", item.title);
    title.id = "detail-title";
    copy.append(title);
    const meta = [metadata(item), item.certificate, item.genres.slice(0, 3).join(" · ")].filter(Boolean).join("  ·  ");
    if (meta) copy.append(node("p", "meta", meta));
    if (item.overview) copy.append(node("p", "summary", item.overview));
    if (["Movie", "Episode", "Video"].includes(item.type)) {
        const actions = node("div", "actions");
        const resume = item.position > 0 && !item.played;
        const status = node("p", "meta");
        status.setAttribute("role", "status");
        let version;
        const show = (restart) => (event) => play(item, restart, version, status, event.currentTarget);
        actions.append(button("primary", "▶  " + (resume ? text("playResume") + "  " + time(item.position) : text("play")), show(false)));
        if (resume) actions.append(button("secondary", text("restart"), show(true)));
        if (item.versions.length > 1) {
            actions.append(selectOptions(text("defaultVersion"), [["", text("defaultVersion")],
                ...item.versions.map((v) => [v.id, v.name + (v.height ? " · " + v.height + "p" : "")])], "",
                (value) => { version = value; }));
        }
        copy.append(actions, status);
    }
    hero.append(poster, copy);
    return hero;
}

async function episodes(item, season, panel, offset = 0) {
    seasonController?.abort();
    seasonController = new AbortController();
    const {signal} = seasonController;
    const table = panel.querySelector(".episode-table");
    const more = panel.querySelector(".episode-more");
    more.hidden = true;
    if (!offset) table.replaceChildren(state(text("loading")));
    try {
        const result = await request("episodes", {id: item.id, season, start: offset}, {signal});
        if (signal.aborted) return;
        if (!offset) table.replaceChildren();
        if (!result.items.length && !offset) table.append(state(text("empty")));
        for (const entry of result.items) {
            const row = button("episode", "", () => showDetail(entry.id, item.id));
            row.append(node("span", "", entry.episode == null ? "·" : String(entry.episode).padStart(2, "0")),
                node("span", "", entry.title), node("small", "", entry.position > 0 && !entry.played ?
                    text("resume") + " " + time(entry.position) : entry.duration > 0 ? time(entry.duration) : ""));
            table.append(row);
        }
        const next = offset + result.items.length;
        more.hidden = result.total ? next >= result.total || !result.items.length : result.items.length < 40;
        more.onclick = () => episodes(item, season, panel, next);
    } catch (error) {
        if (!signal.aborted) table.append(state(readable(error), () => episodes(item, season, panel, offset)));
    }
}

async function seasons(item, panel, signal) {
    const loading = state(text("loading"));
    panel.append(loading);
    try {
        const {items} = await request("seasons", {id: item.id}, {signal});
        if (signal.aborted) return;
        loading.remove();
        if (!items.length) {
            panel.append(state(text("empty")));
            return;
        }
        const season = items.find((value) => value.id === savedSeasons.get(item.id))?.id || items[0].id;
        const select = selectOptions(text("season"), items.map((value) => [value.id, value.title]), season, (id) => {
            if (savedSeasons.size >= 32) savedSeasons.delete(savedSeasons.keys().next().value);
            savedSeasons.set(item.id, id);
            episodes(item, id, panel);
        });
        const more = node("button", "secondary episode-more", text("more"));
        more.type = "button";
        more.hidden = true;
        panel.append(select, node("div", "episode-table"), more);
        episodes(item, season, panel);
    } catch (error) {
        if (!signal.aborted) loading.replaceWith(state(readable(error), () => showDetail(item.id)));
    }
}

async function showDetail(id, seriesId) {
    detailController?.abort();
    seasonController?.abort();
    detailController = new AbortController();
    const {signal} = detailController;
    forgetImages(detailBody);
    const spinner = state(text("loading"));
    spinner.id = "detail-title";
    detailBody.replaceChildren(spinner);
    if (!dialog.open) dialog.showModal();
    dialog.scrollTop = 0;
    $("close-detail").focus();
    try {
        const item = await request("detail", {id}, {signal});
        if (signal.aborted) return;
        detailBody.replaceChildren(detailsHeader(item, seriesId));
        if (item.type === "Series") {
            const panel = node("section", "detail-panel");
            panel.append(node("h2", "", text("episodes")));
            detailBody.append(panel);
            seasons(item, panel, signal);
        }
        if (item.people.length) {
            const panel = node("section", "detail-panel");
            const actors = node("div", "people");
            for (const person of item.people) {
                if (!person.name) continue;
                const el = node("div", "person");
                el.append(cover(person, person.portrait), node("p", "person-name", person.name),
                    node("p", "person-role", person.role));
                actors.append(el);
            }
            panel.append(node("h2", "", text("people")), actors);
            detailBody.append(panel);
        }
    } catch (error) {
        if (!signal.aborted) {
            const message = state(readable(error), () => showDetail(id, seriesId));
            message.id = "detail-title";
            detailBody.replaceChildren(message);
        }
    }
}

dialog.addEventListener("close", () => {
    detailController?.abort();
    seasonController?.abort();
    forgetImages(detailBody);
});
$("brand").addEventListener("click", () => navigate({scope: "home"}));
$("search-form").addEventListener("submit", (event) => {
    event.preventDefault();
    const query = search.value.trim();
    if (query) navigate({scope: "search", q: query});
    else navigate({scope: "home"});
    search.blur();
});
document.addEventListener("keydown", (event) => {
    if (event.key === "/" && !dialog.open && !["INPUT", "SELECT", "TEXTAREA"].includes(event.target.tagName)) {
        event.preventDefault();
        search.focus();
    }
});
history.scrollRestoration = "manual";
window.addEventListener("popstate", (event) => {
    if (dialog.open) dialog.close();
    navigate(event.state || {scope: "home"}, "none", true);
});

async function start() {
    try {
        if (!libraryKey) throw Error("auth");
        const session = await request("session");
        locale = {"en": 0, "zh": 1, "zh-TW": 2}[session.locale] ?? 1;
        const service = session.provider === "fnos" ? ["fnOS Media", "飞牛影视", "飛牛影視"][locale] : "Emby";
        $("service-name").textContent = service;
        document.title = service + " · mpv";
        document.documentElement.lang = ["en", "zh-CN", "zh-TW"][locale];
        nav.setAttribute("aria-label", text("library"));
        search.placeholder = text("search");
        search.setAttribute("aria-label", text("search"));
        $("close-detail").setAttribute("aria-label", text("close"));
        $("account-name").textContent = session.name;
        $("avatar").textContent = Array.from(session.name)[0]?.toUpperCase() || "E";
        $("account").hidden = false;
        $("connection").textContent = text("ready").replace("Emby", service);
        function link(icon, label, target) {
            const el = button("nav-button", "", () => navigate(target));
            const glyph = node("span", "nav-icon", icon);
            glyph.setAttribute("aria-hidden", "true");
            el.append(glyph, node("span", "", label));
            el.dataset.page = target.parent || target.scope;
            nav.append(el);
        }
        nav.replaceChildren();
        link("⌂", text("home"), {scope: "home"});
        link("▷", text("resume"), {scope: "resume"});
        link("◷", text("latest"), {scope: "latest", sort: "recent"});
        navigate({scope: "home"}, "replace");
        try {
            const views = (await request("views")).items;
            if (views.length) nav.append(node("span", "nav-label", text("library")));
            for (const view of views) {
                link("▤", view.title, {scope: "library", title: view.title, parent: view.id});
            }
            setNavigation();
        } catch (error) {
            toast(readable(error));
        }
    } catch (error) {
        $("connection").textContent = text("offline");
        catalog.setAttribute("aria-busy", "false");
        catalog.replaceChildren(state(readable(error), start));
    }
}

start();
