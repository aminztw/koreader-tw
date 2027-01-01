-- 宗教經典書庫：整合佛教（CBETA）、道教（正統道藏精選）、基督教（聖經和合本 66 卷）與伊斯蘭教（古蘭經 114 章＋早期公有領域譯本）
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Cbeta = require("kaijuan.api.cbeta")
local Wikisource = require("kaijuan.api.wikisource")
local HtmlBook = require("kaijuan.util.htmlbook")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")

local Scriptures = Source:extend {
    ID = "scriptures",
    NAME = "宗教經典書庫",
    CAN_BROWSE = true,
    REQUIRES_NETWORK_FOR_SAVE = true,
    SELF_EXPANDS_ZH = true,
}

Scriptures.INDEX_URL = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/scriptures_index.json"
Scriptures.LOCAL_INDEX_RELPATH = "data/scriptures_index.json"
Scriptures.WIKISOURCE_API = "https://zh.wikisource.org/w/api.php"
Scriptures.QURANENC_SURA_BASE = "https://quranenc.com/api/v1/translation/sura/"
Scriptures.ALLOWED_EPUB_PREFIX = "https://quranenc.com/"
Scriptures.USER_AGENT = "KaiJuan-KOReader/1.6.5 (https://github.com/aminztw/kaijuan.koplugin)"
Scriptures.WIKI_SCRIPTURE_NOISE_CSS = table.concat({
    ".ws-header, #headerContainer, #toc, .toc, .mw-editsection, .mw-jump-link,",
    ".noprint, .ws-noexport, .prp-pagequality, .pagenum, #ws-footer,",
    ".licenseContainer, table.header, table.ws-footer { display: none !important; }",
    ".aya-num { font-size: 0.85em; color: #555; margin-right: 0.35em; }",
    ".footnote { font-size: 0.88em; color: #444; margin: 0.2em 0 0.8em 1.5em; }",
}, "\n")

local FETCH_TIMEOUT = 45
local EPUB_TIMEOUT = 90
local SEARCH_PAGE_SIZE = 20
local index_cache = nil

local TRADITIONS = {
    {
        id = "buddhism",
        title = "佛教｜CBETA 中華電子佛典",
        summary = "金剛經、心經、法華經、地藏經等 28 部核心佛典（長經按卷讀）",
    },
    {
        id = "daozang",
        title = "道教｜正統道藏與道教經典",
        summary = "道德經、莊子、清靜經、感應篇、黃庭經、悟真篇、抱朴子等 28 部",
    },
    {
        id = "bible",
        title = "基督教｜聖經和合本（1919 公有領域）",
        summary = "舊約 39 卷・新約 27 卷，正體中文全套 66 卷（含常見精選）",
    },
    {
        id = "quran",
        title = "伊斯蘭教｜古蘭經（完整 114 章）",
        summary = "官方全本 EPUB、百年公有領域古譯本與 114 章按章閱讀",
    },
}

local GROUPS = {
    bible = {
        {
            id = "bible_featured",
            title = "★ 常見經卷精選（7 卷）",
            summary = "創世記、詩篇、箴言、馬太福音、約翰福音、羅馬書、啟示錄",
        },
        { id = "ot_law_history", title = "舊約｜摩西五經與歷史書（17 卷）", summary = "創世記至以斯帖記" },
        { id = "ot_poetry", title = "舊約｜詩歌智慧書（5 卷）", summary = "約伯記、詩篇、箴言、傳道書、雅歌" },
        { id = "ot_prophets", title = "舊約｜先知書（17 卷）", summary = "以賽亞書至瑪拉基書" },
        { id = "nt_gospels", title = "新約｜四福音與使徒行傳（5 卷）", summary = "馬太福音至使徒行傳" },
        { id = "nt_epistles", title = "新約｜書信與啟示錄（22 卷）", summary = "羅馬書至啟示錄" },
    },
    daozang = {
        { id = "dao_liturgy", title = "科儀與勸善經典（10 部）", summary = "清靜經、感應篇、北斗經、玉樞寶經、度人經等" },
        { id = "dao_alchemy", title = "內丹與存思修煉（11 部）", summary = "黃庭內外景經、陰符經、悟真篇、參同契、鍾呂傳道集等" },
        { id = "dao_classics", title = "道家經典與道藏子書（7 部）", summary = "道德經、莊子、抱朴子、淮南子、化書、關尹子、文子" },
    },
    quran = {
        { id = "quran_sura_1_30", title = "第 1–30 章（開端章至羅馬人章）", summary = "按章下載離線閱讀（QuranEnc v1.0.8 原文）" },
        { id = "quran_sura_31_60", title = "第 31–60 章（魯格曼章至受考驗的婦人章）", summary = "按章下載離線閱讀（QuranEnc v1.0.8 原文）" },
        { id = "quran_sura_61_90", title = "第 61–90 章（列陣章至地方章）", summary = "按章下載離線閱讀（QuranEnc v1.0.8 原文）" },
        { id = "quran_sura_91_114", title = "第 91–114 章（太陽章至世人章）", summary = "按章下載離線閱讀（QuranEnc v1.0.8 原文）" },
    },
}

