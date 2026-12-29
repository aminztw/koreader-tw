-- 臺北市資料大平臺（data.taipei）遠端按需分檔書庫模組（隸屬臺灣政府書庫子入口）
-- zip 僅內建 <1 KB manifest.json；各分類與 5 冊以上多冊明細按需下載並依 u 雜湊快取
local JSON = require("json")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")
local Cache = require("kaijuan.util.cache")

local TaipeiPub = {}

TaipeiPub.SOURCE_ID = "datagov"
TaipeiPub.LICENSE_NAME = "政府資料開放授權條款－第1版"
TaipeiPub.LICENSE_URL = "https://data.taipei/license"
TaipeiPub.RAW_BASE = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/taipei_pub/"
TaipeiPub.MANIFEST_URL = TaipeiPub.RAW_BASE .. "manifest.json"
TaipeiPub.MANIFEST_RELPATH = "data/taipei_pub/manifest.json"
TaipeiPub.PDF_BASE = "https://data.taipei/api/dataset/"
TaipeiPub.UNCACHED_HINT = "（尚未快取，點入即可離線搜尋）"

local FETCH_TIMEOUT = 25
local INDEX_CACHE_TTL_SECONDS = 3600
local MULTI_ATTACH_MAX = 4
local MAX_SEARCH_BOOKS = 25
local MAX_SEARCH_FOLDERS = 20

local manifest_cache = Cache.new(INDEX_CACHE_TTL_SECONDS, 2)
local cat_cache = Cache.new(INDEX_CACHE_TTL_SECONDS, 6)
local item_cache = Cache.new(INDEX_CACHE_TTL_SECONDS, 16)

function TaipeiPub.clearCache()
    manifest_cache:clear()
    cat_cache:clear()
    item_cache:clear()
end

local function isValidSplitFile(f)
    if type(f) ~= "string" or f == "" or f:find("..", 1, true) then
        return false
    end
    return f:match("^[%w_%-]+%.json$") ~= nil or f:match("^items/[%w_%-]+%.json$") ~= nil
end

local function normalizeHttpsUrl(raw_url)
    if not StringUtil.assertValidString(raw_url) then
        return nil
    end
    local cleaned = StringUtil.trim(raw_url)
    local scheme, authority, rest = cleaned:match("^(https?)://([^/?#]+)(.*)$")
    if scheme and authority then
        local path, suffix = rest:match("^([^?#]*)(.*)$")
        if path and path ~= "" then
            path = path:gsub("//+", "/")
        end
        cleaned = scheme .. "://" .. authority .. (path or "") .. (suffix or "")
    end
    cleaned = Http.normalizeUrl(cleaned)
    if not (StringUtil.isSafeUrl(cleaned) and cleaned:match("^https://")) then
        return nil
    end
    return cleaned
end

local function formatCountTitle(base, count)
    if count and count > 0 then
        return string.format("%s（%d）", base, count)
    end
    return base
end

local function extractYear(raw_date)
    if not StringUtil.assertValidString(raw_date) then
        return nil
    end
    return StringUtil.trim(raw_date):match("(%d%d%d%d)")
end

function TaipeiPub.expandPdfUrl(raw, pdf_base)
    if not StringUtil.assertValidString(raw) then
        return nil
    end
    local trimmed = StringUtil.trim(raw)
    if trimmed:match("^https://") then
        return normalizeHttpsUrl(trimmed)
    end
    local pid, rid = trimmed:match("^([%w%-]+)/([%w%-]+)$")
    if pid and rid then
        local base = StringUtil.assertValidString(pdf_base) and pdf_base or TaipeiPub.PDF_BASE
        return normalizeHttpsUrl(base .. pid .. "/resource/" .. rid .. "/download")
    end
    return nil
end

local function normalizeManifestDecoded(decoded)
    if type(decoded) ~= "table" or type(decoded.categories) ~= "table" then
        return nil, "無法解析臺北市出版品書庫目錄（manifest.json）"
    end
    local cats = {}
    for __, c in ipairs(decoded.categories) do
        if
            type(c) == "table"
            and StringUtil.assertValidString(c.id)
            and StringUtil.assertValidString(c.name)
            and isValidSplitFile(c.f)
        then
            table.insert(cats, {
                id = StringUtil.trim(c.id),
                name = StringUtil.trim(c.name),
                desc = StringUtil.assertValidString(c.desc) and c.desc or "",
                f = c.f,
                n = tonumber(c.n) or 0,
                u = StringUtil.assertValidString(c.u) and c.u or nil,
            })
        end
    end
    if #cats == 0 then
        return nil, "臺北市出版品書庫目錄為空"
    end
    return {
        schema_version = tonumber(decoded.schema_version) or 1,
        generated_at = StringUtil.assertValidString(decoded.generated_at) and decoded.generated_at or "",
        source = decoded.source or "data.taipei",
        license = StringUtil.assertValidString(decoded.license) and decoded.license or "OGDL-TW-1.0",
        pdf_base = StringUtil.assertValidString(decoded.pdf_base) and decoded.pdf_base or TaipeiPub.PDF_BASE,
        total = tonumber(decoded.total) or 0,
        categories = cats,
    },
        nil
