-- 國家文化記憶庫（TCMB）：官方開放資料 API（9 大主題、授權白名單過濾與單篇／分頁合輯離線 HTML）
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local HtmlBook = require("kaijuan.util.htmlbook")
local Cache = require("kaijuan.util.cache")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")

local Tcmb = Source:extend {
    ID = "tcmb",
    NAME = "國家文化記憶庫",
    CAN_BROWSE = true,
    SELF_EXPANDS_ZH = true,
}

Tcmb.API_BASE = "https://tcmbdata.culture.tw/opendata/dataSet/culture"
Tcmb.SITE_URL = "https://tcmb.culture.tw"
Tcmb.PAGE_SIZE = 20

Tcmb.SUBJECTS = {
    {
        id = "ART_AND_HUMANITY",
        title = "藝術與人文",
        summary = "音樂、戲劇、美術、文學、工藝與建築美學記憶",
        keywords = "藝術 人文 音樂 戲劇 美術 文學 工藝 建築",
    },
    {
        id = "CULTURE_AND_RELIGION",
        title = "民俗與宗教",
        summary = "宮廟信仰、歲時祭典、迎神繞境與民間習俗",
        keywords = "民俗 宗教 信仰 祭典 廟宇 習俗 媽祖",
    },
    {
        id = "SPACE_AND_GEOGRAPHY",
        title = "空間、地域與遷徙",
        summary = "聚落變遷、地名沿革、老街古道與城鄉風貌",
        keywords = "空間 地域 遷徙 聚落 地名 老街 古道 地理",
    },
    {
        id = "PEOPLE_AND_GROUP",
        title = "人物團體",
        summary = "地方耆老、文史人物、社團組織與家族記憶",
        keywords = "人物 團體 家族 社團 傳記 耆老",
    },
    {
        id = "SOCIAL_AND_POLITIC",
        title = "社會與政治",
        summary = "地方治理、教育發展、戰地政務與社會變遷史料",
        keywords = "社會 政治 歷史 教育 戰地 公共 檔案",
    },
    {
        id = "ETHNIC_AND_LANGUAGE",
        title = "多元族群",
        summary = "原住民族、客家、閩南、眷村與新住民族群文化",
        keywords = "族群 原住民 客家 眷村 語言 多元 文化",
    },
    {
        id = "INDUSTRY_AND_ECONOMIC",
        title = "產業經濟",
        summary = "農林漁牧、礦業林業、商號工藝與地方產業記憶",
        keywords = "產業 經濟 農業 漁業 礦業 林業 商號 市場",
    },
    {
        id = "BIOGRAPHY_AND_ECOLOGY_AND_ENVIRONMENT",
        title = "生物、生態與環境",
        summary = "自然地景、氣候紀錄、動植物與環境變遷",
        keywords = "生物 生態 環境 自然 植物 動物 氣候",
    },
    {
        id = "OTHER",
        title = "其他文化記憶",
        summary = "影音修復、常民生活器物與跨主題文化資產",
        keywords = "其他 影音 生活 器物 記憶",
    },
}

local SUBJECT_MAP = {}
for __, subj in ipairs(Tcmb.SUBJECTS) do
    SUBJECT_MAP[subj.id] = subj
end

local FETCH_TIMEOUT = 25
local CACHE_TTL_SECONDS = 600
local page_cache = Cache.new(CACHE_TTL_SECONDS, 16)

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

local function htmlToParagraphs(raw)
    if type(raw) ~= "string" or raw == "" then
        return {}
    end
    local s = HtmlBook.stripDangerousTags(raw)
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[lL][iI]>", "\n")
    s = s:gsub("</[hH][1-6]>", "\n")
    s = s:gsub("<[^>]+>", " ")
    s = HtmlBook.decodeHtmlEntities(s)
    s = s:gsub("[ \t\r]+", " ")

    local paragraphs = {}
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        local trimmed = StringUtil.trim(line)
        if trimmed ~= "" then
            table.insert(paragraphs, trimmed)
        end
    end
    return paragraphs
end

