local mp = require("mp")
local api = require("api")
local profiles = require("profiles")
local fnos = require("fnos")

local playback = {}
local entries = {}
local generation = 0
local entry_id, active, pending_stop, pending_start
local notify
local loading_failed

local ticks_per_second = 10000000
local subtitle_formats = {srt = "srt", subrip = "srt", ass = "ass", ssa = "ssa", vtt = "vtt", webvtt = "vtt"}

local function complete_start(ok, reason)
    local attempt = pending_start
    pending_start = nil
    if attempt then attempt.callback(ok, reason) end
end

local function ticks(seconds)
    return math.floor(math.max(0, seconds) * ticks_per_second + 0.5)
end

local function option(name, value)
    return mp.set_property_native("file-local-options/" .. name, value)
end

local function install_plan(entry, plan)
    -- Native libcurl stops redirects before credentials can leave this origin.
    if not option("curl-enabled", true) or not option("curl-max-redirects", 0) or
        not option("tls-verify", true) or not option("http-header-fields", plan.headers) or
        not option("access-references", false) or not option("load-unsafe-playlists", false) or
        not option("network-timeout", 15) then
        return nil
    end
    if plan.user_agent and not option("user-agent", plan.user_agent) then return nil end
    if #plan.subtitles > 0 and not option("sub-files", plan.subtitles) then notify("subtitles_failed") end
    if mp.get_property_native("option-info/save-watch-history") then option("save-watch-history", false) end
    if plan.position > 0 then option("start", string.format("%.6f", plan.position / ticks_per_second)) end
    if not mp.set_property("stream-open-filename", plan.url) then return nil end
    plan.url, plan.headers, plan.user_agent, plan.subtitles = nil, nil, nil, nil
    plan.account, plan.id, plan.entry_id = entry.account, entry.id, entry_id
    return plan
end

local function source_score(source)
    for _, stream in ipairs(source.MediaStreams or {}) do
        if stream.Type == "Video" then
            return (tonumber(stream.Width) or 0) * (tonumber(stream.Height) or 0)
        end
    end
    return 0
end

local function select_source(sources, requested)
    local best, score
    for _, source in ipairs(sources or {}) do
        if type(source.Id) == "string" and source.Id ~= "" and source.Id ~= "." and source.Id ~= ".." and
            not source.IsRemote and not source.IsInfiniteStream and not source.RequiresOpening and
            (source.Protocol == "File" or source.Protocol == nil) and
            (source.SupportsDirectPlay or source.SupportsDirectStream) then
            if requested == source.Id then return source end
            local candidate_score = source_score(source)
            if not requested and (not score or candidate_score > score) then
                best, score = source, candidate_score
            end
        end
    end
    return best
end