end

function TaipeiPub.parseManifest(body)
    local raw = IndexStore.stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok then
        return nil, "無法解析臺北市出版品書庫目錄（manifest.json）"
    end
    return normalizeManifestDecoded(decoded)
end

function TaipeiPub.loadLocalManifest()
    local body, __, __, decoded = IndexStore.loadBest({
        builtin_path = IndexStore.resolvePluginPath(TaipeiPub.MANIFEST_RELPATH),
        cache_path = IndexStore.cachePath("taipei_pub/manifest.json"),
    })
    if not body then
        return nil, "找不到本機臺北市出版品書庫目錄檔"
    end
    if type(decoded) == "table" then
        return normalizeManifestDecoded(decoded)
    end
    return TaipeiPub.parseManifest(body)
end

function TaipeiPub.loadManifest()
    local cached = manifest_cache:get("manifest")
    if cached then
        return cached, nil
    end
    local local_m, local_err = TaipeiPub.loadLocalManifest()
    if local_m then
        manifest_cache:set("manifest", local_m)
        return local_m, nil
    end
    local body, http_err, status = Http.getBody(TaipeiPub.MANIFEST_URL, { timeout = 12 })
    if body and (not status or status < 400) then
        local m, parse_err = TaipeiPub.parseManifest(body)
        if m then
            IndexStore.writeCachedText("taipei_pub/manifest.json", body)
            manifest_cache:set("manifest", m)
            return m, nil
        end
        http_err = parse_err
    end
    return nil, local_err or http_err or "無法載入臺北市出版品書庫目錄"
end

function TaipeiPub.updateIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex("taipei_pub/manifest.json", TaipeiPub.MANIFEST_URL)
    if not ok then
        return false, nil, err
    end
    TaipeiPub.clearCache()
    local manifest = TaipeiPub.loadLocalManifest()
    if manifest and manifest.total and manifest.total > 0 then
        meta.count = manifest.total
    end
    return true, meta, nil
end

local function findManifestCategory(manifest, cat_id)
    if not (manifest and type(manifest.categories) == "table") then
        return nil
    end
    for __, c in ipairs(manifest.categories) do
        if c.id == cat_id then
            return c
        end
    end
    return nil
end

function TaipeiPub.parseCategoryJson(body, default_pdf_base)
    local raw = IndexStore.stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        return nil, "無法解析臺北市出版品分類清單"
    end
    local default_license = StringUtil.assertValidString(decoded.license) and decoded.license or "OGDL-TW-1.0"
    local pdf_base = StringUtil.assertValidString(decoded.pdf_base) and decoded.pdf_base
        or default_pdf_base
        or TaipeiPub.PDF_BASE
    local items = {}
    for __, item in ipairs(decoded.items) do
        if type(item) == "table" and StringUtil.assertValidString(item.id) and StringUtil.assertValidString(item.t) then
            local entry = {
                id = StringUtil.trim(item.id),
                title = StringUtil.trim(item.t),
                agency = StringUtil.assertValidString(item.a) and item.a or "臺北市政府",
                category = StringUtil.assertValidString(decoded.id) and decoded.id or "taipei_city",
                updated = StringUtil.assertValidString(item.u) and item.u or "",
                summary = StringUtil.assertValidString(item.s) and item.s or "",
                license = StringUtil.assertValidString(item.l) and item.l or default_license,
            }
            if type(item.f) == "string" and isValidSplitFile(item.f) then
                entry.f = item.f
                entry.n = tonumber(item.n) or 0
                entry.vu = StringUtil.assertValidString(item.vu) and item.vu or nil
                table.insert(items, entry)
            else
                local pdfs = {}
                if type(item.pdfs) == "table" and #item.pdfs > 0 then
                    for idx, vol in ipairs(item.pdfs) do
                        if type(vol) == "table" then
                            local expanded = TaipeiPub.expandPdfUrl(vol.p or vol.url, pdf_base)
                            if expanded then
                                local label = StringUtil.assertValidString(vol.l) and StringUtil.trim(vol.l)
                                    or (StringUtil.assertValidString(vol.label) and StringUtil.trim(vol.label))
                                    or string.format("第 %d 冊", idx)
                                table.insert(pdfs, { label = label, url = expanded })
                            end
                        end
                    end
                elseif StringUtil.assertValidString(item.p) or StringUtil.assertValidString(item.pdf) then
                    local expanded = TaipeiPub.expandPdfUrl(item.p or item.pdf, pdf_base)
                    if expanded then
                        table.insert(pdfs, { label = "全文", url = expanded })
                    end
                end
                if #pdfs > 0 then
                    entry.pdfs = pdfs
                    table.insert(items, entry)
                end
            end
        end
    end
    local doc = {
        id = decoded.id,
        u = StringUtil.assertValidString(decoded.u) and decoded.u or nil,
        license = default_license,
        pdf_base = pdf_base,
        items = items,
    }
    decoded = nil
    collectgarbage("step")
    return doc, nil
