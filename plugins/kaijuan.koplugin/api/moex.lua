-- 考選部歷屆試題（考畢試題查詢平臺）：防 OOM 分檔 JSON、u 值版本比對快取與 FAT32 安全命名
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")
local Cache = require("kaijuan.util.cache")

local Moex = Source:extend {
    ID = "moex",
    NAME = "考選部歷屆試題",
    CAN_BROWSE = true,
    SELF_EXPANDS_ZH = true,
}

Moex.RAW_BASE = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/moex/"
Moex.DEFAULT_PDF_BASE = "https://wwwq.moex.gov.tw/exam/wHandExamQandA_File.ashx?"
Moex.LOCAL_DIR_RELPATH = "data/moex"
Moex.SOURCE_FOOTER = "資料來源：考選部考畢試題查詢平臺（依《著作權法》第 9 條公有領域自由利用）"
Moex.PDF_TIP = "提示：考選部試題為 A4 單欄或雙欄 PDF，建議於 KOReader 開啟「自動裁邊」或「頁面重排（Reflow）」閱讀。"
Moex.CATEGORIES = {
    { g = 1, title = "高普初考與地特", summary = "高考、普考、初等考與地方政府特考歷屆試題" },
    { g = 2, title = "公務人員特考", summary = "司法、警察、關務、鐵路、外交及各類特考" },
    { g = 3, title = "專技人員考試", summary = "律師、會計師、建築師、醫護、技師等專技考" },
}

local ATTACHMENT_META = {
    { key = "q", prefix = "[試題] ", label = "試題", action = "下載試題（PDF）", read = "閱讀試題（✓ 已下載）" },
    {
        key = "a",
        prefix = "[答案] ",
        label = "標準答案",
        action = "下載標準答案（PDF）",
        read = "閱讀標準答案（✓ 已下載）",
    },
    {
        key = "m",
        prefix = "[更正答案] ",
        label = "更正答案",
        action = "★ 下載更正答案（PDF）",
        read = "★ 閱讀更正答案（✓ 已下載）",
        highlight = true,
    },
}

local FETCH_TIMEOUT = 30
local DETAIL_CACHE_TTL = 600
local index_cache = nil
local detail_mem_cache = Cache.new(DETAIL_CACHE_TTL, 4)
local detail_search_cache = {}

local function localBaseDir()
    return IndexStore.resolvePluginPath(Moex.LOCAL_DIR_RELPATH)
end

function Moex.clearCache()
    index_cache = nil
    detail_mem_cache:clear()
    detail_search_cache = {}
end

-- FAT32 安全檔名與子資料夾命名
function Moex.cleanExamShortName(exam_name, year)
    local s = tostring(exam_name or "")
    if year then
        local y_pat = "^" .. tostring(year) .. "年%s*"
        s = s:gsub(y_pat, "")
    end
    s = s:gsub("專門職業及技術人員", "專技")
    s = s:gsub("公務人員", "")
    local cleaned = ZhUtil.cleanFileName(s, 48)
    return (cleaned ~= "") and cleaned or "exam"
end

function Moex.examSubdir(year, exam_name)
    local short = Moex.cleanExamShortName(exam_name, year)
    return "開卷文獻庫/考選部歷屆試題/" .. tostring(year) .. "_" .. short
end

function Moex.attachmentFileTitle(kind, subject_name)
    local prefix = "[試題] "
    for __, meta in ipairs(ATTACHMENT_META) do
        if meta.key == kind then
            prefix = meta.prefix
            break
        end
    end
    -- 保留前綴後截斷科目名稱（總長度控制於安全 UTF-8 bytes 內）
    local cleaned = ZhUtil.cleanFileName(subject_name or "科目", 75)
    if cleaned == "" then
        cleaned = "科目"
    end
    return prefix .. cleaned
end

