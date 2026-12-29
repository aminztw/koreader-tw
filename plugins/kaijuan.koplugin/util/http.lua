-- HTTP 請求與下載工具：優先使用系統 curl（透過暫存 config 檔傳遞驗證與 header），無 curl 時降級 KOReader HTTP
local StringUtil = require("kaijuan.util.stringutil")
local FileCheck = require("kaijuan.util.filecheck")

local Http = {}

Http.USER_AGENT = "kaijuan.koplugin/0.1 (KOReader; https://github.com/aminztw/kaijuan.koplugin)"
Http.DEFAULT_TIMEOUT = 20
Http.DOWNLOAD_TIMEOUT = 120

local MAX_REDIRECTS = 5
local REDIRECT_CODES = {
    [301] = true,
    [302] = true,
    [303] = true,
    [307] = true,
    [308] = true,
}
local FLUSH_INTERVAL_BYTES = 16 * 1024
local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local custom_handler = nil
local custom_download_handler = nil
local curl_runner = nil
local has_curl_cached = nil

function Http.setHandler(fn)
    custom_handler = fn
end

function Http.setDownloadHandler(fn)
    custom_download_handler = fn
end

function Http.setCurlAvailable(val)
    if val == nil then
        has_curl_cached = nil
    else
        has_curl_cached = (val == true)
    end
end

function Http.setCurlRunner(fn)
    curl_runner = fn
end

