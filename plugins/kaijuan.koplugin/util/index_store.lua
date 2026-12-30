-- 本地索引熱更新與安全載入工具（三重防呆：原子驗證寫入、版本＋時間嚴格比對、損毀靜默退回）
local JSON = require("json")
local Http = require("kaijuan.util.http")
local StringUtil = require("kaijuan.util.stringutil")

local IndexStore = {}

local cache_dir_override = nil
local bundled_ts_override = nil
local bundled_ts_cache = nil

IndexStore.BUNDLED_INDEX_FILES = {
    "data/datagov_index.json",
    "data/taipei_pub_index.json",
    "data/openmuseum_index.json",
    "data/moex/index.json",
    "data/moj_law/manifest.json",
    "data/cbeta/index.json",
}

-- 純 Lua UTC ISO-8601 解析（YYYY-MM-DDTHH:MM:SSZ），不受裝置時區影響
function IndexStore.parseIsoUtc(iso)
    if type(iso) ~= "string" then
        return nil
    end
    local y, m, d, hh, mm, ss = iso:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)Z?$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    hh, mm, ss = tonumber(hh), tonumber(mm), tonumber(ss)
    if not (y and m and d and hh and mm and ss) then
        return nil
    end
    if m < 1 or m > 12 or d < 1 or d > 31 or hh > 23 or mm > 59 or ss > 59 then
        return nil
    end
    -- Howard Hinnant days_from_civil 演算法（回傳自 1970-01-01 起算之天數）
    if m <= 2 then
        y = y - 1
    end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m > 2) and (m - 3) or (m + 9)
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + hh * 3600 + mm * 60 + ss
end

function IndexStore._setBundledTimestampForTest(ts)
    bundled_ts_override = ts
    bundled_ts_cache = nil
end

function IndexStore.getNewestBundledTimestamp()
    if bundled_ts_override ~= nil then
        return tonumber(bundled_ts_override) or 0
    end
    if bundled_ts_cache ~= nil then
        return bundled_ts_cache
    end
    local newest = 0
    for __, rel in ipairs(IndexStore.BUNDLED_INDEX_FILES) do
        local path = IndexStore.resolvePluginPath(rel)
        local fh = io.open(path, "rb")
        if fh then
            local head = fh:read(512) or ""
            fh:close()
            local iso = head:match('"generated_at"%s*:%s*"([^"]+)"')
            local ts = iso and IndexStore.parseIsoUtc(iso) or nil
            if ts and ts > newest then
                newest = ts
            end
        end
    end
    bundled_ts_cache = newest
    return newest
end

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

IndexStore.stripBom = stripBom

function IndexStore.resolvePluginPath(relpath)
    local root = nil
    local ok, Loader = pcall(require, "kaijuan_loader")
    if ok and type(Loader) == "table" and type(Loader.getRoot) == "function" then
        local r = Loader.getRoot()
        if type(r) == "string" and r ~= "" then
            root = r
        end
    end
    if not root then
        local src = debug.getinfo(1, "S").source
        if type(src) == "string" and src:sub(1, 1) == "@" then
            root = src:sub(2):match("^(.*)[/\\]util[/\\][^/\\]+$")
        end
    end
    local clean_rel = tostring(relpath or ""):gsub("^/+", "")
    return (root or ".") .. "/" .. clean_rel
end

local function shellQuote(str)
    return "'" .. tostring(str):gsub("'", "'\\''") .. "'"
end

local function ensureDir(dir)
    if type(dir) ~= "string" or dir == "" then
        return false
    end
    local ok_lfs, lfs = pcall(require, "libs/libkoreader-lfs")
    if not (ok_lfs and type(lfs) == "table" and type(lfs.mkdir) == "function") then
        ok_lfs, lfs = pcall(require, "lfs")
    end
    if ok_lfs and type(lfs) == "table" and type(lfs.mkdir) == "function" then
        local cur = ""
        for part in dir:gmatch("[^/\\]+") do
            if cur == "" and dir:sub(1, 1) == "/" then
                cur = "/" .. part
            elseif cur == "" then
                cur = part
            else
                cur = cur .. "/" .. part
            end
            lfs.mkdir(cur)
        end
        return true
    end
    os.execute("mkdir -p " .. shellQuote(dir) .. " >/dev/null 2>&1")
    return true
end

function IndexStore._setCacheDirForTest(dir)
    cache_dir_override = dir
end

function IndexStore.getCacheDir()
    if StringUtil.assertValidString(cache_dir_override) then
        return cache_dir_override
    end
    local ok_ds, DataStorage = pcall(require, "datastorage")
    if ok_ds and type(DataStorage) == "table" and type(DataStorage.getSettingsDir) == "function" then
        return DataStorage:getSettingsDir() .. "/kaijuan_indexes"
    end
    return "./kaijuan_indexes"
end