local TRADITION_MAP = {}
local GROUP_MAP = {
    quran_editions = {
        id = "quran_editions",
        title = "全本與早期公有領域譯本（3 部）",
        summary = "QuranEnc 官方全本 EPUB、民國《漢譯古蘭經》、清代《寶命真經直解》",
        tradition = "quran",
    },
}
for __, t in ipairs(TRADITIONS) do
    TRADITION_MAP[t.id] = t
end
for tid, glist in pairs(GROUPS) do
    for __, g in ipairs(glist) do
        GROUP_MAP[g.id] = { id = g.id, title = g.title, summary = g.summary, tradition = tid }
    end
end

local function stripBom(body)
    if type(body) ~= "string" then
        return ""
    end
    return (body:gsub("^\239\187\191", ""))
end

local function escapeHtml(text)
    if text == nil then
        return ""
    end
    return (
        tostring(text)
            :gsub("&", "&amp;")
            :gsub("<", "&lt;")
            :gsub(">", "&gt;")
            :gsub('"', "&quot;")
    )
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
    return (root or ".") .. "/" .. Scriptures.LOCAL_INDEX_RELPATH
end

local function httpOpts(timeout)
    return {
        timeout = timeout or FETCH_TIMEOUT,
        headers = {
            ["User-Agent"] = Scriptures.USER_AGENT,
        },
    }
end

function Scriptures.clearCache()
    index_cache = nil
end

function Scriptures.loadIndex()
    if index_cache then
        return index_cache, nil
    end
    local body, __, __, decoded = IndexStore.loadBest({
        builtin_path = localIndexPath(),
        cache_path = IndexStore.cachePath("scriptures_index.json"),
    })
    if not body then
        local remote, http_err, status = Http.getBody(Scriptures.INDEX_URL, { timeout = 15 })
        if remote and (not status or status < 400) then
            body = remote
            decoded = nil
        else
            return nil, http_err or "找不到本機宗教經典索引檔"
        end
    end

    if type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        local ok, parsed = pcall(JSON.decode, stripBom(body))
        if not ok or type(parsed) ~= "table" or type(parsed.items) ~= "table" then
            return nil, "無法解析宗教經典索引 JSON"
        end
        decoded = parsed
    end

    local items = {}
    for __, item in ipairs(decoded.items) do
        if
            type(item) == "table"
            and StringUtil.assertValidString(item.id)
            and StringUtil.assertValidString(item.title)
            and StringUtil.assertValidString(item.tradition)
            and StringUtil.assertValidString(item.mode)
        then
            table.insert(items, item)
        end
    end
    index_cache = items
    return items, nil
end

function Scriptures.updateLocalIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex("scriptures_index.json", Scriptures.INDEX_URL)
    if not ok then
        return false, nil, err
    end
    Scriptures.clearCache()
    return true, meta, nil
end

local function modeFileType(mode)
    if mode == "ws_epub" or mode == "direct_epub" then
        return "epub"
    end
    return "html"
end

local function makeBookEntry(item)
    local ft = modeFileType(item.mode)
    local is_local = (item.mode == "wiki_html" or item.mode == "quranenc_sura")
    local desc_parts = {}
    if StringUtil.assertValidString(item.summary) then
        table.insert(desc_parts, item.summary)
    end
    if StringUtil.assertValidString(item.authors) then
        table.insert(desc_parts, "版本／譯者：" .. item.authors)
    end
    return Book.new(Scriptures.ID, {
        id = item.id,
        title = item.title,
        display_title = item.title,
        authors = item.authors or "宗教經典書庫",
        language = "中文",
        description = table.concat(desc_parts, "\n"),
        file_type = ft,
        file_size = tonumber(item.file_size),
        is_local_html = is_local,
        formats = { ft },
        tradition = item.tradition,
        scripture_group = item.group,
        scripture_mode = item.mode,
        page_title = item.page_title,
        download_url = item.download_url,
        edition = item.edition,
        version = item.version,
        sura = tonumber(item.sura),
        chapters = tonumber(item.chapters),
        featured = (item.featured == true),
    }, item.id)
