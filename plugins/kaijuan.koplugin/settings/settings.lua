-- 開卷外掛偏好設定持久化模組
local LuaSettings = require("luasettings")
local DataStorage = require("datastorage")
local StringUtil = require("kaijuan.util.stringutil")

local Settings = {}

local DEFAULT_FILE_TYPES = { "epub", "mobi", "pdf", "txt" }
local DEFAULT_SOURCES = {
    "epubtw",
    "wikisource",
    "gutenberg",
    "archive",
    "datagov",
    "moj_law",
    "moex",
    "openmuseum",
    "tcmb",
    "scriptures",
}
-- v1.6.0（加入開放博物館）之前已存在的內建書源清單，用於升級時自動啟用新增書源
local LEGACY_KNOWN_SOURCES = {
    "epubtw",
    "wikisource",
    "gutenberg",
    "archive",
    "datagov",
    "moj_law",
    "moex",
    "cbeta",
}

local instance = nil
local settings_path = nil

local function copyList(list)
    local out = {}
    if type(list) == "table" then
        for __, v in ipairs(list) do
            table.insert(out, v)
        end
    end
    return out
end

local function defaultDownloadDir()
    if G_reader_settings and G_reader_settings.readSetting then
        local home = G_reader_settings:readSetting("home_dir")
        if StringUtil.assertValidString(home) then
            return home
        end
    end
    if DataStorage and DataStorage.getDataDir then
        return DataStorage:getDataDir()
    end
    return "."
end

local function getStore()
    if not instance then
        settings_path = DataStorage:getSettingsDir() .. "/kaijuan_settings.lua"
        instance = LuaSettings:open(settings_path)
    end
    return instance
end

function Settings:reset()
    instance = nil
    settings_path = nil
end

function Settings:save()
    getStore():flush()
end

-- 繁簡顯示與 API 偏好："zh-hant" | "zh-hans" | "any"
function Settings:getScript()
    return getStore():readSetting("script") or "zh-hant"
end

function Settings:setScript(script)
    if script ~= "zh-hant" and script ~= "zh-hans" and script ~= "any" then
        script = "zh-hant"
    end
    getStore():saveSetting("script", script)
    self:save()
end

-- 是否啟用繁簡雙向關鍵字擴展搜尋
function Settings:getExpandZhSearch()
    local val = getStore():readSetting("expand_zh_search")
    if val == nil then
        return true
    end
    return val == true
end

function Settings:setExpandZhSearch(enabled)
    getStore():saveSetting("expand_zh_search", enabled == true)
    self:save()
end

-- 偏好的電子書格式順序
function Settings:getPreferredFileTypes()
    local saved = getStore():readSetting("file_types")
    if type(saved) == "table" and #saved > 0 then
        return copyList(saved)
    end
    return copyList(DEFAULT_FILE_TYPES)
end

function Settings:setPreferredFileTypes(file_types)
    if type(file_types) ~= "table" or #file_types == 0 then
        return false, "至少需保留一種電子書格式"
    end
    getStore():saveSetting("file_types", copyList(file_types))
    self:save()
    return true
end

-- 下載儲存資料夾
function Settings:getDefaultDownloadDir()
    return defaultDownloadDir()
end

function Settings:getDownloadDir()
    local dir = getStore():readSetting("download_dir")
    if StringUtil.assertValidString(dir) then
        return dir
    end
    return defaultDownloadDir()
end

function Settings:setDownloadDir(dir)
    if not StringUtil.assertValidString(dir) then
        return false, "資料夾路徑無效"
    end
    getStore():saveSetting("download_dir", dir)
    self:save()
    return true
end

-- 是否依書源自動建立子資料夾存放下載書檔（預設開啟）
function Settings:getGroupBySource()
    local val = getStore():readSetting("group_by_source")
    if val == nil then
        return true
    end
    return val == true
end

function Settings:setGroupBySource(enabled)
    getStore():saveSetting("group_by_source", enabled == true)
    self:save()
end

function Settings:resetDownloadDir()
    getStore():saveSetting("download_dir", nil)
    self:save()
end

-- 是否已看過新手歡迎提示橫幅
function Settings:isWelcomeSeen()
    return getStore():readSetting("welcome_seen") == true
end

function Settings:setWelcomeSeen(seen)
    getStore():saveSetting("welcome_seen", seen == true)
    self:save()
end

-- 最近搜尋紀錄（最多保留 8 筆，最新在最前，自動去重）
local MAX_SEARCH_HISTORY = 8

