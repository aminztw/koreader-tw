-- 統一書籍資料模型、檔案大小格式化與中文安全存檔路徑
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")

local Book = {}

local UNITS = { [""] = 1, k = 1024, m = 1024 * 1024, g = 1024 * 1024 * 1024 }

Book.SOURCE_FOLDERS = {
    datagov = "臺灣政府書庫",
    moj_law = "全國法規資料庫",
    moex = "考選部歷屆試題",
    openmuseum = "開放博物館",
    tcmb = "國家文化記憶庫",
    cbeta = "CBETA佛典",
    scriptures = "宗教經典",
    epubtw = "寶島書庫",
    wikisource = "維基文庫",
    gutenberg = "古騰堡中文書庫",
    archive = "公開數位圖書館",
}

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

Book.ensureDir = ensureDir

function Book.sourceFolderName(source)
    if not StringUtil.assertValidString(source) then
        return nil
    end
    if Book.SOURCE_FOLDERS[source] then
        return Book.SOURCE_FOLDERS[source]
    end
    local cleaned = ZhUtil.cleanFileName(source)
    return cleaned ~= "" and cleaned or nil
end

function Book.targetDir(book, folder, group_by_source)
    local base = (folder or "."):gsub("/+$", "")
    if type(book) == "table" and StringUtil.assertValidString(book.custom_subdir) then
        local safe_parts = {}
        for part in tostring(book.custom_subdir):gmatch("[^/\\]+") do
            if part ~= "" and part ~= "." and part ~= ".." then
                table.insert(safe_parts, part)
            end
        end
        if #safe_parts > 0 then
            return base .. "/" .. table.concat(safe_parts, "/")
        end
    end
    if group_by_source and type(book) == "table" then
        local sub = Book.sourceFolderName(book.source)
        if sub then
            return base .. "/" .. sub
        end
    end
    return base
end

function Book.new(source, fields, fallback_title)
    local book = { source = source }
    for k, v in pairs(fields or {}) do
        book[k] = v
    end
    local raw_title = fields and fields.title or ""
    local file_title = ZhUtil.cleanFileName(raw_title)
    book.title = file_title ~= "" and file_title or (fallback_title or "book")
    book.display_title = StringUtil.trim(StringUtil.collapseWhitespace(raw_title))
    if book.display_title == "" then
        book.display_title = book.title
    end
    book.authors = StringUtil.assertValidString(fields and fields.authors) and fields.authors or "未知作者"
    book.file_type = type(fields and fields.file_type) == "string" and fields.file_type:lower() or "epub"
    return book
end

function Book.formatSize(bytes)
    bytes = tonumber(bytes)
    if not bytes or bytes <= 0 then
        return nil
    end
    if bytes < 1024 * 1024 then
        return string.format("%d kB", math.max(1, math.floor(bytes / 1024 + 0.5)))
    end
    return string.format("%.1f MB", bytes / (1024 * 1024))
end

function Book.parseSize(size)
    local number, unit = tostring(size or ""):lower():match("^%s*([%d%.]+)%s*([kmg]?)i?b%s*$")
    number = tonumber(number)
    return (number and number > 0) and (number * UNITS[unit]) or nil
end

function Book.fileName(book)
    local base = ZhUtil.cleanFileName(book.title or book.display_title or "book")
    if base == "" then
        base = "book"
    end
    local ext = (book.file_type or "epub"):lower():gsub("[^%w]", "")
    if ext == "" then
        ext = "epub"
    end
    return base .. "." .. ext
end

function Book.path(book, folder, group_by_source)
    local dir = Book.targetDir(book, folder, group_by_source)
    return dir .. "/" .. Book.fileName(book)
end

local function nonEmptyFile(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local size = f:seek("end") or 0
    f:close()
    if size > 0 then
        return path
    end
    return nil
end

-- 檢查下載資料夾中是否已有非空同名書檔（開啟子資料夾時向下相容舊版根目錄）
function Book.existingPath(book, folder, group_by_source)
    if type(book) ~= "table" then
        return nil
    end
    if group_by_source then
        local grouped = nonEmptyFile(Book.path(book, folder, true))
        if grouped then
            return grouped
        end
    end
    return nonEmptyFile(Book.path(book, folder, false))
end

return Book
