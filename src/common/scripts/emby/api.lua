local mp = require("mp")
local utils = require("mp.utils")

local api = {}

function api.base_url(address)
    address = address:match("^%s*(.-)%s*$"):gsub("/+$", "")
    local authority, path = address:match("^https?://([^/]+)(.*)$")
    if not authority or authority:find("[@%%]") or address:find("[%s%c?#\\]") then
        return nil
    end
    local tail = path:lower():match("/([^/]+)$")
    if tail ~= "emby" and tail ~= "mediabrowser" then
        address = address .. "/emby"
    end
    return address
end

function api.encode(value)
    return (tostring(value):gsub("([^%w_.~-])", function(char)
        return string.format("%%%02X", char:byte())
    end))
end

function api.url(account, path, params)
    local query = {}
    for key, value in pairs(params or {}) do
        query[#query + 1] = api.encode(key) .. "=" .. api.encode(value)
    end
    table.sort(query)
    return account.base .. path .. (#query > 0 and "?" .. table.concat(query, "&") or "")
end

local powershell = [[
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$request = $env:MPV_EMBY_REQUEST | ConvertFrom-Json
$headers = @{'Accept' = 'application/json'}
$request.headers.PSObject.Properties | ForEach-Object { $headers[$_.Name] = $_.Value }
$args = @{Uri = $request.url; Method = $request.method; Headers = $headers;
          UseBasicParsing = $true; MaximumRedirection = 0; TimeoutSec = $request.timeout}
if ($null -ne $request.body) {
    $args.Body = [System.Text.Encoding]::UTF8.GetBytes($request.body)
    $args.ContentType = 'application/json'
}
try {
    $response = Invoke-WebRequest @args
    [Console]::Write([string]$response.Content + "`n" + [int]$response.StatusCode)
} catch {
    if ($null -eq $_.Exception.Response) { exit 1 }
    [Console]::Write("`n" + [int]$_.Exception.Response.StatusCode)
}
]]

local function curl_escape(value)
    return '"' .. value:gsub("[\\\"]", "\\%0") .. '"'
end

local function make_command(method, url, headers, body, timeout)
    local command = {
        name = "subprocess",
        capture_stdout = true,
        capture_stderr = true,
        capture_size = 4 * 1024 * 1024,
        playback_only = false,
    }
    if mp.get_property("platform") == "windows" then
        -- mpv's Windows subprocess backend does not pipe stdin_data.
        command.args = {"powershell.exe", "-NoProfile", "-NonInteractive", "-Command", powershell}
        command.env = utils.get_env_list()
        for i = #command.env, 1, -1 do
            if command.env[i]:upper():match("^MPV_EMBY_REQUEST=") then
                table.remove(command.env, i)
            end
        end
        command.env[#command.env + 1] = "MPV_EMBY_REQUEST=" .. utils.format_json({
            url = url, method = method, headers = headers, body = body, timeout = timeout,
        })
    else
        command.args = {
            "curl", "--disable", "--silent", "--show-error", "--globoff",
            "--proto", "=http,https", "--connect-timeout", tostring(math.min(timeout, 4)),
            "--max-time", tostring(timeout), "--max-filesize", tostring(command.capture_size),
            "--request", method, "--write-out", "\n%{http_code}", "--config", "-",
        }
        local config = {
            "url = " .. curl_escape(url),
            'header = "Accept: application/json"',
        }
        for key, value in pairs(headers) do
            config[#config + 1] = "header = " .. curl_escape(key .. ": " .. value)
        end
        if body then
            config[#config + 1] = 'header = "Content-Type: application/json"'
            config[#config + 1] = "data-binary = " .. curl_escape(body)
        end
        command.stdin_data = table.concat(config, "\n") .. "\n"
    end
    return command
end

function api.authorization(account)
    local authorization = 'MediaBrowser Client="mpv.config", Device="mpv", Version="1", DeviceId="' ..
        account.device .. '"'
    if account.token then
        authorization = authorization .. ', Token="' .. account.token .. '"'
    end
    return authorization
end

function api.http(account, method, path, params, headers, data, callback, timeout)
    local body = data and utils.format_json(data)
    local command = make_command(method, api.url(account, path, params), headers, body, timeout or 12)
    return mp.command_native_async(command, function(success, result)
        if not success or not result or result.status ~= 0 then
            local reason = result and result.status == 28 and "timeout" or "transport"
            callback(nil, reason)
            return
        end
        local payload, code = result.stdout:match("^(.*)\n(%d%d%d)$")
        code = tonumber(code)
        if not code or code < 200 or code >= 300 then
            callback(nil, "http", code)
        elseif payload == "" then
            callback(true)
        else
            local decoded = utils.parse_json(payload)
            if type(decoded) == "table" then
                callback(decoded)
            else
                callback(nil, "invalid")
            end
        end
    end)
end

function api.request(account, method, path, params, data, callback, timeout)
    return api.http(account, method, path, params, {['X-Emby-Authorization'] = api.authorization(account)},
        data, callback, timeout)
end

function api.restore(account, callback)
    return api.request(account, "GET", "/Users/Me", nil, nil, function(result, reason, code)
        if type(result) == "table" and type(result.Id) == "string" and result.Id ~= "" then
            account.user = result.Id
            callback(account)
        else
            callback(nil, reason or "invalid", code)
        end
    end)
end

function api.logout(account)
    return api.request(account, "POST", "/Sessions/Logout", nil, nil, function() end, 3)
end

function api.login(account, password, callback)
    return api.request(account, "POST", "/Users/AuthenticateByName", nil, {
        Username = account.username, Pw = password,
    }, function(result, reason, code)
        if type(result) ~= "table" then
            callback(nil, reason or "invalid", code)
            return
        end
        local token = result.AccessToken
        local user = type(result.User) == "table" and result.User.Id
        if type(token) ~= "string" or token == "" or token:find('[%s%c"\\]') or
            type(user) ~= "string" or user == "" then
            callback(nil, "invalid")
            return
        end
        account.token = token
        account.user = user
        callback(account)
    end)
end

return api