end

function Scriptures.buildWikiParseUrl(page_title)
    if not StringUtil.assertValidString(page_title) then
        return nil
    end
    return Scriptures.WIKISOURCE_API
        .. "?action=parse&prop=text|displaytitle&variant=zh-tw&redirects=1&format=json&utf8=1&page="
        .. StringUtil.urlEncode(page_title)
end

function Scriptures.buildQuranSuraUrl(edition, sura)
    local ed = StringUtil.assertValidString(edition) and edition or "chinese_suliman"
    local num = math.floor(tonumber(sura) or 0)
    if num < 1 or num > 114 then
        return nil
    end
    if not ed:match("^[%w_%-]+$") then
        return nil
    end
    return Scriptures.QURANENC_SURA_BASE .. ed .. "/" .. tostring(num)
end

function Scriptures:needsOnline(url)
    return false
end

function Scriptures:browse(url)
    if url and url:match("^cbeta:") then
        return Cbeta:browse(url)
    end

    if url == "scriptures:trad:buddhism" then
        local cbeta_root, cbeta_err = Cbeta:browse("")
        if not cbeta_root then
            return nil, cbeta_err
        end
        return cbeta_root, nil
    end

    local items, err = Scriptures.loadIndex()
    if not items then
        return nil, err
    end

    if not url or url == "" then
        local folders = {}
        for __, t in ipairs(TRADITIONS) do
            table.insert(folders, {
                id = "scriptures_trad_" .. t.id,
                title = t.title,
                summary = t.summary,
                url = "scriptures:trad:" .. t.id,
                is_folder = true,
            })
        end
        return {
            title = "宗教經典書庫",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local trad_id = url:match("^scriptures:trad:([%w_]+)$")
    if trad_id then
        local trad = TRADITION_MAP[trad_id]
        local glist = GROUPS[trad_id]
        if not trad or not glist then
            return nil, "無效的宗教經典分類"
        end
        local folders = {}
        for __, g in ipairs(glist) do
            table.insert(folders, {
                id = "scriptures_group_" .. g.id,
                title = g.title,
                summary = g.summary,
                url = "scriptures:group:" .. g.id,
                is_folder = true,
            })
        end
        local books = {}
        local books_first = false
        if trad_id == "quran" then
            books_first = true
            for __, item in ipairs(items) do
                if item.group == "quran_editions" then
                    table.insert(books, makeBookEntry(item))
                end
            end
        end
        return {
            title = trad.title,
            folders = folders,
            books = books,
            books_first = books_first,
            next_url = nil,
        },
            nil
    end

    local group_id = url:match("^scriptures:group:([%w_]+)$")
    if group_id then
        local group = GROUP_MAP[group_id]
        if not group then
            return nil, "無效的經典子分類"
        end
        local books = {}
        if group_id == "bible_featured" then
            for __, item in ipairs(items) do
                if item.tradition == "bible" and item.featured == true then
                    table.insert(books, makeBookEntry(item))
                end
            end
        else
            for __, item in ipairs(items) do
                if item.group == group_id then
                    table.insert(books, makeBookEntry(item))
                end
            end
        end
        return {
            title = group.title,
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    return nil, "無效的宗教經典書庫路徑"
end

function Scriptures:search(query, page)
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil
    end
    local items, err = Scriptures.loadIndex()
    if not items then
        return nil, err
    end

    local p = math.max(1, math.floor(tonumber(page) or 1))
    local expanded = ZhUtil.expandQuery(trimmed)
    local needle_list = {}
    for __, q in ipairs(expanded) do
        local low = tostring(q or ""):lower()
        if low ~= "" then
            table.insert(needle_list, low)
        end
    end

    local matched = {}
    local cbeta_folders = nil
    local cbeta_books, __, __, found_folders = Cbeta:search(trimmed, 1)
    if type(cbeta_books) == "table" then
        for __, b in ipairs(cbeta_books) do
            table.insert(matched, b)
        end
    end
    if p == 1 and type(found_folders) == "table" and #found_folders > 0 then
        cbeta_folders = found_folders
    end

    for __, item in ipairs(items) do
        local group = GROUP_MAP[item.group]
        local trad = TRADITION_MAP[item.tradition]
        local hay = table.concat({
            item.title or "",
            item.alias or "",
            item.authors or "",
            item.summary or "",
            (group and group.title) or "",
            (trad and trad.title) or "",
        }, " "):lower()
        for __, needle in ipairs(needle_list) do
            if hay:find(needle, 1, true) then
                table.insert(matched, makeBookEntry(item))
                break
            end
        end
    end

    local start_idx = (p - 1) * SEARCH_PAGE_SIZE + 1
    local end_idx = math.min(#matched, start_idx + SEARCH_PAGE_SIZE - 1)
    local page_books = {}
    for i = start_idx, end_idx do
        table.insert(page_books, matched[i])
    end
    local next_page = (end_idx < #matched) and (p + 1) or nil
    return page_books, nil, next_page, cbeta_folders
end

function Scriptures:resolveDownload(book)
    local mode = book and (book.scripture_mode or book.mode) or ""
    if mode == "ws_epub" then
        local dl_url = Wikisource.buildExportUrl(book.page_title, "epub")
        if not dl_url then
            return nil, "缺少有效的維基文庫頁面標題"
        end
        return dl_url, nil, {
            file_type = "epub",
            timeout = EPUB_TIMEOUT,
            headers = {
                ["User-Agent"] = Scriptures.USER_AGENT,
            },
        }
    elseif mode == "direct_epub" then
        local dl_url = book.download_url
        if
            not StringUtil.assertValidString(dl_url)
            or dl_url:sub(1, #Scriptures.ALLOWED_EPUB_PREFIX) ~= Scriptures.ALLOWED_EPUB_PREFIX
        then
            return nil, "不支援的 EPUB 下載來源網址"
        end
        return dl_url, nil, {
            file_type = "epub",
            timeout = EPUB_TIMEOUT,
            headers = {
                ["User-Agent"] = Scriptures.USER_AGENT,
            },
        }
    end
    return nil, "此經典需透過 saveBook 轉製離線閱讀檔"
end

function Scriptures.renderWikiScriptureHtml(book, raw_html, opts)
    opts = opts or {}
    local cleaned = Wikisource.cleanWikiHtml(raw_html)
    if cleaned == "" then
        return nil, "經典內容為空"
    end
    local title = StringUtil.assertValidString(book.title) and book.title or "經典"
    local trad = book.tradition
    local brand = (trad == "bible") and "宗教經典｜聖經和合本（1919）" or "宗教經典｜正統道藏精選"
    local license_note = (trad == "bible")
            and "授權：1919 官話和合本原文公有領域；頁面編校取自中文維基文庫（CC BY-SA 4.0）"
        or "授權：古代原典公有領域；頁面編校取自中文維基文庫（CC BY-SA 4.0）"
    local download_date = opts.download_date or os.date("%Y-%m-%d")
    local source_url = "https://zh.wikisource.org/wiki/" .. StringUtil.urlEncode(book.page_title or title)

    return HtmlBook.renderArticleHtml {
        title = title,
        authors = StringUtil.assertValidString(book.authors) and book.authors or "中文維基文庫",
        article_source_title = "中文維基文庫（zh.wikisource.org）",
        cover_brand = brand,
        cover_meta_lines = {
            "卷目：" .. title,
            "來源：中文維基文庫（zh.wikisource.org）",
            "下載日期：" .. download_date,
            license_note,
        },
        source_line = string.format("卷目：%s · 來源：中文維基文庫（zh.wikisource.org）", title),
        footer_note = string.format("原始網址：%s · 下載日期：%s", source_url, download_date),
        license_line = license_note,
        extra_css = Scriptures.WIKI_SCRIPTURE_NOISE_CSS,
        body_html = cleaned,
    }
end

-- 解析 QuranEnc API JSON（原封不動保留譯文文字，絕不增刪或簡轉繁改作，以符合官方使用條款）
function Scriptures.parseQuranEncSura(body)
    local ok, data = pcall(JSON.decode, stripBom(body))
    if not ok or type(data) ~= "table" or type(data.result) ~= "table" then
        return nil, "無法解析 QuranEnc 經文回應"
    end
    local verses = {}
    for __, row in ipairs(data.result) do
        if type(row) == "table" and row.aya ~= nil and row.translation ~= nil then
            table.insert(verses, {
                sura = tostring(row.sura or ""),
                aya = tostring(row.aya or ""),
                translation = tostring(row.translation),
                footnotes = (row.footnotes ~= nil) and tostring(row.footnotes) or "",
            })
        end
    end
    if #verses == 0 then
        return nil, "QuranEnc 經文內容為空"
    end
    return verses, nil
end

function Scriptures.renderQuranSuraHtml(book, verses, opts)
    opts = opts or {}
    local title = StringUtil.assertValidString(book.title) and book.title or "古蘭經"
    local version = StringUtil.assertValidString(book.version) and book.version or "1.0.8"
    local edition = StringUtil.assertValidString(book.edition) and book.edition or "chinese_suliman"
    local download_date = opts.download_date or os.date("%Y-%m-%d")

    local parts = {}
    for __, v in ipairs(verses or {}) do
        local label = (v.sura ~= "" and v.aya ~= "") and (v.sura .. ":" .. v.aya) or tostring(v.aya)
        table.insert(
            parts,
            string.format(
                '<p><span class="aya-num">[%s]</span>%s</p>',
                escapeHtml(label),
                escapeHtml(v.translation)
            )
        )
        local fn = StringUtil.trim(v.footnotes or "")
        if fn ~= "" then
            table.insert(parts, '<p class="footnote">註：' .. escapeHtml(fn) .. "</p>")
        end
    end
    if #parts == 0 then
        return nil, "古蘭經章節內容為空"
    end

    local source_url = "https://quranenc.com/en/browse/" .. edition .. "/" .. tostring(book.sura or 1)
    local license_note = string.format(
        "來源：QuranEnc.com（版本 v%s，保留官方譯文未作改動；依 QuranEnc 使用條款免費流通，不得增刪或夾帶不當廣告）",
        version
    )

    return HtmlBook.renderArticleHtml {
        title = title,
        authors = StringUtil.assertValidString(book.authors) and book.authors or "QuranEnc.com",
        article_source_title = "QuranEnc.com（v" .. version .. "）",
        cover_brand = "宗教經典｜古蘭經（QuranEnc）",
        cover_meta_lines = {
            "章名：" .. title,
            "譯本：" .. (book.authors or "QuranEnc.com"),
            "來源：QuranEnc.com · 版本 v" .. version,
            "下載日期：" .. download_date,
        },
        source_line = string.format("章名：%s · 來源：QuranEnc.com（v%s）", title, version),
        footer_note = string.format("原始網址：%s · 下載日期：%s", source_url, download_date),
        license_line = license_note,
        extra_css = Scriptures.WIKI_SCRIPTURE_NOISE_CSS,
        body_html = table.concat(parts, "\n"),
    }
end

function Scriptures:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local mode = book and (book.scripture_mode or book.mode) or ""

    if mode == "wiki_html" then
        local api_url = Scriptures.buildWikiParseUrl(book.page_title)
        if not api_url then
            return nil, "缺少有效的維基文庫頁面標題"
        end
        local body, http_err, status = Http.getBody(api_url, httpOpts(FETCH_TIMEOUT))
        if not body or (status and status >= 400) then
            return nil, http_err or string.format("維基文庫回應錯誤（HTTP %s）", tostring(status))
        end
        local raw_html, __, parse_err = Wikisource.parseParseResponse(body, "wikisource")
        if not raw_html then
            return nil, parse_err or "無法解析維基文庫經典內容"
        end
        local html, render_err = Scriptures.renderWikiScriptureHtml(book, raw_html, opts)
        if not html then
            return nil, render_err or "轉製經典 HTML 失敗"
        end
        return Http.saveContent(html, dest_path, {
            file_type = "html",
            part_path = part_path,
            overwrite = opts.overwrite == true,
        })
    elseif mode == "ws_epub" or mode == "direct_epub" then
        local dl_url, resolve_err, dl_opts = self:resolveDownload(book)
        if not dl_url then
            return nil, resolve_err
        end
        dl_opts = dl_opts or {}
        dl_opts.overwrite = opts.overwrite == true
        dl_opts.part_path = part_path
        return Http.download(dl_url, dest_path, dl_opts)
    elseif mode == "quranenc_sura" then
        local api_url = Scriptures.buildQuranSuraUrl(book.edition, book.sura)
        if not api_url then
            return nil, "缺少有效的古蘭經章節編號"
        end
        local body, http_err, status = Http.getBody(api_url, httpOpts(FETCH_TIMEOUT))
        if not body or (status and status >= 400) then
            return nil, http_err or string.format("QuranEnc 回應錯誤（HTTP %s）", tostring(status))
        end
        local verses, parse_err = Scriptures.parseQuranEncSura(body)
        if not verses then
            return nil, parse_err or "解析古蘭經章節失敗"
        end
        local html, render_err = Scriptures.renderQuranSuraHtml(book, verses, opts)
        if not html then
            return nil, render_err or "轉製古蘭經 HTML 失敗"
        end
        return Http.saveContent(html, dest_path, {
            file_type = "html",
            part_path = part_path,
            overwrite = opts.overwrite == true,
        })
    end

    return nil, "未知的經典下載模式：" .. tostring(mode)
end

return Scriptures