local function prepare(entry, position, info)
    if type(info.PlaySessionId) ~= "string" or info.PlaySessionId == "" or
        (info.ErrorCode and info.ErrorCode ~= "") then
        return nil
    end

    local source = select_source(info.MediaSources, entry.source)
    if not source then return nil end

    local account = entry.account
    local item_id = api.encode(entry.id)
    local source_id = api.encode(source.Id)
    local stream_url = api.url(account, "/Videos/" .. item_id .. "/stream", {
        Static = true, MediaSourceId = source.Id, PlaySessionId = info.PlaySessionId,
    })

    local subtitles, subtitle_indices = {}, {}
    for _, stream in ipairs(source.MediaStreams or {}) do
        local format = type(stream.Codec) == "string" and subtitle_formats[stream.Codec:lower()]
        if stream.Type == "Subtitle" and stream.IsExternal and format and
            type(stream.Index) == "number" and stream.Index >= 0 then
            local subtitle_url = api.url(account, "/Videos/" .. item_id .. "/" .. source_id ..
                "/Subtitles/" .. stream.Index .. "/Stream." .. format)
            subtitles[#subtitles + 1] = subtitle_url
            subtitle_indices[subtitle_url] = stream.Index
        end
    end

    return {
        url = stream_url, headers = {"X-Emby-Token: " .. account.token}, subtitles = subtitles,
        source = source.Id, session = info.PlaySessionId, position = position, duration = tonumber(source.RunTimeTicks),
        subtitle_indices = subtitle_indices,
    }
end

local function negotiate(entry, hook, path)
    local function fail(reason, code)
        if code == 401 then profiles.invalidate(entry.account) end
        if mp.get_property("path") == path then
            loading_failed = true
            notify(reason, code)
        end
        if pending_start and pending_start.path == path then complete_start(false, reason) end
        hook:cont()
    end

    local function finish(plan, reason, code)
        if mp.get_property("path") ~= path then hook:cont(); return end
        if not plan then fail(reason or "invalid", code); return end
        local ok, session = pcall(install_plan, entry, plan)
        active = ok and entry.account and session or nil
        if not active then fail("no_direct_source"); return end
        hook:cont()
    end

    if entry.url then
        local ok, opened = pcall(install_plan, entry, {url = entry.url, headers = {}, subtitles = {}, position = 0})
        if not ok or not opened then fail("no_direct_source"); return end
        hook:cont()
        return
    end
    if not entry.account.token then fail("auth", 401); return end
    if entry.account.provider == "fnos" then
        fnos.prepare(entry, finish)
        return
    end

    local function resolve(item)
        if mp.get_property("path") ~= path then
            hook:cont()
            return
        end
        local position = 0
        if not entry.restart and type(item.UserData) == "table" and not item.UserData.Played then
            position = math.max(0, tonumber(item.UserData.PlaybackPositionTicks) or 0)
        end
        api.request(entry.account, "POST", "/Items/" .. api.encode(entry.id) .. "/PlaybackInfo", nil, {
            UserId = entry.account.user, StartTimeTicks = position, MediaSourceId = entry.source,
            EnableDirectPlay = true, EnableDirectStream = true, EnableTranscoding = false,
            IsPlayback = true, AutoOpenLiveStream = false,
        }, function(info, reason, code)
            if type(info) ~= "table" then
                fail(reason or "invalid", code)
                return
            end
            if info.ErrorCode == "NotAllowed" then
                fail("forbidden", 403)
                return
            end
            if mp.get_property("path") == path then
                -- A malformed media source should release the player's load hook too.
                local ok, plan = pcall(prepare, entry, position, info)
                if not ok or not plan then
                    fail(ok and "no_direct_source" or "invalid")
                    return
                end
                finish(plan)
                return
            end
            hook:cont()
        end, 6)
    end

    if entry.restart then
        resolve({})
        return
    end
    api.request(entry.account, "GET", "/Users/" .. api.encode(entry.account.user) ..
        "/Items/" .. api.encode(entry.id), {EnableUserData = true}, nil, function(item, reason, code)
        if type(item) == "table" then
            resolve(item)
        else
            fail(reason or "invalid", code)
        end
    end, 6)
end

local function sample(session)
    local position = mp.get_property_number("time-pos")
    local duration = mp.get_property_number("duration")
    if position and position >= 0 then session.position = ticks(position) end
    if duration and duration > 0 then session.duration = ticks(duration) end
    session.paused = mp.get_property_native("pause", false)
    session.can_seek = mp.get_property_native("seekable", false)
    session.audio_index, session.subtitle_index = nil, -1
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        if track.selected and track.type == "audio" and not track.external then
            session.audio_index = track["ff-index"]
        elseif track.selected and track.type == "sub" then
            if track.external then
                session.subtitle_index = session.subtitle_indices[track["external-filename"]]
            else
                session.subtitle_index = track["ff-index"]
            end
        end
    end
end

local function report(session, action, event_name, on_done)
    local function complete(result, reason, code)
        session.request = nil
        if not result then
            if code == 401 then profiles.invalidate(session.account) end
            mp.msg.warn("Media library playback report failed (" .. (code or reason or "unknown") .. ")")
            if action == "/Stopped" then notify("progress_failed", code) end
        end
        local done = session.after_request or on_done
        session.after_request = nil
        if done then done() end
    end
    if not session.account.token then complete(nil, "auth"); return end
    if session.account.provider == "fnos" then
        session.request = fnos.report(session, complete)
        return
    end
    local data = {
        ItemId = session.id, MediaSourceId = session.source, PlaySessionId = session.session,
        PositionTicks = session.position,
    }
    if action == "/Stopped" then
        data.Failed = session.failed
    else
        data.IsPaused = session.paused
        data.CanSeek = session.can_seek
        data.RunTimeTicks = session.duration
        data.AudioStreamIndex = session.audio_index
        data.SubtitleStreamIndex = session.subtitle_index
        data.PlayMethod = "DirectPlay"
        data.EventName = event_name
    end
    session.request = api.request(session.account, "POST", "/Sessions/Playing" .. action, nil, data, complete, 3)
end

local function progress(event_name)
    if active and active.loaded and not active.ending and not active.request then
        sample(active)
        report(active, "/Progress", event_name)
    end
end

function playback.queue(account, item, get, callback)
    if item.Type ~= "Episode" or not item.SeriesId or not item.SeasonId then
        callback({item}, 1)
        return
    end
    local items, selected = {}, nil
    local function page(offset)
        get("/Shows/" .. api.encode(item.SeriesId) .. "/Episodes", {
            UserId = account.user, SeasonId = item.SeasonId, StartIndex = offset, Limit = 100,
        }, function(result)
            local batch = result.Items or {}
            for _, episode in ipairs(batch) do
                if type(episode.Id) == "string" and episode.Id ~= "" and episode.Id ~= "." and episode.Id ~= ".." then
                    items[#items + 1] = episode
                    if episode.Id == item.Id then selected = #items end
                end
            end
            if #batch == 100 and offset + #batch < (tonumber(result.TotalRecordCount) or math.huge) and offset < 900 then
                page(offset + #batch)
            elseif selected then
                callback(items, selected)
            else
                callback({item}, 1)
            end
        end)
    end
    page(0)
end

function playback.play(account, queue, selected, restart, source, ready)
    if not mp.get_property_native("option-info/curl-max-redirects") then
        notify("missing_curl")
        if ready then ready(false, "missing_curl") end
        return
    end

    complete_start(false, "load_failed")
    generation = generation + 1
    entries = {}
    local prefix = account.provider == "fnos" and "media-library://" or "emby://"
    if ready then
        pending_start = {path = prefix .. generation .. "/" .. selected, callback = ready}
    end
    local function add(index, flags, at)
        local item = queue[index]
        local path = prefix .. generation .. "/" .. index
        entries[path] = {
            account = account, id = item.Id,
            restart = index == selected and restart,
            source = index == selected and source or nil,
        }
        local ok = mp.command_native({"loadfile", path, flags, at, {
            ["force-media-title"] = item.Name or "Emby",
            ["resume-playback"] = "no",
            ["save-position-on-quit"] = "no",
            ["autoload-files"] = "no",
            ytdl = "no",
        }})
        if not ok then entries[path] = nil end
        return ok
    end

    if not add(selected, "replace", -1) then
        notify("load_failed")
        complete_start(false, "load_failed")
        return
    end
    for i = 1, selected - 1 do add(i, "insert-at", i - 1) end
    for i = selected + 1, #queue do add(i, "append", -1) end
    for i, item in ipairs(mp.get_property_native("playlist", {})) do
        local index = entries[item.filename] and tonumber(item.filename:match("/(%d+)$"))
        if index then mp.set_property("playlist/" .. (i - 1) .. "/title", queue[index].Name or "Emby") end
    end
end

function playback.open_url(url)
    if not mp.get_property_native("option-info/curl-max-redirects") then notify("missing_curl"); return end
    generation = generation + 1
    local path = "media-library://" .. generation .. "/url"
    entries = {[path] = {url = url}}
    if not mp.command_native({"loadfile", path, "replace", -1, {
        ["force-media-title"] = "Network video", ["resume-playback"] = "no", ["save-position-on-quit"] = "no",
        ["autoload-files"] = "no", ytdl = "no",
    }}) then notify("load_failed") end
end

function playback.init(status)
    notify = status
    mp.register_event("start-file", function(event)
        entry_id = event.playlist_entry_id
        active = nil
        loading_failed = false
    end)
    mp.add_hook("on_load", 15, function(hook)
        local path = mp.get_property("path")
        if pending_start then
            if pending_start.path == path then
                pending_start.entry_id = entry_id
            else
                complete_start(false, "load_failed")
            end
        end
        local entry = entries[path]
        if not entry then return end
        hook:defer()
        negotiate(entry, hook, path)
    end)
    mp.register_event("file-loaded", function()
        if not active then return end
        active.loaded = true
        sample(active)
        report(active, "")
        if pending_start and pending_start.entry_id == entry_id then
            complete_start(true)
        end
    end)
    mp.add_periodic_timer(10, function() progress("timeupdate") end)
    mp.register_event("playback-restart", function() progress("timeupdate") end)
    mp.observe_property("pause", "bool", function(_, paused)
        progress(paused and "pause" or "unpause")
    end)
    mp.add_hook("on_unload", 50, function()
        if active and active.loaded then
            sample(active)
            active.ending = true
        end
    end)
    mp.register_event("end-file", function(event)
        if event.playlist_entry_id ~= entry_id then return end
        if pending_start and pending_start.entry_id == entry_id then
            complete_start(false, "load_failed")
        end
        local session = active
        local early_eof = session and session.duration and session.duration > 0 and event.reason == "eof" and
            session.position < session.duration - math.min(ticks(10), session.duration * 0.03)
        local failed = event.reason == "error" or early_eof == true
        pending_stop = {
            session = session and session.loaded and session or nil,
            hold_playlist = failed,
            already_reported_error = loading_failed,
            entry_id = event.playlist_entry_id,
        }
        if session then session.failed = failed end
        active = nil
    end)
    mp.add_hook("on_after_end_file", 50, function(hook)
        local stop = pending_stop
        pending_stop = nil
        if not stop then return end
        if stop.hold_playlist then
            local playlist = mp.get_property_native("playlist", {})
            local current = (mp.get_property_number("playlist-pos", -1) or -1) + 1
            local item = playlist[current]
            if item and item.id == stop.entry_id and entries[item.filename] then
                mp.commandv("stop", "keep-playlist")
                if not stop.already_reported_error then notify("load_failed") end
            end
        end
        if not stop.session then return end

        hook:defer()
        local session = stop.session
        local function finish()
            report(session, "/Stopped", nil, function() hook:cont() end)
        end
        if session.request then
            session.after_request = finish
        else
            finish()
        end
    end)
end

return playback
