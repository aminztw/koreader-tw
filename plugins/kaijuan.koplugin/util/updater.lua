-- 外掛版本檢查與 OTA 自動更新模組：讀取 GitHub Releases plugin-manifest.json、驗證 SHA-256／Lua 語法並執行原子替換
local JSON = require("json")
local Http = require("kaijuan.util.http")
local StringUtil = require("kaijuan.util.stringutil")

local Updater = {}

Updater.PLUGIN_ID = "kaijuan"
Updater.PLUGIN_FOLDER = "kaijuan.koplugin"
Updater.MANIFEST_URL =
    "https://github.com/aminztw/kaijuan.koplugin/releases/latest/download/plugin-manifest.json"
Updater.RELEASES_URL = "https://github.com/aminztw/kaijuan.koplugin/releases/latest"
Updater.REQUIRED_FILES = {
    "_meta.lua",
    "main.lua",
    "kaijuan.lua",
    "kaijuan_loader.lua",
    "version.txt",
    "ui/homeview.lua",
    "util/http.lua",
    "util/updater.lua",
}
Updater.MAX_ARCHIVE_ENTRIES = 500
Updater.MAX_ARCHIVE_UNCOMPRESSED_BYTES = 20 * 1024 * 1024

local COPY_CHUNK_SIZE = 65536

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

local function normalizePath(path)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    local norm = path:gsub("\\", "/"):gsub("//+", "/"):gsub("/+$", "")
    if norm == "" then
        norm = "/"
    end
    return norm
end

local function parentDir(path)
    local norm = normalizePath(path)
    if not norm or norm == "/" then
        return nil
    end
    local parent = norm:match("^(.*)/[^/]+$")
    if not parent or parent == "" then
        return norm:sub(1, 1) == "/" and "/" or "."
    end
    return parent
end