function IndexStore.cachePath(rel_name)
    return IndexStore.getCacheDir() .. "/" .. tostring(rel_name)
end

local function readFile(path)
    if not StringUtil.assertValidString(path) then
        return nil
    end
    local fh = io.open(path, "rb")
    if not fh then
        return nil
    end
    local body = fh:read("*a")
    fh:close()
    return body
end

IndexStore.readFile = readFile

-- 解析索引 JSON 並提取驗證後之 metadata
function IndexStore.validateJson(body, opts)
    opts = opts or {}
    if type(body) ~= "string" or body == "" then
        return nil, nil, "索引內容為空"
    end
    local ok, decoded = pcall(JSON.decode, stripBom(body))
    if not ok or type(decoded) ~= "table" then
        return nil, nil, "索引 JSON 解析失敗"
    end

    -- 陣列型資料檔（例如 moj_law/laws_core.json）
    if opts.is_array then
        if #decoded == 0 then
            return nil, nil, "索引資料筆數為 0"
        end
        return decoded, {
            schema_version = nil,
            generated_at = "",
            count = #decoded,
        },
            nil
    end

    local schema = tonumber(decoded.schema_version)
    if not schema then
        return nil, nil, "索引缺少 schema_version"
    end
    local count = 0
    if type(decoded.items) == "table" then
        count = #decoded.items
    elseif type(decoded.exams) == "table" then
        count = #decoded.exams
    elseif type(decoded.core) == "table" and tonumber(decoded.core.count) then
        count = tonumber(decoded.core.count)
    elseif tonumber(decoded.total_active) then
        count = tonumber(decoded.total_active)
    elseif tonumber(decoded.total) then
        count = tonumber(decoded.total)
    end
    if count <= 0 then
        return nil, nil, "索引資料筆數為 0"
    end
    local generated_at = StringUtil.assertValidString(decoded.generated_at) and decoded.generated_at or ""
    return decoded, {
        schema_version = schema,
        generated_at = generated_at,
        count = count,
    },
        nil
end

-- 統一載入輔助函式：同時比對「外掛內建檔」與「熱更新快取檔」
-- 僅在快取檔解析成功、schema_version 相符、且 generated_at 嚴格大於內建檔時才採用快取
-- 回傳 body, source ("cache"|"builtin"), meta, decoded（避免呼叫端重複 JSON.decode）
function IndexStore.loadBest(opts)
    opts = opts or {}
    local builtin_body = readFile(opts.builtin_path)
    local cache_body = readFile(opts.cache_path)

    local builtin_decoded, builtin_meta = nil, nil
    if builtin_body then
        builtin_decoded, builtin_meta = IndexStore.validateJson(builtin_body, { is_array = opts.is_array })
    end

    if cache_body then
        local cache_decoded, cache_meta = IndexStore.validateJson(cache_body, { is_array = opts.is_array })
        if cache_decoded and cache_meta then
            if not builtin_decoded then
                -- 無可用內建檔時才直接採用合法快取
                return cache_body, "cache", cache_meta, cache_decoded
            end
            if opts.is_array then
                -- 搭配 manifest 更新之陣列檔，由 opts.allow_cache_when_array 控制是否採用
                if opts.allow_cache_when_array == true then
                    return cache_body, "cache", cache_meta, cache_decoded
                end
            else
                local same_schema = (cache_meta.schema_version == builtin_meta.schema_version)
                local newer = (cache_meta.generated_at ~= "")
                    and (builtin_meta.generated_at == "" or cache_meta.generated_at > builtin_meta.generated_at)
                if same_schema and newer then
                    return cache_body, "cache", cache_meta, cache_decoded
                end
            end
        end
    end

    if builtin_body and builtin_decoded then
        return builtin_body, "builtin", builtin_meta, builtin_decoded
    end
    return nil, nil, nil, nil
end

-- 原子寫入並驗證遠端索引：寫入 .part → JSON + schema_version + count > 0 驗證 → os.rename 覆蓋
-- 回傳 ok, meta, err
function IndexStore.updateRemoteIndex(rel_name, url, opts)
    opts = opts or {}
    local cache_path = IndexStore.cachePath(rel_name)
    local parent = cache_path:match("^(.*)[/\\][^/\\]+$")
    if parent then
        ensureDir(parent)
    end
    local part_path = cache_path .. ".part"
    os.remove(part_path)

    local body, http_err, status = Http.getBody(url, { timeout = opts.timeout or 20 })
    if not body or (status and status >= 400) then
        os.remove(part_path)
        return false, nil, http_err or string.format("伺服器回應錯誤（HTTP %s）", tostring(status))
    end

    local decoded, meta, val_err = IndexStore.validateJson(body, { is_array = opts.is_array })
    if not decoded then
        os.remove(part_path)
        return false, nil, val_err or "索引驗證失敗"
    end

    if opts.expected_schema and not opts.is_array and meta.schema_version ~= opts.expected_schema then
        os.remove(part_path)
        return false, nil, string.format(
            "索引版本不相符（遠端 v%s，需要 v%s）",
            tostring(meta.schema_version),
            tostring(opts.expected_schema)
        )
    end

    local fh, ferr = io.open(part_path, "wb")
    if not fh then
        return false, nil, "無法寫入暫存檔：" .. tostring(ferr)
    end
    local ok_w, werr = fh:write(body)
    fh:close()
    if not ok_w then
        os.remove(part_path)
        return false, nil, "寫入暫存檔失敗：" .. tostring(werr)
    end

    local ok_mv, mv_err = os.rename(part_path, cache_path)
    if not ok_mv then
        os.remove(part_path)
        return false, nil, "無法更新快取檔：" .. tostring(mv_err)
    end
    return true, meta, nil