function Moex.buildPdfUrl(exam_code, rel_path, pdf_base)
    if not StringUtil.assertValidString(rel_path) then
        return nil
    end
    if rel_path:match("^https://") or rel_path:match("^http://") then
        return rel_path
    end
    local base = StringUtil.assertValidString(pdf_base) and pdf_base or Moex.DEFAULT_PDF_BASE
    local clean_rel = rel_path:gsub("^%?", ""):gsub("^&", "")
    if clean_rel:find("code=", 1, true) then
        return base .. clean_rel
    end
    if StringUtil.assertValidString(exam_code) then
        return base .. "code=" .. tostring(exam_code) .. "&" .. clean_rel
    end
    return base .. clean_rel
end

local function isValidDetailFilename(filename)
    return type(filename) == "string" and filename:match("^[%d]+_[%w]+%.json$") ~= nil
end

function Moex.loadIndex()
    if index_cache then
        return index_cache, nil
    end
    local body, __, __, decoded = IndexStore.loadBest({
        builtin_path = localBaseDir() .. "/index.json",
        cache_path = IndexStore.cachePath("moex/index.json"),
    })
    if not body then
        local remote, err, status = Http.getBody(Moex.RAW_BASE .. "index.json", { timeout = FETCH_TIMEOUT })
        if not remote or (status and status >= 400) then
            return nil, err or "找不到本機考選部歷屆試題總目錄"
        end
        body = remote
        decoded = nil
    end
    if type(decoded) ~= "table" or type(decoded.exams) ~= "table" then
        local ok, parsed = pcall(JSON.decode, IndexStore.stripBom(body))
        if not ok or type(parsed) ~= "table" or type(parsed.exams) ~= "table" then
            return nil, "無法解析考選部總目錄 JSON"
        end
        decoded = parsed
    end
    index_cache = decoded
    return decoded, nil
end

function Moex.updateLocalIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex(
        "moex/index.json",
        Moex.RAW_BASE .. "index.json",
        { timeout = FETCH_TIMEOUT }
    )
    if not ok then
        return false, nil, err
    end
    Moex.clearCache()
    return true, meta, nil
end

local function findExamEntry(idx_data, filename)
    for __, entry in ipairs((idx_data and idx_data.exams) or {}) do
        if entry.f == filename then
            return entry
        end
    end
    return nil
end

local function detailLoadOpts(exam_entry)
    return {
        mem_cache = detail_mem_cache,
        mem_key = exam_entry.f,
        cache_rel = "moex/" .. exam_entry.f,
        builtin_path = localBaseDir() .. "/" .. exam_entry.f,
        url = Moex.RAW_BASE .. exam_entry.f,
        expected_u = exam_entry.u,
        timeout = FETCH_TIMEOUT,
        error_prefix = "無法下載考試明細",
        parse = function(body)
            local ok, decoded = pcall(JSON.decode, IndexStore.stripBom(body))
            if not ok or type(decoded) ~= "table" then
                return nil, "無法解析考選部考試明細 JSON"
            end
            return decoded, nil
        end,
    }
end

local function readMatchingLocalDetail(exam_entry)
    if not (exam_entry and isValidDetailFilename(exam_entry.f)) then
        return nil
    end
    return IndexStore.readVersionedLocal(detailLoadOpts(exam_entry))
end

-- 按需載入並比對 u 值：一致則直接離線讀取，缺失或不一致則連網下載並原子覆蓋本地快取
function Moex.loadExamDetail(exam_entry)
    if type(exam_entry) ~= "table" or not isValidDetailFilename(exam_entry.f) then
        return nil, "無效的考選部明細檔名"
    end
    local detail, err = IndexStore.loadVersionedJson(detailLoadOpts(exam_entry))
    if detail then
        detail_search_cache[exam_entry.f] = { u = exam_entry.u or "", detail = detail }
    end
    return detail, err
end