local function pureBase64(data)
    local out = {}
    local len = #data
    local i = 1
    while i <= len do
        local a = data:byte(i) or 0
        local b = data:byte(i + 1)
        local c = data:byte(i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1 = math.floor(n / 262144) % 64 + 1
        local c2 = math.floor(n / 4096) % 64 + 1
        local c3 = math.floor(n / 64) % 64 + 1
        local c4 = n % 64 + 1
        table.insert(out, B64_CHARS:sub(c1, c1))
        table.insert(out, B64_CHARS:sub(c2, c2))
        table.insert(out, b and B64_CHARS:sub(c3, c3) or "=")
        table.insert(out, c and B64_CHARS:sub(c4, c4) or "=")
        i = i + 3
    end
    return table.concat(out)
end

local function base64Encode(data)
    local ok, mime = pcall(require, "mime")
    if ok and type(mime) == "table" and type(mime.b64) == "function" then
        return (mime.b64(data):gsub("[\r\n]", ""))
    end
    return pureBase64(data)
end

local function detectExtensionFromContentType(content_type)
    if type(content_type) ~= "string" or content_type == "" then
        return nil
    end
    local mime = (content_type:lower():match("^%s*([^;%s]+)")) or ""
    if mime == "application/pdf" then
        return "pdf"
    elseif mime == "text/html" or mime == "application/xhtml+xml" then
        return "html"
    end
    return nil
end

local function replaceExtension(path, ext)
    local base, cur_ext = path:match("^(.*)%.([^./]+)$")
    if base and cur_ext then
        if cur_ext:lower() == ext:lower() then
            return path
        end
        return base .. "." .. ext
    end
    return path .. "." .. ext
end

-- 保留已編碼 %XX 與 ASCII 字元，僅對空白與非 ASCII 位元組進行百分號編碼
function Http.normalizeUrl(url)
    if type(url) ~= "string" then
        return nil
    end
    local trimmed = StringUtil.trim(url)
    if trimmed == "" then
        return ""
    end
    return (
        trimmed:gsub("([ \128-\255])", function(ch)
            return string.format("%%%02X", string.byte(ch))
        end)
    )
end

local function shellQuote(str)
    return "'" .. tostring(str):gsub("'", "'\\''") .. "'"
end

local function curlConfigEscape(str)
    return tostring(str):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("[\r\n]", "")
end

local function isAndroidDevice()
    local ok_dev, Device = pcall(require, "device")
    if ok_dev and type(Device) == "table" and type(Device.isAndroid) == "function" then
        local ok_call, yes = pcall(Device.isAndroid, Device)
        if ok_call and yes then
            return true
        end
    end
    return false
end

local function hasCurl()
    if has_curl_cached ~= nil then
        return has_curl_cached
    end
    -- Android 系統內建 curl 常缺 CA 憑證或環境受限，改優先使用 KOReader 內建 OpenSSL/LuaSec
    if isAndroidDevice() then
        has_curl_cached = false
        return false
    end
    local ok = os.execute("command -v curl >/dev/null 2>&1")
    has_curl_cached = (ok == 0 or ok == true)
    return has_curl_cached
end

local tmp_seq = 0

local function makeTempFilePath(prefix, fallback_dir_file)
    tmp_seq = tmp_seq + 1
    local ok_ds, DataStorage = pcall(require, "datastorage")
    if ok_ds and type(DataStorage) == "table" and type(DataStorage.getSettingsDir) == "function" then
        local ok_dir, sdir = pcall(DataStorage.getSettingsDir, DataStorage)
        if ok_dir and type(sdir) == "string" and sdir ~= "" then
            local candidate = string.format(
                "%s/.kaijuan_%s_%d_%d",
                sdir:gsub("/+$", ""),
                prefix or "tmp",
                os.time(),
                tmp_seq
            )
            local f = io.open(candidate, "wb")
            if f then
                f:close()
                return candidate
            end
        end
    end
    if type(fallback_dir_file) == "string" and fallback_dir_file ~= "" then
        local candidate = string.format("%s.%s_%d", fallback_dir_file, prefix or "tmp", tmp_seq)
        local f = io.open(candidate, "wb")
        if f then
            f:close()
            return candidate
        end
    end
    local ok_tmp, tmp_path = pcall(os.tmpname)
    if ok_tmp and type(tmp_path) == "string" and tmp_path ~= "" then
        return tmp_path
    end
    return nil
end

local function isHttpsDowngrade(from_url, to_url)
    return type(from_url) == "string"
        and type(to_url) == "string"
        and from_url:sub(1, 8):lower() == "https://"
        and to_url:sub(1, 7):lower() == "http://"
end

local function writeCurlConfig(url, opts, output_path)
    local cfg_path = makeTempFilePath("curlcfg", output_path)
    if not cfg_path then
        return nil, "無法建立暫存設定檔（請確認儲存空間與檔案權限）"
    end
    os.execute("chmod 600 " .. shellQuote(cfg_path) .. " 2>/dev/null")
    local f, err = io.open(cfg_path, "wb")
    if not f then
        os.remove(cfg_path)
        return nil, err or "無法建立暫存設定檔"
    end
    local timeout = opts.timeout or Http.DEFAULT_TIMEOUT
    f:write('url = "', curlConfigEscape(url), '"\n')
    f:write('user-agent = "', curlConfigEscape(opts.user_agent or Http.USER_AGENT), '"\n')
    f:write("location\n")
    f:write("max-redirs = 5\n")
    if url:sub(1, 8):lower() == "https://" then
        f:write('proto-redir = "=https"\n')
    end
    f:write("silent\n")
    f:write("show-error\n")
    f:write(string.format("connect-timeout = %d\n", math.min(timeout, 20)))
    f:write(string.format("max-time = %d\n", timeout))
    if output_path then
        f:write('output = "', curlConfigEscape(output_path), '"\n')
    end
    if opts.auth and StringUtil.assertValidString(opts.auth.username) then
        f:write('user = "', curlConfigEscape(opts.auth.username .. ":" .. (opts.auth.password or "")), '"\n')
        f:write("anyauth\n")
    end
    if type(opts.headers) == "table" then
        for k, v in pairs(opts.headers) do
            f:write('header = "', curlConfigEscape(k .. ": " .. v), '"\n')
        end
    end
    f:close()
    return cfg_path
end

-- 透過 PID 檔安全終止背景 curl 子程序，並清除暫存 PID 檔
function Http.killPidFile(pid_file)
    if type(pid_file) ~= "string" or pid_file == "" then
        return
    end
    local f = io.open(pid_file, "rb")
    if f then
        local content = f:read(64) or ""
        f:close()
        local pid = content:match("(%d+)")
        if pid then
            os.execute("kill -TERM " .. pid .. " 2>/dev/null")
        end
    end
    os.remove(pid_file)
end

local function requestWithCurl(url, opts, output_path)
    local body_file = output_path or makeTempFilePath("curlbody")
    if not body_file then
        return nil, "無法建立暫存下載檔（請確認儲存空間與檔案權限）", nil, url
    end
    local cfg_path, cfg_err = writeCurlConfig(url, opts, body_file)
    if not cfg_path then
        if not output_path then
            os.remove(body_file)
        end
        return nil, cfg_err, nil, url
    end

    local curl_cmd = string.format(
        "curl -K %s -w %s 2>/dev/null",
        shellQuote(cfg_path),
        shellQuote("\n%{http_code}\t%{url_effective}\t%{content_type}")
    )
    local pid_file = (type(opts.pid_file) == "string" and opts.pid_file ~= "") and opts.pid_file or nil
    local cmd = curl_cmd
    if pid_file then
        cmd = string.format(
            "(%s & pid=$!; echo $pid > %s; wait $pid)",
            curl_cmd,
            shellQuote(pid_file)
        )
    end
    local pipe = io.popen(cmd, "r")
    local meta = pipe and pipe:read("*a") or ""
    if pipe then
        pipe:close()
    end
    os.remove(cfg_path)
    if pid_file then
        os.remove(pid_file)
    end

    local tail_line = meta:match("([^\r\n]+)%s*$") or ""
    local code_str, final_url, content_type = tail_line:match("(%d%d%d)\t([^\t\r\n]*)\t?([^\r\n]*)")
    local status = tonumber(code_str)
    final_url = (final_url and final_url ~= "") and final_url or url
    content_type = (content_type and content_type ~= "") and content_type or nil

    if output_path then
        if not status or status == 0 then
            return nil, "無法連線至伺服器", nil, final_url, content_type
        end
        return true, nil, status, final_url, content_type
    end

    local f = io.open(body_file, "rb")
    local body = f and f:read("*a") or nil
    if f then
        f:close()
    end
    os.remove(body_file)

    if not status or status == 0 then
        return nil, "無法連線至伺服器", nil, final_url, content_type
    end
    return body or "", nil, status, final_url, content_type
end

local function runCurl(url, opts, output_path)
    if curl_runner then
        return curl_runner(url, opts, output_path)
    end
    return requestWithCurl(url, opts, output_path)
end

local function loadHttpModule(url)
    local is_https = url:match("^https://") ~= nil
    local ok_lib, mod = pcall(require, is_https and "ssl.https" or "socket.http")
    if ok_lib and type(mod) == "table" and type(mod.request) == "function" then
        return mod, nil
    end
    return nil, "系統缺少 curl 且無法載入 KOReader HTTP 模組"
end

local function canUseKoreaderHttp(url)
    local mod = loadHttpModule(url)
    local ok_ltn, ltn12 = pcall(require, "ltn12")
    return mod ~= nil and ok_ltn and type(ltn12) == "table"
end

local function getHeaderValue(headers, target_lower)
    if type(headers) ~= "table" then
        return nil
    end
    if type(headers[target_lower]) == "string" and headers[target_lower] ~= "" then
        return headers[target_lower]
    end
    for k, v in pairs(headers) do
        if type(k) == "string" and k:lower() == target_lower and type(v) == "string" and v ~= "" then
            return v
        end
    end
    return nil
end

local function makeFileSink(output_path, total_timeout)
    local fh, ferr = io.open(output_path, "wb")
    if not fh then
        return nil, nil, "無法寫入暫存檔：" .. tostring(ferr)
    end
    local closed = false
    local start_ts = os.time()
    local written_since_flush = 0

    local function closeFile()
        if not closed then
            closed = true
            fh:close()
        end
    end

    local function sink(chunk, __)
        if not chunk then
            closeFile()
            return 1
        end
        if os.time() - start_ts > total_timeout then
            closeFile()
            return nil, "sink timeout"
        end
        local ok_write, werr = fh:write(chunk)
        if not ok_write then
            closeFile()
            return nil, werr
        end
        written_since_flush = written_since_flush + #chunk
        if written_since_flush >= FLUSH_INTERVAL_BYTES then
            fh:flush()
            written_since_flush = 0
        end
        return 1
    end

    return sink, closeFile, nil
end

local function makeTableSink(chunks, total_timeout)
    local start_ts = os.time()
    return function(chunk, __)
        if chunk then
            if os.time() - start_ts > total_timeout then
                return nil, "sink timeout"
            end
            table.insert(chunks, chunk)
        end
        return 1
    end
end

local function requestWithKoreader(url, opts, output_path)
    opts = opts or {}
    local ok_ltn, ltn12 = pcall(require, "ltn12")
    if not ok_ltn or type(ltn12) ~= "table" then
        return nil, "系統缺少 curl 且無法載入 KOReader HTTP 模組", nil, url
    end

    local is_download = (output_path ~= nil)
    local timeout = tonumber(opts.timeout) or (is_download and Http.DOWNLOAD_TIMEOUT or Http.DEFAULT_TIMEOUT)
    local block_timeout, total_timeout
    if is_download then
        block_timeout = math.min(timeout, 90)
        total_timeout = math.max(timeout, Http.DOWNLOAD_TIMEOUT)
    else
        block_timeout = timeout
        total_timeout = math.max(timeout * 2, 30)
    end

    local ok_su, socketutil = pcall(require, "socketutil")
    local has_socketutil = ok_su
        and type(socketutil) == "table"
        and type(socketutil.set_timeout) == "function"
        and type(socketutil.reset_timeout) == "function"
    local saved_timeouts = {}

    if has_socketutil then
        socketutil:set_timeout(block_timeout, total_timeout)
    end

    local function restoreTimeouts()
        if has_socketutil then
            pcall(socketutil.reset_timeout, socketutil)
        else
            for m, orig in pairs(saved_timeouts) do
                if orig == false then
                    m.TIMEOUT = nil
                else
                    m.TIMEOUT = orig
                end
            end
        end
    end

    local origin_site = StringUtil.siteOf(url)

    local function doRequest()
        local current_url = url
        for hop = 0, MAX_REDIRECTS do
            local mod, mod_err = loadHttpModule(current_url)
            if not mod then
                if output_path then
                    os.remove(output_path)
                end
                return nil, mod_err, nil, current_url
            end
            if not has_socketutil and saved_timeouts[mod] == nil then
                saved_timeouts[mod] = (mod.TIMEOUT == nil) and false or mod.TIMEOUT
                mod.TIMEOUT = block_timeout
            end

            local headers = {
                ["User-Agent"] = opts.user_agent or Http.USER_AGENT,
                ["Accept-Encoding"] = "identity",
            }
            if type(opts.headers) == "table" then
                for k, v in pairs(opts.headers) do
                    headers[k] = v
                end
            end
            if
                opts.auth
                and StringUtil.assertValidString(opts.auth.username)
                and origin_site ~= nil
                and StringUtil.siteOf(current_url) == origin_site
            then
                local creds = opts.auth.username .. ":" .. (opts.auth.password or "")
                headers["Authorization"] = "Basic " .. base64Encode(creds)
            end

            local res, code, resp_headers
            local chunks = nil
            for attempt = 1, 2 do
                local sink, close_fn, sink_err
                if output_path then
                    sink, close_fn, sink_err = makeFileSink(output_path, total_timeout)
                    if not sink then
                        return nil, sink_err, nil, current_url
                    end
                else
                    chunks = {}
                    sink = makeTableSink(chunks, total_timeout)
                end

                -- 每次呼叫都建立全新 request table（LuaSec 會就地寫入 req.create）
                local req = {
                    url = current_url,
                    method = "GET",
                    headers = headers,
                    sink = sink,
                    redirect = false,
                    response_headers = function(response_code)
                        return REDIRECT_CODES[response_code] == true
                    end,
                }
                if current_url:match("^https://") then
                    req.protocol = "any"
                    req.options = "all"
                end
                res, code, resp_headers = mod.request(req)
                if close_fn then
                    close_fn()
                end
                if not res and code == "wantread" and attempt == 1 then
                    res = nil
                else
                    break
                end
            end

            if not res then
                if output_path then
                    os.remove(output_path)
                end
                return nil, tostring(code or "連線失敗"), nil, current_url
            end

            local status = tonumber(code)
            local content_type = getHeaderValue(resp_headers, "content-type")
            local location = (status and REDIRECT_CODES[status]) and getHeaderValue(resp_headers, "location") or nil
            if location then
                if hop >= MAX_REDIRECTS then
                    if output_path then
                        os.remove(output_path)
                    end
                    return nil, "伺服器重新導向次數過多", status, current_url, content_type
                end
                local next_url = Http.normalizeUrl(StringUtil.absoluteUrl(current_url, location))
                if not StringUtil.isSafeUrl(next_url) then
                    if output_path then
                        os.remove(output_path)
                    end
                    return nil, "無效的重導向網址", status, current_url, content_type
                end
                if isHttpsDowngrade(current_url, next_url) then
                    if output_path then
                        os.remove(output_path)
                    end
                    return nil, "拒絕不安全的 HTTPS 降級重導向", status, current_url, content_type
                end
                current_url = next_url
            else
                if output_path then
                    return true, nil, status, current_url, content_type
                end
                return table.concat(chunks or {}), nil, status, current_url, content_type
            end
        end

        if output_path then
            os.remove(output_path)
        end
        return nil, "伺服器重新導向次數過多", nil, current_url, nil
    end

    local ok_call, r1, r2, r3, r4, r5 = pcall(doRequest)
    restoreTimeouts()
    if not ok_call then
        if output_path then
            os.remove(output_path)
        end
        return nil, "網路連線異常：" .. tostring(r1), nil, url, nil
    end
    return r1, r2, r3, r4, r5
end

-- 回傳 body, err, status, final_url, content_type
function Http.getBody(url, opts)
    opts = opts or {}
    url = Http.normalizeUrl(url)
    if not StringUtil.isSafeUrl(url) then
        return nil, "無效的網址", nil, url, nil
    end
    if custom_handler then
        return custom_handler(url, opts)
    end
    if hasCurl() then
        local body, err, status, final_url, content_type = runCurl(url, opts, nil)
        if body == nil and (not status or status == 0) and canUseKoreaderHttp(url) then
            return requestWithKoreader(url, opts, nil)
        end
        return body, err, status, final_url, content_type
    end
    return requestWithKoreader(url, opts, nil)
end

local function fileExists(path)
    local f = io.open(path, "rb")
    if f then
        f:close()
        return true
    end
    return false
end

local function fileSize(path)
    local f = io.open(path, "rb")
    if not f then
        return 0
    end
    local size = f:seek("end") or 0
    f:close()
    return size
end

-- 避免覆蓋已存在的同名檔案，加上 (2)、(3)...
local function uniqueDestPath(dest_path)
    if not fileExists(dest_path) then
        return dest_path
    end
    local base, ext = dest_path:match("^(.*)(%.[^./]+)$")
    if not base then
        base, ext = dest_path, ""
    end
    local n = 2
    while true do
        local candidate = string.format("%s (%d)%s", base, n, ext)
        if not fileExists(candidate) then
            return candidate
        end
        n = n + 1
    end
end

-- 下載到 dest_path.part，驗證檔案完整性與格式後再改名至最終路徑
-- 回傳 saved_path, err
function Http.download(url, dest_path, opts)
    opts = opts or {}
    url = Http.normalizeUrl(url)
    if not StringUtil.isSafeUrl(url) then
        return nil, "無效的下載網址"
    end
    local part_path = (type(opts.part_path) == "string" and opts.part_path ~= "")
            and opts.part_path
        or (dest_path .. ".part")
    os.remove(part_path)

    local dl_opts = {}
    for k, v in pairs(opts) do
        dl_opts[k] = v
    end
    dl_opts.timeout = opts.timeout or Http.DOWNLOAD_TIMEOUT
    dl_opts.part_path = part_path

    local ok, err, status, __, content_type
    if custom_download_handler then
        ok, err, status, __, content_type = custom_download_handler(url, part_path, dl_opts)
    elseif hasCurl() then
        ok, err, status, __, content_type = runCurl(url, dl_opts, part_path)
        if not ok and (not status or status == 0) and canUseKoreaderHttp(url) then
            os.remove(part_path)
            ok, err, status, __, content_type = requestWithKoreader(url, dl_opts, part_path)
        end
    else
        ok, err, status, __, content_type = requestWithKoreader(url, dl_opts, part_path)
    end

    if not ok or (status and (status < 200 or status >= 300)) then
        os.remove(part_path)
        if status and status >= 400 then
            return nil, string.format("伺服器回應錯誤（HTTP %d）", status)
        end
        return nil, err or "下載失敗"
    end

    if fileSize(part_path) == 0 then
        os.remove(part_path)
        return nil, "下載的檔案是空的"
    end

    local effective_type = opts.file_type
    if opts.detect_extension then
        local detected = detectExtensionFromContentType(content_type)
        if not detected then
            local head = FileCheck.head(part_path)
            if FileCheck.isFileType(head, "pdf") then
                detected = "pdf"
            elseif opts.allow_html and FileCheck.isWebPage(head) then
                detected = "html"
            end
        end
        if detected then
            effective_type = detected
        end
        if effective_type == "pdf" or effective_type == "html" then
            dest_path = replaceExtension(dest_path, effective_type)
        end
    end

    if effective_type then
        local problem, detail = FileCheck.problem(part_path, effective_type)
        if problem == "web page" then
            os.remove(part_path)
            return nil, "伺服器回傳了網頁而非電子書" .. (detail and ("（" .. detail .. "）") or "")
        elseif problem == "file type" then
            os.remove(part_path)
            return nil, string.format("下載檔案格式不符合 %s", effective_type:upper())
        end
    end

    if FileCheck.isCutOff(part_path) then
        os.remove(part_path)
        return nil, "檔案下載不完整，已自動取消儲存"
    end

    local final_path = opts.overwrite and dest_path or uniqueDestPath(dest_path)
    local renamed, rerr = os.rename(part_path, final_path)
    if not renamed then
        os.remove(part_path)
        return nil, "無法儲存電子書檔案：" .. tostring(rerr)
    end
    return final_path, nil
end

-- 將本地生成的電子書內容（例如 JSON 轉製的 HTML）原子寫入目標路徑
-- 回傳 saved_path, err
function Http.saveContent(content, dest_path, opts)
    opts = opts or {}
    if type(content) ~= "string" or #content == 0 then
        return nil, "沒有可儲存的內容"
    end
    local part_path = (type(opts.part_path) == "string" and opts.part_path ~= "")
            and opts.part_path
        or (dest_path .. ".part")
    os.remove(part_path)

    local f, ferr = io.open(part_path, "wb")
    if not f then
        return nil, "無法建立暫存檔：" .. tostring(ferr)
    end
    local ok_write, werr = f:write(content)
    f:close()
    if not ok_write then
        os.remove(part_path)
        return nil, "寫入檔案失敗：" .. tostring(werr)
    end

    if opts.file_type then
        local problem, detail = FileCheck.problem(part_path, opts.file_type)
        if problem == "web page" then
            os.remove(part_path)
            return nil, "產生內容為網頁而非預期電子書" .. (detail and ("（" .. detail .. "）") or "")
        elseif problem == "file type" then
            os.remove(part_path)
            return nil, string.format("產生檔案格式不符合 %s", opts.file_type:upper())
        end
    end

    local final_path = opts.overwrite and dest_path or uniqueDestPath(dest_path)
    local renamed, rerr = os.rename(part_path, final_path)
    if not renamed then
        os.remove(part_path)
        return nil, "無法儲存電子書檔案：" .. tostring(rerr)
    end
    return final_path, nil
end

return Http