local function cleanSingleLine(raw)
    local paras = htmlToParagraphs(raw)
    if #paras == 0 then
        return ""
    end
    return table.concat(paras, " ")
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
    y = s:match("(%d%d%d%d)")
    return s, y
end

-- 授權白名單判定：僅收錄可合法改作離線閱讀之開放授權條目，嚴格排除 ND／僅限瀏覽／權利所有
function Tcmb.classifyLicense(raw)
    if type(raw) ~= "string" then
        return nil, false
    end
    local s = StringUtil.trim(raw)
    if s == "" then
        return nil, false
    end
    local sl = s:lower()

    for __, marker in ipairs({
        "禁止改作",
        "-nd",
        "by-nd",
        " nd",
        "著作權利所有",
        "all rights reserved",
        "僅限",
        "權利不明",
        "undetermined",
        "not evaluated",
    }) do
        if sl:find(marker, 1, true) then
            return nil, false
        end
    end
    if sl == "nd" or sl:match("%f[%w]nd%f[%W]") then
        return nil, false
    end

    if sl:find("ogdl", 1, true) or s:find("政府資料開放", 1, true) then
        return "OGDL-TW-1.0", true
    end
    if sl:find("public domain", 1, true) or s:find("公眾領域標章", 1, true) or sl:match("%f[%w]pdm%f[%W]") then
        return "PDM", true
    end
    if sl:find("cc0", 1, true) or s:find("公眾領域貢獻", 1, true) then
        return "CC0", true
    end
    if sl:find("cc by", 1, true) or sl:find("cc-by", 1, true) or sl:find("創用cc", 1, true) then
        local has_nc = s:find("非商業性", 1, true) or sl:match("%f[%w]nc%f[%W]") ~= nil
        local has_sa = s:find("相同方式分享", 1, true) or sl:match("%f[%w]sa%f[%W]") ~= nil
        if has_nc and has_sa then
            return "CC BY-NC-SA", true
        elseif has_nc then
            return "CC BY-NC", true
        elseif has_sa then
            return "CC BY-SA", true
        end
        return "CC BY", true
    end

    return nil, false
end

function Tcmb.clearCache()
    page_cache:clear()
end

function Tcmb.safeFileTitle(title)
    local cleaned = ZhUtil.cleanFileName(title or "國家文化記憶庫", 80)
    return (cleaned ~= "") and cleaned or "國家文化記憶庫"
end

local function makeLicenseLine(license_code, agency)
    local note = "授權：" .. license_code .. "（顯名引用：文化部國家文化記憶庫 / " .. agency .. "）"
    if license_code:find("NC", 1, true) then
        note = note .. "；僅供個人非商業閱讀"
    end
    return note
end

local function makeSubjectFolder(subj)
    return {
        id = "tcmb_" .. subj.id,
        title = subj.title,
        summary = subj.summary,
        url = "tcmb:subject:" .. subj.id .. ":0",
        source_id = Tcmb.ID,
        search_text = table.concat({
            "國家文化記憶庫",
            "文化記憶庫",
            subj.title,
            subj.summary,
            subj.keywords or "",
        }, " "),
    }
end

