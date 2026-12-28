-- 台灣政府資料開放平臺（data.gov.tw）：輕量索引 JSON＋直連 PDF/HTML，遵循 OGDL-TW-1.0 顯名規範
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local Settings = require("kaijuan.settings.settings")
local Cache = require("kaijuan.util.cache")

local DataGov = Source:extend {
    ID = "datagov",
    NAME = "臺灣政府書庫",
    CAN_BROWSE = true,
}

DataGov.LICENSE_NAME = "政府資料開放授權條款－第1版"
DataGov.LICENSE_URL = "https://data.gov.tw/license"
DataGov.INDEX_URL = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/datagov_index.json"
DataGov.BOCH_BASE_URL = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/boch/"
DataGov.LOCAL_INDEX_RELPATH = "data/datagov_index.json"

local DATASET_API_BASE = "https://data.gov.tw/api/v2/rest/dataset/"
local FETCH_TIMEOUT = 25
local DOWNLOAD_TIMEOUT = 120
local CACHE_TTL_SECONDS = 600
local INDEX_CACHE_TTL_SECONDS = 3600
local MAX_SEARCH_PRESETS = 3
local MAX_SEARCH_INDEX_FOLDERS = 20
local RECENT_EXPLORE_LIMIT = 30

local dataset_cache = Cache.new(CACHE_TTL_SECONDS, 16)
local index_cache = Cache.new(INDEX_CACHE_TTL_SECONDS, 2)
local local_index_cache = nil

function DataGov.clearCache()
    dataset_cache:clear()
    index_cache:clear()
    local_index_cache = nil
end

-- 供搜尋使用的零網路延遲索引載入（優先用遠端快取，否則讀本機備援索引並快取）
local function loadIndexForSearch()
    local cached = index_cache:get("all")
    if cached then
        return cached
    end
    if local_index_cache then
        return local_index_cache
    end
    local items = DataGov.loadLocalIndex()
    if items and #items > 0 then
        local_index_cache = items
        return items
    end
    return nil
end

local function normalizeGovUrl(raw_url)
    if not StringUtil.assertValidString(raw_url) then
        return nil
    end
    local cleaned = StringUtil.trim(raw_url)
    -- 修補機關 API 常見的路徑雙斜線（如 https://data.cip.gov.tw//Shared/...）
    local scheme, authority, rest = cleaned:match("^(https?)://([^/?#]+)(.*)$")
    if scheme and authority then
        local path, suffix = rest:match("^([^?#]*)(.*)$")
        if path and path ~= "" then
            path = path:gsub("//+", "/")
        end
        cleaned = scheme .. "://" .. authority .. (path or "") .. (suffix or "")
    end
    cleaned = Http.normalizeUrl(cleaned)
    if not StringUtil.isSafeUrl(cleaned) then
        return nil
    end
    return cleaned
end

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

local function stripDocExt(text)
    if not StringUtil.assertValidString(text) then
        return ""
    end
    local cleaned = StringUtil.trim(text)
    cleaned = cleaned:gsub("%.[Pp][Dd][Ff]$", "")
    cleaned = cleaned:gsub("%.[Hh][Tt][Mm][Ll]?$", "")
    return StringUtil.trim(cleaned)
end

local function extractDateAndYear(raw_date)
    if not StringUtil.assertValidString(raw_date) then
        return nil, nil
    end
    local s = StringUtil.trim(raw_date)
    local y, m, d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)")
    if y then
        return y .. "-" .. m .. "-" .. d, y
    end
    y, m, d = s:match("^(%d%d%d%d)(%d%d)(%d%d)$")
    if y then
        return y .. "-" .. m .. "-" .. d, y
    end
    y = s:match("^(%d%d%d%d)$")
    if y then
        return y, y
    end
    local found_y = s:match("(%d%d%d%d)")
    return s, found_y
end

local function detectFileType(fmt_str, url)
    if type(fmt_str) == "string" and fmt_str ~= "" then
        local upper = fmt_str:upper()
        if upper:find("PDF", 1, true) then
            return "pdf"
        elseif upper:find("HTML", 1, true) or upper:find("HTM", 1, true) then
            return "html"
        end
    end
    if type(url) == "string" then
        local lower = url:lower()
        if lower:match("%.pdf[%?#]") or lower:match("%.pdf$") then
            return "pdf"
        elseif lower:match("%.html?[%?#]") or lower:match("%.html?$") then
            return "html"
        end
    end
    return nil
end

local function buildAttribution(agency, dataset_title, extra_summary)
    local parts = {}
    if StringUtil.assertValidString(extra_summary) then
        table.insert(parts, StringUtil.trim(extra_summary))
    end
    local source_line = "來源：政府資料開放平臺（data.gov.tw）"
    if StringUtil.assertValidString(agency) then
        source_line = source_line .. " · 提供機關：" .. agency
    end
    if StringUtil.assertValidString(dataset_title) then
        source_line = source_line .. " · 資料集：" .. dataset_title
    end
    table.insert(parts, source_line)
    table.insert(parts, string.format("授權：%s（%s）", DataGov.LICENSE_NAME, DataGov.LICENSE_URL))
    return table.concat(parts, "\n")
end

local BOCH_SLIM_FIELDS = {
    title = { "t" },
    meta = { "c", "g" },
    body = { "b" },
    ref_url = { "u" },
}

local BOCH_REGIONS = {
    {
        id = "north",
        name = "北部地區",
        desc = "臺北、新北、桃園、新竹、基隆",
        cities = {
            { slug = "taipei", name = "臺北市" },
            { slug = "new_taipei", name = "新北市" },
            { slug = "taoyuan", name = "桃園市" },
            { slug = "hsinchu_city", name = "新竹市" },
            { slug = "hsinchu_county", name = "新竹縣" },
            { slug = "keelung", name = "基隆市" },
        },
    },
    {
        id = "central",
        name = "中部地區",
        desc = "臺中、彰化、雲林、苗栗、南投",
        cities = {
            { slug = "taichung", name = "臺中市" },
            { slug = "changhua", name = "彰化縣" },
            { slug = "yunlin", name = "雲林縣" },
            { slug = "miaoli", name = "苗栗縣" },
            { slug = "nantou", name = "南投縣" },
        },
    },
    {
        id = "south",
        name = "南部地區",
        desc = "臺南、高雄、屏東、嘉義",
        cities = {
            { slug = "tainan", name = "臺南市" },
            { slug = "kaohsiung", name = "高雄市" },
            { slug = "pingtung", name = "屏東縣" },
            { slug = "chiayi_county", name = "嘉義縣" },
            { slug = "chiayi_city", name = "嘉義市" },
        },
    },
    {
        id = "east",
        name = "東部地區",
        desc = "宜蘭、花蓮、臺東",
        cities = {
            { slug = "yilan", name = "宜蘭縣" },
            { slug = "hualien", name = "花蓮縣" },
            { slug = "taitung", name = "臺東縣" },
        },
    },
    {
        id = "islands",
        name = "離島地區",
        desc = "金門、澎湖、連江",
        cities = {
            { slug = "kinmen", name = "金門縣" },
            { slug = "penghu", name = "澎湖縣" },
            { slug = "lienchiang", name = "連江縣" },
        },
    },
}

-- 依 data/boch/manifest.json 記錄的各分檔精確筆數（供選單即時顯示）
local BOCH_COUNTS = {
    crafts = 216,
    folklore_important = 24,
    folklore_north = 38,
    folklore_central = 51,
    folklore_south = 138,
    folklore_east = 29,
    folklore_islands = 16,
    monuments_national = 112,
    monuments_taipei = 211,
    monuments_new_taipei = 93,
    monuments_taoyuan = 32,
    monuments_hsinchu_city = 44,
    monuments_hsinchu_county = 32,
    monuments_keelung = 16,
    monuments_taichung = 60,
    monuments_changhua = 60,
    monuments_yunlin = 29,
    monuments_miaoli = 17,
    monuments_nantou = 18,
    monuments_tainan = 142,
    monuments_kaohsiung = 51,
    monuments_pingtung = 27,
    monuments_chiayi_county = 25,
    monuments_chiayi_city = 18,
    monuments_yilan = 44,
    monuments_hualien = 20,
    monuments_kinmen = 96,
    monuments_penghu = 27,
    monuments_lienchiang = 4,
    historic_taipei = 351,
    historic_new_taipei = 79,
    historic_taoyuan = 109,
    historic_hsinchu_city = 32,
    historic_hsinchu_county = 45,
    historic_keelung = 30,
    historic_taichung = 118,
    historic_changhua = 107,
    historic_yunlin = 90,
    historic_miaoli = 67,
    historic_nantou = 46,
    historic_tainan = 90,
    historic_kaohsiung = 68,
    historic_pingtung = 77,
    historic_chiayi_county = 31,
    historic_chiayi_city = 33,
    historic_yilan = 92,
    historic_hualien = 66,
    historic_taitung = 53,
    historic_kinmen = 148,
    historic_penghu = 56,
    historic_lienchiang = 5,
}

local function formatCountTitle(base, count)
    if count and count > 0 then
        return string.format("%s（%d）", base, count)
    end
    return base
end

local MONUMENT_FILTER_CHIPS = {
    "國定古蹟",
    "寺廟",
    "宅第",
    "學校",
    "書院",
    "衙署",
    "產業",
    "商店",
    "橋樑",
    "城郭",
}

local HISTORIC_FILTER_CHIPS = {
    "宅第",
    "商店",
    "產業",
    "學校",
    "衙署",
    "寺廟",
    "辦公廳舍",
    "橋樑",
}

local function matchesAnyKeyword(hay, keywords)
    for __, kw in ipairs(keywords or {}) do
        if hay:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function bookYearNumber(book)
    local y = tonumber(book and book.year)
    if y and y > 0 then
        return y
    end
    if type(book and book.description) == "string" then
        local found = book.description:match("(%d%d%d%d)")
        if found then
            return tonumber(found)
        end
    end
    return nil
end

local function bookSearchText(book)
    return table.concat({
        book and book.display_title or "",
        book and book.title or "",
        book and book.description or "",
    }, " ")
end

local BOCH_CRAFTS_SUBGROUPS = {
    {
        id = "important",
        title = "★ 重要傳統工藝（人間國寶）",
        summary = "文化部指定國家級重要傳統工藝",
        exclusive = false,
        match = function(book)
            return (book.description or ""):find("重要傳統工藝", 1, true) ~= nil
        end,
    },
    {
        id = "weaving",
        title = "編織與刺繡",
        summary = "竹藤編織、織布、刺繡與染織工藝",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "編織", "刺繡", "織繡", "竹藤", "染織" })
        end,
    },
    {
        id = "wood",
        title = "木作與雕塑",
        summary = "傳統木雕、細木作、大木作與雕塑工藝",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "木作", "木雕", "雕塑", "石雕", "神像" })
        end,
    },
    {
        id = "paint",
        title = "彩繪、剪黏與建築工藝",
        summary = "廟宇彩繪、剪黏、泥塑與交趾陶等建築藝術",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "彩繪", "剪黏", "交趾陶", "泥塑", "土水", "砌石" })
        end,
    },
    {
        id = "ceramic_metal",
        title = "製陶、髹漆與金工",
        summary = "製陶、漆藝、打鐵、錫工藝與金屬細工",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "製陶", "陶藝", "髹漆", "漆藝", "金工", "錫", "鑄造" })
        end,
    },
    {
        id = "other",
        title = "其他傳統工藝",
        summary = "製紙、製香、糊紙與其他珍貴民間工藝",
        is_fallback = true,
    },
}

