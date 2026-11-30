local mp = require("mp")
local utils = require("mp.utils")
local api = require("api")
local playback = require("playback")
local profiles = require("profiles")
local fnos = require("fnos")

local library = {}
local settings = {python = "", open_browser = true}
require("mp.options").read_options(settings, "emby-library")

local helper = utils.join_path(mp.get_script_directory(), "library/server.py")
local current

local function path(session, name)
    return utils.join_path(session.directory, name)
end

local function read_json(filename)
    local file = io.open(filename, "rb")
    if not file then return nil end
    local data = utils.parse_json(file:read(8192) or "")
    file:close()
    return data
end

local function command(interpreter, ...)
    local args = {}
    for _, word in ipairs(interpreter) do args[#args + 1] = word end
    args[#args + 1] = helper
    for _, word in ipairs({...}) do args[#args + 1] = word end
    return {name = "subprocess", args = args, playback_only = false,
            capture_stdout = true, capture_stderr = true, capture_size = 32768}
end

local function close(session)
    if session.timer then session.timer:kill() end
    if session.request then mp.abort_async_command(session.request) end
    if session.directory then
        local file = io.open(path(session, "close"), "wb")
        if file then file:close() end
    end
    if current == session then current = nil end
end

local function valid_id(value)
    return type(value) == "string" and #value <= 128 and value:match("^[a-zA-Z0-9][a-zA-Z0-9_.:-]*$")
end

local function process(session, data)
    if type(data) ~= "table" or type(data.ticket) ~= "string" or #data.ticket ~= 24 or
        not data.ticket:match("^[a-f0-9]+$") or type(data.expires) ~= "number" or data.expires < os.time() then
        return
    end
    local function reply(ok, reason)
        if session.pending ~= data.ticket then return end
        session.pending = nil
        if current ~= session or os.time() > data.expires then return end
        local filename = path(session, "reply-" .. data.ticket)
        local file = io.open(filename .. ".tmp", "wb")
        if not file then return end
        local written = file:write(utils.format_json({ok = ok, error = reason}))
        local closed = file:close()
        if written and closed then os.rename(filename .. ".tmp", filename .. ".json") end
        if ok and mp.get_property_bool("window-minimized", false) then
            mp.set_property_bool("window-minimized", false)
        end
    end
    session.pending = data.ticket
    if not valid_id(data.id) or (data.source and not valid_id(data.source)) then
        reply(false, "invalid")
        return
    end
    local account = session.account
    if account.provider == "fnos" then
        session.request = fnos.details(account, data.id, nil, function(item, reason, code)
            if current ~= session or session.pending ~= data.ticket or os.time() > data.expires then return end
            session.request = nil
            if not item or (item.Type ~= "Movie" and item.Type ~= "Episode" and item.Type ~= "Video") then
                if code == 401 then profiles.invalidate(account) end
                reply(false, code == 401 and "auth" or reason or "unsupported")
                return
            end
            if item.Type ~= "Episode" or not fnos.valid_id(item.SeasonId) then
                playback.play(account, {item}, 1, data.restart == true, data.source, reply)
                return
            end
            session.request = fnos.request(account, "GET", "/episode/list/" .. api.encode(item.SeasonId), nil, nil,
                function(result)
                    if current ~= session or session.pending ~= data.ticket or os.time() > data.expires then return end
                    session.request = nil
                    local queue = fnos.items(result, "Episode")
                    for index, episode in ipairs(queue) do
                        if episode.Id == item.Id then
                            playback.play(account, queue, index, data.restart == true, data.source, reply)
                            return
                        end
                    end
                    playback.play(account, {item}, 1, data.restart == true, data.source, reply)
                end, 6)
        end)
        return
    end
    local function get(endpoint, params, done)
        session.request = api.request(account, "GET", endpoint, params, nil, function(result, reason, code)
            if current ~= session or session.pending ~= data.ticket or os.time() > data.expires then return end
            session.request = nil
            if type(result) == "table" then
                done(result)
            else
                if code == 401 then profiles.invalidate(account) end
                reply(false, code == 401 and "auth" or code == 403 and "forbidden" or reason)
            end
        end, 6)
    end
    get("/Users/" .. api.encode(account.user) .. "/Items/" .. api.encode(data.id), nil, function(item)
        if item.Id ~= data.id or not (item.Type == "Movie" or item.Type == "Episode" or item.Type == "Video") then
            reply(false, "unsupported")
            return
        end
        playback.queue(account, item, get, function(queue, selected)
            playback.play(account, queue, selected, data.restart == true, data.source, reply)
        end)
    end)
end

local function tick(session)
    local now = mp.get_time()
    if now >= session.heartbeat then
        local file = io.open(path(session, "alive"), "wb")
        if file then file:close() end
        session.heartbeat = now + 3
    end
    if not session.ready then
        local ready = read_json(path(session, "ready.json"))
        if type(ready) == "table" and type(ready.url) == "string" then
            session.ready = true
        elseif now > session.deadline then
            close(session)
            session.notify("library_failed")
        end
        return
    end
    if not utils.file_info(path(session, "ready.json")) then
        close(session)
        session.notify("library_failed")
        return
    end
    if utils.file_info(path(session, "browser-failed")) and os.remove(path(session, "browser-failed")) then
        session.notify("library_browser")
    end
    if utils.file_info(path(session, "expired")) and os.remove(path(session, "expired")) then
        profiles.invalidate(session.account)
    end
    if session.pending and os.time() <= session.expires then return end
    if session.pending then
        session.pending = nil
        if session.request then mp.abort_async_command(session.request) end
        session.request = nil
    end
    local filename = path(session, "play.json")
    local data = read_json(filename)
    if type(data) ~= "table" or not os.remove(filename) then return end
    session.expires = tonumber(data.expires) or 0
    process(session, data)
end

local function serve(session, interpreter)
    local args = command(interpreter, "serve", session.directory)
    -- Let the companion close its listener and remove its private files when mpv exits.
    args.detach, args.capture_stdout, args.capture_stderr = true, false, false
    if not settings.open_browser then args.args[#args.args + 1] = "--no-open" end
    args.env = utils.get_env_list()
    for i = #args.env, 1, -1 do
        if args.env[i]:upper():match("^MPV_EMBY_LIBRARY=") then table.remove(args.env, i) end
    end
    local account = session.account
    args.env[#args.env + 1] = "MPV_EMBY_LIBRARY=" .. utils.format_json({
        base = account.base, user = account.user, username = account.username,
        provider = account.provider, authorization = account.provider == "fnos" and account.token or api.authorization(account),
        locale = session.locale,
    })
    session.interpreter = interpreter
    session.deadline = mp.get_time() + 8
    session.heartbeat = 0
    session.timer = mp.add_periodic_timer(0.18, function() tick(session) end)
    mp.command_native_async(args, function(success, result)
        if current == session and (not success or not result or result.status ~= 0) then
            close(session)
            session.notify("library_failed")
        end
    end)
end

function library.open(account, locale, notify)
    if current and current.account == account and current.locale == locale then
        if current.ready and settings.open_browser then
            mp.command_native_async(command(current.interpreter, "open", current.directory))
        end
        return
    end
    if current then close(current) end
    local session = {account = account, locale = locale, notify = notify}
    current = session
    local interpreters = {{"python3"}}
    if settings.python ~= "" then
        interpreters = {{settings.python}}
    elseif mp.get_property("platform") == "windows" then
        interpreters = {{"py", "-3"}, {"python.exe"}}
    end
    local function try(index)
        local interpreter = interpreters[index]
        if not interpreter then
            close(session)
            notify("library_python")
            return
        end
        mp.command_native_async(command(interpreter, "prepare"), function(success, result)
            local data = success and result and result.status == 0 and utils.parse_json(result.stdout)
            if type(data) == "table" and type(data.directory) == "string" then
                session.directory = data.directory
                if current == session then
                    serve(session, interpreter)
                else
                    mp.command_native_async(command(interpreter, "discard", session.directory))
                end
            elseif current == session then
                try(index + 1)
            end
        end)
    end
    try(1)
end

function library.close(account)
    if current and current.account == account then close(current) end
end

mp.register_event("shutdown", function()
    if current then close(current) end
end)

return library