end

function IndexStore.readCachedText(rel_name)
    return readFile(IndexStore.cachePath(rel_name))
end

function IndexStore.writeCachedText(rel_name, body)
    if type(body) ~= "string" or body == "" then
        return false, "快取內容為空"
    end
    local cache_path = IndexStore.cachePath(rel_name)
    local parent = cache_path:match("^(.*)[/\\][^/\\]+$")
    if parent then
        ensureDir(parent)
    end
    local part_path = cache_path .. ".part"
    os.remove(part_path)

    local fh, ferr = io.open(part_path, "wb")
    if not fh then
        return false, "無法寫入暫存檔：" .. tostring(ferr)
    end
    local ok_w, werr = fh:write(body)
    fh:close()
    if not ok_w then
        os.remove(part_path)
        return false, "寫入暫存檔失敗：" .. tostring(werr)
    end

    local ok_mv, mv_err = os.rename(part_path, cache_path)
    if not ok_mv then
        os.remove(part_path)
        return false, "無法更新快取檔：" .. tostring(mv_err)
    end
    return true, nil
end

local function defaultParseJson(body)
    local ok, decoded = pcall(JSON.decode, stripBom(body))
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析索引 JSON"
    end
    return decoded, nil
end

local function hashMatches(parsed, expected_u)
    if not StringUtil.assertValidString(expected_u) then
        return true
    end
    return type(parsed) == "table" and parsed.u == expected_u
end

-- 從本機快取（優先）或隨附路徑讀取分檔 JSON，若有指定 expected_u 則嚴格比對雜湊一致才回傳
function IndexStore.readVersionedLocal(opts)
    opts = opts or {}
    local parse = opts.parse or defaultParseJson
    local expected_u = opts.expected_u

    if StringUtil.assertValidString(opts.cache_rel) then
        local cache_body = IndexStore.readCachedText(opts.cache_rel)
        if cache_body then
            local parsed = parse(cache_body)
            if parsed and hashMatches(parsed, expected_u) then
                return parsed
            end
        end
    end

    if StringUtil.assertValidString(opts.builtin_path) then
        local builtin_body = readFile(opts.builtin_path)
        if builtin_body then
            local parsed = parse(builtin_body)
            if parsed and hashMatches(parsed, expected_u) then
                return parsed
            end
        end
    end

    return nil
end

-- 通用遠端分檔按需載入：記憶體快取 → 本機/快取（比對 u 雜湊）→ 遠端下載並原子寫入本機快取
function IndexStore.loadVersionedJson(opts)
    opts = opts or {}
    local parse = opts.parse or defaultParseJson
    local expected_u = opts.expected_u
    local mem_cache = opts.mem_cache
    local mem_key = opts.mem_key

    if mem_cache and mem_key ~= nil then
        local mem = mem_cache:get(mem_key)
        if mem and hashMatches(mem, expected_u) then
            return mem, nil
        end
    end

    local local_doc = IndexStore.readVersionedLocal(opts)
    if local_doc then
        if mem_cache and mem_key ~= nil then
            mem_cache:set(mem_key, local_doc)
        end
        return local_doc, nil
    end

    if not StringUtil.assertValidString(opts.url) then
        return nil, opts.missing_error or "無法載入索引分檔"
    end

    local body, http_err, status = Http.getBody(opts.url, { timeout = opts.timeout or 25 })
    if not body or (status and status >= 400) then
        local prefix = opts.error_prefix or "無法下載索引分檔"
        return nil, http_err or string.format("%s（HTTP %s）", prefix, tostring(status))
    end

    local parsed, parse_err = parse(body)
    if not parsed then
        return nil, parse_err or "無法解析索引 JSON"
    end

    if opts.write_cache ~= false and StringUtil.assertValidString(opts.cache_rel) then
        IndexStore.writeCachedText(opts.cache_rel, body)
    end
    if mem_cache and mem_key ~= nil then
        mem_cache:set(mem_key, parsed)
    end
    collectgarbage("step")
    return parsed, nil
end

return IndexStore
