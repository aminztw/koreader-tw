-- 寶島書庫（epub.tw）：內建靜態 OPDS 1.2 台灣繁體中文合法書源（支援分類瀏覽與快取搜尋）
local Source = require("kaijuan.api.source")
local OpdsSource = require("kaijuan.api.opds")
local StringUtil = require("kaijuan.util.stringutil")
local Cache = require("kaijuan.util.cache")
local IndexStore = require("kaijuan.util.index_store")
local JSON = require("json")

local EpubTw = Source:extend {
    ID = "epubtw",
    NAME = "寶島書庫",
    CAN_BROWSE = true,
    ROOT_URL = "https://www.epub.tw/opds.xml",
}

local CACHE_TTL_SECONDS = 600
local MAX_CRAWL_DEPTH = 2
-- 搜尋在子程序執行，記憶體快取無法跨次搜尋保留；目錄很小且少異動，另存檔避免每次重爬
local CATALOG_DISK_REL = "epubtw/catalog.json"
local CATALOG_DISK_TTL_SECONDS = 6 * 3600

local client = OpdsSource.new(EpubTw.ID, {
    name = EpubTw.NAME,
    url = EpubTw.ROOT_URL,
    kind = OpdsSource.OPDS,
})

local catalog_cache = Cache.new(CACHE_TTL_SECONDS, 4)

function EpubTw.clearCache()
    catalog_cache:clear()
    os.remove(IndexStore.cachePath(CATALOG_DISK_REL))
end

local function loadCatalogFromDisk()
    local body = IndexStore.readCachedText(CATALOG_DISK_REL)
    if not body then
        return nil
    end
    local ok, decoded = pcall(JSON.decode, body)
    if not ok or type(decoded) ~= "table" or type(decoded.books) ~= "table" or #decoded.books == 0 then
        return nil
    end
    local age = os.time() - (tonumber(decoded.saved_at) or 0)
    -- 裝置時鐘倒退（age < 0）時不信任存檔
    if age < 0 or age >= CATALOG_DISK_TTL_SECONDS then
        return nil
    end
    return decoded.books
end

local function saveCatalogToDisk(books)
    local ok, body = pcall(JSON.encode, { saved_at = os.time(), books = books })
    if ok and type(body) == "string" then
        IndexStore.writeCachedText(CATALOG_DISK_REL, body)
    end
end

local function loadAllBooks()
    local cached = catalog_cache:get("all")
    if cached then
        return cached, nil
    end

    local from_disk = loadCatalogFromDisk()
    if from_disk then
        catalog_cache:set("all", from_disk)
        return from_disk, nil
    end

    local collected = {}
    local seen_books = {}
    local visited = {}
    local incomplete = false

    local function crawl(url, depth)
        if not url or visited[url] or depth > MAX_CRAWL_DEPTH then
            return nil
        end
        visited[url] = true

        local data, err = client:browse(url)
        if not data then
            incomplete = true
            return err
        end

        for __, book in ipairs(data.books or {}) do
            local key = tostring(book.id or book.display_title)
            if not seen_books[key] then
                seen_books[key] = true
                table.insert(collected, book)
            end
        end

        if depth < MAX_CRAWL_DEPTH then
            for __, folder in ipairs(data.folders or {}) do
                crawl(folder.url, depth + 1)
            end
        end

        if data.next_url then
            crawl(data.next_url, depth)
        end
        return nil
    end

    local root_err = crawl(EpubTw.ROOT_URL, 0)
    if root_err and #collected == 0 then
        return nil, root_err
    end

    catalog_cache:set("all", collected)
    -- 只存完整爬取的結果，避免中途斷線的殘缺目錄被保留數小時
    if not incomplete and #collected > 0 then
        saveCatalogToDisk(collected)
    end
    return collected, nil
end

local function matchesQuery(book, needle)
    for __, field in ipairs { book.display_title, book.authors, book.description } do
        if type(field) == "string" and field:lower():find(needle, 1, true) then
            return true
        end
    end
    return false
end

function EpubTw:browse(url)
    return client:browse(url or EpubTw.ROOT_URL)
end

function EpubTw:search(query, page)
    page = page or 1
    if page > 1 then
        return {}, nil, nil
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil
    end

    local all_books, err = loadAllBooks()
    if not all_books then
        return nil, err
    end

    local needle = trimmed:lower()
    local matched = {}
    for __, book in ipairs(all_books) do
        if matchesQuery(book, needle) then
            table.insert(matched, book)
        end
    end
    return matched, nil, nil
end

function EpubTw:resolveDownload(book)
    return client:resolveDownload(book)
end

return EpubTw