function Tcmb.parsePageResponse(body, subject_obj, page)
    subject_obj = subject_obj or Tcmb.SUBJECTS[1]
    page = math.max(0, math.floor(tonumber(page) or 0))

    local ok, data = pcall(JSON.decode, stripBom(body))
    if not ok or type(data) ~= "table" or type(data.rows) ~= "table" then
        return nil, "無法解析國家文化記憶庫 JSON 資料", 0
    end

    local total = tonumber(data.total) or #data.rows
    local books = {}
    local entries = {}

    for i, row in ipairs(data.rows) do
        if type(row) == "table" then
            local license_code, allowed = Tcmb.classifyLicense(row.contentLicense)
            local title = cleanSingleLine(row.title or "")
            local paragraphs = htmlToParagraphs(row.description or "")
            if allowed and title ~= "" and #paragraphs > 0 then
                local agency = cleanSingleLine(row.createDept or "")
                if agency == "" then
                    agency = "國家文化記憶庫"
                end
                local date_str, year = extractDateAndYear(row.lastUpdateDate)
                local raw_ref = StringUtil.assertValidString(row.tcmbUrl) and StringUtil.trim(row.tcmbUrl)
                    or (StringUtil.assertValidString(row.originalUrl) and StringUtil.trim(row.originalUrl) or nil)
                local safe_ref = (raw_ref and StringUtil.isSafeUrl(raw_ref)) and raw_ref or nil

                local meta_lines = {
                    "主題：" .. subject_obj.title,
                    "典藏／提供機關：" .. agency,
                    "授權條款：" .. license_code,
                }
                if date_str then
                    table.insert(meta_lines, "更新日期：" .. date_str)
                end
                if type(row.keywords) == "table" and #row.keywords > 0 then
                    local kws = {}
                    for __, kw in ipairs(row.keywords) do
                        local clean_kw = cleanSingleLine(kw)
                        if clean_kw ~= "" then
                            table.insert(kws, clean_kw)
                        end
                    end
                    if #kws > 0 then
                        table.insert(meta_lines, "關鍵詞：" .. table.concat(kws, "、"))
                    end
                end

                local desc_parts = {
                    string.format("典藏／提供機關：%s · %s", agency, subject_obj.title),
                    "授權：" .. license_code .. (license_code:find("NC", 1, true) and "（僅供個人非商業閱讀）" or ""),
                }
                local preview = paragraphs[1]
                if preview and preview ~= "" then
                    table.insert(desc_parts, preview)
                end

                local book_id = "tcmb_" .. tostring(row.id or i)
                local lic_line = makeLicenseLine(license_code, agency)
                local cover_meta = {
                    "主題：" .. subject_obj.title,
                    "提供機關：" .. agency,
                    "授權：" .. license_code,
                }
                if date_str then
                    table.insert(cover_meta, "更新日期：" .. date_str)
                end

                table.insert(
                    books,
                    Book.new(Tcmb.ID, {
                        id = book_id,
                        title = title,
                        display_title = title,
                        file_title = Tcmb.safeFileTitle(title),
                        authors = agency,
                        year = year,
                        language = "中文",
                        file_type = "html",
                        is_local_html = true,
                        license = license_code,
                        article_source_title = "國家文化記憶庫｜" .. subject_obj.title,
                        cover_brand = "國家文化記憶庫｜" .. subject_obj.title,
                        cover_meta_lines = cover_meta,
                        article_meta = meta_lines,
                        article_paragraphs = paragraphs,
                        article_ref_url = safe_ref,
                        source_line = "來源：文化部國家文化記憶庫（tcmb.culture.tw）",
                        license_line = lic_line,
                        description = table.concat(desc_parts, "\n"),
                    }, book_id)
                )

                local entry_meta = {
                    "提供機關：" .. agency .. " · 授權：" .. license_code,
                }
                if date_str then
                    table.insert(entry_meta, "更新日期：" .. date_str)
                end
                table.insert(entries, {
                    title = title,
                    meta = entry_meta,
                    paragraphs = paragraphs,
                    ref_url = safe_ref,
                })
            end
        end
    end

    if #entries >= 2 then
        local anth_title = string.format("★ %s・第 %d 頁精選合輯（%d 篇）", subject_obj.title, page + 1, #entries)
        local anth_id = string.format("tcmb_anth_%s_p%d", subject_obj.id, page)
        local anthology = Book.new(Tcmb.ID, {
            id = anth_id,
            title = anth_title,
            display_title = anth_title,
            file_title = Tcmb.safeFileTitle(string.format("國家文化記憶庫_%s_第%d頁", subject_obj.title, page + 1)),
            authors = "文化部國家文化記憶庫",
            language = "中文",
            file_type = "html",
            is_local_html = true,
            article_source_title = "國家文化記憶庫｜" .. subject_obj.title,
            cover_brand = "國家文化記憶庫｜主題合輯",
            cover_meta_lines = {
                "主題：" .. subject_obj.title,
                string.format("頁次：第 %d 頁（收錄 %d 篇開放授權條目）", page + 1, #entries),
                "授權：各篇依 OGDL-TW-1.0／CC 開放條款（詳見篇首標示）",
            },
            anthology_entries = entries,
            source_line = "來源：文化部國家文化記憶庫（tcmb.culture.tw）",
            license_line = "授權：本合輯僅收錄開放授權條目（OGDL-TW-1.0／CC BY／CC BY-SA／CC0／PDM／CC BY-NC）；"
                .. "含 NC 條目僅供個人非商業閱讀，各篇原典藏機關與原始網址見內文。",
            description = string.format(
                "一次打包本頁 %d 篇「%s」開放授權條目為含目錄的單本離線 HTML 電子書。",
                #entries,
                subject_obj.title
            ),
        }, anth_id)
        table.insert(books, 1, anthology)
    end

    return books, nil, total
end

function Tcmb:needsOnline(url)
    if not StringUtil.assertValidString(url) or url == "tcmb:root" then
        return false
    end
    return true
end

function Tcmb:browse(url)
    if not StringUtil.assertValidString(url) or url == "tcmb:root" then
        local folders = {}
        for __, subj in ipairs(Tcmb.SUBJECTS) do
            table.insert(folders, makeSubjectFolder(subj))
        end
        return {
            title = "國家文化記憶庫 · 9 大主題",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local subject_id, page_str = url:match("^tcmb:subject:([%u_]+):(%d+)$")
    local subject_obj = subject_id and SUBJECT_MAP[subject_id]
    local page = page_str and tonumber(page_str)
    if not subject_obj or not page or page < 0 then
        return nil, "無效的國家文化記憶庫主題路徑"
    end
    page = math.floor(page)

    local cache_key = subject_id .. ":" .. tostring(page)
    local cached = page_cache:get(cache_key)
    if cached then
        return cached, nil
    end

    local api_url = string.format("%s?subject=%s&page=%d&size=%d", Tcmb.API_BASE, subject_id, page, Tcmb.PAGE_SIZE)
    local body, err, status = Http.getBody(api_url, { timeout = FETCH_TIMEOUT })
    if not body or (status and status >= 400) then
        return nil, err or "無法連線至國家文化記憶庫開放資料 API"
    end

    local books, parse_err, total = Tcmb.parsePageResponse(body, subject_obj, page)
    if not books then
        return nil, parse_err
    end

    local next_url = nil
    if ((page + 1) * Tcmb.PAGE_SIZE) < (total or 0) then
        next_url = string.format("tcmb:subject:%s:%d", subject_id, page + 1)
    end

    local result = {
        title = string.format("國家文化記憶庫 · %s（第 %d 頁）", subject_obj.title, page + 1),
        folders = {},
        books = books,
        next_url = next_url,
    }
    page_cache:set(cache_key, result)
    return result, nil
end

function Tcmb:search(query, page)
    if (tonumber(page) or 1) > 1 then
        return {}, nil, nil
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil
    end

    local needles = {}
    for __, variant in ipairs(ZhUtil.expandQuery(trimmed)) do
        table.insert(needles, variant:lower())
    end

    local folders = {}
    for __, subj in ipairs(Tcmb.SUBJECTS) do
        local hay = table.concat({
            "國家文化記憶庫",
            "文化記憶庫",
            subj.title,
            subj.summary,
            subj.keywords or "",
        }, " "):lower()
        local matched = false
        for __, needle in ipairs(needles) do
            if hay:find(needle, 1, true) then
                matched = true
                break
            end
        end
        if matched then
            table.insert(folders, makeSubjectFolder(subj))
        end
    end

    return {}, nil, nil, folders
end

function Tcmb:resolveDownload(_book)
    return nil, "此文獻需透過 saveBook 轉製離線 HTML 閱讀檔"
end

function Tcmb:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local html, err = HtmlBook.renderArticleHtml(book)
    if not html then
        return nil, err or "轉換國家文化記憶庫離線 HTML 失敗"
    end
    return Http.saveContent(html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = (opts.overwrite == true),
    })
end

return Tcmb