local BOCH_PERFORMING_SUBGROUPS = {
    {
        id = "important",
        title = "★ 重要傳統表演藝術（人間國寶）",
        summary = "文化部指定國家級重要傳統表演藝術",
        exclusive = false,
        match = function(book)
            return (book.description or ""):find("重要傳統表演藝術", 1, true) ~= nil
        end,
    },
    {
        id = "opera",
        title = "戲曲（歌仔戲／布袋戲／傀儡）",
        summary = "臺灣傳統地方戲曲與偶戲表演",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "戲曲", "歌仔戲", "布袋戲", "傀儡", "皮影", "亂彈" })
        end,
    },
    {
        id = "music",
        title = "傳統音樂、說唱與歌謠",
        summary = "南北管、客家八音、原民歌謠與說唱藝術",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "音樂", "說唱", "歌謠", "南管", "北管", "八音", "古調" })
        end,
    },
    {
        id = "dance",
        title = "舞蹈、雜技與陣頭",
        summary = "傳統民俗舞蹈、雜技與藝陣表演",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "舞蹈", "雜技", "陣頭", "八家將", "宋江", "舞獅", "舞龍" })
        end,
    },
    {
        id = "other",
        title = "其他表演藝術",
        summary = "跨類型與地方特色傳統表演藝術",
        is_fallback = true,
    },
}

local NPM_SUBGROUPS = {
    {
        id = "y2025",
        title = "2025–2026 最新特展",
        summary = "故宮近期舉辦的特展與文物導覽",
        match = function(book)
            local y = bookYearNumber(book)
            return y ~= nil and y >= 2025
        end,
    },
    {
        id = "y2023",
        title = "2023–2024 精選特展",
        summary = "2023 至 2024 年故宮特展回顧",
        match = function(book)
            local y = bookYearNumber(book)
            return y ~= nil and y >= 2023 and y <= 2024
        end,
    },
    {
        id = "y2020",
        title = "2020–2022 展覽回顧",
        summary = "2020 至 2022 年故宮展覽回顧",
        match = function(book)
            local y = bookYearNumber(book)
            return y ~= nil and y >= 2020 and y <= 2022
        end,
    },
    {
        id = "earlier",
        title = "2019 年以前經典特展",
        summary = "早期經典故宮展覽導覽紀錄",
        is_fallback = true,
    },
}

local NSTM_SUBGROUPS = {
    {
        id = "permanent",
        title = "常設展與體驗設施",
        summary = "科工館常設展示廳與互動體驗區導覽",
        match = function(book)
            return matchesAnyKeyword(book.description or "", { "分類：常設展", "分類：體驗設施" })
        end,
    },
    {
        id = "y2021",
        title = "近期特展（2021 起）",
        summary = "2021 年起舉辦的科普與技術特展",
        match = function(book)
            local y = bookYearNumber(book)
            return y ~= nil and y >= 2021
        end,
    },
    {
        id = "y2016",
        title = "中近期特展（2016–2020）",
        summary = "2016 至 2020 年特展導覽紀錄",
        match = function(book)
            local y = bookYearNumber(book)
            return y ~= nil and y >= 2016 and y <= 2020
        end,
    },
    {
        id = "earlier",
        title = "歷年經典特展（2015 以前）",
        summary = "早期經典科學工藝特展導覽",
        is_fallback = true,
    },
}

local MOA_SUBGROUPS = {
    {
        id = "fish",
        title = "魚類與遠洋漁業",
        summary = "海水魚、淡水魚、漁具與遠洋漁業問答",
        match = function(book)
            return matchesAnyKeyword(bookSearchText(book), { "魚", "漁業", "拖網", "網具", "鮪", "鰻", "吳郭" })
        end,
    },
    {
        id = "shellfish",
        title = "蝦、蟹與貝類養殖",
        summary = "草蝦、白蝦、螃蟹、牡蠣、文蛤與池蜆相關知識",
        match = function(book)
            return matchesAnyKeyword(
                bookSearchText(book),
                { "蝦", "蟹", "貝", "牡蠣", "蚵", "蛤", "蜆", "九孔", "鮑", "軟體" }
            )
        end,
    },
    {
        id = "water_health",
        title = "養殖水質與疾病防治",
        summary = "水質管理、藥物劑量、寄生蟲與魚病防治",
        match = function(book)
            return matchesAnyKeyword(
                bookSearchText(book),
                { "病", "防治", "水質", "藥物", "ppm", "溶氧", "酸鹼", "寄生", "感染", "死" }
            )
        end,
    },
    {
        id = "processing",
        title = "水產加工與營養保存",
        summary = "保鮮、冷凍、加工製品與水產營養知識",
        match = function(book)
            return matchesAnyKeyword(
                bookSearchText(book),
                { "加工", "營養", "保鮮", "冷凍", "鮮度", "味道", "煮", "食", "毒素", "重金屬" }
            )
        end,
    },
    {
        id = "other",
        title = "其他水產知識",
        summary = "藻類、海洋生態與綜合水產問答",
        is_fallback = true,
    },
}

local function partitionBooksBySubgroups(books, subgroups)
    local buckets = {}
    for __, sg in ipairs(subgroups or {}) do
        buckets[sg.id] = {}
    end
    for __, book in ipairs(books or {}) do
        local matched_exclusive = false
        local fallback_id = nil
        for __, sg in ipairs(subgroups or {}) do
            if sg.is_fallback then
                fallback_id = sg.id
            elseif type(sg.match) == "function" then
                if sg.match(book) then
                    table.insert(buckets[sg.id], book)
                    if sg.exclusive ~= false then
                        matched_exclusive = true
                        break
                    end
                end
            end
        end
        if not matched_exclusive and fallback_id then
            table.insert(buckets[fallback_id], book)
        end
    end
    return buckets
end

