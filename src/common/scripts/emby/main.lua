local mp = require("mp")
local input = require("mp.input")
local utils = require("mp.utils")
local api = require("api")
local profiles = require("profiles")
local playback = require("playback")
local library = require("library")
local fnos = require("fnos")

local strings = {
    accounts = {"Emby media library", "Emby 媒体库", "Emby 媒體庫"},
    add = {"Add server account", "添加服务器账号", "新增伺服器帳號"},
    address = {"Emby server URL (http:// or https://)", "Emby 服务器地址（http:// 或 https://）", "Emby 伺服器網址（http:// 或 https://）"},
    username = {"Emby username", "Emby 用户名", "Emby 使用者名稱"},
    password = {"Emby password · Enter to sign in · Esc to cancel", "Emby 密码 · 回车登录 · Esc 取消", "Emby 密碼 · Enter 登入 · Esc 取消"},
    bad_url = {"Enter a complete Emby server URL", "请输入完整的 Emby 服务器地址", "請輸入完整的 Emby 伺服器網址"},
    bad_user = {"Enter an Emby username", "请输入 Emby 用户名", "請輸入 Emby 使用者名稱"},
    save_failed = {"Connected, but the server profile could not be saved", "已连接，服务器配置保存失败", "已連線，伺服器設定儲存失敗"},
    loading = {"Loading Emby…", "正在读取 Emby…", "正在讀取 Emby…"},
    posters = {"Open poster library", "打开海报媒体库", "開啟海報媒體庫"},
    library_failed = {"Unable to open the Emby poster library", "无法打开 Emby 海报媒体库", "無法開啟 Emby 海報媒體庫"},
    library_python = {"Install Python 3.9 or newer to open the poster library", "海报媒体库需要 Python 3.9 或更新版本", "海報媒體庫需要 Python 3.9 或更新版本"},
    library_browser = {"Unable to launch a browser for the poster library", "无法启动浏览器打开海报媒体库", "無法啟動瀏覽器開啟海報媒體庫"},
    libraries = {"Media libraries", "媒体库分类", "媒體庫分類"},
    resume = {"Continue watching", "继续观看", "繼續觀看"},
    latest = {"Recently added", "最近入库", "最近入庫"},
    search = {"Search titles", "搜索片名", "搜尋片名"},
    back = {"Back", "返回", "返回"},
    retry = {"Retry", "重试", "重試"},
    next_page = {"Next page", "下一页", "下一頁"},
    previous_page = {"Previous page", "上一页", "上一頁"},
    empty = {"No playable items", "没有可播放条目", "沒有可播放項目"},
    play = {"Play", "播放", "播放"},
    restart = {"Play from beginning", "从头播放", "從頭播放"},
    versions = {"Choose version", "选择片源版本", "選擇片源版本"},
    seasons = {"Choose season", "选择季", "選擇季"},
    unsupported = {"This item is unavailable for direct playback", "此条目无法原片直放", "此項目無法原檔直放"},
    no_direct_source = {"No supported original file for this item", "此条目没有可用的原片直放源", "此項目沒有可用的原檔直放來源"},
    subtitles_failed = {"Unable to load Emby external subtitles", "无法加载 Emby 外挂字幕", "無法載入 Emby 外掛字幕"},
    load_failed = {"Emby playback stopped. Choose an item to retry.", "Emby 播放已停止，可重新选择条目重试", "Emby 播放已停止，可重新選擇項目重試"},
    progress_failed = {"Unable to save progress to Emby", "无法同步播放进度到 Emby", "無法同步播放進度到 Emby"},
    missing_curl = {"Emby playback requires mpv with native libcurl support", "Emby 播放需要支持原生 libcurl 的 mpv", "Emby 播放需要支援原生 libcurl 的 mpv"},
    auth = {"Emby sign-in failed or expired. Sign in again.", "Emby 登录失败或已失效，请重新登录", "Emby 登入失敗或已失效，請重新登入"},
    forbidden = {"This Emby account lacks permission", "此 Emby 账号没有访问权限", "此 Emby 帳號沒有存取權限"},
    timeout = {"Emby request timed out", "Emby 请求超时", "Emby 請求逾時"},
    transport = {"Cannot connect to Emby. Check the server, TLS and HTTP client.", "无法连接 Emby，请检查地址、证书和 HTTP 客户端", "無法連線至 Emby，請檢查網址、憑證和 HTTP 用戶端"},
    http = {"Emby returned an HTTP error", "Emby 返回 HTTP 错误", "Emby 傳回 HTTP 錯誤"},
    invalid = {"Unexpected response from Emby", "Emby 返回了无法读取的数据", "Emby 傳回了無法讀取的資料"},
    media = {"Media library", "媒体库", "媒體庫"},
    service = {"Service", "服务", "服務"},
    login = {"Sign in", "登录", "登入"},
    switch = {"Switch or add account", "切换或添加账号", "切換或新增帳號"},
    manage = {"Manage account", "管理账号", "管理帳號"},
    logout = {"Sign out", "注销", "登出"},
    forget = {"Forget account", "忘记账号", "忘記帳號"},
    remember = {"Remember address and username", "记住地址和用户名", "記住網址和使用者名稱"},
    automatic = {"Sign in automatically (system keyring)", "下次自动登录（系统凭据库）", "下次自動登入（系統憑證庫）"},
    keyring = {"System keyring unavailable. You can still sign in manually.", "系统凭据库不可用，下次可手动登录。", "系統憑證庫無法使用，下次可手動登入。"},
    link = {"Paste media URL", "粘贴媒体链接", "貼上媒體連結"},
    bad_link = {"This media URL is unsupported or needs a matching server account", "链接格式暂不支持，或需要先添加对应的服务器账号", "連結格式暫不支援，或須先新增對應的伺服器帳號"},
    clipboard = {"Clipboard unavailable. On Linux, install wl-clipboard or xclip if needed.", "无法读取剪贴板。Linux 可安装 wl-clipboard 或 xclip。", "無法讀取剪貼簿。Linux 可安裝 wl-clipboard 或 xclip。"},
    incompatible = {"This fnOS version requires a supported authentication method", "此飞牛版本要求额外的接入认证", "此飛牛版本要求額外的接入驗證"},
}