local function makeSubjectBook(exam_entry, group_name, subj, pdf_base)
    local subj_name = subj.n or "未命名科目"
    local exam_name = exam_entry.n or tostring(exam_entry.c or "")
    local subdir = Moex.examSubdir(exam_entry.y, exam_name)
    local attachments = {}
    local labels = {}

    for __, meta in ipairs(ATTACHMENT_META) do
        local rel = subj[meta.key]
        if StringUtil.assertValidString(rel) then
            local url = Moex.buildPdfUrl(exam_entry.c, rel, pdf_base)
            local att_title = Moex.attachmentFileTitle(meta.key, subj_name)
            local sub_book = Book.new(Moex.ID, {
                id = string.format("moex_%s_%s_%s", tostring(exam_entry.c), meta.key, tostring(rel):gsub("%W", "")),
                title = att_title,
                display_title = meta.prefix .. subj_name,
                authors = "考選部",
                language = "中文",
                file_type = "pdf",
                custom_subdir = subdir,
                download_url = url,
                moex_kind = meta.key,
            }, "moex_pdf")
            table.insert(attachments, {
                key = meta.key,
                label = meta.label,
                action_label = meta.action,
                read_label = meta.read,
                highlight = meta.highlight == true,
                url = url,
                book = sub_book,
            })
            table.insert(labels, meta.highlight and ("【" .. meta.label .. "】") or meta.label)
        end
    end

    local desc_lines = {
        "考試：" .. exam_name,
        "類科：" .. tostring(group_name or "共同科目"),
        "可下載項目：" .. table.concat(labels, " / "),
        "",
        Moex.SOURCE_FOOTER,
        Moex.PDF_TIP,
    }
    local primary_att = attachments[1]
    local book_id = string.format(
        "moex_%s_%s",
        tostring(exam_entry.c),
        tostring((primary_att and subj.q) or subj_name):gsub("%W", "")
    )
    local book = Book.new(Moex.ID, {
        id = book_id,
        title = Moex.attachmentFileTitle("q", subj_name),
        display_title = subj_name,
        authors = "考選部",
        language = "中文",
        file_type = "pdf",
        custom_subdir = subdir,
        download_url = primary_att and primary_att.url or nil,
        moex_attachments = attachments,
        description = table.concat(desc_lines, "\n"),
    }, book_id)
    return book
end

function Moex:needsOnline(url)
    if not url or url == "" then
        return false
    end
    if url:match("^moex:group:") then
        return false
    end
    local filename = url:match("^moex:exam:([^|]+)")
    if filename then
        local idx_data = Moex.loadIndex()
        local entry = findExamEntry(idx_data, filename)
        if entry then
            local mem = detail_mem_cache:get(filename)
            if mem and (not entry.u or mem.u == entry.u) then
                return false
            end
            if readMatchingLocalDetail(entry) then
                return false
            end
        end
        return true
    end
    return true
end

local function findCategoryMeta(g)
    for __, cat in ipairs(Moex.CATEGORIES) do
        if cat.g == g then
            return cat
        end
    end
    return nil
end

