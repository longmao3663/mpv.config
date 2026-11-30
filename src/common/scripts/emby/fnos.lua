local http = require("api")

local fnos = {}
local prefix = "/v/api/v1"
local subtitles = {srt = true, subrip = true, ssa = true, ass = true, vtt = true, webvtt = true}

function fnos.valid_id(value)
    return type(value) == "string" and #value <= 128 and value:match("^[%w_][%w_.:%-]*$") ~= nil
end

local function token_ok(token)
    return type(token) == "string" and #token <= 4096 and token ~= "" and not token:find("[%s%c]")
end

function fnos.base_url(address)
    address = address:match("^%s*(.-)%s*$"):gsub("/+$", "")
    local authority = address:match("^https?://([^/]+)")
    if not authority or authority:find("[@%%]") or address:find("[%s%c?#\\]") then return nil end
    return (address:gsub("/v/api/v1$", ""):gsub("/v$", ""))
end

function fnos.request(account, method, endpoint, params, body, callback, timeout)
    local headers = {Cookie = "mode=relay"}
    if token_ok(account.token) then headers.Authorization = account.token end
    return http.http(account, method, prefix .. endpoint, params, headers, body, function(result, reason, code)
        if type(result) ~= "table" then
            callback(nil, reason or "invalid", code)
            return
        end
        local status = tonumber(result.code)
        if status == 0 then
            callback(result.data == nil and true or result.data)
        elseif status == 5000 and result.msg == "invalid sign" then
            callback(nil, "incompatible")
        elseif status == 401 or status == 403 then
            callback(nil, "http", status)
        else
            callback(nil, endpoint == "/login" and "auth" or "invalid")
        end
    end, timeout)
end

function fnos.login(account, password, callback)
    return fnos.request(account, "POST", "/login", nil, {
        app_name = "trimemedia-web", username = account.username, password = password,
    }, function(result, reason, code)
        if type(result) == "table" and token_ok(result.token) then
            account.token = result.token
            account.user = tostring(result.uid or result.id or account.username)
            callback(account)
        else
            callback(nil, reason or "invalid", code)
        end
    end)
end

function fnos.restore(account, callback)
    return fnos.request(account, "GET", "/user/info", nil, nil, function(result, reason, code)
        if type(result) == "table" then
            account.user = tostring(result.uid or result.id or account.username)
            callback(account)
        else
            callback(nil, reason or "invalid", code)
        end
    end, 5)
end

function fnos.logout(account)
    return fnos.request(account, "POST", "/logout", nil, {}, function() end, 3)
end

function fnos.item(raw, kind)
    if type(raw) ~= "table" then return nil end
    local id = raw.item_guid or raw.itemGuid or raw.guid or raw.mdb_guid
    if not fnos.valid_id(id) then return nil end
    local name = raw.title or raw.name or raw.mdb_name or raw.tv_title
    kind = kind or ({TV = "Series", Series = "Series", Directory = "Folder", Folder = "Folder", Season = "Season",
        Episode = "Episode", Movie = "Movie", Video = "Video"})[raw.type]
    if not kind then return nil end
    local position = tonumber(raw.ts or raw.watched_ts or raw.watchedTs) or 0
    return {
        Id = id, Name = type(name) == "string" and name or id, Type = kind,
        Overview = raw.overview, SeriesName = raw.tv_title, SeasonId = raw.parent_guid, SeriesId = raw.grand_guid,
        IsFolder = kind == "Library" or kind == "Folder", MediaType = raw.can_play ~= 0 and "Video" or nil,
        Poster = raw.poster or raw.posters, ProductionYear = raw.release_date and tostring(raw.release_date):match("^%d%d%d%d"),
        UserData = {PlaybackPositionTicks = math.max(position, 0) * 10000000, Played = raw.watched == 1 or raw.watched == true},
        Duration = tonumber(raw.duration), ItemNumber = tonumber(raw.episode_number),
    }
end