end

local function categoryLoadOpts(cat_entry, pdf_base)
    return {
        mem_cache = cat_cache,
        mem_key = cat_entry.id,
        cache_rel = "taipei_pub/" .. cat_entry.f,
        builtin_path = IndexStore.resolvePluginPath("data/taipei_pub/" .. cat_entry.f),
        url = TaipeiPub.RAW_BASE .. cat_entry.f,
        expected_u = cat_entry.u,
        timeout = FETCH_TIMEOUT,
        error_prefix = "無法下載分類索引",
        parse = function(body)
            return TaipeiPub.parseCategoryJson(body, pdf_base)
        end,
    }
end

local function readMatchingLocalCategory(cat_entry, pdf_base)
    if not (cat_entry and isValidSplitFile(cat_entry.f)) then
        return nil
    end
    return IndexStore.readVersionedLocal(categoryLoadOpts(cat_entry, pdf_base))
end

function TaipeiPub.loadCategory(cat_entry, pdf_base)
    if type(cat_entry) ~= "table" or not isValidSplitFile(cat_entry.f) then
        return nil, "無效的臺北市出版品分類檔名"
    end
    return IndexStore.loadVersionedJson(categoryLoadOpts(cat_entry, pdf_base))
end

function TaipeiPub.parseItemDetail(body, default_pdf_base)
    local raw = IndexStore.stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" or type(decoded.pdfs) ~= "table" then
        return nil, "無法解析多冊專書分冊清單"
    end
    local pdf_base = StringUtil.assertValidString(decoded.pdf_base) and decoded.pdf_base
        or default_pdf_base
        or TaipeiPub.PDF_BASE
    local pdfs = {}
    for idx, vol in ipairs(decoded.pdfs) do
        if type(vol) == "table" then
            local expanded = TaipeiPub.expandPdfUrl(vol.p or vol.url, pdf_base)
            if expanded then
                local label = StringUtil.assertValidString(vol.l) and StringUtil.trim(vol.l)
                    or (StringUtil.assertValidString(vol.label) and StringUtil.trim(vol.label))
                    or string.format("第 %d 冊", idx)
                table.insert(pdfs, { label = label, url = expanded })
            end
        end
    end
    if #pdfs == 0 then
        return nil, "此專書未包含有效的 PDF 連結"
    end
    return {
        u = StringUtil.assertValidString(decoded.u) and decoded.u or nil,
        pdfs = pdfs,
    },
        nil
end

local function itemLoadOpts(item_ref, pdf_base)
    return {
        mem_cache = item_cache,
        mem_key = item_ref.f,
        cache_rel = "taipei_pub/" .. item_ref.f,
        builtin_path = IndexStore.resolvePluginPath("data/taipei_pub/" .. item_ref.f),
        url = TaipeiPub.RAW_BASE .. item_ref.f,
        expected_u = item_ref.vu,
        timeout = FETCH_TIMEOUT,
        error_prefix = "無法下載分冊清單",
        parse = function(body)
            return TaipeiPub.parseItemDetail(body, pdf_base)
        end,
    }
end

local function readMatchingLocalItem(item_ref, pdf_base)
    if not (item_ref and isValidSplitFile(item_ref.f)) then
        return nil
    end
    return IndexStore.readVersionedLocal(itemLoadOpts(item_ref, pdf_base))
end

function TaipeiPub.loadItemDetail(item_ref, pdf_base)
    if type(item_ref) ~= "table" or not isValidSplitFile(item_ref.f) then
        return nil, "無效的多冊專書分冊檔名"
    end
    local doc, err = IndexStore.loadVersionedJson(itemLoadOpts(item_ref, pdf_base))
    if not doc then
        return nil, err
    end
    return doc.pdfs, nil
end

local function buildAttribution(item)
    local parts = {}
    if StringUtil.assertValidString(item.summary) then
        table.insert(parts, StringUtil.trim(item.summary))
    end
    local date_part = (item.updated ~= "") and (" · 日期：" .. item.updated) or ""
    table.insert(
        parts,
        string.format("來源：臺北市資料大平臺（data.taipei） · 提供機關：%s%s", item.agency, date_part)
    )
    local lic = item.license or "OGDL-TW-1.0"
    if lic == "OGDL-TW-1.0" then
        table.insert(parts, string.format("授權：%s（%s）", TaipeiPub.LICENSE_NAME, TaipeiPub.LICENSE_URL))
    else
        local lic_line = "授權：" .. lic
        if lic:upper():find("NC", 1, true) then
            lic_line = lic_line .. "（僅供個人非商業閱讀使用）"
        end
        table.insert(parts, lic_line)
    end
    table.insert(parts, "閱讀提示：建議開啟 KOReader「自動裁邊」或「頁面重排（Reflow）」以獲得最佳閱讀體驗。")
    return table.concat(parts, "\n")