function Settings:getSearchHistory()
    local saved = getStore():readSetting("search_history")
    if type(saved) ~= "table" then
        return {}
    end
    local out = {}
    for __, item in ipairs(saved) do
        if type(item) == "string" then
            local trimmed = StringUtil.trim(item)
            if trimmed ~= "" then
                table.insert(out, trimmed)
            end
        end
    end
    return out
end

function Settings:addSearchHistory(query)
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return
    end
    local history = {}
    table.insert(history, trimmed)
    for __, item in ipairs(self:getSearchHistory()) do
        if item ~= trimmed and #history < MAX_SEARCH_HISTORY then
            table.insert(history, item)
        end
    end
    getStore():saveSetting("search_history", history)
    self:save()
end

function Settings:clearSearchHistory()
    getStore():saveSetting("search_history", {})
    self:save()
end

-- 最近下載紀錄（最多保留 10 筆，最新在最前，依檔案路徑去重）
local MAX_RECENT_DOWNLOADS = 10

local function normalizeDownloadEntry(entry)
    return {
        title = entry.title or "",
        authors = entry.authors or "",
        path = entry.path,
        source = entry.source or "",
        downloaded_at = tonumber(entry.downloaded_at) or 0,
    }
end

function Settings:getRecentDownloads()
    local saved = getStore():readSetting("recent_downloads")
    if type(saved) ~= "table" then
        return {}
    end
    local out = {}
    for __, item in ipairs(saved) do
        if type(item) == "table" and StringUtil.trim(item.path or "") ~= "" then
            table.insert(out, normalizeDownloadEntry(item))
        end
    end
    return out
end

function Settings:addRecentDownload(entry)
    if type(entry) ~= "table" then
        return
    end
    local clean_path = StringUtil.trim(entry.path or "")
    if clean_path == "" then
        return
    end
    local list = {}
    table.insert(list, normalizeDownloadEntry({
        title = entry.title,
        authors = entry.authors,
        path = clean_path,
        source = entry.source,
        downloaded_at = tonumber(entry.downloaded_at) or os.time(),
    }))
    for __, item in ipairs(self:getRecentDownloads()) do
        if item.path ~= clean_path and #list < MAX_RECENT_DOWNLOADS then
            table.insert(list, item)
        end
    end
    getStore():saveSetting("recent_downloads", list)
    self:save()
end

function Settings:removeRecentDownload(path)
    if not StringUtil.assertValidString(path) then
        return
    end
    local list = {}
    for __, item in ipairs(self:getRecentDownloads()) do
        if item.path ~= path then
            table.insert(list, item)
        end
    end
    getStore():saveSetting("recent_downloads", list)
    self:save()
end

function Settings:clearRecentDownloads()
    getStore():saveSetting("recent_downloads", {})
    self:save()
end

-- 啟用搜尋的書源 ID 列表（升級後自動合併尚未認識的新內建書源，不覆蓋既有取消勾選）
function Settings:getEnabledSources()
    local saved = getStore():readSetting("enabled_sources")
    if type(saved) ~= "table" then
        return copyList(DEFAULT_SOURCES)
    end
    local out = copyList(saved)
    local known = getStore():readSetting("known_builtin_sources")
    local known_list = (type(known) == "table") and known or LEGACY_KNOWN_SOURCES
    local known_set = {}
    for __, sid in ipairs(known_list) do
        known_set[sid] = true
    end
    local enabled_set = {}
    for __, sid in ipairs(out) do
        enabled_set[sid] = true
    end
    local upgraded = false
    for __, sid in ipairs(DEFAULT_SOURCES) do
        if not known_set[sid] and not enabled_set[sid] then
            table.insert(out, sid)
            enabled_set[sid] = true
            upgraded = true
        end
    end
    if upgraded then
        getStore():saveSetting("enabled_sources", out)
        getStore():saveSetting("known_builtin_sources", copyList(DEFAULT_SOURCES))
        self:save()
    end
    return out
end

function Settings:setEnabledSources(sources)
    if type(sources) ~= "table" then
        return false, "書源列表無效"
    end
    getStore():saveSetting("enabled_sources", copyList(sources))
    getStore():saveSetting("known_builtin_sources", copyList(DEFAULT_SOURCES))
    self:save()
    return true
end

