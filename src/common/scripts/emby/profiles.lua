local mp = require("mp")
local utils = require("mp.utils")
local api = require("api")
local fnos = require("fnos")

local profiles = {}
local path = mp.command_native({"expand-path", "~~/media-library-profiles.json"})
local legacy_path = mp.command_native({"expand-path", "~~/emby-profiles.json"})
local helper = utils.join_path(mp.get_script_directory(), "profile_store.py")
local device = string.format("mpv-%x-%x", os.time(), utils.getpid())
local sessions = {}
local platform = mp.get_property("platform")
local providers = {emby = api, fnos = fnos}

local function key(account)
    return (account.provider or "emby") .. "\n" .. account.base .. "\n" .. account.username
end

local function read_json(filename)
    local file = filename and io.open(filename, "rb")
    if not file then return nil end
    local data = utils.parse_json(file:read(1024 * 1024) or "")
    file:close()
    if type(data) == "table" and type(data.accounts) == "table" and
        type(data.device) == "string" and data.device:match("^[%w_-]+$") then
        return data
    end
end

local function read()
    return read_json(path) or read_json(legacy_path) or {device = device, accounts = {}}
end

function profiles.list(provider)
    local data = read()
    local accounts, seen = {}, {}
    for _, profile in ipairs(data.accounts) do
        local kind = type(profile) == "table" and (profile.provider or "emby")
        local backend = providers[kind]
        if backend and (not provider or kind == provider) and type(profile.base) == "string" and
            type(profile.username) == "string" and profile.username ~= "" and backend.base_url(profile.base) == profile.base then
            local id = key(profile)
            if not seen[id] then
                profile.provider, profile.device = kind, data.device
                local account = sessions[id] or profile
                account.last_used = profile.last_used
                accounts[#accounts + 1] = account
                seen[id] = true
            end
        end
    end
    for id, account in pairs(sessions) do
        if not seen[id] and (not provider or account.provider == provider) then accounts[#accounts + 1] = account end
    end
    table.sort(accounts, function(a, b)
        if (a.last_used or 0) ~= (b.last_used or 0) then return (a.last_used or 0) > (b.last_used or 0) end
        return key(a) < key(b)
    end)
    return accounts
end

function profiles.new(base, username, provider)
    return {base = base, username = username, device = read().device, provider = provider or "emby"}
end

local function credential_command(action, account, callback)
    if platform ~= "linux" or not account.base or not account.username then
        if callback then callback(nil) end
        return
    end
    local args = {"secret-tool", action}
    if action == "store" then args[#args + 1] = "--label=mpv Media Library" end
    for _, value in ipairs({"application", "mpv-media-library", "provider", account.provider or "emby",
                            "server", account.base, "username", account.username}) do
        args[#args + 1] = value
    end
    local command = {name = "subprocess", args = args, playback_only = false, capture_stdout = true,
        capture_stderr = true, capture_size = 8192, stdin_data = action == "store" and account.token or nil}
    local timer
    local request = mp.command_native_async(command, function(ok, result)
        if timer then timer:kill() end
        if callback then callback(ok and result and result.status == 0 and result.stdout or nil) end
    end)
    timer = mp.add_timeout(5, function() mp.abort_async_command(request) end)
    return request
end

function profiles.lookup(account, callback)
    return credential_command("lookup", account, function(result)
        local token = type(result) == "string" and result:gsub("[\r\n]+$", "") or nil
        callback(token and token ~= "" and #token <= 4096 and not token:find('[%s%c"\\]') and token or nil)
    end)
end

function profiles.store_token(account, callback)
    return credential_command("store", account, function(result) callback(result ~= nil) end)
end

function profiles.invalidate(account)
    local id = key(account)
    if sessions[id] and sessions[id] ~= account then return end
    sessions[id] = nil
    account.token = nil
    if account.auto_login then credential_command("clear", account) end
end

local function disk_change(account, remove)
    if not path then return false end
    local record = {provider = account.provider, base = account.base, username = account.username,
                    auto_login = account.auto_login == true, last_used = account.last_used}
    if platform ~= "windows" then
        local result = mp.command_native({name = "subprocess", args = {"python3", helper, path, legacy_path},
            playback_only = false, capture_stdout = true, capture_stderr = true, capture_size = 8192,
            stdin_data = utils.format_json({record = record, device = account.device, remove = remove == true})})
        if result and result.status == 0 then return true end
        if platform == "linux" then return false end
    end
    local data = read()
    for i = #data.accounts, 1, -1 do
        local entry = data.accounts[i]
        if type(entry) == "table" and key(entry) == key(record) then table.remove(data.accounts, i) end
    end
    if not remove then data.accounts[#data.accounts + 1] = record end
    local temp = path .. "." .. utils.getpid() .. ".tmp"
    local file = io.open(temp, "wb")
    if not file then return false end
    local written = file:write(utils.format_json(data), "\n")
    local closed = file:close()
    if written and closed then
        if os.rename(temp, path) then return true end
        local backup = temp .. ".bak"
        if platform == "windows" and os.rename(path, backup) then
            if os.rename(temp, path) then os.remove(backup); return true end
            os.rename(backup, path)
        end
    end
    os.remove(temp)
    return false
end

function profiles.remember(account, persist)
    account.last_used = os.time()
    sessions[key(account)] = account
    if persist == false then return true end
    return disk_change(account)
end

function profiles.forget(account)
    profiles.invalidate(account)
    return disk_change(account, true)
end

return profiles