function fnos.items(data, kind)
    local result = {}
    if type(data) ~= "table" then return result end
    for _, raw in ipairs(data.list or data.items or data) do
        local item = fnos.item(raw, kind)
        if item then result[#result + 1] = item end
    end
    return result
end

function fnos.list_body(id, folder, page, limit)
    return {
        parent_guid = folder and id or nil, ancestor_guid = not folder and id or nil,
        page = page, page_size = limit, sort_column = "sort_title", sort_type = "ASC",
        exclude_grouped_video = folder and 0 or 1,
        tags = {type = {"Movie", "TV", "Directory", "Video"}},
    }
end

function fnos.details(account, id, fallback, callback)
    return fnos.request(account, "POST", "/play/info", nil, {item_guid = id}, function(info, reason, code)
        if type(info) ~= "table" then callback(nil, reason, code); return end
        local raw = type(info.item) == "table" and info.item or info
        local item = fnos.item(raw, fallback and fallback.Type) or fallback
        if not item or item.Id ~= id then callback(nil, "invalid"); return end
        if tonumber(info.ts) then item.UserData.PlaybackPositionTicks = math.max(0, tonumber(info.ts)) * 10000000 end
        item.SeasonId = item.SeasonId or info.parent_guid
        callback(item)
    end, 6)
end

function fnos.sources(streams)
    local result = {}
    for _, video in ipairs(streams.video_streams or {}) do
        if type(video) == "table" and fnos.valid_id(video.media_guid) then
            result[#result + 1] = {Id = video.media_guid, Name = video.title or video.resolution_type or video.media_guid,
                video = video}
        end
    end
    return result
end

function fnos.prepare(entry, callback)
    local account, id = entry.account, entry.id
    fnos.request(account, "POST", "/play/info", nil, {item_guid = id}, function(info, reason, code)
        if type(info) ~= "table" then callback(nil, reason, code); return end
        fnos.request(account, "GET", "/stream/list/" .. http.encode(id), nil, nil, function(streams, err, status)
            if type(streams) ~= "table" then callback(nil, err, status); return end
            local versions = fnos.sources(streams)
            local source
            for _, candidate in ipairs(versions) do
                if candidate.Id == (entry.source or info.media_guid) then source = candidate; break end
            end
            source = source or (not entry.source and versions[1])
            if not source then callback(nil, "no_direct_source"); return end
            fnos.request(account, "POST", "/stream", nil, {
                header = {["User-Agent"] = {"trim_player"}}, level = 1, media_guid = source.Id,
                ip = account.username,
            }, function(stream, resolve_error, resolve_status)
                if type(stream) ~= "table" then callback(nil, resolve_error, resolve_status); return end
                local urls, indices = {}, {}
                for _, sub in ipairs(stream.subtitle_streams or streams.subtitle_streams or {}) do
                    if type(sub) == "table" and (sub.is_external == true or sub.is_external == 1) and fnos.valid_id(sub.guid) and
                        subtitles[tostring(sub.format):lower()] then
                        local url = account.base .. prefix .. "/subtitle/dl/" .. http.encode(sub.guid)
                        urls[#urls + 1], indices[url] = url, sub.guid
                    end
                end
                local position = entry.restart and 0 or math.max(0, tonumber(info.ts) or 0)
                local duration = type(info.item) == "table" and tonumber(info.item.duration) or nil
                callback({
                    url = account.base .. prefix .. "/media/range/" .. http.encode(source.Id),
                    headers = {"Authorization: " .. account.token, "Cookie: mode=relay"},
                    user_agent = "trim_player", subtitles = urls, subtitle_indices = indices,
                    position = position * 10000000, duration = duration and duration * 10000000,
                    source = source.Id, video_guid = source.video.guid or info.video_guid,
                    audio_guid = info.audio_guid, subtitle_guid = info.subtitle_guid,
                })
            end, 6)
        end, 6)
    end, 6)
end

function fnos.report(session, callback)
    local duration = math.max(0, math.floor((session.duration or 0) / 10000000))
    return fnos.request(session.account, "POST", "/play/record", nil, {
        item_guid = session.id, media_guid = session.source, video_guid = session.video_guid or "",
        audio_guid = session.audio_guid or "", subtitle_guid = session.subtitle_guid or "no_display",
        play_link = session.account.base:match("^https?://([^/]+)") or "",
        ts = math.max(0, math.floor((session.position or 0) / 10000000)), duration = duration,
    }, callback, 3)
end

return fnos