local language, generation = 1, 0
local open_posters, legacy_open, provider_label
local uosc, menu_action, request, cancel_password

local function provider_name(account)
    return account.provider == "fnos" and ({"fnOS Media", "飞牛影视", "飛牛影視"})[language] or "Emby"
end

local function provider_api(account)
    return account.provider == "fnos" and fnos or api
end

local function t(key)
    local message = strings[key][language]
    return provider_label and message:gsub("Emby", provider_label) or message
end

local function error_text(reason, code)
    if code == 401 then return t("auth") end
    if code == 403 then return t("forbidden") end
    return t(strings[reason] and reason or "invalid") .. (code and " (" .. code .. ")" or "")
end

local function notify(reason, code)
    mp.osd_message(error_text(reason, code), 4)
end

local function cancel_pending()
    generation = generation + 1
    menu_action = nil
    if request then
        mp.abort_async_command(request)
        request = nil
    end
    if cancel_password then cancel_password() end
end

local function choose(title, rows)
    local current = generation
    local function select_row(index)
        if generation ~= current or not rows[index] or not rows[index].action then return end
        cancel_pending()
        if uosc then
            mp.commandv("script-message-to", "uosc", "close-menu", "emby")
        else
            input.terminate()
        end
        rows[index].action()
    end
    menu_action = select_row

    if uosc then
        local items = {}
        for i, row in ipairs(rows) do
            items[i] = {
                title = row.title, hint = row.hint, selectable = row.action ~= nil,
                value = {generation = current, index = i},
            }
        end
        mp.commandv("script-message-to", "uosc", "open-menu", utils.format_json({
            type = "emby", title = title, items = items, callback = {mp.get_script_name(), "menu-callback"},
        }))
    else
        local items = {}
        for i, row in ipairs(rows) do
            items[i] = row.title .. (row.hint and "  ·  " .. row.hint or "")
        end
        input.select({prompt = title, items = items, keep_open = true, submit = select_row})
    end
end

local function row(key, action)
    return {title = t(key), action = action}
end