end

local function makeVolumeBook(item, vol, idx, desc, year, is_multi)
    local title_base
    if is_multi then
        local safe_t = ZhUtil.cleanFileName(item.title, 80)
        local safe_l = ZhUtil.cleanFileName(vol.label, 32)
        if safe_l ~= "" then
            title_base = safe_t .. " - " .. safe_l
        else
            title_base = safe_t .. " - " .. string.format("第 %d 冊", idx)
        end
    else
        title_base = ZhUtil.cleanFileName(item.title, 112)
    end
    title_base = ZhUtil.cleanFileName(title_base, 120)
    if title_base == "" then
        title_base = tostring(item.id)
    end
    local display_title = is_multi and (item.title .. " · " .. vol.label) or item.title
    return Book.new(TaipeiPub.SOURCE_ID, {
        id = is_multi and (item.id .. "_v" .. tostring(idx)) or item.id,
        title = title_base,
        display_title = display_title,
        authors = item.agency,
        year = year,
        language = "中文",
        file_type = "pdf",
        download_url = vol.url,
        license = item.license,
        description = desc,
    }, item.id)
end

local function buildEntry(item, cat_id)
    local date_part = (item.updated ~= "") and (" · " .. item.updated) or ""
    if type(item.f) == "string" then
        local count_text = (item.n and item.n > 0) and string.format("共 %d 冊 PDF", item.n) or "多冊 PDF"
        return {
            kind = "folder",
            folder = {
                id = "dg_tp_item_" .. item.id,
                title = item.title,
                summary = string.format("%s · %s%s", item.agency, count_text, date_part),
                url = string.format("datagov:taipei_pub:item:%s:%s", tostring(cat_id or item.category), item.id),
                is_folder = true,
            },
        }
    end

    local pdfs = item.pdfs or {}
    local year = extractYear(item.updated)
    local desc = buildAttribution(item)

    if #pdfs >= MULTI_ATTACH_MAX + 1 then
        return {
            kind = "folder",
            folder = {
                id = "dg_tp_item_" .. item.id,
                title = item.title,
                summary = string.format("%s · 共 %d 冊 PDF%s", item.agency, #pdfs, date_part),
                url = string.format("datagov:taipei_pub:item:%s:%s", tostring(cat_id or item.category), item.id),
                is_folder = true,
            },
        }
    end

    if #pdfs == 1 then
        return {
            kind = "book",
            book = makeVolumeBook(item, pdfs[1], 1, desc, year, false),
        }
    end

    local attachments = {}
    local labels = {}
    for idx, vol in ipairs(pdfs) do
        local vol_book = makeVolumeBook(item, vol, idx, desc, year, true)
        table.insert(attachments, {
            key = "v" .. tostring(idx),
            label = vol.label,
            action_label = "下載 " .. vol.label,
            read_label = "閱讀 " .. vol.label,
            url = vol.url,
            book = vol_book,
        })
        table.insert(labels, vol.label)
    end
    local multi_desc = desc .. "\n收錄分冊：" .. table.concat(labels, " / ")
    local parent_book = makeVolumeBook(item, pdfs[1], 1, multi_desc, year, false)
    parent_book.id = item.id
    parent_book.multi_attachments = attachments
    return {
        kind = "book",
        book = parent_book,
    }
end

local function containsAny(text, keywords)
    if type(text) ~= "string" or text == "" then
        return false
    end
    for __, kw in ipairs(keywords) do
        if text:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local SUBGROUP_FOLD_THRESHOLD = 20

local SUBGROUPS_BY_CAT = {
    taipei_city = {
        {
            id = "huakan",
            title = "《臺北畫刊》歷期",
            summary = "臺北市觀光傳播局發行之城市生活畫刊",
            match = function(it)
                return containsAny(it.title, { "臺北畫刊", "台北畫刊" })
            end,
        },
        {
            id = "metro_tech",
            title = "《捷運技術》與捷運工程專書",
            summary = "臺北捷運工程規劃、施工、環評與技術專刊",
            match = function(it)
                return containsAny(it.title, { "捷運" })
                    or containsAny(it.agency, { "捷運" })
            end,
        },
        {
            id = "edu_center",
            title = "《教師天地》與教育專刊",
            summary = "教育研究發展中心與教育局教學專刊",
            match = function(it)
                return containsAny(it.title, { "教師天地", "南海傳真" })
                    or containsAny(it.agency, { "教研中心", "教育局", "幼兒園" })
            end,
        },
        {
            id = "econ_labor",
            title = "產業經濟與勞動故事",
            summary = "《臺北產經期刊》、創業白皮書、工會故事、手語教材與《樂活樂學》",
            match = function(it)
                return containsAny(it.agency, {
                    "產業局",
                    "商業處",
                    "勞動局",
                    "重建處",
                    "職能學院",
                    "就服處",
                    "公訓處",
                })
                    or containsAny(it.title, { "產經", "勞動", "創業", "工會", "手語", "樂活樂學" })
            end,
        },
        {
            id = "xinjing",
            title = "《心鏡宗教季刊》",
            summary = "臺北市政府民政局發行之宗教文化季刊",
            match = function(it)
                return containsAny(it.title, { "心鏡宗教季刊" })
            end,
        },
        {
            id = "sports",
            title = "《臺北體育》期刊",
            summary = "臺北市政府體育局發行之運動體育專刊",
            match = function(it)
                return containsAny(it.title, { "臺北體育" })
                    or containsAny(it.agency, { "體育局" })
            end,
        },
        {
            id = "city_books",
            title = "城市風貌與市政專書",
            summary = "《臺北蓋水》《臺北新畫堤》、法務專論、年鑑與市政專書",
            is_fallback = true,
        },
    },
    taipei_science = {
        {
            id = "star",
            title = "《臺北星空》天文期刊",
            summary = "臺北市立天文科學教育館發行之天文科普期刊",
            match = function(it)
                return containsAny(it.title, { "臺北星空", "台北星空" })
                    or containsAny(it.agency, { "天文館" })
            end,
        },
        {
            id = "zoo",
            title = "《動物園雜誌》與動物園專書",
            summary = "臺北市立動物園保育期刊與動物生態專書",
            match = function(it)
                return containsAny(it.title, { "動物園" })
                    or containsAny(it.agency, { "動物園" })
            end,
        },
        {
            id = "health_disaster",
            title = "健康醫療與防災手冊",
            summary = "衛生局健康季刊、衛教易讀手冊與消防防災指南",
            match = function(it)
                return containsAny(it.agency, { "衛生局", "消防局" })
                    or containsAny(it.title, { "健康", "醫療", "防災", "火災", "地震", "颱風" })
            end,
        },
        {
            id = "science_other",
            title = "其他自然與科普專書",
            summary = "環境生態與其他自然科學主題出版品",
            is_fallback = true,
        },
    },
    taipei_culture = {
        {
            id = "wenxian_guan",
            title = "臺北市立文獻館、地方史與遺址",
            summary = "《臺北市志》、區志、二二八史料、口述歷史與考古遺址",
            match = function(it)
                return containsAny(it.agency, { "文獻館", "二二八" })
                    or containsAny(it.title, { "臺北市志", "區志", "地方志", "二二八", "口述歷史", "古蹟", "遺址" })
            end,
        },
        {
            id = "hakka",
            title = "客家文化出版品",
            summary = "客委會文學獎作品集與客家生活文化專書",
            match = function(it)
                return containsAny(it.agency, { "客委會" })
                    or containsAny(it.title, { "客家", "後生" })
            end,
        },
        {
            id = "library",
            title = "臺北市立圖書館出版品",
            summary = "圖書館館訊、好書指南與終身學習網通訊",
            match = function(it)
                return containsAny(it.agency, { "圖書館" })
                    or containsAny(it.title, { "圖書館", "終身學習", "好書指南" })
            end,
        },
        {
            id = "tfam",
            title = "北美館與當代藝術",
            summary = "《現代美術學報》、北美館典藏目錄與當代藝術展覽專書",
            match = function(it)
                return containsAny(it.agency, { "北美館", "美術館" })
                    or containsAny(it.title, { "美術" })
            end,
        },
        {
            id = "tco_music",
            title = "北市國樂與音樂",
            summary = "《國樂．新絲路》期刊與國樂創作專書",
            match = function(it)
                return containsAny(it.agency, { "北市國" })
                    or containsAny(it.title, { "國樂", "戲曲", "音樂" })
            end,
        },
        {
            id = "lit_culture",
            title = "臺北文學、詩歌與文化",
            summary = "臺北文學獎、詩歌節、眷村觀察學與文化局出版品",
            match = function(it)
                return containsAny(it.agency, { "文化局", "中山堂" })
                    or containsAny(it.title, { "文學", "詩歌", "眷村", "電影", "藝術", "藝文" })
            end,
        },
        {
            id = "culture_other",
            title = "其他文史專書",
            summary = "其他跨機關文史與文化出版品",
            is_fallback = true,
        },
    },
}

local ERA_BUCKETS = {
    {
        id = "y2024p",
        label = "2024–2026",
        match = function(y)
            return y ~= nil and y >= 2024
        end,
    },
    {
        id = "y2021_2023",
        label = "2021–2023",
        match = function(y)
            return y ~= nil and y >= 2021 and y <= 2023
        end,
    },
    {
        id = "y2016_2020",
        label = "2016–2020",
        match = function(y)
            return y ~= nil and y >= 2016 and y <= 2020
        end,
    },
    {
        id = "y_old",
        label = "2015 以前",
        match = function(y)
            return y == nil or y <= 2015
        end,
    },
}

local function findSubgroup(cat_id, sub_id)
    local defs = SUBGROUPS_BY_CAT[cat_id]
    if not defs then
        return nil
    end
    for __, sg in ipairs(defs) do
        if sg.id == sub_id then
            return sg
        end
    end
    return nil
end

local function findEraBucket(era_id)
    for __, era in ipairs(ERA_BUCKETS) do
        if era.id == era_id then
            return era
        end
    end
    return nil
end

local function partitionBySubgroups(items, defs)
    local buckets = {}
    local fallback_id = nil
    for __, sg in ipairs(defs or {}) do
        buckets[sg.id] = {}
        if sg.is_fallback then
            fallback_id = sg.id
        end
    end
    for __, it in ipairs(items or {}) do
        local placed = false
        for __, sg in ipairs(defs or {}) do
            if not sg.is_fallback and type(sg.match) == "function" and sg.match(it) then
                table.insert(buckets[sg.id], it)
                placed = true
                break
            end
        end
        if not placed and fallback_id then
            table.insert(buckets[fallback_id], it)
        end
    end
    return buckets
end

local function filterItemsByEra(items, era_id)
    local era = findEraBucket(era_id)
    if not era then
        return items
    end
    local out = {}
    for __, it in ipairs(items or {}) do
        local y = tonumber(extractYear(it.updated))
        if era.match(y) then
            table.insert(out, it)
        end
    end
    return out
end

local function buildEraFilterChips(items, all_url, era_url_prefix)
    if type(items) ~= "table" or #items < 15 then
        return nil
    end
    local counts = {}
    for __, era in ipairs(ERA_BUCKETS) do
        counts[era.id] = 0
    end
    for __, it in ipairs(items) do
        local y = tonumber(extractYear(it.updated))
        for __, era in ipairs(ERA_BUCKETS) do
            if era.match(y) then
                counts[era.id] = counts[era.id] + 1
                break
            end
        end
    end
    local non_empty = 0
    for __, era in ipairs(ERA_BUCKETS) do
        if counts[era.id] > 0 then
            non_empty = non_empty + 1
        end
    end
    if non_empty < 2 then
        return nil
    end
    local chips = {
        { label = "全部", count = #items, url = all_url },
    }
    for __, era in ipairs(ERA_BUCKETS) do
        if counts[era.id] > 0 then
            table.insert(chips, {
                label = era.label,
                count = counts[era.id],
                url = era_url_prefix .. era.id,
            })
        end
    end
    return chips
end

local function buildEntriesPage(title, items, cat_id, filter_chips)
    local folders = {}
    local books = {}
    for __, item in ipairs(items or {}) do
        local built = buildEntry(item, cat_id)
        if built.kind == "folder" then
            table.insert(folders, built.folder)
        else
            table.insert(books, built.book)
        end
    end
    return {
        title = title,
        folders = folders,
        books = books,
        next_url = nil,
        filter_chips = filter_chips,
    },
        nil
end

function TaipeiPub.needsOnline(url)
    if url == "datagov:taipei_pub" then
        return false
    end
    local item_cat, item_id = url:match("^datagov:taipei_pub:item:([%w_%-]+):([%w_%-]+)$")
    if item_cat and item_id then
        local manifest = TaipeiPub.loadLocalManifest() or manifest_cache:get("manifest")
        local cat_entry = findManifestCategory(manifest, item_cat)
        local cat_doc = cat_entry
            and (cat_cache:get(cat_entry.id) or readMatchingLocalCategory(cat_entry, manifest.pdf_base))
        if cat_doc then
            for __, it in ipairs(cat_doc.items or {}) do
                if it.id == item_id then
                    if type(it.f) ~= "string" then
                        return false
                    end
                    local mem = item_cache:get(it.f)
                    if mem and (not it.vu or mem.u == it.vu) then
                        return false
                    end
                    return readMatchingLocalItem(it, cat_doc.pdf_base) == nil
                end
            end
        end
        return true
    end
    local cat_id = url:match("^datagov:taipei_pub:sub:([%w_%-]+):[%w_%-]+")
        or url:match("^datagov:taipei_pub:era:([%w_%-]+):[%w_%-]+$")
        or url:match("^datagov:taipei_pub:([%w_%-]+)$")
    if cat_id then
        local manifest = TaipeiPub.loadLocalManifest() or manifest_cache:get("manifest")
        local cat_entry = findManifestCategory(manifest, cat_id)
        if not cat_entry then
            return true
        end
        local mem = cat_cache:get(cat_entry.id)
        if mem and (not cat_entry.u or mem.u == cat_entry.u) then
            return false
        end
        return readMatchingLocalCategory(cat_entry, manifest and manifest.pdf_base) == nil
    end
    return nil
end

function TaipeiPub.browse(url)
    local item_cat, item_id = url:match("^datagov:taipei_pub:item:([%w_%-]+):([%w_%-]+)$")
    if item_cat and item_id then
        local manifest, m_err = TaipeiPub.loadManifest()
        if not manifest then
            return nil, m_err
        end
        local cat_entry = findManifestCategory(manifest, item_cat)
        if not cat_entry then
            return nil, "找不到指定的臺北市出版品分類"
        end
        local cat_doc, c_err = TaipeiPub.loadCategory(cat_entry, manifest.pdf_base)
        if not cat_doc then
            return nil, c_err
        end
        local target = nil
        for __, item in ipairs(cat_doc.items or {}) do
            if item.id == item_id then
                target = item
                break
            end
        end
        if not target then
            return nil, "找不到指定的臺北市出版品"
        end
        local pdfs = target.pdfs
        if type(target.f) == "string" then
            local d_err
            pdfs, d_err = TaipeiPub.loadItemDetail(target, cat_doc.pdf_base)
            if not pdfs then
                return nil, d_err
            end
        end
        local year = extractYear(target.updated)
        local desc = buildAttribution(target)
        local books = {}
        for idx, vol in ipairs(pdfs or {}) do
            table.insert(books, makeVolumeBook(target, vol, idx, desc, year, true))
        end
        return {
            title = target.title,
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    if url == "datagov:taipei_pub" then
        local manifest, m_err = TaipeiPub.loadManifest()
        if not manifest then
            return nil, m_err
        end
        local folders = {}
        for __, cat in ipairs(manifest.categories or {}) do
            table.insert(folders, {
                id = "dg_tp_cat_" .. cat.id,
                title = formatCountTitle(cat.name, cat.n),
                summary = cat.desc,
                url = "datagov:taipei_pub:" .. cat.id,
                is_folder = true,
            })
        end
        return {
            title = formatCountTitle("臺北市出版品書庫", manifest.total),
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 子分類＋年代篩選：datagov:taipei_pub:sub:<cat_id>:<sub_id>[:<era_id>]
    local sub_cat_id, sub_id, sub_era_id =
        url:match("^datagov:taipei_pub:sub:([%w_%-]+):([%w_%-]+):([%w_%-]+)$")
    if not sub_cat_id then
        sub_cat_id, sub_id = url:match("^datagov:taipei_pub:sub:([%w_%-]+):([%w_%-]+)$")
    end
    if sub_cat_id and sub_id then
        local manifest, m_err = TaipeiPub.loadManifest()
        if not manifest then
            return nil, m_err
        end
        local cat_entry = findManifestCategory(manifest, sub_cat_id)
        if not cat_entry then
            return nil, "找不到指定的臺北市出版品分類"
        end
        local cat_doc, c_err = TaipeiPub.loadCategory(cat_entry, manifest.pdf_base)
        if not cat_doc then
            return nil, c_err
        end
        local all_items = cat_doc.items or {}
        local base_items = all_items
        local page_title = "全部" .. cat_entry.name
        if sub_id ~= "all" then
            local defs = SUBGROUPS_BY_CAT[cat_entry.id]
            local sg = findSubgroup(cat_entry.id, sub_id)
            if not defs or not sg then
                return nil, "找不到指定的臺北市出版品子分類"
            end
            base_items = partitionBySubgroups(all_items, defs)[sub_id] or {}
            page_title = sg.title
        end
        local base_url = string.format("datagov:taipei_pub:sub:%s:%s", cat_entry.id, sub_id)
        local chips = buildEraFilterChips(base_items, base_url, base_url .. ":")
        local shown_items = base_items
        if sub_era_id then
            local era = findEraBucket(sub_era_id)
            if not era then
                return nil, "找不到指定的年代篩選"
            end
            shown_items = filterItemsByEra(base_items, sub_era_id)
            page_title = page_title .. " · " .. era.label
        end
        return buildEntriesPage(page_title, shown_items, cat_entry.id, chips)
    end

    -- 分類年代篩選（主要用於《臺北文獻》直開清單）：datagov:taipei_pub:era:<cat_id>:<era_id>
    local era_cat_id, era_id = url:match("^datagov:taipei_pub:era:([%w_%-]+):([%w_%-]+)$")
    if era_cat_id and era_id then
        local manifest, m_err = TaipeiPub.loadManifest()
        if not manifest then
            return nil, m_err
        end
        local cat_entry = findManifestCategory(manifest, era_cat_id)
        if not cat_entry then
            return nil, "找不到指定的臺北市出版品分類"
        end
        local era = findEraBucket(era_id)
        if not era then
            return nil, "找不到指定的年代篩選"
        end
        local cat_doc, c_err = TaipeiPub.loadCategory(cat_entry, manifest.pdf_base)
        if not cat_doc then
            return nil, c_err
        end
        local all_items = cat_doc.items or {}
        local chips = buildEraFilterChips(
            all_items,
            "datagov:taipei_pub:" .. cat_entry.id,
            "datagov:taipei_pub:era:" .. cat_entry.id .. ":"
        )
        local shown_items = filterItemsByEra(all_items, era_id)
        return buildEntriesPage(
            "臺北市出版品 · " .. cat_entry.name .. " · " .. era.label,
            shown_items,
            cat_entry.id,
            chips
        )
    end

    local cat_id = url:match("^datagov:taipei_pub:([%w_%-]+)$")
    if cat_id then
        local manifest, m_err = TaipeiPub.loadManifest()
        if not manifest then
            return nil, m_err
        end
        local cat_entry = findManifestCategory(manifest, cat_id)
        if not cat_entry then
            return nil, "找不到指定的臺北市出版品分類"
        end
        local cat_doc, c_err = TaipeiPub.loadCategory(cat_entry, manifest.pdf_base)
        if not cat_doc then
            return nil, c_err
        end
        local items = cat_doc.items or {}
        local defs = SUBGROUPS_BY_CAT[cat_entry.id]
        if defs and #items >= SUBGROUP_FOLD_THRESHOLD then
            local buckets = partitionBySubgroups(items, defs)
            local folders = {}
            for __, sg in ipairs(defs) do
                local cnt = #(buckets[sg.id] or {})
                if cnt > 0 then
                    table.insert(folders, {
                        id = string.format("dg_tp_sub_%s_%s", cat_entry.id, sg.id),
                        title = formatCountTitle(sg.title, cnt),
                        summary = sg.summary or "",
                        url = string.format("datagov:taipei_pub:sub:%s:%s", cat_entry.id, sg.id),
                        is_folder = true,
                    })
                end
            end
            table.insert(folders, {
                id = "dg_tp_sub_" .. cat_entry.id .. "_all",
                title = string.format("全部%s（共 %d 筆）", cat_entry.name, #items),
                summary = "檢視此分類全部出版品，可點右上「過濾」即時搜尋",
                url = "datagov:taipei_pub:sub:" .. cat_entry.id .. ":all",
                is_folder = true,
            })
            return {
                title = "臺北市出版品 · " .. cat_entry.name,
                folders = folders,
                books = {},
                next_url = nil,
            },
                nil
        end

        local chips = buildEraFilterChips(
            items,
            "datagov:taipei_pub:" .. cat_entry.id,
            "datagov:taipei_pub:era:" .. cat_entry.id .. ":"
        )
        if not chips then
            chips = {}
            for __, c in ipairs(manifest.categories or {}) do
                table.insert(chips, {
                    label = c.name,
                    count = c.n,
                    url = "datagov:taipei_pub:" .. c.id,
                })
            end
        end
        return buildEntriesPage("臺北市出版品 · " .. cat_entry.name, items, cat_entry.id, chips)
    end

    return nil, nil
end

-- 零延遲搜尋：比對 manifest 分類卡（未快取時補提示），並僅掃描本機已快取之分類檔
function TaipeiPub.search(needles, matches_fn, seen_books, results, matched_folders, opts)
    opts = opts or {}
    local max_books = opts.max_books or MAX_SEARCH_BOOKS
    local max_folders = opts.max_folders or MAX_SEARCH_FOLDERS
    local manifest = manifest_cache:get("manifest") or TaipeiPub.loadLocalManifest()
    if not (manifest and type(manifest.categories) == "table") then
        return
    end
    local book_hits = 0
    for __, cat in ipairs(manifest.categories) do
        local cat_doc = cat_cache:get(cat.id)
        if not (cat_doc and (not cat.u or cat_doc.u == cat.u)) then
            cat_doc = readMatchingLocalCategory(cat, manifest.pdf_base)
        end
        local is_cached = (cat_doc ~= nil)

        if #matched_folders < max_folders and matches_fn(needles, cat.name, cat.desc) then
            local summary = cat.desc or ""
            if not is_cached then
                summary = (summary ~= "") and (summary .. TaipeiPub.UNCACHED_HINT) or TaipeiPub.UNCACHED_HINT
            end
            table.insert(matched_folders, {
                id = "dg_tp_cat_" .. cat.id,
                title = "臺北市出版品 · " .. formatCountTitle(cat.name, cat.n),
                summary = summary,
                url = "datagov:taipei_pub:" .. cat.id,
                source_id = TaipeiPub.SOURCE_ID,
                is_folder = true,
            })
        end

        if is_cached and type(cat_doc.items) == "table" then
            for __, item in ipairs(cat_doc.items) do
                if matches_fn(needles, item.title, item.agency, item.summary) then
                    local built = buildEntry(item, cat.id)
                    if built.kind == "folder" then
                        if #matched_folders < max_folders then
                            built.folder.source_id = TaipeiPub.SOURCE_ID
                            table.insert(matched_folders, built.folder)
                        end
                    elseif book_hits < max_books and not seen_books[built.book.id] then
                        seen_books[built.book.id] = true
                        book_hits = book_hits + 1
                        table.insert(results, built.book)
                    end
                end
            end
        end
    end
end

return TaipeiPub