-- 自訂 OPDS 書庫列表：{ { id, name, url, kind, search_url, username, password }, ... }
function Settings:getLibraries()
    local saved = getStore():readSetting("libraries")
    if type(saved) ~= "table" then
        return {}
    end
    local copy = {}
    for __, lib in ipairs(saved) do
        if type(lib) == "table" and StringUtil.assertValidString(lib.id) and StringUtil.assertValidString(lib.url) then
            table.insert(copy, {
                id = lib.id,
                name = lib.name or lib.url,
                url = lib.url,
                kind = lib.kind or "opds",
                search_url = lib.search_url,
                username = lib.username or "",
                password = lib.password or "",
            })
        end
    end
    return copy
end

function Settings:setLibraries(libraries)
    if type(libraries) ~= "table" then
        return false, "書庫列表無效"
    end
    getStore():saveSetting("libraries", libraries)
    self:save()
    return true
end

-- 自訂政府開放資料集清單：{ { id, title, agency, kind, url, dataset_id, summary }, ... }
local VALID_DATAGOV_KINDS = {
    dataset_v2 = true,
    datastore_json = true,
    article_json = true,
}

local function normalizeDataGovEntry(entry)
    return {
        id = StringUtil.trim(tostring(entry.id)),
        title = StringUtil.trim(tostring(entry.title or entry.dataset_id or entry.url or "")),
        agency = StringUtil.trim(tostring(entry.agency or "")),
        kind = VALID_DATAGOV_KINDS[entry.kind] and entry.kind or "dataset_v2",
        url = StringUtil.trim(tostring(entry.url or "")),
        dataset_id = entry.dataset_id and tostring(entry.dataset_id) or nil,
        summary = StringUtil.trim(tostring(entry.summary or "")),
    }
end

function Settings:getDataGovDatasets()
    local saved = getStore():readSetting("datagov_datasets")
    if type(saved) ~= "table" then
        return {}
    end
    local out = {}
    for __, item in ipairs(saved) do
        if type(item) == "table" and StringUtil.assertValidString(item.id) then
            local entry = normalizeDataGovEntry(item)
            if entry.title ~= "" and (entry.url ~= "" or entry.dataset_id ~= nil) then
                table.insert(out, entry)
            end
        end
    end
    return out
end

function Settings:addDataGovDataset(entry)
    if type(entry) ~= "table" or not StringUtil.assertValidString(entry.id) then
        return nil, "資料集設定無效"
    end
    local normalized = normalizeDataGovEntry(entry)
    if normalized.title == "" or (normalized.url == "" and not normalized.dataset_id) then
        return nil, "資料集資訊不完整"
    end
    local list = {}
    table.insert(list, normalized)
    for __, existing in ipairs(self:getDataGovDatasets()) do
        if existing.id ~= normalized.id then
            table.insert(list, existing)
        end
    end
    getStore():saveSetting("datagov_datasets", list)
    self:save()
    return normalized, nil
end

function Settings:removeDataGovDataset(id)
    if not StringUtil.assertValidString(id) then
        return
    end
    local list = {}
    for __, existing in ipairs(self:getDataGovDatasets()) do
        if existing.id ~= id then
            table.insert(list, existing)
        end
    end
    getStore():saveSetting("datagov_datasets", list)
    self:save()
end

-- 介面色彩模式："auto"（彩色閱讀器啟用柔和彩墨，黑白機維持高對比黑白）| "bw"（強制純黑白）
function Settings:getColorUI()
    local mode = getStore():readSetting("color_ui")
    if mode == "bw" then
        return "bw"
    end
    return "auto"
end

-- 常逛分類收藏（固定順序，上限 8 筆，依 source_id + url 識別）
local MAX_PINNED_SHELVES = 8

local function normalizeShelfEntry(entry)
    return {
        source_id = StringUtil.trim(tostring(entry.source_id or "")),
        url = StringUtil.trim(tostring(entry.url or "")),
        title = StringUtil.trim(tostring(entry.title or "")),
        source_name = StringUtil.trim(tostring(entry.source_name or "")),
    }
end

function Settings:getPinnedShelves()
    local saved = getStore():readSetting("pinned_shelves")
    if type(saved) ~= "table" then
        return {}
    end
    local out = {}
    for __, item in ipairs(saved) do
        if type(item) == "table" then
            local entry = normalizeShelfEntry(item)
            if entry.source_id ~= "" then
                table.insert(out, entry)
            end
        end
    end
    return out
end

function Settings:isShelfPinned(source_id, url)
    local clean_sid = StringUtil.trim(tostring(source_id or ""))
    local clean_url = StringUtil.trim(tostring(url or ""))
    if clean_sid == "" then
        return false
    end
    for __, entry in ipairs(self:getPinnedShelves()) do
        if entry.source_id == clean_sid and entry.url == clean_url then
            return true
        end
    end
    return false