local function computeActiveFilterChips(books, candidates)
    if type(books) ~= "table" or #books < 12 or type(candidates) ~= "table" or #candidates == 0 then
        return nil
    end
    local chips = {}
    for __, kw in ipairs(candidates) do
        local count = 0
        for __, book in ipairs(books) do
            if matchesAnyKeyword(bookSearchText(book), { kw }) then
                count = count + 1
            end
        end
        if count > 0 and count < #books then
            table.insert(chips, { label = kw, count = count })
        end
    end
    if #chips == 0 then
        return nil
    end
    table.sort(chips, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.label < b.label
    end)
    local top = {}
    for i = 1, math.min(#chips, 6) do
        top[i] = chips[i]
    end
    return top
end

local function buildBochRegionPresets(prefix, short_label, file_stem, summary_prefix, keywords, opts)
    opts = opts or {}
    local skip_cities = opts.skip_cities or {}
    local chip_candidates = opts.filter_chip_candidates
    local out = {}
    if opts.include_national then
        local nat_key = file_stem .. "_national"
        table.insert(out, {
            key = prefix .. "_national",
            title = formatCountTitle("★ 全臺國定古蹟", BOCH_COUNTS[nat_key]),
            agency = "文化部文化資產局",
            kind = "article_json",
            url = DataGov.BOCH_BASE_URL .. nat_key .. ".json",
            anthology = false,
            summary = "全臺國定古蹟精選導覽（含總統府、赤崁樓、鹿港龍山寺、北門等），支援類型快篩",
            keywords = keywords .. " 國定古蹟 總統府 赤崁樓 鹿港龍山寺 北門",
            fields = BOCH_SLIM_FIELDS,
            filter_chip_candidates = chip_candidates,
        })
    end
    for __, reg in ipairs(BOCH_REGIONS) do
        local city_presets = {}
        local city_names = {}
        local reg_total = 0
        for __, city in ipairs(reg.cities) do
            if not skip_cities[city.slug] then
                local c_key = file_stem .. "_" .. city.slug
                local c_count = BOCH_COUNTS[c_key]
                if c_count then
                    reg_total = reg_total + c_count
                end
                table.insert(city_names, city.name)
                table.insert(city_presets, {
                    key = prefix .. "_" .. city.slug,
                    title = formatCountTitle(city.name .. short_label, c_count),
                    agency = "文化部文化資產局",
                    kind = "article_json",
                    url = DataGov.BOCH_BASE_URL .. c_key .. ".json",
                    anthology = false,
                    summary = summary_prefix .. "（可免打字快篩寺廟、宅第、學校等類型）",
                    keywords = keywords .. " " .. reg.name .. " " .. city.name,
                    fields = BOCH_SLIM_FIELDS,
                    filter_chip_candidates = chip_candidates,
                })
            end
        end
        if #city_presets > 0 then
            local reg_title = (reg_total > 0)
                    and string.format("%s（%d 縣市 · %d 處）", reg.name, #city_presets, reg_total)
                or string.format("%s（%d 縣市）", reg.name, #city_presets)
            table.insert(out, {
                key = prefix .. "_" .. reg.id,
                title = reg_title,
                agency = "文化部文化資產局",
                kind = "region_group",
                summary = table.concat(city_names, "、"),
                keywords = keywords .. " " .. reg.name .. " " .. table.concat(city_names, " "),
                presets = city_presets,
            })
        end
    end
    return out
end

local function buildBochFolklorePresets()
    local out = {
        {
            key = "boch_folklore_important",
            title = formatCountTitle("★ 全臺重要民俗", BOCH_COUNTS.folklore_important),
            agency = "文化部文化資產局",
            kind = "article_json",
            url = DataGov.BOCH_BASE_URL .. "folklore_important.json",
            anthology = false,
            summary = "文化部指定全臺重要民俗祭典與信仰儀式特色（如鷄籠中元祭、媽祖進香等）",
            keywords = "重要民俗 民俗 祭典 信仰 儀式 中元祭 媽祖 文化",
            fields = BOCH_SLIM_FIELDS,
        },
    }
    for __, reg in ipairs(BOCH_REGIONS) do
        local f_key = "folklore_" .. reg.id
        table.insert(out, {
            key = "boch_" .. f_key,
            title = formatCountTitle(reg.name .. "民俗", BOCH_COUNTS[f_key]),
            agency = "文化部文化資產局",
            kind = "article_json",
            url = DataGov.BOCH_BASE_URL .. f_key .. ".json",
            anthology = false,
            summary = string.format("%s地方民俗祭典與信仰儀式特色（%s）", reg.name, reg.desc),
            keywords = "民俗 祭典 信仰 儀式 文化 " .. reg.name .. " " .. reg.desc,
            fields = BOCH_SLIM_FIELDS,
        })
    end
    return out
end

-- 內建精選 5 大主題均衡閱讀分類（實測 OGDL-TW-1.0 / license="1" 輕量端點與拆檔）
DataGov.CATEGORIES = {
    {
        id = "heritage",
        title = "臺灣古蹟與文化資產",
        summary = "全臺古蹟與歷史建築、民俗祭典、傳統工藝、文化景觀、表演藝術與考古遺址",
        presets = {
            {
                key = "boch_monuments",
                title = "臺灣古蹟導覽（國定／21 縣市）",
                agency = "文化部文化資產局",
                kind = "region_group",
                summary = "含全臺國定古蹟專區與 5 大區域→縣市超輕量小檔，支援建築類型過濾",
                keywords = "古蹟 國定古蹟 歷史 建築 文資 廟宇 寺廟 書院 文化 導覽",
                presets = buildBochRegionPresets(
                    "boch_monuments",
                    "古蹟",
                    "monuments",
                    "古蹟歷史沿革與建築特色導覽",
                    "古蹟 建築 歷史 文資",
                    {
                        include_national = true,
                        skip_cities = { taitung = true },
                        filter_chip_candidates = MONUMENT_FILTER_CHIPS,
                    }
                ),
            },
            {
                key = "boch_historic",
                title = "臺灣歷史建築導覽（22 縣市）",
                agency = "文化部文化資產局",
                kind = "region_group",
                summary = "全臺歷史建築沿革與空間特色導覽，5 大區域→22 縣市按需載入",
                keywords = "歷史建築 古蹟 老屋 文資 文化 導覽",
                presets = buildBochRegionPresets(
                    "boch_historic",
                    "歷史建築",
                    "historic",
                    "歷史建築沿革與構造特色導覽",
                    "歷史建築 老屋 文化 文資",
                    {
                        filter_chip_candidates = HISTORIC_FILTER_CHIPS,
                    }
                ),
            },
            {
                key = "boch_folklore",
                title = "臺灣民俗典藏（重要／5 區）",
                agency = "文化部文化資產局",
                kind = "region_group",
                summary = "含全臺重要民俗專區與 5 大區域輕量分檔，涵蓋中元祭與信仰儀式特色",
                keywords = "民俗 重要民俗 祭典 信仰 儀式 中元祭 媽祖 文化",
                presets = buildBochFolklorePresets(),
            },
            {
                key = "boch_crafts",
                title = formatCountTitle("臺灣傳統工藝", BOCH_COUNTS.crafts),
                agency = "文化部文化資產局",
                kind = "article_json",
                url = DataGov.BOCH_BASE_URL .. "crafts.json",
                anthology = false,
                summary = "含人間國寶重要工藝與編織、木作、彩繪、陶藝漆器門類分組",
                keywords = "傳統 工藝 重要傳統工藝 人間國寶 雕刻 陶藝 漆藝 編織 文化",
                fields = BOCH_SLIM_FIELDS,
                subgroups = BOCH_CRAFTS_SUBGROUPS,
            },
            {
                key = "boch_landscape",
                title = "臺灣文化景觀導覽",
                agency = "文化部文化資產局",
                kind = "article_json",
                url = "https://data.boch.gov.tw/opendata/v2/assetsCase/3.1.json",
                anthology = false,
                summary = "79 處文化景觀（如阿里山林鐵等）歷史沿革與文史背景導覽",
                keywords = "文資 文化景觀 古蹟 歷史 阿里山 鐵道 導覽",
                fields = {
                    title = { "caseName" },
                    meta = { "assetsClassifyName", "govInstitutionName" },
                    body = { "briefDescribe", "feature", "registerReason", "content", "actualState" },
                    ref_url = { "caseUrl" },
                },
            },
            {
                key = "boch_performing",
                title = "臺灣傳統表演藝術",
                agency = "文化部文化資產局",
                kind = "article_json",
                url = "https://data.boch.gov.tw/opendata/v2/assetsCase/4.1.json",
                anthology = false,
                summary = "142 篇歌仔戲、布袋戲、南北管與原民樂舞源流，依國寶與門類分組",
                keywords = "表演 藝術 重要傳統表演藝術 歌仔戲 布袋戲 南管 北管 舞蹈 戲曲",
                fields = {
                    title = { "caseName" },
                    meta = { "assetsClassifyName", "assetsTypes", "govInstitutionName" },
                    body = { "historyDevelopment", "registerReason" },
                    ref_url = { "caseUrl" },
                },
                subgroups = BOCH_PERFORMING_SUBGROUPS,
            },
            {
                key = "boch_archaeology",
                title = "臺灣考古遺址導覽",
                agency = "文化部文化資產局",
                kind = "article_json",
                url = "https://data.boch.gov.tw/opendata/v2/assetsCase/2.1.json",
                anthology = false,
                summary = "58 處史前考古遺址文化意涵與發掘歷史導覽",
                keywords = "考古 遺址 史前 歷史 文化",
                fields = {
                    title = { "caseName" },
                    meta = { "assetsClassifyName", "govInstitutionName" },
                    body = { "cultralMean", "pastHistory", "registerReason", "actualStatus" },
                    ref_url = { "caseUrl" },
                },
            },
            {
                key = "boch_oral",
                title = "臺灣口述傳統",
                agency = "文化部文化資產局",
                kind = "article_json",
                url = "https://data.boch.gov.tw/opendata/v2/assetsCase/5.2.json",
                anthology = true,
                summary = "12 篇各族群口傳史詩、歷史與神話故事，附合訂本",
                keywords = "口述 傳統 神話 史詩 原住民 文化 故事",
                fields = {
                    title = { "caseName" },
                    meta = { "assetsClassifyName", "govInstitutionName", "recorder" },
                    body = { "historyDevelopment", "ceremonyFeature", "registerReason" },
                    ref_url = { "caseUrl" },
                },
            },
            {
                key = "boch_knowledge",
                title = "臺灣傳統知識與實踐",
                agency = "文化部文化資產局",
                kind = "article_json",
                url = "https://data.boch.gov.tw/opendata/v2/assetsCase/5.3.json",
                anthology = true,
                summary = "8 篇傳統製茶、農漁生態智慧與工藝知識，附合訂本",
                keywords = "傳統 知識 製茶 生態 智慧 文化",
                fields = {
                    title = { "caseName" },
                    meta = { "assetsClassifyName", "govInstitutionName" },
                    body = { "historyDevelopment", "registerReason" },
                    ref_url = { "caseUrl" },
                },
            },
        },
    },
    {
        id = "museums",
        title = "博物館與藝文特展",
        summary = "故宮展覽回顧、科博館動植物與地質標本故事、科工館特展與客家文藝沙龍",
        presets = {
            {
                key = "npm_exhibitions",
                title = "故宮北部院區展覽回顧",
                agency = "國立故宮博物院",
                kind = "article_json",
                url = "https://odapi.npm.gov.tw/data/open/api/v1/exhibition/past.json",
                anthology = false,
                summary = "323 篇歷年故宮特展導覽，依年份區間自動分組",
                keywords = "故宮 展覽 歷史 文物 藝術 書畫 導覽",
                fields = {
                    title = { "title" },
                    date = { "time" },
                    meta = { "location" },
                    body = { "description" },
                    ref_url = { "link" },
                },
                subgroups = NPM_SUBGROUPS,
            },
            {
                key = "nmns_zoology",
                title = "科博館 · 動物學標本館藏故事",
                agency = "國立自然科學博物館",
                kind = "article_json",
                url = "https://web3.nmns.edu.tw/Project/OpenData/digicoll/%E5%8B%95%E7%89%A9%E5%AD%B8.json",
                anthology = true,
                summary = "10 篇動物標本背後的故事（含雲豹等珍稀紀錄），附合訂本",
                keywords = "科博館 動物 標本 故事 科普 自然 雲豹",
                fields = {
                    title = { "藏品名稱" },
                    meta = { "類別", "學名", "館號" },
                    body = { "藏品簡述", "藏品故事" },
                    ref_url = { "照片URL" },
                },
            },
            {
                key = "nmns_geology",
                title = "科博館 · 地質學標本館藏故事",
                agency = "國立自然科學博物館",
                kind = "article_json",
                url = "https://web3.nmns.edu.tw/Project/OpenData/digicoll/%E5%9C%B0%E8%B3%AA%E5%AD%B8.json",
                anthology = true,
                summary = "10 篇地質與古生物館藏故事（含澎湖原人等），附合訂本",
                keywords = "科博館 地質 化石 古生物 故事 科普 澎湖原人",
                fields = {
                    title = { "藏品名稱" },
                    meta = { "類別", "學名", "館號" },
                    body = { "藏品簡述", "藏品故事" },
                    ref_url = { "照片URL" },
                },
            },
            {
                key = "nmns_botany",
                title = "科博館 · 植物學標本館藏故事",
                agency = "國立自然科學博物館",
                kind = "article_json",
                url = "https://web3.nmns.edu.tw/Project/OpenData/digicoll/%E6%A4%8D%E7%89%A9%E5%AD%B8.json",
                anthology = true,
                summary = "10 篇台灣特色植物標本與發現歷程，附合訂本",
                keywords = "科博館 植物 標本 故事 科普 自然 金門母草",
                fields = {
                    title = { "藏品名稱" },
                    meta = { "類別", "學名", "館號" },
                    body = { "藏品簡述", "藏品故事" },
                    ref_url = { "照片URL" },
                },
            },
            {
                key = "nstm_exhibitions",
                title = "科工館歷年特展導覽",
                agency = "國立科學工藝博物館",
                kind = "article_json",
                url = "https://www.nstm.gov.tw/Handlers/OpenDataHandler.ashx"
                    .. "?ID=8d2ebef5-cf0e-44b7-ae63-513ba3805865&Type=5",
                anthology = false,
                summary = "362 篇科學與技術展導覽，依常設展與年份自動分組",
                keywords = "科工館 科學 技術 特展 展覽 科普 導覽",
                fields = {
                    title = { "ExhibitionName" },
                    date = { "ExhibitionStartTime", "ExYear" },
                    meta = { "Category", "Floor" },
                    body = { "Content" },
                    ref_url = { "Website" },
                },
                subgroups = NSTM_SUBGROUPS,
            },
            {
                key = "hakka_salon",
                title = "客家文藝沙龍",
                agency = "客家委員會",
                kind = "article_json",
                url = "https://cloud.hakka.gov.tw/Pub/Opendata/DTST20230700004.json",
                anthology = true,
                summary = "42 篇客家文化、音樂與文學沙龍深度評論文章，附合訂本",
                keywords = "客家 文藝 沙龍 音樂 文學 文化 評論",
                fields = {
                    title = { "title", "name" },
                    subtitle = { "name" },
                    date = { "Date" },
                    meta = { "place", "chatman" },
                    body = { "sub_title", "desription", "description" },
                    ref_url = { "URL" },
                },
            },
        },
    },
    {
        id = "nature",
        title = "自然生態與專欄",
        summary = "水產科普、河川復育與水利專欄、浮游動物圖鑑、海洋素養教材與生態旅遊手冊",
        presets = {
            {
                key = "moa_fishery_qa",
                title = "水產知識淺說",
                agency = "農業部水產試驗所",
                kind = "article_json",
                url = "https://data.moa.gov.tw/Service/OpenData/Tfrin.aspx?key=1200&IsTransData=1&UnitId=373",
                anthology = false,
                summary = "438 篇海洋與水產科普問答集，依主題自動分組",
                keywords = "水產 海洋 魚類 科普 知識 問答",
                fields = {
                    title = { "title" },
                    date = { "pubDate" },
                    body = { "description" },
                    ref_url = { "link" },
                },
                subgroups = MOA_SUBGROUPS,
            },
            {
                key = "wra_river_column",
                title = "河川復育達人專欄",
                agency = "經濟部水利署",
                kind = "article_json",
                url = "https://opendata.wra.gov.tw/api/v2/1c0e6b23-0f52-4f2a-bb58-9784d8894f2f"
                    .. "?sort=_importdate%20asc&format=JSON",
                anthology = false,
                summary = "113 篇專家撰寫的生態工法與河川治理深度專欄",
                keywords = "河川 復育 生態 工法 專欄 達人",
                fields = {
                    title = { "title" },
                    date = { "date" },
                    meta = { "author" },
                    body = { "content" },
                },
            },
            {
                key = "wra_knowledge",
                title = "水利知識文章",
                agency = "經濟部水利署",
                kind = "article_json",
                url = "https://opendata.wra.gov.tw/api/v2/810deeac-4094-47e6-bdda-170d64e257b6"
                    .. "?sort=_importdate%20asc&format=JSON",
                anthology = false,
                summary = "62 篇水資源、環境保護與生態知識文章",
                keywords = "水利 水資源 環境 生態 知識 科普",
                fields = {
                    title = { "title" },
                    date = { "year" },
                    meta = { "category" },
                    body = { "description" },
                },
            },
            {
                key = "namr_zooplankton",
                title = "浮游動物圖鑑專書",
                agency = "國家海洋研究院",
                kind = "dataset_v2",
                dataset_id = 175470,
                summary = "臺灣周邊海域浮游動物彩色圖鑑與科普專書 PDF",
                keywords = "浮游動物 圖鑑 海洋 生物 科普 專書",
            },
            {
                key = "namr_ocean_textbooks",
                title = "海洋科學序列教材（初階／進階）",
                agency = "國家海洋研究院",
                kind = "dataset_bundle",
                dataset_ids = { 176486, 176485 },
                summary = "G3-G5 初階與 G6-G8 進階海洋素養系列教材 PDF（6 冊）",
                keywords = "海洋 科學 素養 教材 科普 國海院",
            },
            {
                key = "tourism_eco_guides",
                title = "臺灣生態與地景旅遊手冊合輯",
                agency = "交通部觀光署",
                kind = "dataset_bundle",
                dataset_ids = { 176452, 176438, 176439, 176417 },
                summary = "觀音山猛禽辨識與生態旅遊、澎湖海洋地質公園與燕鷗之美 PDF",
                keywords = "觀光 生態 旅遊 地景 猛禽 觀音山 澎湖 燕鷗 手冊",
            },
        },
    },
    {
        id = "indigenous_local",
        title = "原民與地方書刊",
        summary = "原民會專書百科、臺中原住民教材、《飛．行》季刊與地方文化期刊",
        presets = {
            {
                key = "cip_dict",
                title = "族語新聞：文化小辭典",
                agency = "原住民族委員會",
                kind = "datastore_json",
                url = "https://data.cip.gov.tw/API/v1/dump/datastore/A53000000A-115082-001",
                summary = "原住民族各族文化知識與辭典分冊 PDF（23 篇）",
                keywords = "族語 文化 小辭典 原住民 原住民族",
            },
            {
                key = "cip_rights",
                title = "原住民族權利手冊",
                agency = "原住民族委員會",
                kind = "datastore_json",
                url = "https://data.cip.gov.tw/API/v1/dump/datastore/A53000000A-115081-001",
                summary = "正名歷程、原住民族日與基本法導讀手冊 PDF",
                keywords = "原住民 原住民族 權利 手冊 基本法",
            },
            {
                key = "cip_pacific",
                title = "太平洋諸島百科事典",
                agency = "原住民族委員會",
                kind = "datastore_json",
                url = "https://data.cip.gov.tw/API/v1/dump/datastore/A53000000A-115038-001",
                default_format = "pdf",
                summary = "涵蓋南島民族與太平洋諸島自然、歷史與文化發展",
                keywords = "太平洋 南島 百科 原住民 原住民族 文化",
                fields = {
                    title = { "名稱" },
                    date = { "資料年度_西元年", "DateListed" },
                    summary = { "描述" },
                    url = { "網址" },
                },
            },
            {
                key = "cip_knowledge",
                title = "臺灣原住民族知識研究選集",
                agency = "原住民族委員會",
                kind = "datastore_json",
                url = "https://data.cip.gov.tw/API/v1/dump/datastore/A53000000A-115062-001",
                default_format = "pdf",
                summary = "原住民族知識理論、民族生態與文化傳承研究專書",
                keywords = "原住民 原住民族 知識 生態 文化 選集",
                fields = {
                    title = { "名稱" },
                    date = { "資料年度_西元年", "DateListed" },
                    summary = { "描述" },
                    url = { "網址" },
                },
            },
            {
                key = "tc_indigenous_text",
                title = "臺中市原住民族傳統文化教材",
                agency = "臺中市政府原住民族事務委員會",
                kind = "dataset_v2",
                dataset_id = 178075,
                summary = "部落大學彙編原住民族傳統文化教材 PDF（9 冊）",
                keywords = "臺中 台中 原住民 原住民族 文化 教材 部落",
            },
            {
                key = "fly_quarterly",
                title = "《飛．行》季刊",
                agency = "桃園國際機場股份有限公司",
                kind = "dataset_v2",
                dataset_id = 174271,
                summary = "桃機官方季刊電子版 PDF（20 期）",
                keywords = "飛行 飛．行 季刊 機場 旅遊 航空 期刊",
            },
            {
                key = "bundle_local_journals",
                title = "地方文化與專業期刊合輯",
                agency = "臺中市政府／交通部／數發部",
                kind = "dataset_bundle",
                dataset_ids = { 178074, 174163, 175312 },
                summary = "臺中客家文化期刊、臺灣公路工程期刊、數位內容產業年鑑",
                keywords = "客家 文化 期刊 公路 工程 數位內容 年鑑",
            },
        },
    },
    {
        id = "policy",
        title = "白皮書與政府年報",
        summary = "央行與衛福年報、陸委會出版品、海洋／氣象白皮書與地方政府公報",
        presets = {
            {
                key = "cbc_report",
                title = "中央銀行年報",
                agency = "中央銀行",
                kind = "dataset_v2",
                dataset_id = 175492,
                summary = "1999 年起歷年中央銀行年報 PDF（26 期）",
                keywords = "央行 中央銀行 年報 金融 經濟 白皮書",
            },
            {
                key = "mohw_report",
                title = "衛生福利年報",
                agency = "衛生福利部",
                kind = "dataset_v2",
                dataset_id = 175747,
                summary = "歷年衛生福利施政成果年報 PDF",
                keywords = "衛福 衛生 福利 醫療 年報",
            },
            {
                key = "mac_pubs",
                title = "大陸委員會出版品",
                agency = "大陸委員會",
                kind = "dataset_v2",
                dataset_id = 175616,
                summary = "陸委會年報與政策出版品合輯 PDF（17 冊）",
                keywords = "陸委會 大陸 出版品 年報",
            },
            {
                key = "oca_report",
                title = "海洋保育署年報",
                agency = "海洋委員會海洋保育署",
                kind = "dataset_v2",
                dataset_id = 175658,
                summary = "歷年海洋保育工作成果年報 PDF",
                keywords = "海洋 保育 年報",
            },
            {
                key = "bundle_whitepapers",
                title = "精選施政白皮書合輯",
                agency = "海洋委員會／中央氣象署",
                kind = "dataset_bundle",
                dataset_ids = { 174780, 174272, 175666 },
                summary = "2025 國家海洋政策、氣象業務、海洋污染防治白皮書",
                keywords = "白皮書 海洋 氣象 政策 污染防治",
            },
            {
                key = "bundle_kinmen_gazette",
                title = "金門縣政府公報合輯",
                agency = "金門縣政府",
                kind = "dataset_bundle",
                dataset_ids = { 177527, 177528, 177529 },
                summary = "金門縣政府公報第 30～32 期 PDF",
                keywords = "公報 金門 縣府 政府公報",
            },
        },
    },
}

local LEGACY_CATEGORY_ALIASES = {
    culture = "heritage",
    science = "nature",
}

local function findCategory(cat_id)
    local target = LEGACY_CATEGORY_ALIASES[cat_id] or cat_id
    for __, cat in ipairs(DataGov.CATEGORIES) do
        if cat.id == target then
            return cat
        end
    end
    return nil
end

local function searchPresetList(list, preset_key)
    for __, preset in ipairs(list or {}) do
        if preset.key == preset_key then
            return preset
        end
        if preset.kind == "region_group" and type(preset.presets) == "table" then
            local found = searchPresetList(preset.presets, preset_key)
            if found then
                return found
            end
        end
    end
    return nil
end

local function findPreset(preset_key)
    for __, cat in ipairs(DataGov.CATEGORIES) do
        local found = searchPresetList(cat.presets, preset_key)
        if found then
            return found
        end
    end
    return nil
end

local function searchGroupList(list, group_key)
    for __, preset in ipairs(list or {}) do
        if preset.kind == "region_group" then
            if preset.key == group_key then
                return preset
            end
            if type(preset.presets) == "table" then
                local found = searchGroupList(preset.presets, group_key)
                if found then
                    return found
                end
            end
        end
    end
    return nil
end

local function findGroup(group_key)
    for __, cat in ipairs(DataGov.CATEGORIES) do
        local found = searchGroupList(cat.presets, group_key)
        if found then
            return found
        end
    end
    return nil
end

local function findCustomDataset(custom_id)
    for __, item in ipairs(Settings:getDataGovDatasets()) do
        if item.id == custom_id then
            return item
        end
    end
    return nil
end

function DataGov.buildDatasetApiUrl(dataset_id)
    local id_str = tostring(dataset_id or ""):match("^(%d+)$")
    if not id_str then
        return nil
    end
    return DATASET_API_BASE .. id_str
end

local function firstNonEmptyField(record, candidates)
    for __, key in ipairs(candidates) do
        local val = record[key]
        if type(val) == "string" then
            local trimmed = StringUtil.trim(val)
            if trimmed ~= "" then
                return trimmed
            end
        elseif type(val) == "number" then
            return tostring(val)
        end
    end
    return nil
end

-- 解析 data.gov.tw /api/v2/rest/dataset/{id} JSON
function DataGov.parseDatasetV2(body, preset)
    preset = preset or {}
    local raw = stripBom(body)
    local ok, data = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(data) ~= "table" or type(data.result) ~= "table" then
        return nil, "無法解析政府開放資料集 JSON 格式"
    end

    local result = data.result
    local dataset_title = StringUtil.assertValidString(result.title) and result.title or preset.title or "政府開放資料"
    local agency = preset.agency
    if not StringUtil.assertValidString(agency) then
        agency = StringUtil.assertValidString(result.publisherContactName) and result.publisherContactName
            or "政府資料開放平臺機關"
    end
    local dataset_desc = StringUtil.assertValidString(result.description) and StringUtil.stripTags(result.description)
        or preset.summary
    local dists = type(result.distribution) == "table" and result.distribution or {}
    local modified_date, modified_year = extractDateAndYear(result.modifiedDate or result.publishedDate)
    local id_prefix = tostring(result.datasetId or preset.dataset_id or preset.key or "ds")

    local books = {}
    for i, dist in ipairs(dists) do
        if type(dist) == "table" then
            local dl_url = normalizeGovUrl(dist.resourceDownloadUrl)
            local fmt = detectFileType(dist.resourceFormat, dl_url)
            if dl_url and fmt then
                local raw_title = stripDocExt(dist.resourceDescription)
                if raw_title == "" then
                    raw_title = dataset_title
                end
                local date_str, year = extractDateAndYear(dist.resourceQualityCheckTime)
                date_str = date_str or modified_date
                year = year or modified_year
                local summary_parts = {}
                if date_str then
                    table.insert(summary_parts, "發布／檢核日期：" .. date_str)
                end
                if StringUtil.assertValidString(dataset_desc) then
                    table.insert(summary_parts, dataset_desc)
                end
                local desc = buildAttribution(agency, dataset_title, table.concat(summary_parts, "\n"))
                local book_id = string.format("dg_%s_%d", id_prefix, i)
                table.insert(
                    books,
                    Book.new(DataGov.ID, {
                        id = book_id,
                        title = raw_title,
                        authors = agency,
                        year = year,
                        language = "中文",
                        file_type = fmt,
                        download_url = dl_url,
                        description = desc,
                    }, book_id)
                )
            end
        end
    end

    local meta = {
        dataset_id = result.datasetId,
        title = dataset_title,
        agency = agency,
        summary = dataset_desc or "",
        cost = result.cost,
        license = tostring(result.license or ""),
    }
    data = nil
    result = nil
    dists = nil
    collectgarbage("step")
    return books, nil, meta
end

local DEFAULT_TITLE_FIELDS = { "書名", "標題", "名稱", "title", "Title" }
local DEFAULT_SUBTITLE_FIELDS = { "涵蓋族別", "涵蓋章節與定位", "分檔順序", "期別", "subtitle" }
local DEFAULT_DATE_FIELDS = { "年度", "發布日期", "出版日期", "DateListed", "日期", "date", "Date" }
local DEFAULT_SUMMARY_FIELDS = { "篇章索引與起始頁", "內容摘要", "摘要", "描述", "內容類型", "summary", "description" }
local DEFAULT_URL_FIELDS = { "網址", "下載網址", "下載位置", "連結", "URL", "url", "Url" }
local DEFAULT_FORMAT_FIELDS = { "檔案格式", "格式", "format", "Format" }
local DEFAULT_AGENCY_FIELDS = { "機關名稱", "提供機關", "作者", "agency" }

local function extractRecordsList(decoded)
    if type(decoded) ~= "table" then
        return nil
    end
    if type(decoded.result) == "table" and type(decoded.result.records) == "table" then
        return decoded.result.records
    end
    if type(decoded.data) == "table" then
        return decoded.data
    end
    if #decoded > 0 then
        local first = decoded[1]
        if type(first) == "table" and type(first.result) == "table" and type(first.result.records) == "table" then
            return first.result.records
        end
        return decoded
    end
    return {}
end

-- 解析 CKAN / Datastore 或一般陣列型輕量索引 JSON
function DataGov.parseDatastoreJson(body, preset)
    preset = preset or {}
    local raw = stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析政府開放資料 JSON 格式"
    end

    local records = extractRecordsList(decoded)
    if type(records) ~= "table" then
        return nil, "政府開放資料 JSON 缺少紀錄清單"
    end

    local fields = preset.fields or {}
    local title_fields = fields.title or DEFAULT_TITLE_FIELDS
    local sub_fields = fields.subtitle or DEFAULT_SUBTITLE_FIELDS
    local date_fields = fields.date or DEFAULT_DATE_FIELDS
    local summary_fields = fields.summary or DEFAULT_SUMMARY_FIELDS
    local url_fields = fields.url or DEFAULT_URL_FIELDS
    local fmt_fields = fields.format or DEFAULT_FORMAT_FIELDS
    local agency_fields = fields.agency or DEFAULT_AGENCY_FIELDS

    local dataset_title = preset.title or "政府開放資料"
    local default_agency = StringUtil.assertValidString(preset.agency) and preset.agency or "政府資料開放平臺機關"
    local id_prefix = tostring(preset.key or preset.id or "ds")

    local books = {}
    for i, rec in ipairs(records) do
        if type(rec) == "table" then
            local dl_url = normalizeGovUrl(firstNonEmptyField(rec, url_fields))
            local fmt = detectFileType(firstNonEmptyField(rec, fmt_fields), dl_url) or preset.default_format
            if dl_url and fmt then
                local base_title = firstNonEmptyField(rec, title_fields) or dataset_title
                local subtitle = firstNonEmptyField(rec, sub_fields)
                local full_title = (subtitle and subtitle ~= base_title)
                        and (stripDocExt(base_title) .. " - " .. subtitle)
                    or stripDocExt(base_title)
                local raw_date = firstNonEmptyField(rec, date_fields)
                local date_str, year = extractDateAndYear(raw_date)
                local agency = firstNonEmptyField(rec, agency_fields) or default_agency
                local summary = firstNonEmptyField(rec, summary_fields)
                local summary_parts = {}
                if date_str then
                    table.insert(summary_parts, "發布／年度：" .. date_str)
                end
                if summary then
                    table.insert(summary_parts, StringUtil.stripTags(summary))
                end
                local desc = buildAttribution(agency, dataset_title, table.concat(summary_parts, "\n"))
                local book_id = string.format("dg_%s_%d", id_prefix, i)
                table.insert(
                    books,
                    Book.new(DataGov.ID, {
                        id = book_id,
                        title = full_title,
                        authors = agency,
                        year = year,
                        language = "中文",
                        file_type = fmt,
                        download_url = dl_url,
                        description = desc,
                    }, book_id)
                )
            end
        end
    end

    decoded = nil
    records = nil
    collectgarbage("step")
    return books, nil
end

local function escapeHtml(text)
    if type(text) ~= "string" then
        return ""
    end
    return (
        text
            :gsub("&", "&amp;")
            :gsub("<", "&lt;")
            :gsub(">", "&gt;")
            :gsub('"', "&quot;")
    )
end

local function cleanArticleText(raw)
    if type(raw) ~= "string" or raw == "" then
        return ""
    end
    local text = raw:gsub("\r\n", "\n"):gsub("\r", "\n")
    -- 將常見內嵌 HTML 斷行與標題標籤轉成換行後再剝離標籤
    text = text:gsub("<[Bb][Rr]%s*/?>", "\n")
    text = text:gsub("</[Pp]%s*>", "\n\n")
    text = text:gsub("</[Hh][1-6]%s*>", "\n\n")
    text = text:gsub("</[Dd][Ii][Vv]%s*>", "\n")
    text = text:gsub("</[Ll][Ii]%s*>", "\n")
    text = text:gsub("<[^>]+>", "")
    text = StringUtil.convertHtmlToText(text)
    return StringUtil.trim(text)
end

local function splitParagraphs(text)
    local out = {}
    local cleaned = cleanArticleText(text)
    if cleaned == "" then
        return out
    end
    for line in (cleaned .. "\n"):gmatch("([^\n]*)\n") do
        local trimmed = StringUtil.trim(line)
        if trimmed ~= "" then
            table.insert(out, trimmed)
        end
    end
    return out
end

local function collectBodyParagraphs(rec, body_fields)
    local paragraphs = {}
    local seen = {}
    for __, field_name in ipairs(body_fields) do
        local val = rec[field_name]
        if type(val) == "string" and val ~= "" then
            for __, p in ipairs(splitParagraphs(val)) do
                if not seen[p] then
                    seen[p] = true
                    table.insert(paragraphs, p)
                end
            end
        end
    end
    return paragraphs
end

local META_LABELS = {
    location = "地點",
    place = "地點",
    chatman = "與談人",
    author = "作者",
    category = "分類",
    Category = "分類",
    Floor = "樓層",
    assetsClassifyName = "類別",
    assetsTypes = "門類",
    govInstitutionName = "主管機關",
    recorder = "保存者／記錄者",
    c = "類別",
    g = "主管機關",
}

local function collectMetaList(rec, meta_fields)
    local out = {}
    for __, field_name in ipairs(meta_fields or {}) do
        local val = rec[field_name]
        local label = META_LABELS[field_name] or field_name
        if type(val) == "string" or type(val) == "number" then
            local cleaned = StringUtil.stripTags(tostring(val))
            if cleaned ~= "" then
                table.insert(out, label .. "：" .. cleaned)
            end
        elseif type(val) == "table" then
            local names = {}
            local seen = {}
            for __, entry in ipairs(val) do
                local raw_name = (type(entry) == "table" and entry.name) or (type(entry) == "string" and entry) or nil
                if type(raw_name) == "string" then
                    local cleaned = StringUtil.stripTags(raw_name)
                    if cleaned ~= "" and not seen[cleaned] then
                        seen[cleaned] = true
                        table.insert(names, cleaned)
                    end
                end
            end
            if #names > 0 then
                table.insert(out, label .. "：" .. table.concat(names, "、"))
            end
        end
    end
    return out
end

local DEFAULT_ARTICLE_TITLE_FIELDS = { "藏品名稱", "title", "標題", "name", "名稱" }
local DEFAULT_ARTICLE_DATE_FIELDS = { "Date", "time", "發佈日期", "發布日期", "年度", "date" }
local DEFAULT_ARTICLE_BODY_FIELDS = {
    "藏品簡述",
    "藏品故事",
    "sub_title",
    "desription",
    "description",
    "content",
    "Content",
    "內容說明",
    "內文",
    "內容",
    "摘要",
    "summary",
    "briefDescribe",
}
local DEFAULT_ARTICLE_REF_FIELDS = { "link", "URL", "url", "照片URL" }

local HTML_STYLE = table.concat({
    "body{font-family:serif;line-height:1.75;margin:1em 0.9em;background:#fff;color:#000;}",
    ".cover-page{border:3px double #222;background:#fff;color:#000;"
        .. "padding:2em 1.5em;margin:1em;text-align:center;"
        .. "page-break-after:always;break-after:page;}",
    ".cover-category{font-size:0.95em;color:#222;border-bottom:1px solid #222;"
        .. "padding-bottom:0.6em;margin-bottom:2em;}",
    ".cover-title{font-size:1.7em;font-weight:bold;line-height:1.5;color:#000;margin:1.5em 0 2em;}",
    ".cover-meta{font-size:0.85em;line-height:1.65;color:#222;border-top:1px solid #222;"
        .. "padding-top:0.8em;margin-top:2em;}",
    ".cover-meta div{margin:0.2em 0;}",
    "h1{margin:0.3em 0 0.4em;border-bottom:2px solid #333;padding-bottom:0.25em;}",
    "h2{margin:1.3em 0 0.4em;border-bottom:1px solid #888;padding-bottom:0.2em;}",
    ".meta{color:#444;margin:0.2em 0 0.9em;line-height:1.5;}",
    "p{margin:0.75em 0;text-align:justify;}",
    "p.verse{margin:0.2em 0;text-align:left;}",
    ".toc{margin:0.8em 0 1.2em;padding:0.6em 1em;border:1px solid #999;}",
    ".toc ol{margin:0.3em 0;padding-left:1.5em;}",
    ".toc li{margin:0.25em 0;}",
    "footer{margin-top:2em;padding-top:0.8em;border-top:1px solid #999;color:#444;line-height:1.5;}",
}, "\n")

-- 解析文字型開放資料 JSON 為可直接轉製成乾淨 HTML 的電子書項目（可選自動產生合訂本）
function DataGov.parseArticleJson(body, preset)
    preset = preset or {}
    local raw = stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析政府開放資料 JSON 格式"
    end

    local records = extractRecordsList(decoded)
    if type(records) ~= "table" then
        return nil, "政府開放資料 JSON 缺少紀錄清單"
    end

    local fields = preset.fields or {}
    local title_fields = fields.title or DEFAULT_ARTICLE_TITLE_FIELDS
    local sub_fields = fields.subtitle or {}
    local date_fields = fields.date or DEFAULT_ARTICLE_DATE_FIELDS
    local meta_fields = fields.meta or {}
    local body_fields = fields.body or DEFAULT_ARTICLE_BODY_FIELDS
    local ref_fields = fields.ref_url or DEFAULT_ARTICLE_REF_FIELDS

    local dataset_title = preset.title or "政府開放資料讀物"
    local agency = StringUtil.assertValidString(preset.agency) and preset.agency or "政府資料開放平臺機關"
    local id_prefix = tostring(preset.key or preset.id or "art")

    local articles = {}
    local anthology_entries = {}
    local wants_anthology = (preset.anthology == true)

    for i, rec in ipairs(records) do
        if type(rec) == "table" then
            local raw_title = firstNonEmptyField(rec, title_fields)
            local paragraphs = collectBodyParagraphs(rec, body_fields)
            if raw_title and #paragraphs > 0 then
                local clean_title = StringUtil.stripTags(raw_title)
                local raw_date = firstNonEmptyField(rec, date_fields)
                local date_str, year = extractDateAndYear(raw_date)
                local meta_list = collectMetaList(rec, meta_fields)
                local subtitle = (#sub_fields > 0) and firstNonEmptyField(rec, sub_fields) or nil
                if subtitle and subtitle ~= clean_title then
                    table.insert(meta_list, 1, StringUtil.stripTags(subtitle))
                end
                if date_str then
                    table.insert(meta_list, 1, "日期：" .. date_str)
                end

                local ref_url = normalizeGovUrl(firstNonEmptyField(rec, ref_fields))
                local preview = StringUtil.shorten(paragraphs[1], 68)
                if #meta_list > 0 then
                    preview = table.concat(meta_list, " · ") .. "\n" .. preview
                end
                local desc = buildAttribution(agency, dataset_title, preview)
                local book_id = string.format("dg_%s_%d", id_prefix, i)

                table.insert(
                    articles,
                    Book.new(DataGov.ID, {
                        id = book_id,
                        title = clean_title,
                        authors = agency,
                        year = year,
                        language = "中文",
                        file_type = "html",
                        is_local_html = true,
                        description = desc,
                        article_meta = meta_list,
                        article_paragraphs = paragraphs,
                        article_source_title = dataset_title,
                        article_ref_url = ref_url,
                    }, book_id)
                )

                if wants_anthology and #anthology_entries < 50 then
                    table.insert(anthology_entries, {
                        title = clean_title,
                        meta = meta_list,
                        paragraphs = paragraphs,
                        ref_url = ref_url,
                    })
                end
            end
        end
    end

    local results = {}
    if wants_anthology and #articles >= 2 and #articles <= 50 then
        local bundle_title = string.format("【整輯合訂本】%s（共 %d 篇）", dataset_title, #articles)
        local bundle_desc = buildAttribution(
            agency,
            dataset_title,
            string.format("收錄本輯全部 %d 篇文章並附目錄連結，可自由縮放字體閱讀。", #articles)
        )
        local bundle_id = "dg_" .. id_prefix .. "_anthology"
        table.insert(
            results,
            Book.new(DataGov.ID, {
                id = bundle_id,
                title = dataset_title .. "（合訂本）",
                authors = agency,
                language = "中文",
                file_type = "html",
                is_local_html = true,
                description = bundle_desc,
                article_source_title = dataset_title,
                anthology_entries = anthology_entries,
            }, bundle_id)
        )
        results[1].display_title = bundle_title
    end

    for __, item in ipairs(articles) do
        table.insert(results, item)
    end

    decoded = nil
    records = nil
    collectgarbage("step")
    return results, nil
end

local function appendMetaAndBody(out, meta_list, paragraphs, ref_url)
    if type(meta_list) == "table" and #meta_list > 0 then
        local escaped_meta = {}
        for __, line in ipairs(meta_list) do
            table.insert(escaped_meta, escapeHtml(line))
        end
        table.insert(out, '<div class="meta">' .. table.concat(escaped_meta, "<br/>") .. "</div>")
    end
    for __, p in ipairs(paragraphs or {}) do
        table.insert(out, "<p>" .. escapeHtml(p) .. "</p>")
    end
    if StringUtil.assertValidString(ref_url) and StringUtil.isSafeUrl(ref_url) then
        local safe = escapeHtml(ref_url)
        table.insert(out, '<p class="meta">原始參考連結：<a href="' .. safe .. '">' .. safe .. "</a></p>")
    end
end

-- 將文章／合訂本 Book 轉製為極簡電子紙友善 HTML5 文件（不寫死 px 字級，共用純 CSS 動態書封）
function DataGov.renderArticleHtml(book)
    if type(book) ~= "table" then
        return nil, "無效的書籍資料"
    end
    local title = book.display_title or book.title or "政府開放資料讀物"
    local agency = StringUtil.assertValidString(book.authors) and book.authors or "政府資料開放平臺機關"
    local dataset_title = StringUtil.assertValidString(book.article_source_title) and book.article_source_title or title
    local cover_label = StringUtil.assertValidString(book.cover_brand) and book.cover_brand
        or ("臺灣政府書庫｜" .. agency)
    local cover_meta = {}
    if type(book.cover_meta_lines) == "table" and #book.cover_meta_lines > 0 then
        for __, line in ipairs(book.cover_meta_lines) do
            if StringUtil.assertValidString(line) then
                table.insert(cover_meta, escapeHtml(line))
            end
        end
    else
        if StringUtil.assertValidString(dataset_title) and dataset_title ~= title then
            table.insert(cover_meta, "資料集：" .. escapeHtml(dataset_title))
        end
        if StringUtil.assertValidString(book.id) then
            table.insert(cover_meta, "編號：" .. escapeHtml(book.id))
        end
        if type(book.article_meta) == "table" then
            for __, line in ipairs(book.article_meta) do
                if type(line) == "string" and (line:find("日期") or line:find("時間") or line:find("發布")) then
                    table.insert(cover_meta, escapeHtml(line))
                    break
                end
            end
        end
        table.insert(cover_meta, "授權：" .. escapeHtml(DataGov.LICENSE_NAME) .. "（OGDL-TW-1.0）")
    end

    local out = {
        "<!DOCTYPE html>",
        '<html lang="zh-Hant">',
        "<head>",
        '<meta charset="utf-8"/>',
        "<title>" .. escapeHtml(title) .. "</title>",
        "<style>" .. HTML_STYLE .. "</style>",
        "</head>",
        "<body>",
        '<div class="cover-page">',
        '<div class="cover-category">' .. escapeHtml(cover_label) .. "</div>",
        '<div class="cover-title">' .. escapeHtml(title) .. "</div>",
        '<div class="cover-meta"><div>' .. table.concat(cover_meta, "</div><div>") .. "</div></div>",
        "</div>",
    }

    if StringUtil.assertValidString(book.body_html) then
        table.insert(out, book.body_html)
    else
        table.insert(out, "<h1>" .. escapeHtml(title) .. "</h1>")
        table.insert(out, '<div class="meta">提供機關：' .. escapeHtml(agency) .. "</div>")
        if type(book.anthology_entries) == "table" and #book.anthology_entries > 0 then
            table.insert(out, '<nav class="toc"><strong>目錄</strong><ol>')
            for i, entry in ipairs(book.anthology_entries) do
                table.insert(out, string.format('<li><a href="#ch-%d">%s</a></li>', i, escapeHtml(entry.title or "")))
            end
            table.insert(out, "</ol></nav>")
            for i, entry in ipairs(book.anthology_entries) do
                table.insert(out, string.format('<section id="ch-%d">', i))
                table.insert(out, "<h2>" .. escapeHtml(entry.title or "") .. "</h2>")
                appendMetaAndBody(out, entry.meta, entry.paragraphs, entry.ref_url)
                table.insert(out, "</section>")
            end
        else
            appendMetaAndBody(out, book.article_meta, book.article_paragraphs, book.article_ref_url)
        end
    end

    local source_line = StringUtil.assertValidString(book.source_line) and book.source_line
        or "來源：政府資料開放平臺（data.gov.tw）"
    table.insert(out, "<footer>")
    table.insert(out, "<div>" .. escapeHtml(source_line) .. "</div>")
    table.insert(out, "<div>提供機關：" .. escapeHtml(agency) .. " · 資料集：" .. escapeHtml(dataset_title) .. "</div>")
    if StringUtil.assertValidString(book.footer_note) then
        table.insert(out, "<div>" .. escapeHtml(book.footer_note) .. "</div>")
    end
    if StringUtil.assertValidString(book.license_line) then
        table.insert(out, "<div>" .. escapeHtml(book.license_line) .. "</div>")
    else
        table.insert(
            out,
            string.format(
                '<div>授權：%s（<a href="%s">%s</a>）</div>',
                escapeHtml(DataGov.LICENSE_NAME),
                escapeHtml(DataGov.LICENSE_URL),
                escapeHtml(DataGov.LICENSE_URL)
            )
        )
    end
    table.insert(out, "</footer>")
    table.insert(out, "</body></html>")
    return table.concat(out, "\n"), nil
end

function DataGov:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local html, err = DataGov.renderArticleHtml(book)
    if not html then
        return nil, err
    end
    return Http.saveContent(html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = opts.overwrite == true,
    })
end

local function fetchDatasetV2(dataset_id, preset)
    local api_url = DataGov.buildDatasetApiUrl(dataset_id)
    if not api_url then
        return nil, "無效的資料集編號"
    end
    local body, err, status = Http.getBody(api_url, { timeout = FETCH_TIMEOUT })
    if not body or (status and status >= 400) then
        return nil, err or string.format("政府開放資料回應錯誤（HTTP %s）", tostring(status))
    end
    return DataGov.parseDatasetV2(body, preset)
end

local function loadPresetBooks(preset)
    local cache_key = tostring(preset.key or preset.id or preset.dataset_id or preset.url)
    local cached = dataset_cache:get(cache_key)
    if cached then
        return cached, nil
    end

    local books
    local err
    if preset.kind == "dataset_v2" then
        books, err = fetchDatasetV2(preset.dataset_id, preset)
    elseif preset.kind == "datastore_json" or preset.kind == "article_json" then
        local target_url = normalizeGovUrl(preset.url)
        if not target_url then
            return nil, "無效的政府資料集 JSON 網址"
        end
        local body, http_err, status = Http.getBody(target_url, { timeout = FETCH_TIMEOUT })
        if not body or (status and status >= 400) then
            return nil, http_err or string.format("政府開放資料回應錯誤（HTTP %s）", tostring(status))
        end
        if preset.kind == "article_json" then
            books, err = DataGov.parseArticleJson(body, preset)
        else
            books, err = DataGov.parseDatastoreJson(body, preset)
        end
    elseif preset.kind == "dataset_bundle" then
        books = {}
        local last_err = nil
        for __, ds_id in ipairs(preset.dataset_ids or {}) do
            local ds_books, ds_err = fetchDatasetV2(ds_id, {
                key = tostring(preset.key) .. "_" .. tostring(ds_id),
                agency = preset.agency,
            })
            if ds_books then
                for __, b in ipairs(ds_books) do
                    table.insert(books, b)
                end
            else
                last_err = ds_err
            end
        end
        if #books == 0 and last_err then
            return nil, last_err
        end
    else
        return nil, "不支援的政府資料集類型"
    end

    if not books then
        return nil, err
    end
    dataset_cache:set(cache_key, books)
    return books, nil
end

-- 解析 GitHub Actions 定期產出的輕量可讀索引 JSON（data/datagov_index.json）
function DataGov.parseIndexJson(body)
    local raw = stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        return nil, "無法解析政府開放資料索引清單"
    end
    local default_license = StringUtil.assertValidString(decoded.license) and decoded.license or "OGDL-TW-1.0"
    local items = {}
    for __, item in ipairs(decoded.items) do
        if type(item) == "table" and tonumber(item.id) and StringUtil.assertValidString(item.t) then
            table.insert(items, {
                id = tonumber(item.id),
                title = item.t,
                agency = StringUtil.assertValidString(item.a) and item.a or "政府機關",
                category = item.c or "policy",
                count = tonumber(item.n) or 1,
                updated = StringUtil.assertValidString(item.u) and item.u or "",
                summary = StringUtil.assertValidString(item.s) and item.s or "",
                license = StringUtil.assertValidString(item.l) and item.l or default_license,
            })
        end
    end
    local meta = {
        generated_at = decoded.generated_at,
        license = default_license,
        total = #items,
    }
    decoded = nil
    collectgarbage("step")
    return items, nil, meta
end

local function localIndexPath()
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
            root = src:sub(2):match("^(.*)[/\\]api[/\\][^/\\]+$")
        end
    end
    return (root or ".") .. "/" .. DataGov.LOCAL_INDEX_RELPATH
end

function DataGov.loadLocalIndex()
    local body = IndexStore.loadBest({
        builtin_path = localIndexPath(),
        cache_path = IndexStore.cachePath("datagov_index.json"),
    })
    if not body then
        return nil, "找不到本機政府開放資料索引檔"
    end
    return DataGov.parseIndexJson(body)
end

function DataGov.updateLocalIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex("datagov_index.json", DataGov.INDEX_URL)
    if not ok then
        return false, nil, err
    end
    DataGov.clearCache()
    return true, meta, nil
end

-- 優先抓取線上最新輕量索引，若失敗或離線則優雅降級至外掛內建的本機備援索引
function DataGov.loadIndex()
    local cached = index_cache:get("all")
    if cached then
        return cached, nil
    end
    local body, http_err, status = Http.getBody(DataGov.INDEX_URL, { timeout = 12 })
    if body and (not status or status < 400) then
        local items, parse_err = DataGov.parseIndexJson(body)
        if items and #items > 0 then
            index_cache:set("all", items)
            return items, nil
        end
        http_err = parse_err
    end
    local local_items, local_err = DataGov.loadLocalIndex()
    if local_items and #local_items > 0 then
        index_cache:set("all", local_items)
        return local_items, nil
    end
    return nil, http_err or local_err or "無法載入政府開放資料索引清單"
end

-- 探索索引 7 大均衡主題（避免 1 筆孤兒分類佔用選單，6 吋電子紙可單頁完整顯示）
DataGov.EXPLORE_CATEGORIES = {
    {
        id = "culture_travel",
        title = "文化旅遊與地方故事",
        summary = "觀光漫遊手冊、燈塔與古蹟修復、博物館與地方故事",
    },
    {
        id = "policy_annual",
        title = "政策年報與財經專刊",
        summary = "金融穩定報告、金融專刊、白皮書、產業調查與各機關年報",
    },
    {
        id = "digital_life",
        title = "數位、健康與生活手冊",
        summary = "數位與 AI 指南、綠建築、防災、慢性病健康與原民語教材",
    },
    {
        id = "maritime_aviation",
        title = "港灣、海運與航空研究",
        summary = "商港碼頭、防波堤海氣象、機場空側與民航研究",
    },
    {
        id = "land_transport",
        title = "公路、鐵道與道路安全",
        summary = "公路橋梁、軌道安全、運輸規劃與自行車道手冊",
    },
    {
        id = "marine_science",
        title = "海洋科學與專題研究",
        summary = "海洋觀測、氣候氣象、環境調查與綜合海洋研究",
    },
    {
        id = "ocean_conservation",
        title = "海洋保育與生態調查",
        summary = "白海豚、鯨豚、海龜、海鳥、棲地保育與減塑成果",
    },
}

-- 可擴充細分主題：當該分類有效筆數未達 min_count 時，自動併入 fallback 主題避免孤兒分類
DataGov.EXPANDABLE_EXPLORE_CATEGORIES = {
    {
        id = "public_domain_heritage",
        title = "公領域古籍文獻",
        summary = "公領域古籍、日治時期臺灣文獻與檔案典藏公開讀物",
        fallback = "culture_travel",
        min_count = 5,
    },
    {
        id = "medical_health",
        title = "醫學與健康照護",
        summary = "衛福部與地方衛生局釋出之臨床指引、照護、防疫與營養手冊",
        fallback = "digital_life",
        min_count = 10,
    },
    {
        id = "judicial_legislative",
        title = "司法與國會報告",
        summary = "司法院、立法院、檢察署等公開研究報告與專題文獻",
        fallback = "culture_travel",
        min_count = 5,
    },
    {
        id = "academic_science",
        title = "學術與科普期刊",
        summary = "中研院、科博館、中央銀行等開放出版品、季刊與專書",
        fallback = "policy_annual",
        min_count = 5,
    },
}

local EXPLORE_CATEGORY_ALIASES = {
    culture = "culture_travel",
    indigenous_local = "culture_travel",
    science = "ocean_conservation",
    nature_ocean = "ocean_conservation",
    transport_tech = "land_transport",
    policy = "policy_annual",
}

local function findExploreCategory(cat_id)
    for __, cat in ipairs(DataGov.EXPLORE_CATEGORIES) do
        if cat.id == cat_id then
            return cat
        end
    end
    for __, cat in ipairs(DataGov.EXPANDABLE_EXPLORE_CATEGORIES) do
        if cat.id == cat_id then
            return cat
        end
    end
    return nil
end

local function findExpandableCategory(cat_id)
    for __, cat in ipairs(DataGov.EXPANDABLE_EXPLORE_CATEGORIES) do
        if cat.id == cat_id then
            return cat
        end
    end
    return nil
end

local function normalizeExploreCategory(raw_cat)
    if type(raw_cat) == "string" then
        if findExploreCategory(raw_cat) then
            return raw_cat
        end
        if EXPLORE_CATEGORY_ALIASES[raw_cat] then
            return EXPLORE_CATEGORY_ALIASES[raw_cat]
        end
    end
    return "policy_annual"
end

-- 依實際有效筆數決定細分主題獨立顯示或併入主分類
local function buildExploreGroups(items)
    local raw_counts = {}
    for __, item in ipairs(items) do
        local cid = normalizeExploreCategory(item.category)
        raw_counts[cid] = (raw_counts[cid] or 0) + 1
    end

    local promoted = {}
    for __, ext in ipairs(DataGov.EXPANDABLE_EXPLORE_CATEGORIES) do
        if (raw_counts[ext.id] or 0) >= (ext.min_count or 5) then
            promoted[ext.id] = true
        end
    end

    local buckets = {}
    local ordered_cats = {}
    for __, cat in ipairs(DataGov.EXPLORE_CATEGORIES) do
        table.insert(ordered_cats, cat)
        buckets[cat.id] = {}
    end
    for __, ext in ipairs(DataGov.EXPANDABLE_EXPLORE_CATEGORIES) do
        if promoted[ext.id] then
            table.insert(ordered_cats, ext)
            buckets[ext.id] = {}
        end
    end

    for __, item in ipairs(items) do
        local cid = normalizeExploreCategory(item.category)
        local ext = findExpandableCategory(cid)
        if ext and not promoted[cid] then
            cid = ext.fallback
        end
        if not buckets[cid] then
            buckets[cid] = {}
        end
        table.insert(buckets[cid], item)
    end
    return ordered_cats, buckets
end

local function buildExploreFolderCards(items)
    local folders = {}
    for __, item in ipairs(items) do
        local date_part = (item.updated ~= "") and (" · " .. item.updated) or ""
        local lic_part = ""
        if StringUtil.assertValidString(item.license) and item.license ~= "OGDL-TW-1.0" then
            lic_part = " · " .. item.license
            if item.license:upper():find("NC", 1, true) then
                lic_part = lic_part .. "（限非商業）"
            end
        end
        local summary = string.format("%s · %d 份 PDF%s%s", item.agency, item.count, date_part, lic_part)
        if item.summary ~= "" then
            summary = summary .. "\n" .. item.summary
        end
        table.insert(folders, {
            id = "dg_idx_" .. tostring(item.id),
            title = item.title,
            summary = summary,
            url = "datagov:index:" .. tostring(item.id),
            is_folder = true,
        })
    end
    return folders
end

function DataGov:needsOnline(url)
    if not url or url == "" then
        return false
    end
    if
        url:match("^datagov:cat:")
        or url:match("^datagov:group:")
        or url:match("^datagov:explore") ~= nil
    then
        return false
    end
    local sub_key = url:match("^datagov:preset:([%w_%-]+):[%w_%-]+$")
    if sub_key and dataset_cache:get(sub_key) then
        return false
    end
    return true
end

function DataGov:browse(url)
    -- 第 1 層：4 大精選分類 + 探索索引入口（免連網）
    if not url or url == "" then
        local folders = {}
        for __, cat in ipairs(DataGov.CATEGORIES) do
            table.insert(folders, {
                id = "dg_cat_" .. cat.id,
                title = cat.title,
                summary = cat.summary,
                url = "datagov:cat:" .. cat.id,
                is_folder = true,
            })
        end
        table.insert(folders, {
            id = "dg_explore",
            title = "探索全臺官方書刊",
            summary = "按主題瀏覽全站可讀官方出版品，可篩選並一鍵收藏",
            url = "datagov:explore",
            is_folder = true,
        })
        local custom_list = Settings:getDataGovDatasets()
        if #custom_list > 0 then
            table.insert(folders, {
                id = "dg_cat_custom",
                title = string.format("我的收藏與自訂 (%d)", #custom_list),
                summary = "你收藏或手動新增的官方書刊與資料集",
                url = "datagov:cat:custom",
                is_folder = true,
            })
        end
        return {
            title = "臺灣政府書庫",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 分類層：列出該分類的資料集（免連網）
    local cat_id = url:match("^datagov:cat:([%w_%-]+)$")
    if cat_id then
        if cat_id == "custom" then
            local folders = {}
            for __, item in ipairs(Settings:getDataGovDatasets()) do
                local summary = item.summary ~= "" and item.summary
                    or (item.agency ~= "" and ("提供機關：" .. item.agency) or "自訂臺灣政府書庫資料集")
                table.insert(folders, {
                    id = "dg_custom_" .. item.id,
                    title = item.title,
                    summary = summary,
                    url = "datagov:custom:" .. item.id,
                    is_folder = true,
                })
            end
            return {
                title = "臺灣政府書庫 · 我的收藏與自訂",
                folders = folders,
                books = {},
                next_url = nil,
            },
                nil
        end

        local cat = findCategory(cat_id)
        if not cat then
            return nil, "找不到指定的臺灣政府書庫分類"
        end
        local folders = {}
        for __, preset in ipairs(cat.presets) do
            local target_url = (preset.kind == "region_group")
                    and ("datagov:group:" .. preset.key)
                or ("datagov:preset:" .. preset.key)
            table.insert(folders, {
                id = "dg_preset_" .. preset.key,
                title = preset.title,
                summary = preset.agency .. " · " .. preset.summary,
                url = target_url,
                is_folder = true,
            })
        end
        return {
            title = "臺灣政府書庫 · " .. cat.title,
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 區域／縣市分組層：支援巢狀區域與縣市子資料集（免連網）
    local group_key = url:match("^datagov:group:([%w_%-]+)$")
    if group_key then
        local group = findGroup(group_key)
        if not group then
            return nil, "找不到指定的區域分組"
        end
        local folders = {}
        for __, sub in ipairs(group.presets or {}) do
            local target_url = (sub.kind == "region_group")
                    and ("datagov:group:" .. sub.key)
                or ("datagov:preset:" .. sub.key)
            table.insert(folders, {
                id = "dg_preset_" .. sub.key,
                title = sub.title,
                summary = sub.agency .. " · " .. sub.summary,
                url = target_url,
                is_folder = true,
            })
        end
        return {
            title = group.title,
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 子分類層：從快取中的長書單依門類／年份／主題篩選（免額外請求）
    local sub_preset_key, sub_id = url:match("^datagov:preset:([%w_%-]+):([%w_%-]+)$")
    if sub_preset_key and sub_id then
        local preset = findPreset(sub_preset_key)
        if not preset then
            return nil, "找不到指定的政府開放資料集"
        end
        local books, err = loadPresetBooks(preset)
        if not books then
            return nil, err
        end
        if sub_id == "all" then
            return {
                title = preset.title .. " · 全部",
                folders = {},
                books = books,
                next_url = nil,
            },
                nil
        end
        if type(preset.subgroups) ~= "table" then
            return nil, "此書單不支援子分類"
        end
        local target_sg = nil
        for __, sg in ipairs(preset.subgroups) do
            if sg.id == sub_id then
                target_sg = sg
                break
            end
        end
        if not target_sg then
            return nil, "找不到指定的子分類"
        end
        local buckets = partitionBooksBySubgroups(books, preset.subgroups)
        return {
            title = target_sg.title,
            folders = {},
            books = buckets[sub_id] or {},
            next_url = nil,
        },
            nil
    end

    -- 第 2 層：精選資料集書目列表（需連網＋快取；長書單自動呈現記憶體分組資料夾）
    local preset_key = url:match("^datagov:preset:([%w_%-]+)$")
    if preset_key then
        local preset = findPreset(preset_key)
        if not preset then
            return nil, "找不到指定的政府開放資料集"
        end
        local books, err = loadPresetBooks(preset)
        if not books then
            return nil, err
        end
        if type(preset.subgroups) == "table" and #preset.subgroups > 0 and #books >= 15 then
            local buckets = partitionBooksBySubgroups(books, preset.subgroups)
            local folders = {}
            for __, sg in ipairs(preset.subgroups) do
                local count = #(buckets[sg.id] or {})
                if count > 0 then
                    table.insert(folders, {
                        id = string.format("dg_sub_%s_%s", preset.key, sg.id),
                        title = string.format("%s（%d）", sg.title, count),
                        summary = sg.summary or "",
                        url = string.format("datagov:preset:%s:%s", preset.key, sg.id),
                        is_folder = true,
                    })
                end
            end
            table.insert(folders, {
                id = "dg_sub_" .. preset.key .. "_all",
                title = string.format("全部篇目（共 %d 篇）", #books),
                summary = "檢視此系列全部內容，可點右上「過濾」即時搜尋",
                url = "datagov:preset:" .. preset.key .. ":all",
                is_folder = true,
            })
            return {
                title = preset.title,
                folders = folders,
                books = {},
                next_url = nil,
            },
                nil
        end
        return {
            title = preset.title,
            folders = {},
            books = books,
            next_url = nil,
            filter_chips = computeActiveFilterChips(books, preset.filter_chip_candidates),
        },
            nil
    end

    -- 探索索引主題分類列表（線上最新優先，離線自動使用內建備援索引）
    if url == "datagov:explore" then
        local items, err = DataGov.loadIndex()
        if not items then
            return nil, err
        end
        local ordered_cats, buckets = buildExploreGroups(items)
        local folders = {}
        if #items > 0 then
            table.insert(folders, {
                id = "dg_explore_recent",
                title = string.format("最近更新（前 %d 筆）", math.min(#items, RECENT_EXPLORE_LIMIT)),
                summary = "依政府開放資料最新更新日期排序，快速查看新上架出版品",
                url = "datagov:explore:recent",
                is_folder = true,
            })
        end
        for __, cat in ipairs(ordered_cats) do
            local cnt = #(buckets[cat.id] or {})
            if cnt > 0 then
                table.insert(folders, {
                    id = "dg_explore_" .. cat.id,
                    title = string.format("%s（%d）", cat.title, cnt),
                    summary = cat.summary,
                    url = "datagov:explore:" .. cat.id,
                    is_folder = true,
                })
            end
        end
        table.insert(folders, {
            id = "dg_explore_all",
            title = string.format("全部出版品（共 %d 筆）", #items),
            summary = "檢視所有收錄書刊，可點右上「過濾」即時搜尋關鍵字",
            url = "datagov:explore:all",
            is_folder = true,
        })
        return {
            title = string.format("探索全臺官方書刊（共 %d 筆）", #items),
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 探索索引單一主題或全部資料集列表
    local explore_cat = url:match("^datagov:explore:([%w_%-]+)$")
    if explore_cat then
        local items, err = DataGov.loadIndex()
        if not items then
            return nil, err
        end
        if explore_cat == "recent" then
            local sorted = {}
            for i, item in ipairs(items) do
                sorted[i] = item
            end
            table.sort(sorted, function(a, b)
                if (a.updated or "") ~= (b.updated or "") then
                    return (a.updated or "") > (b.updated or "")
                end
                if (a.count or 0) ~= (b.count or 0) then
                    return (a.count or 0) > (b.count or 0)
                end
                return (a.id or 0) > (b.id or 0)
            end)
            local recent = {}
            local cap = math.min(#sorted, RECENT_EXPLORE_LIMIT)
            for i = 1, cap do
                recent[i] = sorted[i]
            end
            return {
                title = "探索 · 最近更新",
                folders = buildExploreFolderCards(recent),
                books = {},
                next_url = nil,
            },
                nil
        end
        if explore_cat == "all" then
            return {
                title = "探索 · 全部官方書刊",
                folders = buildExploreFolderCards(items),
                books = {},
                next_url = nil,
            },
                nil
        end
        local cat = findExploreCategory(explore_cat)
        if not cat then
            return nil, "找不到指定的探索分類"
        end
        local __, buckets = buildExploreGroups(items)
        local filtered = buckets[explore_cat] or {}
        if #filtered == 0 then
            for __, item in ipairs(items) do
                if normalizeExploreCategory(item.category) == explore_cat then
                    table.insert(filtered, item)
                end
            end
        end
        local explore_chips_map = {
            ocean_conservation = { "鯨豚", "白海豚", "海龜", "海鳥", "珊瑚", "海廢", "棲地", "保育", "濕地", "廢棄物" },
            marine_science = { "波浪", "潮位", "海象", "聲景", "水質", "觀測", "氣候", "魚類", "生態" },
            land_transport = { "公路", "橋梁", "鐵道", "軌道", "道路", "路口", "自行車", "安全", "交通" },
            digital_life = { "數位", "AI", "資安", "建築", "防災", "健康", "慢性病", "教材", "手冊" },
            maritime_aviation = { "商港", "港口", "碼頭", "防波堤", "機場", "航空", "航運", "民航" },
        }
        local folders = buildExploreFolderCards(filtered)
        local chips = nil
        local cand = explore_chips_map[explore_cat]
        if cand then
            chips = {}
            for __, label in ipairs(cand) do
                local count = 0
                for __, f in ipairs(folders) do
                    local hay = (f.title or "") .. " " .. (f.summary or "")
                    if hay:find(label, 1, true) then
                        count = count + 1
                    end
                end
                if count > 0 then
                    table.insert(chips, { label = label, count = count })
                end
            end
            if #chips == 0 then
                chips = nil
            end
        end
        return {
            title = "探索 · " .. cat.title,
            folders = folders,
            books = {},
            next_url = nil,
            filter_chips = chips,
        },
            nil
    end

    -- 從探索索引點入單一資料集（附帶 bookmark_entry 供一鍵收藏）
    local idx_id = url:match("^datagov:index:(%d+)$")
    if idx_id then
        local books, err, meta = fetchDatasetV2(idx_id, {
            key = "idx_" .. idx_id,
            dataset_id = idx_id,
        })
        if not books then
            return nil, err
        end
        local idx_num = tonumber(idx_id)
        local idx_license = nil
        local idx_items = DataGov.loadIndex()
        if idx_num and type(idx_items) == "table" then
            for __, it in ipairs(idx_items) do
                if it.id == idx_num and StringUtil.assertValidString(it.license) then
                    idx_license = it.license
                    break
                end
            end
        end
        if idx_license and idx_license ~= "OGDL-TW-1.0" then
            local lic_note = "授權代碼：" .. idx_license
            if idx_license:upper():find("NC", 1, true) then
                lic_note = lic_note .. "（僅供個人非商業閱讀使用）"
            end
            for __, b in ipairs(books) do
                local base_desc = StringUtil.assertValidString(b.description) and (b.description .. "\n") or ""
                b.description = base_desc .. lic_note
                b.license = idx_license
            end
        end
        local ds_title = (meta and meta.title) or ("資料集 " .. idx_id)
        local agency = (meta and meta.agency) or "政府資料開放平臺機關"
        local bookmark = {
            id = "ds_" .. idx_id,
            title = ds_title,
            agency = agency,
            kind = "dataset_v2",
            dataset_id = idx_id,
            url = DataGov.buildDatasetApiUrl(idx_id),
            summary = string.format("共 %d 筆可下載資源 · %s", #books, (meta and meta.summary) or ""),
        }
        return {
            title = ds_title,
            folders = {},
            books = books,
            next_url = nil,
            bookmark_entry = bookmark,
        },
            nil
    end

    -- 第 2 層：使用者動態加入的自訂資料集
    local custom_id = url:match("^datagov:custom:(.+)$")
    if custom_id then
        local item = findCustomDataset(custom_id)
        if not item then
            return nil, "找不到指定的自訂政府資料集"
        end
        local books, err = loadPresetBooks(item)
        if not books then
            return nil, err
        end
        return {
            title = item.title,
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    return nil, "無效的政府開放資料書架路徑"
end

-- 解析使用者輸入的資料集編號、data.gov.tw 網址或輕量 JSON 網址並驗證授權與資源
function DataGov.discover(input)
    local trimmed = StringUtil.trim(input or "")
    if trimmed == "" then
        return nil, "請輸入 data.gov.tw 資料集編號（如 175492）或 JSON 網址"
    end

    local dataset_id = trimmed:match("^(%d+)$")
        or trimmed:match("data%.gov%.tw/dataset/(%d+)")
        or trimmed:match("data%.gov%.tw/api/v2/rest/dataset/(%d+)")

    if dataset_id then
        local books, err, meta = fetchDatasetV2(dataset_id, {
            key = "custom_" .. dataset_id,
            dataset_id = dataset_id,
        })
        if not books then
            return nil, err
        end
        if meta.cost and meta.cost ~= "" and meta.cost ~= "free" then
            return nil, "此資料集並非免費開放資料，基於授權安全考量已略過"
        end
        if meta.license ~= "" and meta.license ~= "1" then
            return nil, "此資料集非「政府資料開放授權條款－第1版」，基於授權安全考量已略過"
        end
        if #books == 0 then
            return nil, "此資料集未包含可直接下載閱讀的 PDF 或 HTML 檔案"
        end
        return {
            id = "ds_" .. dataset_id,
            title = meta.title or ("資料集 " .. dataset_id),
            agency = meta.agency or "政府資料開放平臺機關",
            kind = "dataset_v2",
            dataset_id = dataset_id,
            url = DataGov.buildDatasetApiUrl(dataset_id),
            summary = string.format("共 %d 筆可下載資源 · %s", #books, meta.summary or ""),
        },
            nil
    end

    local target_url = normalizeGovUrl(trimmed)
    if not target_url then
        return nil, "請輸入有效的 data.gov.tw 資料集編號或 http(s) JSON 網址"
    end
    local body, http_err, status = Http.getBody(target_url, { timeout = FETCH_TIMEOUT })
    if not body or (status and status >= 400) then
        return nil, http_err or string.format("無法讀取 JSON 網址（HTTP %s）", tostring(status))
    end
    local temp_id = "url_" .. string.format("%x", os.time()) .. "_" .. tostring(math.random(100, 999))
    local site_title = StringUtil.siteOf(target_url) or "自訂政府資料集"
    local books, parse_err = DataGov.parseDatastoreJson(body, {
        key = temp_id,
        title = site_title,
    })
    if not books then
        return nil, parse_err
    end
    if #books > 0 then
        return {
            id = temp_id,
            title = site_title,
            agency = "政府開放資料（自訂 JSON）",
            kind = "datastore_json",
            url = target_url,
            summary = string.format("自訂輕量 JSON 索引 · 共 %d 筆資源", #books),
        },
            nil
    end
    local articles, article_err = DataGov.parseArticleJson(body, {
        key = temp_id,
        title = site_title,
        anthology = false,
    })
    if articles and #articles > 0 then
        return {
            id = temp_id,
            title = site_title,
            agency = "政府開放資料（自訂文章）",
            kind = "article_json",
            url = target_url,
            summary = string.format("自訂文章 JSON · 共 %d 篇讀物", #articles),
        },
            nil
    end
    return nil, article_err or "該 JSON 未解析出可下載閱讀的 PDF／HTML 連結或文章內容"
end

local function matchesText(needle, ...)
    for i = 1, select("#", ...) do
        local field = select(i, ...)
        if type(field) == "string" and field:lower():find(needle, 1, true) then
            return true
        end
    end
    return false
end

function DataGov:search(query, page)
    page = page or 1
    if page > 1 then
        return {}, nil, nil
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil
    end
    local needle = trimmed:lower()

    local candidates = {}
    for __, cat in ipairs(DataGov.CATEGORIES) do
        for __, preset in ipairs(cat.presets) do
            table.insert(candidates, preset)
        end
    end
    for __, item in ipairs(Settings:getDataGovDatasets()) do
        table.insert(candidates, item)
    end

    local matched_presets = {}
    local matched_folders = {}
    local seen_keys = {}
    local cached_keys = {}

    for __, preset in ipairs(candidates) do
        local key = tostring(preset.key or preset.id)
        if matchesText(needle, preset.title, preset.agency, preset.summary, preset.keywords) then
            seen_keys[key] = true
            if preset.kind == "region_group" then
                table.insert(matched_folders, {
                    id = "dg_group_" .. preset.key,
                    title = preset.title,
                    summary = preset.agency .. " · " .. preset.summary,
                    url = "datagov:group:" .. preset.key,
                    source_id = DataGov.ID,
                    is_folder = true,
                })
            else
                table.insert(matched_presets, preset)
            end
        elseif preset.kind ~= "region_group" and dataset_cache:get(key) then
            table.insert(cached_keys, preset)
        end
    end

    local results = {}
    local seen_books = {}
    local last_err = nil
    local fetched = 0

    local function collectFrom(preset)
        local books, err = loadPresetBooks(preset)
        if not books then
            last_err = err
            return
        end
        for __, book in ipairs(books) do
            if
                not seen_books[book.id]
                and matchesText(needle, book.display_title, book.title, book.authors, book.description)
            then
                seen_books[book.id] = true
                table.insert(results, book)
            end
        end
    end

    for __, preset in ipairs(matched_presets) do
        if fetched >= MAX_SEARCH_PRESETS then
            break
        end
        fetched = fetched + 1
        collectFrom(preset)
    end

    for __, preset in ipairs(cached_keys) do
        local key = tostring(preset.key or preset.id)
        if not seen_keys[key] then
            collectFrom(preset)
        end
    end

    -- 同步以本機／快取探索索引做零延遲關鍵字比對，回傳資料夾卡供直接點入
    local idx_items = loadIndexForSearch()
    if idx_items then
        for __, item in ipairs(idx_items) do
            if #matched_folders >= MAX_SEARCH_INDEX_FOLDERS then
                break
            end
            if matchesText(needle, item.title, item.agency, item.summary) then
                local card = buildExploreFolderCards({ item })[1]
                card.source_id = DataGov.ID
                table.insert(matched_folders, card)
            end
        end
    end

    if #results == 0 and #matched_folders == 0 and last_err and fetched > 0 then
        return nil, last_err
    end
    return results, nil, nil, (#matched_folders > 0) and matched_folders or nil
end

function DataGov:resolveDownload(book)
    if not book or not StringUtil.isSafeUrl(book.download_url) then
        return nil, "缺少有效的政府開放資料下載網址"
    end
    return book.download_url, nil, {
        file_type = book.file_type or "pdf",
        detect_extension = true,
        allow_html = true,
        timeout = DOWNLOAD_TIMEOUT,
    }
end

return DataGov