local function buildYearFilterChips(g, exams_in_group)
    local year_counts = {}
    local years = {}
    for __, e in ipairs(exams_in_group) do
        local y = tonumber(e.y)
        if y then
            if not year_counts[y] then
                year_counts[y] = 0
                table.insert(years, y)
            end
            year_counts[y] = year_counts[y] + 1
        end
    end
    table.sort(years, function(a, b)
        return a > b
    end)

    local latest = years[1]
    local recent3_count = 0
    for __, e in ipairs(exams_in_group) do
        local y = tonumber(e.y)
        if latest and y and y >= (latest - 2) then
            recent3_count = recent3_count + 1
        end
    end

    local chips = {
        { label = "全部", count = #exams_in_group, url = string.format("moex:group:%d|yr:all", g) },
    }
    if #years > 1 then
        table.insert(chips, {
            label = "近3年",
            count = recent3_count,
            url = string.format("moex:group:%d|yr:recent3", g),
        })
    end
    for i = 1, math.min(#years, 8) do
        local y = years[i]
        table.insert(chips, {
            label = tostring(y) .. "年",
            count = year_counts[y],
            url = string.format("moex:group:%d|yr:%d", g, y),
        })
    end
    return chips, latest
end

function Moex:browse(url)
    -- 第一層：3 大考試類別
    if not url or url == "" then
        local idx_data = Moex.loadIndex()
        local counts = { [1] = 0, [2] = 0, [3] = 0 }
        for __, e in ipairs((idx_data and idx_data.exams) or {}) do
            local g = tonumber(e.g) or 2
            counts[g] = (counts[g] or 0) + 1
        end
        local folders = {}
        for __, cat in ipairs(Moex.CATEGORIES) do
            table.insert(folders, {
                id = "moex_cat_" .. tostring(cat.g),
                title = cat.title,
                summary = string.format("%s（%d 場）", cat.summary, counts[cat.g] or 0),
                url = "moex:group:" .. tostring(cat.g),
                is_folder = true,
            })
        end
        return {
            title = "考選部歷屆試題",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local idx_data, idx_err = Moex.loadIndex()
    if not idx_data then
        return nil, idx_err
    end

    -- 第二層：單一大類下的考試清單＋年度快篩列
    local g_str, yr_filter = url:match("^moex:group:(%d+)|yr:([%w]+)$")
    if not g_str then
        g_str = url:match("^moex:group:(%d+)$")
        yr_filter = "all"
    end
    if g_str then
        local g = tonumber(g_str)
        local cat = findCategoryMeta(g)
        if not cat then
            return nil, "無效的考選部考試類別"
        end
        local all_in_group = {}
        for __, e in ipairs(idx_data.exams or {}) do
            if (tonumber(e.g) or 2) == g then
                table.insert(all_in_group, e)
            end
        end
        local chips, latest_y = buildYearFilterChips(g, all_in_group)
        local folders = {}
        for __, e in ipairs(all_in_group) do
            local y = tonumber(e.y)
            local keep = true
            if yr_filter == "recent3" and latest_y and y then
                keep = (y >= latest_y - 2)
            elseif yr_filter ~= "all" and yr_filter ~= "recent3" then
                keep = (tostring(y) == yr_filter)
            end
            if keep then
                table.insert(folders, {
                    id = "moex_exam_" .. tostring(e.c),
                    title = e.n or tostring(e.c),
                    summary = string.format("民國 %s 年 · 代碼 %s", tostring(e.y or ""), tostring(e.c or "")),
                    url = "moex:exam:" .. tostring(e.f),
                    is_folder = true,
                })
            end
        end
        local filter_suffix = ""
        if yr_filter == "recent3" then
            filter_suffix = "（近3年）"
        elseif yr_filter ~= "all" then
            filter_suffix = string.format("（%s年）", yr_filter)
        end
        return {
            title = "考選部 · " .. cat.title .. filter_suffix,
            folders = folders,
            books = {},
            filter_chips = chips,
            next_url = nil,
        },
            nil
    end

    -- 第三層：單次考試明細（★ 共同科目置頂 + 類科清單 / 科目清單）
    local exam_file, sub = url:match("^moex:exam:([^|]+)|(.+)$")
    if not exam_file then
        exam_file = url:match("^moex:exam:([^|]+)$")
        sub = nil
    end
    if not exam_file then
        return nil, "無效的考選部瀏覽路徑"
    end

    local entry = findExamEntry(idx_data, exam_file)
    if not entry then
        return nil, "找不到對應的考試資料（請嘗試「更新本地索引」）"
    end
    local detail, derr = Moex.loadExamDetail(entry)
    if not detail then
        return nil, derr
    end
    local pdf_base = idx_data.pdf_base or Moex.DEFAULT_PDF_BASE

    if sub == "common" then
        local books = {}
        for __, subj in ipairs(detail.common or {}) do
            table.insert(books, makeSubjectBook(entry, "共同科目", subj, pdf_base))
        end
        return {
            title = "★ 共同科目 · " .. Moex.cleanExamShortName(entry.n, entry.y),
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    local grp_idx_str = sub and sub:match("^grp:(%d+)$")
    if grp_idx_str then
        local grp = (detail.groups or {})[tonumber(grp_idx_str)]
        if not grp then
            return nil, "找不到對應的類科"
        end
        local books = {}
        for __, subj in ipairs(grp.s or {}) do
            table.insert(books, makeSubjectBook(entry, grp.g, subj, pdf_base))
        end
        return {
            title = tostring(grp.g or "類科") .. " · " .. Moex.cleanExamShortName(entry.n, entry.y),
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    local folders = {}
    if type(detail.common) == "table" and #detail.common > 0 then
        table.insert(folders, {
            id = "moex_common_" .. tostring(entry.c),
            title = "★ 共同科目",
            summary = string.format("共 %d 科（置頂去重）", #detail.common),
            url = "moex:exam:" .. tostring(entry.f) .. "|common",
            is_folder = true,
        })
    end
    for i, grp in ipairs(detail.groups or {}) do
        table.insert(folders, {
            id = string.format("moex_grp_%s_%d", tostring(entry.c), i),
            title = grp.g or ("類科 " .. tostring(i)),
            summary = string.format("共 %d 科", #(grp.s or {})),
            url = string.format("moex:exam:%s|grp:%d", tostring(entry.f), i),
            is_folder = true,
        })
    end
    return {
        title = Moex.cleanExamShortName(entry.n, entry.y),
        folders = folders,
        books = {},
        next_url = nil,
    },
        nil
end

-- 跨書源搜尋：比對 index.json 考試名稱（回傳 folders）及已快取明細檔科目（回傳 books）
function Moex:search(query, page)
    if (page or 1) > 1 then
        return {}, nil, nil, {}
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil, {}
    end
    local idx_data = Moex.loadIndex()
    if not idx_data then
        return {}, nil, nil, {}
    end

    local needles = {}
    for __, q in ipairs(ZhUtil.expandQuery(trimmed)) do
        table.insert(needles, q:lower())
    end
    local function matches(text)
        if type(text) ~= "string" or text == "" then
            return false
        end
        local lower = text:lower()
        for __, needle in ipairs(needles) do
            if lower:find(needle, 1, true) then
                return true
            end
        end
        return false
    end

    local folders = {}
    local books = {}
    local seen_books = {}
    local pdf_base = idx_data.pdf_base or Moex.DEFAULT_PDF_BASE

    for __, entry in ipairs(idx_data.exams or {}) do
        if matches(entry.n) or matches(tostring(entry.c or "")) then
            table.insert(folders, {
                id = "moex_exam_" .. tostring(entry.c),
                source_id = Moex.ID,
                title = entry.n or tostring(entry.c),
                summary = string.format("民國 %s 年 · 考選部歷屆試題", tostring(entry.y or "")),
                url = "moex:exam:" .. tostring(entry.f),
                is_folder = true,
            })
        end

        local cached_entry = detail_search_cache[entry.f]
        local entry_u = entry.u or ""
        local cached_detail
        if cached_entry and cached_entry.u == entry_u then
            cached_detail = cached_entry.detail or nil
        else
            cached_detail = readMatchingLocalDetail(entry)
            detail_search_cache[entry.f] = { u = entry_u, detail = cached_detail or false }
        end
        if cached_detail then
            for __, subj in ipairs(cached_detail.common or {}) do
                if matches(subj.n) then
                    local key = tostring(entry.c) .. ":common:" .. tostring(subj.n)
                    if not seen_books[key] and #books < 30 then
                        seen_books[key] = true
                        table.insert(books, makeSubjectBook(entry, "共同科目", subj, pdf_base))
                    end
                end
            end
            for __, grp in ipairs(cached_detail.groups or {}) do
                for __, subj in ipairs(grp.s or {}) do
                    if matches(subj.n) or matches(grp.g) then
                        local key = tostring(entry.c) .. ":" .. tostring(grp.g) .. ":" .. tostring(subj.n)
                        if not seen_books[key] and #books < 30 then
                            seen_books[key] = true
                            table.insert(books, makeSubjectBook(entry, grp.g, subj, pdf_base))
                        end
                    end
                end
            end
        end
    end

    return books, nil, nil, folders
end

function Moex:resolveDownload(book)
    if type(book) == "table" and StringUtil.assertValidString(book.download_url) then
        return book.download_url, nil, {
            file_type = "pdf",
            timeout = 90,
        }
    end
    return nil, "缺少考選部 PDF 下載網址"
end

return Moex