local function isInsideDir(path, dir)
    local p = normalizePath(path)
    local d = normalizePath(dir)
    if not p or not d then
        return false
    end
    if p == d then
        return true
    end
    if d == "/" then
        return p:sub(1, 1) == "/"
    end
    return p:sub(1, #d + 1) == (d .. "/")
end

local function shellQuote(str)
    return "'" .. tostring(str):gsub("'", "'\\''") .. "'"
end

local function resolveLfs(explicit)
    if explicit ~= nil then
        return explicit
    end
    local ok_kr, kr_lfs = pcall(require, "libs/libkoreader-lfs")
    if ok_kr and kr_lfs then
        return kr_lfs
    end
    local ok, lfs_mod = pcall(require, "lfs")
    if ok and lfs_mod then
        return lfs_mod
    end
    return nil
end

local function resolvePluginDir(explicit)
    if type(explicit) == "string" and explicit ~= "" then
        return normalizePath(explicit)
    end
    local ok, Loader = pcall(require, "kaijuan_loader")
    if ok and type(Loader) == "table" and type(Loader.getRoot) == "function" then
        local r = Loader.getRoot()
        if type(r) == "string" and r ~= "" then
            return normalizePath(r)
        end
    end
    return nil
end

local function versionFilePath()
    local root = resolvePluginDir()
    if root then
        return root .. "/version.txt"
    end
    return "version.txt"
end

local function fileExists(path)
    if type(path) ~= "string" or path == "" then
        return false
    end
    local fh = io.open(path, "rb")
    if fh then
        fh:close()
        return true
    end
    return false
end

local function fileSize(path, lfs_mod)
    if lfs_mod and type(lfs_mod.attributes) == "function" then
        local ok, sz = pcall(lfs_mod.attributes, path, "size")
        if ok and type(sz) == "number" and sz >= 0 then
            return sz
        end
    end
    local fh = io.open(path, "rb")
    if not fh then
        return 0
    end
    local sz = fh:seek("end") or 0
    fh:close()
    return sz
end

local function isSymlink(path, lfs_mod)
    if not path or not lfs_mod or type(lfs_mod.symlinkattributes) ~= "function" then
        return false
    end
    local ok, mode = pcall(lfs_mod.symlinkattributes, path, "mode")
    return ok and mode == "link"
end

local function isDirectory(path, lfs_mod)
    if type(path) ~= "string" or path == "" or not lfs_mod or type(lfs_mod.attributes) ~= "function" then
        return false
    end
    local ok, mode = pcall(lfs_mod.attributes, path, "mode")
    return ok and mode == "directory"
end

local function mkdirRecursive(dir, lfs_mod)
    local norm = normalizePath(dir)
    if not norm then
        return false, "invalid_dir"
    end
    if not lfs_mod or type(lfs_mod.mkdir) ~= "function" then
        return false, "missing_lfs"
    end
    if isDirectory(norm, lfs_mod) then
        return true, nil
    end
    local prefix = (norm:sub(1, 1) == "/") and "/" or ""
    local cur = prefix
    for part in norm:gmatch("[^/]+") do
        if cur == "" or cur == "/" then
            cur = cur .. part
        else
            cur = cur .. "/" .. part
        end
        if not isDirectory(cur, lfs_mod) then
            local ok, err = lfs_mod.mkdir(cur)
            if not ok and not isDirectory(cur, lfs_mod) then
                return false, tostring(err or ("mkdir failed: " .. cur))
            end
        end
    end
    return isDirectory(norm, lfs_mod), nil
end

local function removeTreeInside(target_dir, root_dir, lfs_mod)
    local norm_target = normalizePath(target_dir)
    local norm_root = normalizePath(root_dir)
    if
        not norm_target
        or not norm_root
        or norm_target == norm_root
        or not isInsideDir(norm_target, norm_root)
    then
        return false, "unsafe_path"
    end
    if not lfs_mod or type(lfs_mod.dir) ~= "function" then
        return false, "missing_lfs"
    end
    if not isDirectory(norm_target, lfs_mod) then
        if fileExists(norm_target) or isSymlink(norm_target, lfs_mod) then
            os.remove(norm_target)
        end
        return true, nil
    end
    local function purge(dir)
        if not isInsideDir(dir, norm_root) then
            return false, "unsafe_path"
        end
        local ok_iter, iter, state = pcall(lfs_mod.dir, dir)
        if not ok_iter or not iter then
            return false, "dir_iter_failed"
        end
        local children = {}
        for entry in iter, state do
            if entry ~= "." and entry ~= ".." then
                table.insert(children, dir .. "/" .. entry)
            end
        end
        for i = 1, #children do
            local child = children[i]
            if isSymlink(child, lfs_mod) then
                os.remove(child)
            elseif isDirectory(child, lfs_mod) then
                local ok_p, err_p = purge(child)
                if not ok_p then
                    return false, err_p
                end
            else
                os.remove(child)
            end
        end
        if type(lfs_mod.rmdir) == "function" then
            pcall(lfs_mod.rmdir, dir)
        end
        return true, nil
    end
    return purge(norm_target)
end

local function isSafeSegment(seg)
    return type(seg) == "string"
        and seg ~= ""
        and seg ~= "."
        and seg ~= ".."
        and not seg:find("[%z/\\:]")
end

local function isIgnoredArchiveEntry(parts)
    if #parts == 0 then
        return true
    end
    if parts[1] == "__MACOSX" then
        return true
    end
    local leaf = parts[#parts]
    return leaf == ".DS_Store" or leaf:sub(1, 2) == "._"
end

local function normalizeArchiveRelPath(raw_path, expected_folder)
    if type(raw_path) ~= "string" or raw_path == "" then
        return nil, "empty_entry_path"
    end
    if raw_path:sub(1, 1) == "/" or raw_path:sub(1, 1) == "\\" or raw_path:find("\\", 1, true)
        or raw_path:find(":", 1, true) or raw_path:find("%z") then
        return nil, "unsafe_archive_path"
    end
    if raw_path:sub(-1) == "/" then
        return nil, "directory"
    end
    local parts = {}
    for seg in raw_path:gmatch("[^/]+") do
        if not isSafeSegment(seg) then
            return nil, "unsafe_archive_path"
        end
        table.insert(parts, seg)
    end
    if isIgnoredArchiveEntry(parts) then
        return nil, "ignored"
    end
    if #parts >= 2 and parts[1] == expected_folder then
        local rel = {}
        for i = 2, #parts do
            table.insert(rel, parts[i])
        end
        return table.concat(rel, "/"), nil
    end
    return nil, "unexpected_archive_root"
end

local function isSystemReadOnlyPath(dir)
    if type(dir) ~= "string" then
        return false
    end
    return dir:match("^/system/") ~= nil
        or dir:match("^/vendor/") ~= nil
        or dir:match("^/product/") ~= nil
        or dir:match("^/data/app/") ~= nil
        or dir:match("^/apex/") ~= nil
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

function Updater.parseManifest(body, opts)
    opts = opts or {}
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
    local zip_url = StringUtil.assertValidString(decoded.zip_url) and StringUtil.trim(decoded.zip_url)
        or Updater.RELEASES_URL
    local sha = StringUtil.assertValidString(decoded.zip_sha256) and StringUtil.trim(decoded.zip_sha256):lower()
        or nil
    if sha and not sha:match("^[0-9a-f]+$") then
        sha = nil
    end
    if sha and #sha ~= 64 then
        sha = nil
    end
    local url_is_safe = zip_url:sub(1, 8):lower() == "https://"
        or (opts.allow_http == true and zip_url:sub(1, 7):lower() == "http://")
    return {
        id = StringUtil.assertValidString(decoded.id) and StringUtil.trim(decoded.id) or Updater.PLUGIN_ID,
        folder = StringUtil.assertValidString(decoded.folder) and StringUtil.trim(decoded.folder)
            or Updater.PLUGIN_FOLDER,
        version = ver,
        tag = StringUtil.assertValidString(decoded.tag) and decoded.tag or ("v" .. ver),
        zip_url = zip_url,
        zip_url_safe = url_is_safe,
        zip_sha256 = sha,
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

function Updater.canSelfUpdate(opts)
    opts = opts or {}
    local plugin_dir = resolvePluginDir(opts.plugin_dir)
    if not plugin_dir then
        return false, "plugin_dir_unknown"
    end
    if isSystemReadOnlyPath(plugin_dir) then
        return false, "read_only_system_dir"
    end
    local lfs_mod = resolveLfs(opts.lfs)
    if not lfs_mod then
        return false, "missing_lfs"
    end
    if not isDirectory(plugin_dir, lfs_mod) then
        return false, "plugin_dir_missing"
    end
    if isSymlink(plugin_dir, lfs_mod) then
        return false, "symlink_plugin_dir"
    end
    local parent = parentDir(plugin_dir)
    if not parent or not isDirectory(parent, lfs_mod) then
        return false, "parent_dir_missing"
    end
    local probe = parent .. "/.kaijuan_ota_probe_" .. tostring(os.time())
    local fh = io.open(probe, "wb")
    if not fh then
        return false, "read_only_dir"
    end
    fh:write("ok")
    fh:close()
    os.remove(probe)
    return true, nil
end

function Updater.sha256File(path, opts)
    opts = opts or {}
    if type(opts.sha256_file) == "function" then
        return opts.sha256_file(path)
    end
    if not fileExists(path) then
        return nil, "file_not_found"
    end
    local ok_sha, sha2 = pcall(require, "ffi/sha2")
    if ok_sha and sha2 and type(sha2.sha256) == "function" then
        local ok_stream, append = pcall(sha2.sha256)
        if ok_stream and type(append) == "function" then
            local fh, open_err = io.open(path, "rb")
            if not fh then
                return nil, tostring(open_err or "open_failed")
            end
            while true do
                local chunk = fh:read(COPY_CHUNK_SIZE)
                if not chunk then
                    break
                end
                append(chunk)
            end
            fh:close()
            local digest = append()
            if type(digest) == "string" and #digest == 64 then
                return digest:lower(), nil
            end
        end
    end
    local cmds = {
        "sha256sum " .. shellQuote(path) .. " 2>/dev/null",
        "shasum -a 256 " .. shellQuote(path) .. " 2>/dev/null",
    }
    for i = 1, #cmds do
        local pipe = io.popen(cmds[i], "r")
        if pipe then
            local out = pipe:read("*a") or ""
            pipe:close()
            local hex = out:match("^([0-9a-fA-F]+)")
            if hex and #hex == 64 then
                return hex:lower(), nil
            end
        end
    end
    return nil, "sha256_unavailable"
end

function Updater.extractZip(zip_path, stage_dir, opts)
    opts = opts or {}
    if type(opts.extract_zip) == "function" then
        return opts.extract_zip(zip_path, stage_dir, Updater.PLUGIN_FOLDER)
    end
    local lfs_mod = resolveLfs(opts.lfs)
    local ok_mk, mk_err = mkdirRecursive(stage_dir, lfs_mod)
    if not ok_mk then
        return false, mk_err or "mkdir_failed"
    end
    local max_entries = tonumber(opts.max_archive_entries) or Updater.MAX_ARCHIVE_ENTRIES
    local max_bytes = tonumber(opts.max_archive_bytes) or Updater.MAX_ARCHIVE_UNCOMPRESSED_BYTES

    local ok_arc, Archiver = pcall(require, "ffi/archiver")
    if ok_arc and Archiver and Archiver.Reader then
        local arc = Archiver.Reader:new()
        if not arc:open(zip_path) then
            local err = arc.err or "archive_open_failed"
            arc:close()
            return false, tostring(err)
        end
        local extracted = 0
        local entry_count = 0
        local total_bytes = 0
        local extract_err = nil
        for entry in arc:iterate() do
            entry_count = entry_count + 1
            if entry_count > max_entries then
                extract_err = "archive_too_many_entries"
                break
            end
            if type(entry) == "table" and entry.size ~= nil then
                total_bytes = total_bytes + (tonumber(entry.size) or 0)
                if total_bytes > max_bytes then
                    extract_err = "archive_too_large"
                    break
                end
            end
            local mode = type(entry) == "table" and entry.mode or nil
            if mode == "link" or mode == "symlink" then
                extract_err = "symlink_in_archive"
                break
            end
            if mode ~= "directory" and mode ~= "dir" then
                local entry_path = type(entry) == "table" and entry.path or nil
                local rel, rerr = normalizeArchiveRelPath(entry_path, Updater.PLUGIN_FOLDER)
                if rerr ~= "directory" and rerr ~= "ignored" then
                    if not rel then
                        extract_err = rerr or "unsafe_archive_path"
                        break
                    end
                    local dst = stage_dir .. "/" .. rel
                    local dst_parent = parentDir(dst)
                    local ok_p, perr = mkdirRecursive(dst_parent, lfs_mod)
                    if not ok_p then
                        extract_err = perr or "mkdir_failed"
                        break
                    end
                    local ok_ex = arc:extractToPath(entry_path, dst)
                    if not ok_ex then
                        extract_err = tostring(arc.err or "extract_failed")
                        break
                    end
                    extracted = extracted + 1
                end
            end
        end
        arc:close()
        if extract_err then
            return false, extract_err
        end
        if extracted == 0 then
            return false, "empty_archive"
        end
        return true, nil
    end

    local summary_pipe = io.popen("unzip -Zt " .. shellQuote(zip_path) .. " 2>/dev/null", "r")
    if summary_pipe then
        local summary = summary_pipe:read("*a") or ""
        summary_pipe:close()
        local uncompressed_bytes = tonumber(summary:match("(%d+)%s+bytes%s+uncompressed"))
        if uncompressed_bytes and uncompressed_bytes > max_bytes then
            return false, "archive_too_large"
        end
    end

    local list_pipe = io.popen("unzip -Z1 " .. shellQuote(zip_path) .. " 2>/dev/null", "r")
    if not list_pipe then
        return false, "archiver_unavailable"
    end
    local listed = list_pipe:read("*a") or ""
    list_pipe:close()
    if listed == "" then
        return false, "empty_or_invalid_archive"
    end
    local entry_count = 0
    local valid = 0
    for line in listed:gmatch("[^\r\n]+") do
        entry_count = entry_count + 1
        if entry_count > max_entries then
            return false, "archive_too_many_entries"
        end
        local rel, rerr = normalizeArchiveRelPath(line, Updater.PLUGIN_FOLDER)
        if rerr ~= "directory" and rerr ~= "ignored" then
            if not rel then
                return false, rerr or "unsafe_archive_path"
            end
            valid = valid + 1
        end
    end
    if valid == 0 then
        return false, "empty_archive"
    end
    local ok_unzip = os.execute("unzip -o -qq " .. shellQuote(zip_path)
        .. " -d " .. shellQuote(parentDir(stage_dir)) .. " >/dev/null 2>&1")
    if ok_unzip ~= 0 and ok_unzip ~= true then
        return false, "unzip_failed"
    end
    return true, nil
end

function Updater.validateStagedDir(stage_dir, opts)
    opts = opts or {}
    local lfs_mod = resolveLfs(opts.lfs)
    for i = 1, #Updater.REQUIRED_FILES do
        local rel = Updater.REQUIRED_FILES[i]
        if not fileExists(stage_dir .. "/" .. rel) then
            return false, "missing_required_file:" .. rel
        end
    end
    local validator = opts.validate_lua_fn or function(path)
        local chunk, err = loadfile(path)
        if not chunk then
            return false, err
        end
        return true, nil
    end
    local function checkTree(dir)
        local ok_iter, iter, state = pcall(lfs_mod.dir, dir)
        if not ok_iter or not iter then
            return false, "cannot_list_stage"
        end
        for entry in iter, state do
            if entry ~= "." and entry ~= ".." then
                local full = dir .. "/" .. entry
                if isSymlink(full, lfs_mod) then
                    return false, "symlink_in_stage"
                elseif isDirectory(full, lfs_mod) then
                    local ok_sub, sub_err = checkTree(full)
                    if not ok_sub then
                        return false, sub_err
                    end
                elseif entry:lower():sub(-4) == ".lua" then
                    local ok_lua, lua_err = validator(full)
                    if not ok_lua then
                        return false, "lua_syntax_error:" .. entry .. ":" .. tostring(lua_err)
                    end
                end
            end
        end
        return true, nil
    end
    return checkTree(stage_dir)
end

function Updater.installUpdate(manifest, opts)
    opts = opts or {}
    if type(manifest) ~= "table" or not StringUtil.assertValidString(manifest.zip_url) then
        return false, "invalid_manifest"
    end
    if not StringUtil.assertValidString(manifest.zip_sha256) or #manifest.zip_sha256 ~= 64 then
        return false, "missing_checksum"
    end
    local allow_http = opts.allow_http == true
    local zip_url = StringUtil.trim(manifest.zip_url)
    if zip_url:sub(1, 8):lower() ~= "https://" and not (allow_http and zip_url:sub(1, 7):lower() == "http://") then
        return false, "insecure_url"
    end

    local plugin_dir = resolvePluginDir(opts.plugin_dir)
    local lfs_mod = resolveLfs(opts.lfs)
    local writable, werr = Updater.canSelfUpdate({ plugin_dir = plugin_dir, lfs = lfs_mod })
    if not writable then
        return false, werr
    end

    local parent = parentDir(plugin_dir)
    local workspace_dir = parent .. "/.kaijuan_plugin_update_" .. tostring(os.time())
    local zip_path = workspace_dir .. "/plugin.zip"
    local stage_root = workspace_dir .. "/stage"
    local stage_dir = stage_root .. "/" .. Updater.PLUGIN_FOLDER
    local backup_dir = workspace_dir .. "/backup_" .. Updater.PLUGIN_FOLDER

    local function cleanup()
        if isInsideDir(workspace_dir, parent) and workspace_dir ~= parent then
            removeTreeInside(workspace_dir, parent, lfs_mod)
        end
    end

    local ok_mk, mk_err = mkdirRecursive(stage_root, lfs_mod)
    if not ok_mk then
        cleanup()
        return false, mk_err or "mkdir_failed"
    end

    local saved_zip, dl_err
    if type(opts.download_fn) == "function" then
        saved_zip, dl_err = opts.download_fn(zip_url, zip_path, opts)
    else
        saved_zip, dl_err = Http.download(zip_url, zip_path, {
            overwrite = true,
            timeout = opts.timeout or Http.DOWNLOAD_TIMEOUT,
            pid_file = opts.pid_file,
        })
    end
    if not saved_zip then
        cleanup()
        return false, tostring(dl_err or "download_failed")
    end

    local expected_sz = tonumber(manifest.zip_size_bytes) or 0
    if expected_sz > 0 and fileSize(saved_zip, lfs_mod) ~= expected_sz then
        cleanup()
        return false, "size_mismatch"
    end

    local actual_sha, sha_err = Updater.sha256File(saved_zip, opts)
    if not actual_sha then
        cleanup()
        return false, sha_err or "sha256_failed"
    end
    if actual_sha:lower() ~= manifest.zip_sha256:lower() then
        cleanup()
        return false, "checksum_mismatch"
    end

    local ok_ex, ex_err = Updater.extractZip(saved_zip, stage_dir, opts)
    if not ok_ex then
        cleanup()
        return false, ex_err or "extract_failed"
    end

    local ok_val, val_err = Updater.validateStagedDir(stage_dir, opts)
    if not ok_val then
        cleanup()
        return false, val_err or "validation_failed"
    end

    local rename_fn = opts.rename_fn or os.rename
    local ok_bak, bak_err = rename_fn(plugin_dir, backup_dir)
    if not ok_bak then
        cleanup()
        return false, "backup_failed:" .. tostring(bak_err)
    end

    local ok_swap, swap_err = rename_fn(stage_dir, plugin_dir)
    if not ok_swap then
        rename_fn(backup_dir, plugin_dir)
        cleanup()
        return false, "swap_failed:" .. tostring(swap_err)
    end

    cleanup()
    return true, {
        version = manifest.version,
        tag = manifest.tag,
        plugin_dir = plugin_dir,
    }
end

return Updater