end

function Settings:addPinnedShelf(entry)
    if type(entry) ~= "table" then
        return nil, "分類設定無效"
    end
    local normalized = normalizeShelfEntry(entry)
    if normalized.source_id == "" then
        return nil, "缺少書源識別碼"
    end
    local list = self:getPinnedShelves()
    for i, existing in ipairs(list) do
        if existing.source_id == normalized.source_id and existing.url == normalized.url then
            -- 原地更新標題與書源名，維持固定順序以利電子紙肌肉記憶
            list[i].title = normalized.title
            list[i].source_name = normalized.source_name
            getStore():saveSetting("pinned_shelves", list)
            self:save()
            return list[i], nil
        end
    end
    if #list >= MAX_PINNED_SHELVES then
        return nil, "最多可收藏 8 個常逛分類，請先移除不需要的項目"
    end
    table.insert(list, normalized)
    getStore():saveSetting("pinned_shelves", list)
    self:save()
    return normalized, nil
end

function Settings:removePinnedShelf(source_id, url)
    local clean_sid = StringUtil.trim(tostring(source_id or ""))
    local clean_url = StringUtil.trim(tostring(url or ""))
    if clean_sid == "" then
        return
    end
    local list = {}
    for __, existing in ipairs(self:getPinnedShelves()) do
        if not (existing.source_id == clean_sid and existing.url == clean_url) then
            table.insert(list, existing)
        end
    end
    getStore():saveSetting("pinned_shelves", list)
    self:save()
end

function Settings:clearPinnedShelves()
    getStore():saveSetting("pinned_shelves", {})
    self:save()
end

-- 上次瀏覽分類紀錄
function Settings:getLastShelf()
    local saved = getStore():readSetting("last_shelf")
    if type(saved) ~= "table" then
        return nil
    end
    local entry = normalizeShelfEntry(saved)
    if entry.source_id == "" then
        return nil
    end
    entry.visited_at = tonumber(saved.visited_at) or 0
    return entry
end

function Settings:setLastShelf(entry)
    if type(entry) ~= "table" then
        return nil
    end
    local normalized = normalizeShelfEntry(entry)
    if normalized.source_id == "" then
        return nil
    end
    normalized.visited_at = tonumber(entry.visited_at) or os.time()
    getStore():saveSetting("last_shelf", normalized)
    self:save()
    return normalized
end

function Settings:clearLastShelf()
    getStore():saveSetting("last_shelf", nil)
    self:save()
end

-- 上次更新本地索引的時間戳記（預設超過 7 天且已連網時提示更新；關閉提示後暫緩 3 天）
local INDEX_UPDATE_REMIND_SECONDS = 7 * 86400
local INDEX_UPDATE_SNOOZE_SECONDS = 3 * 86400

function Settings:getLastIndexUpdate()
    local ts = tonumber(getStore():readSetting("last_index_update"))
    if ts and ts > 0 then
        return ts
    end
    return 0
end

function Settings:setLastIndexUpdate(ts)
    local clean_ts = tonumber(ts) or os.time()
    getStore():saveSetting("last_index_update", clean_ts)
    getStore():saveSetting("index_update_snooze_until", 0)
    self:save()
    return clean_ts
end

function Settings:getIndexUpdateSnoozeUntil()
    local ts = tonumber(getStore():readSetting("index_update_snooze_until"))
    if ts and ts > 0 then
        return ts
    end
    return 0
end

function Settings:snoozeIndexUpdate(now_ts, duration_sec)
    local until_ts = (tonumber(now_ts) or os.time()) + (tonumber(duration_sec) or INDEX_UPDATE_SNOOZE_SECONDS)
    getStore():saveSetting("index_update_snooze_until", until_ts)
    self:save()
    return until_ts
end

function Settings:shouldSuggestIndexUpdate(now_ts, max_age_sec, baseline_ts)
    local now = tonumber(now_ts) or os.time()
    if now < self:getIndexUpdateSnoozeUntil() then
        return false
    end
    local max_age = tonumber(max_age_sec) or INDEX_UPDATE_REMIND_SECONDS
    local effective_last = math.max(self:getLastIndexUpdate(), tonumber(baseline_ts) or 0)
    return (now - effective_last) >= max_age
end

function Settings:setColorUI(mode)
    if mode ~= "bw" then
        mode = "auto"
    end
    getStore():saveSetting("color_ui", mode)
    self:save()
end

return Settings