local function prompt(key, submit, value, cancel)
    local accepted, current = nil, generation
    input.get({prompt = t(key), default_text = value, keep_open = true, submit = function(text)
        accepted = text
        input.terminate()
    end, closed = function()
        if current ~= generation then return end
        if accepted ~= nil then submit(accepted) elseif cancel then cancel() end
    end})
end

local function masked_prompt(submit, back, label, limit)
    -- mp.input's console has no masked text mode.
    local password = ""
    local overlay = mp.create_osd_overlay("ass-events")
    local function draw()
        overlay.data = "{\\an5\\bord2}" .. label .. "\\N" ..
            ("*"):rep(math.min(50, #password:gsub("[\128-\191]", "")))
        overlay:update()
    end
    local bindings = {"emby-password-text", "emby-password-backspace", "emby-password-cancel", "emby-password-submit",
        "emby-password-paste"}
    cancel_password = function()
        for _, binding in ipairs(bindings) do mp.remove_key_binding(binding) end
        overlay:remove()
        password = ""
        cancel_password = nil
    end
    mp.add_forced_key_binding("any_unicode", bindings[1], function(event)
        if event.key_text and (event.event == "down" or event.event == "press" or event.event == "repeat") then
            if #password + #event.key_text <= limit then
                password = password .. event.key_text
                draw()
            end
        end
    end, {complex = true, repeatable = true})
    mp.add_forced_key_binding("BS", bindings[2], function()
        password = password:gsub("[^\128-\191][\128-\191]*$", "")
        draw()
    end, {repeatable = true})
    mp.add_forced_key_binding("ESC", bindings[3], function()
        cancel_password()
        if back then back() end
    end)
    mp.add_forced_key_binding("ENTER", bindings[4], function()
        local value = password
        cancel_password()
        submit(value)
    end)
    mp.add_forced_key_binding("Ctrl+v", bindings[5], function()
        local owner = cancel_password
        local function paste(value)
            if owner == cancel_password and type(value) == "string" and value ~= "" and
                #value <= limit and not value:find("%c") then
                password = value
                draw()
                return true
            end
        end
        mp.commandv("update-clipboard", "text")
        if paste(mp.get_property("clipboard/text")) then return end
        local args = mp.get_property("platform") == "linux" and
            (os.getenv("WAYLAND_DISPLAY") and {"wl-paste", "-n"} or {"xclip", "-selection", "clipboard", "-o"})
        if not args then mp.osd_message(t("clipboard"), 3); return end
        mp.command_native_async({name = "subprocess", args = args, playback_only = false,
            capture_stdout = true, capture_stderr = true, capture_size = limit + 1}, function(ok, result)
            if owner ~= cancel_password then return end
            if not (ok and result and result.status == 0 and paste(result.stdout)) then mp.osd_message(t("clipboard"), 3) end
        end)
    end)
    mp.flush_keybindings()
    draw()
end

local show_accounts

local function operation(start, callback)
    local current = generation
    mp.osd_message(t("loading"), 2)
    request = start(function(...)
        if current ~= generation then return end
        request = nil
        mp.osd_message("", 0)
        callback(...)
    end)
end

local function fn_query(account, method, endpoint, params, data, done, back)
    operation(function(callback) return fnos.request(account, method, endpoint, params, data, callback) end,
        function(result, reason, code)
            if type(result) == "table" then done(result); return end
            if code == 401 then profiles.invalidate(account) end
            choose(error_text(reason, code), {row("retry", function()
                if code == 401 then show_accounts(); return end
                fn_query(account, method, endpoint, params, data, done, back)
            end), row("back", code == 401 and show_accounts or back)})
        end)
end

local function query(account, path, params, done, back)
    local current = generation
    mp.osd_message(t("loading"), 2)
    request = api.request(account, "GET", path, params, nil, function(result, reason, code)
        if generation ~= current then return end
        request = nil
        mp.osd_message("", 0)
        if type(result) == "table" then
            done(result)
        elseif code == 401 then
            profiles.invalidate(account)
            choose(error_text(reason, code), {row("back", show_accounts)})
        else
            local rows = {row("retry", function() query(account, path, params, done, back) end)}
            if back then rows[#rows + 1] = row("back", back) end
            choose(error_text(reason, code), rows)
        end
    end)
end

local function id(item)
    if type(item) ~= "table" then return nil end
    local value = item.Id
    return type(value) == "string" and value ~= "" and value ~= "." and value ~= ".." and api.encode(value) or nil
end

local function title(item)
    return type(item.Name) == "string" and item.Name or "Emby"
end

local function user_items(account)
    return "/Users/" .. api.encode(account.user) .. "/Items"
end

local function running_time(position)
    return string.format("%d:%02d", math.floor(position / 600000000), math.floor(position / 10000000) % 60)
end

local show_item, show_home, show_paged, fn_show_item, fn_home, manage_account, show_link

local function show_detail(account, item, back, season_items)
    local function play(restart, source)
        if account.provider == "fnos" then
            local queue = season_items or {item}
            for index, candidate in ipairs(queue) do
                if candidate.Id == item.Id then playback.play(account, queue, index, restart, source); return end
            end
            playback.play(account, {item}, 1, restart, source)
            return
        end
        playback.queue(account, item, function(endpoint, params, done)
            query(account, endpoint, params, done, back)
        end, function(queue, selected)
            playback.play(account, queue, selected, restart, source)
        end)
    end
    local offset = tonumber(item.UserData and not item.UserData.Played and item.UserData.PlaybackPositionTicks) or 0
    local actions = {
        {title = offset > 0 and t("resume") or t("play"), action = function() play(false) end,
            hint = offset > 0 and running_time(offset) or nil},
    }
    if offset > 0 then
        actions[#actions + 1] = row("restart", function() play(true) end)
    end
    if type(item.MediaSources) == "table" and #item.MediaSources > 1 then
        actions[#actions + 1] = row("versions", function()
            local versions = {}
            for _, source in ipairs(item.MediaSources) do
                if id(source) then
                    local hint = source.Container
                    for _, stream in ipairs(source.MediaStreams or {}) do
                        if stream.Type == "Video" and type(stream.Height) == "number" and stream.Height > 0 then
                            hint = stream.Height .. "p" .. (hint and " · " .. hint or "")
                            break
                        end
                    end
                    versions[#versions + 1] = {
                        title = type(source.Name) == "string" and source.Name or source.Id, hint = hint,
                        action = function() play(false, source.Id) end,
                    }
                end
            end
            versions[#versions + 1] = row("back", function() show_detail(account, item, back, season_items) end)
            choose(t("versions"), versions)
        end)
    end
    if type(item.Overview) == "string" and item.Overview ~= "" then
        local overview = item.Overview:gsub("%s+", " ")
        if #overview > 480 then
            overview = overview:sub(1, 480):gsub("[^\128-\191][\128-\191]*$", "") .. "…"
        end
        actions[#actions + 1] = {title = overview}
    end
    actions[#actions + 1] = row("back", back)
    choose(title(item), actions)
end

show_item = function(account, item, back)
    if item.Type == "Series" then
        query(account, "/Shows/" .. id(item) .. "/Seasons", {UserId = account.user}, function(result)
            local rows = {}
            for _, season in ipairs(result.Items or {}) do
                if id(season) then
                    rows[#rows + 1] = {title = title(season), action = function()
                        show_paged(account, title(season), "/Shows/" .. id(item) .. "/Episodes",
                            {UserId = account.user, SeasonId = season.Id}, 0,
                            function() show_item(account, item, back) end)
                    end}
                end
            end
            if #rows == 0 then rows[1] = row("empty") end
            rows[#rows + 1] = row("back", back)
            choose(title(item) .. " · " .. t("seasons"), rows)
        end, back)
    elseif item.IsFolder then
        show_paged(account, title(item), user_items(account), {ParentId = item.Id, SortBy = "SortName"}, 0, back)
    elseif item.MediaType == "Video" or item.Type == "Movie" or item.Type == "Episode" or item.Type == "Video" then
        query(account, user_items(account) .. "/" .. id(item), {
            Fields = "Overview,MediaSources", EnableUserData = true,
        }, function(detail)
            if id(detail) then show_detail(account, detail, back) else notify("invalid") end
        end, back)
    else
        choose(title(item), {row("unsupported"), row("back", back)})
    end
end

local function item_rows(account, items, back, select_item)
    local rows = {}
    for _, item in ipairs(items) do
        if type(item) == "table" and id(item) then
            local hint = item.Type == "Episode" and item.SeriesName or item.ProductionYear
            rows[#rows + 1] = {
                title = title(item), hint = hint and tostring(hint),
                action = function() (select_item or show_item)(account, item, back) end,
            }
        end
    end
    if #rows == 0 then rows[1] = row("empty") end
    return rows
end

show_paged = function(account, label, path, filters, offset, back)
    local limit = 40
    local params = {Limit = limit, StartIndex = offset, EnableUserData = true}
    for key, value in pairs(filters) do params[key] = value end
    local function reopen() show_paged(account, label, path, filters, offset, back) end
    query(account, path, params, function(result)
        local items = result.Items or {}
        local rows = item_rows(account, items, reopen)
        if offset > 0 then
            rows[#rows + 1] = row("previous_page", function()
                show_paged(account, label, path, filters, offset - limit, back)
            end)
        end
        if #items >= limit and offset + #items < (tonumber(result.TotalRecordCount) or math.huge) then
            rows[#rows + 1] = row("next_page", function()
                show_paged(account, label, path, filters, offset + limit, back)
            end)
        end
        rows[#rows + 1] = row("back", back)
        choose(label, rows)
    end, back)
end

show_home = function(account)
    provider_label = provider_name(account)
    if open_posters then
        open_posters = false
        library.open(account, ({"en", "zh", "zh-TW"})[language], notify)
        return
    end
    if account.provider == "fnos" then fn_home(account); return end
    local function home() show_home(account) end
    local function latest()
        query(account, user_items(account) .. "/Latest", {Limit = 40, GroupItems = false},
            function(result)
                local rows = item_rows(account, result, latest)
                rows[#rows + 1] = row("back", home)
                choose(t("latest"), rows)
            end, home)
    end
    choose(account.username .. " · Emby", {
        row("libraries", function()
            query(account, "/Users/" .. api.encode(account.user) .. "/Views", nil, function(result)
                local rows = item_rows(account, result.Items or {}, home)
                rows[#rows + 1] = row("back", home)
                choose(t("libraries"), rows)
            end, home)
        end),
        row("resume", function()
            -- Emby may return an empty resume list without a media type.
            show_paged(account, t("resume"), user_items(account) .. "/Resume", {MediaTypes = "Video"}, 0, home)
        end),
        row("latest", latest),
        row("search", function() prompt("search", function(term)
            if term:match("^%s*$") then home(); return end
            show_paged(account, term, user_items(account),
                {SearchTerm = term, Recursive = true, IncludeItemTypes = "Movie,Series,Episode,Video"}, 0, home)
        end) end),
        row("link", function() show_link(account) end),
        row("manage", function() manage_account(account) end),
        row("switch", show_accounts),
        row("posters", function()
            library.open(account, ({"en", "zh", "zh-TW"})[language], notify)
        end),
    })
end

local function fn_list(account, label, parent, is_folder, page, back)
    local limit = 40
    local function reopen() fn_list(account, label, parent, is_folder, page, back) end
    fn_query(account, "POST", "/item/list", nil, fnos.list_body(parent, is_folder, page, limit), function(data)
        local items = fnos.items(data)
        local rows = item_rows(account, items, reopen, fn_show_item)
        if page > 1 then
            rows[#rows + 1] = row("previous_page", function() fn_list(account, label, parent, is_folder, page - 1, back) end)
        end
        if #items >= limit and page * limit < (tonumber(data.total) or math.huge) then
            rows[#rows + 1] = row("next_page", function() fn_list(account, label, parent, is_folder, page + 1, back) end)
        end
        rows[#rows + 1] = row("back", back)
        choose(label, rows)
    end, back)
end

local function fn_episodes(account, season, back)
    local function reopen() fn_episodes(account, season, back) end
    fn_query(account, "GET", "/episode/list/" .. id(season), nil, nil, function(data)
        local episodes = fnos.items(data, "Episode")
        table.sort(episodes, function(a, b) return (a.ItemNumber or 0) < (b.ItemNumber or 0) end)
        local rows = item_rows(account, episodes, reopen, function(a, item, b) fn_show_item(a, item, b, episodes) end)
        rows[#rows + 1] = row("back", back)
        choose(title(season), rows)
    end, back)
end

fn_show_item = function(account, item, back, season_items)
    if item.Type == "Series" then
        fn_query(account, "GET", "/season/list/" .. id(item), nil, nil, function(data)
            local rows = item_rows(account, fnos.items(data, "Season"),
                function() fn_show_item(account, item, back) end, fn_episodes)
            rows[#rows + 1] = row("back", back)
            choose(title(item) .. " · " .. t("seasons"), rows)
        end, back)
    elseif item.Type == "Season" then
        fn_episodes(account, item, back)
    elseif item.IsFolder then
        fn_list(account, title(item), item.Id, item.Type ~= "Library", 1, back)
    else
        operation(function(callback) return fnos.details(account, item.Id, item, callback) end, function(detail, reason, code)
            if not detail then
                if code == 401 then profiles.invalidate(account) end
                choose(error_text(reason, code), {row("back", code == 401 and show_accounts or back)})
                return
            end
            fn_query(account, "GET", "/stream/list/" .. id(detail), nil, nil, function(streams)
                detail.MediaSources = fnos.sources(streams)
                local function open(values) show_detail(account, detail, back, values) end
                if not season_items and detail.Type == "Episode" and fnos.valid_id(detail.SeasonId) then
                    fn_query(account, "GET", "/episode/list/" .. api.encode(detail.SeasonId), nil, nil,
                        function(data) open(fnos.items(data, "Episode")) end, back)
                else
                    open(season_items)
                end
            end, back)
        end)
    end
end

fn_home = function(account)
    local function home() fn_home(account) end
    local function display(label, data, kind, reopen)
        local rows = item_rows(account, fnos.items(data, kind), reopen or home, fn_show_item)
        rows[#rows + 1] = row("back", home)
        choose(label, rows)
    end
    choose(account.username .. " · " .. provider_name(account), {
        row("libraries", function()
            fn_query(account, "GET", "/mediadb/list", nil, nil, function(data) display(t("libraries"), data, "Library") end, home)
        end),
        row("resume", function()
            fn_query(account, "GET", "/play/list", nil, nil, function(data) display(t("resume"), data) end, home)
        end),
        row("search", function()
            prompt("search", function(term)
                if not term:match("%S") then home(); return end
                fn_query(account, "GET", "/search/list", {q = term}, nil, function(data) display(term, data) end, home)
            end, nil, home)
        end),
        row("posters", function() library.open(account, ({"en", "zh", "zh-TW"})[language], notify) end),
        row("link", function() show_link(account) end),
        row("manage", function() manage_account(account) end),
        row("switch", show_accounts),
    })
end

local pending_link
local function open_link(account, identifier)
    local function back() show_home(account) end
    if account.provider == "fnos" then
        fn_show_item(account, {Id = identifier, Name = identifier, UserData = {}}, back)
    else
        query(account, user_items(account) .. "/" .. api.encode(identifier),
            {Fields = "Overview,MediaSources", EnableUserData = true}, function(item)
                if id(item) then show_item(account, item, back) else notify("invalid") end
            end, back)
    end
end

local function enter_account(account)
    if pending_link then
        local identifier = pending_link
        pending_link = nil
        open_link(account, identifier)
    else
        show_home(account)
    end
end

local function accept_login(account, remember)
    account.remember = remember ~= false
    if not profiles.remember(account, remember) then notify("save_failed") end
    enter_account(account)
end

local function login(profile, retry)
    provider_label = provider_name(profile)
    masked_prompt(function(password)
        local account = profiles.new(profile.base, profile.username, profile.provider)
        operation(function(callback) return provider_api(account).login(account, password, callback) end, function(result, reason, code)
            if not result then
                choose(error_text(reason, code), {row("retry", retry), row("back", show_accounts)})
                return
            end
            if profile.auto_login then
                operation(function(callback) return profiles.store_token(account, callback) end, function(saved)
                    account.auto_login = saved
                    accept_login(account, true)
                    if not saved then mp.osd_message(t("keyring"), 4) end
                end)
            else
                accept_login(account, profile.remember ~= false)
            end
        end)
        password = nil
    end, retry, t("password"), 1024)
end

local function select_account(account)
    provider_label = provider_name(account)
    if account.token then
        profiles.remember(account, account.remember)
        enter_account(account)
        return
    end
    local function ask() login(account, show_accounts) end
    if not account.auto_login then ask(); return end
    operation(function(callback) return profiles.lookup(account, callback) end, function(token)
        if not token then mp.osd_message(t("keyring"), 4); ask(); return end
        local candidate = profiles.new(account.base, account.username, account.provider)
        candidate.token, candidate.auto_login = token, true
        operation(function(callback) return provider_api(candidate).restore(candidate, callback) end, function(restored, _, code)
            if restored then accept_login(restored, true); return end
            if code == 401 then profiles.invalidate(candidate) end
            ask()
        end)
    end)
end

show_link = function(account)
    local function back() if account then show_home(account) else show_accounts() end end
    masked_prompt(function(value)
        value = value:match("^%s*(.-)%s*$")
        local origin, rest = value:match("^(https?://[^/]+)(/.*)$")
        if not origin or origin:find("[@%%]") or value:find("[%s%c\\]") then
            choose(t("bad_link"), {row("back", back)})
            return
        end
        local query_text = rest:match("%?(.*)") or ""
        local identifier
        for key, entry in query_text:gmatch("([%w_]+)=([^&#]+)") do
            if key == "id" or key == "itemId" or key == "item_guid" or key == "guid" then identifier = entry; break end
        end
        identifier = identifier or rest:match("/item/detail/([%w_.:%-]+)") or rest:match("/detail/([%w_.:%-]+)")
        local matches = account and {account} or profiles.list()
        if fnos.valid_id(identifier) then
            for _, candidate in ipairs(matches) do
                local base = candidate.base
                local prefix = candidate.provider == "emby" and base:gsub("/[Ee][Mm][Bb][Yy]$", "") or base
                if (value:sub(1, #prefix + 1) == prefix .. "/") then
                    if candidate.token then open_link(candidate, identifier)
                    else pending_link = identifier; select_account(candidate) end
                    return
                end
            end
        elseif query_text == "" and not value:find("[#?]") and
            ({mkv = true, mp4 = true, webm = true, mov = true, m4v = true, ts = true, avi = true})[rest:lower():match("%.(%w+)$")] then
            playback.open_url(value)
            return
        end
        choose(t("bad_link"), {row("back", back)})
    end, back, t("link") .. " · Ctrl+V · Enter", 8192)
end

manage_account = function(account)
    local function end_session(forget)
        if account.token then provider_api(account).logout(account) end
        library.close(account)
        if forget then
            if not profiles.forget(account) then notify("save_failed") end
        else
            profiles.invalidate(account)
        end
        show_accounts()
    end
    choose(account.username .. " · " .. provider_name(account), {
        row("logout", account.token and function() end_session(false) end or nil),
        row("forget", function() end_session(true) end),
        row("back", function() if account.token then show_home(account) else show_accounts() end end),
    })
end

local function legacy_add()
    provider_label = "Emby"
    prompt("address", function(address)
        local base = api.base_url(address)
        if not base then notify("bad_url"); show_accounts(); return end
        prompt("username", function(username)
            username = username:match("^%s*(.-)%s*$")
            if username == "" then notify("bad_user"); show_accounts(); return end
            login({base = base, username = username, provider = "emby"}, show_accounts)
        end)
    end)
end

local function add_account()
    local profile = {provider = "emby", remember = true}
    local function form()
        provider_label = provider_name(profile)
        local function edit(key, field)
            prompt(key, function(value)
                profile[field] = value:match("^%s*(.-)%s*$")
                form()
            end, profile[field], form)
        end
        choose(t("add"), {
            {title = t("service"), hint = provider_label, action = function()
                choose(t("service"), {
                    {title = "Emby", action = function() profile.provider = "emby"; form() end},
                    {title = provider_name({provider = "fnos"}), action = function() profile.provider = "fnos"; form() end},
                    row("back", form),
                })
            end},
            {title = t("address"), hint = profile.address, action = function() edit("address", "address") end},
            {title = t("username"), hint = profile.username, action = function() edit("username", "username") end},
            {title = (profile.remember and "[✓] " or "[ ] ") .. t("remember"), action = function()
                profile.remember = not profile.remember
                if not profile.remember then profile.auto_login = false end
                form()
            end},
            {title = (profile.auto_login and "[✓] " or "[ ] ") .. t("automatic"), action = function()
                profile.auto_login = not profile.auto_login
                if profile.auto_login then profile.remember = true end
                form()
            end},
            row("login", function()
                local address = profile.address or ""
                if address ~= "" and not address:find("://", 1, true) then address = "https://" .. address end
                profile.base = provider_api(profile).base_url(address)
                if not profile.base or not profile.username or profile.username == "" or profile.username:find("%c") then
                    form()
                    notify(profile.base and "bad_user" or "bad_url")
                    return
                end
                login(profile, form)
            end),
            row("back", show_accounts),
        })
    end
    form()
end

show_accounts = function()
    provider_label, pending_link = "Emby", nil
    local rows = {}
    local accounts = profiles.list(legacy_open and "emby" or nil)
    for _, account in ipairs(accounts) do
        rows[#rows + 1] = {title = account.username,
            hint = legacy_open and account.base or (provider_name(account) .. " · " .. account.base),
            action = function() select_account(account) end}
    end
    rows[#rows + 1] = row("add", legacy_open and legacy_add or add_account)
    if not legacy_open then
        rows[#rows + 1] = row("link", function() show_link() end)
        if #accounts > 0 then
            rows[#rows + 1] = row("manage", function()
                local actions = {}
                for _, account in ipairs(accounts) do
                    actions[#actions + 1] = {title = account.username, hint = provider_name(account) .. " · " .. account.base,
                        action = function() manage_account(account) end}
                end
                actions[#actions + 1] = row("back", show_accounts)
                choose(t("manage"), actions)
            end)
        end
    end
    choose(t(legacy_open and "accounts" or "media"), rows)
end

mp.register_script_message("uosc-version", function() uosc = true end)
mp.register_script_message("menu-callback", function(json)
    local event = utils.parse_json(json)
    if type(event) == "table" and event.type == "activate" and menu_action and
        type(event.value) == "table" and event.value.generation == generation then
        menu_action(event.value.index)
    end
end)
local function open(locale, mode, legacy)
    cancel_pending()
    input.terminate()
    language = ({zh = 2, ["zh-TW"] = 3})[locale] or 1
    open_posters, legacy_open = mode == "posters", legacy == true
    pending_link = nil
    local accounts = not legacy_open and profiles.list() or {}
    if accounts[1] and (accounts[1].token or accounts[1].auto_login) then
        select_account(accounts[1])
    elseif not legacy_open and #accounts == 0 then
        add_account()
    else
        show_accounts()
    end
end
mp.register_script_message("open", function(locale, mode) open(locale, mode, true) end)
mp.register_script_message("media-library", function(locale) open(locale, nil, false) end)

local idle_button = mp.create_osd_overlay("ass-events")
local function idle_locale()
    return (mp.get_property_native("options/script-opts", {}) or {})["logo-language"] or "zh"
end
mp.set_key_bindings({{"MBTN_LEFT", function() open(idle_locale(), nil, false) end}}, "media-library-idle", "force")
local function draw_idle_button()
    local width, height = mp.get_osd_size()
    if not width or width < 144 or not height or height < 104 or not mp.get_property_bool("idle-active") then
        idle_button:remove()
        mp.disable_key_bindings("media-library-idle")
        return
    end
    local title = ({zh = "媒体库", ["zh-TW"] = "媒體庫"})[idle_locale()] or "Media library"
    idle_button.res_x, idle_button.res_y = width, height
    idle_button.data = "{\\an7\\pos(12,48)\\bord0\\shad0\\1c&H292924&\\p1}m 0 0 l 120 0 120 32 0 32{\\p0}" ..
        "\n{\\an5\\pos(72,64)\\bord0\\shad0\\fs16\\1c&HFFFFFF&}" .. title
    idle_button:update()
    mp.set_mouse_area(12, 48, 132, 80, "media-library-idle")
    mp.enable_key_bindings("media-library-idle", "allow-hide-cursor")
end
mp.observe_property("idle-active", "bool", draw_idle_button)
mp.observe_property("osd-dimensions", "native", draw_idle_button)
playback.init(notify)
