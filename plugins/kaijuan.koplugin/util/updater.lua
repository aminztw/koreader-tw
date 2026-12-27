-- 外掛版本檢查模組：讀取 GitHub Releases 最新 plugin-manifest.json 並比對目前版本
local JSON = require("json")
local Http = require("kaijuan.util.http")
local StringUtil = require("kaijuan.util.stringutil")

local Updater = {}

Updater.MANIFEST_URL =
    "https://github.com/aminztw/kaijuan.koplugin/releases/latest/download/plugin-manifest.json"
Updater.RELEASES_URL = "https://github.com/aminztw/kaijuan.koplugin/releases/latest"

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

local function versionFilePath()
    local root = nil
    local ok, Loader = pcall(require, "kaijuan_loader")
    if ok and type(Loader) == "table" and type(Loader.getRoot) == "function" then
        local r = Loader.getRoot()
        if type(r) == "string" and r ~= "" then
            root = r
        end
    end
    if root then
        return root .. "/version.txt"
    end
    return "version.txt"
end

function Updater.getCurrentVersion()
    local fh = io.open(versionFilePath(), "rb")
    if fh then
        local raw = fh:read("*a")
        fh:close()
        local cleaned = StringUtil.trim(stripBom(raw or ""))
        if cleaned ~= "" then
            return cleaned
        end
    end
    local ok, meta = pcall(require, "kaijuan._meta")
    if ok and type(meta) == "table" and StringUtil.assertValidString(meta.version) then
        return StringUtil.trim(meta.version)
    end
    return "1.1.0"
end

local function parseVersionParts(raw)
    local s = StringUtil.trim(tostring(raw or "")):gsub("^[vV]", ""):gsub("%-.*$", "")
    local parts = {}
    for num in s:gmatch("(%d+)") do
        table.insert(parts, tonumber(num) or 0)
    end
    return parts
end

-- 回傳 -1 (a < b)、0 (a == b)、1 (a > b)
function Updater.compareVersions(a, b)
    local pa = parseVersionParts(a)
    local pb = parseVersionParts(b)
    local max_len = math.max(#pa, #pb)
    for i = 1, max_len do
        local na = pa[i] or 0
        local nb = pb[i] or 0
        if na < nb then
            return -1
        elseif na > nb then
            return 1
        end
    end
    return 0
end

function Updater.parseManifest(body)
    local raw = stripBom(body)
    if raw == "" then
        return nil, "更新資訊內容為空"
    end
    local ok, decoded = pcall(JSON.decode, raw)
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析更新資訊 JSON"
    end
    local ver = StringUtil.assertValidString(decoded.version) and StringUtil.trim(decoded.version) or nil
    if not ver then
        return nil, "更新資訊缺少版本號"
    end
    local notes = ""
    if type(decoded.release_notes_i18n) == "table" then
        if StringUtil.assertValidString(decoded.release_notes_i18n.zh_TW) then
            notes = StringUtil.trim(decoded.release_notes_i18n.zh_TW)
        elseif StringUtil.assertValidString(decoded.release_notes_i18n.en) then
            notes = StringUtil.trim(decoded.release_notes_i18n.en)
        end
    end
    return {
        version = ver,
        tag = StringUtil.assertValidString(decoded.tag) and decoded.tag or ("v" .. ver),
        zip_url = StringUtil.assertValidString(decoded.zip_url) and decoded.zip_url or Updater.RELEASES_URL,
        zip_sha256 = StringUtil.assertValidString(decoded.zip_sha256) and decoded.zip_sha256 or nil,
        zip_size_bytes = tonumber(decoded.zip_size_bytes),
        published_at = StringUtil.assertValidString(decoded.published_at) and decoded.published_at or nil,
        notes = notes,
    },
        nil
end

function Updater.check(current_version)
    local cur = StringUtil.assertValidString(current_version) and StringUtil.trim(current_version)
        or Updater.getCurrentVersion()
    local body, err, status = Http.getBody(Updater.MANIFEST_URL, { timeout = 15 })
    if not body or (status and status >= 400) then
        return nil, err or string.format("無法取得更新資訊（HTTP %s）", tostring(status))
    end
    local manifest, parse_err = Updater.parseManifest(body)
    if not manifest then
        return nil, parse_err
    end
    manifest.current_version = cur
    manifest.has_update = (Updater.compareVersions(cur, manifest.version) < 0)
    return manifest, nil
end

return Updater
