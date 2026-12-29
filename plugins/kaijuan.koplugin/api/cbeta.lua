-- CBETA 中華電子佛典：直連 GitHub DILA-edu/CBETA-txt（免 API Key）＋ 低記憶體逐行串流排版
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local HtmlBook = require("kaijuan.util.htmlbook")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")

local Cbeta = Source:extend {
    ID = "cbeta",
    NAME = "CBETA 中華電子佛典",
    CAN_BROWSE = true,
    REQUIRES_NETWORK_FOR_SAVE = true,
    SELF_EXPANDS_ZH = true,
}

Cbeta.RAW_BASE = "https://raw.githubusercontent.com/DILA-edu/CBETA-txt/master/"
Cbeta.INDEX_URL = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/cbeta_index.json"
Cbeta.LOCAL_INDEX_RELPATH = "data/cbeta_index.json"
Cbeta.SOURCE_FOOTER = "資料來源：CBETA 中華電子佛典協會（非商業免費流通授權）"
Cbeta.COPYRIGHT_NOTE = "原始純文字取自 DILA-edu/CBETA-txt（T-wPunction），僅供非商業免費流通與閱讀。"
Cbeta.MULTI_JUAN_THRESHOLD = 10

local FETCH_TIMEOUT = 45
local index_cache = nil

local CATEGORY_ORDER = {
    { id = "featured", title = "精選常用經典", summary = "金剛經、心經、法華經、楞嚴經、地藏經、阿彌陀經、六祖壇經等" },
    { id = "般若部", title = "般若部", summary = "金剛般若波羅蜜經、心經等般若經典" },
    { id = "法華部", title = "法華部", summary = "妙法蓮華經、無量義經" },
    { id = "淨土部", title = "淨土部", summary = "阿彌陀經、無量壽經、觀無量壽經、藥師經" },
    { id = "禪宗部", title = "禪宗部", summary = "六祖大師法寶壇經、楞伽經" },
    { id = "華嚴／寶積／涅槃部", title = "華嚴／寶積／涅槃部", summary = "華嚴經、圓覺經、涅槃經、大寶積經（大部頭按卷下載）" },
    { id = "唯識／中觀與論部", title = "唯識／中觀與論部", summary = "解深密經、大乘起信論、中論、成唯識論、百法明門論" },
    { id = "經集部", title = "經集部", summary = "維摩詰經、地藏經、父母恩重難報經、盂蘭盆經、報恩經" },
    { id = "阿含部", title = "阿含部", summary = "長阿含經、雜阿含經（大部頭按卷下載）" },
    { id = "密教與其他經典", title = "密教與其他經典", summary = "首楞嚴經等重要經典" },
}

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
    return (root or ".") .. "/" .. Cbeta.LOCAL_INDEX_RELPATH
end

function Cbeta.clearCache()
    index_cache = nil
end

function Cbeta.loadIndex()
    if index_cache then
        return index_cache, nil
    end
    local body, __, __, decoded = IndexStore.loadBest({
        builtin_path = localIndexPath(),
        cache_path = IndexStore.cachePath("cbeta_index.json"),
    })
    if not body then
        local remote, http_err, status = Http.getBody(Cbeta.INDEX_URL, { timeout = 15 })
        if remote and (not status or status < 400) then
            body = remote
            decoded = nil
        else
            return nil, http_err or "找不到本機 CBETA 經目索引檔"
        end
    end

    if type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        local ok, parsed = pcall(JSON.decode, stripBom(body))
        if not ok or type(parsed) ~= "table" or type(parsed.items) ~= "table" then
            return nil, "無法解析 CBETA 經目索引 JSON"
        end
        decoded = parsed
    end
    local items = {}
    for __, item in ipairs(decoded.items) do
        if type(item) == "table" and StringUtil.assertValidString(item.work) and StringUtil.assertValidString(item.title) then
            table.insert(items, {
                work = item.work,
                title = item.title,
                alias = StringUtil.assertValidString(item.alias) and item.alias or "",
                byline = StringUtil.assertValidString(item.byline) and item.byline or "",
                juans = tonumber(item.juans) or 1,
                category = StringUtil.assertValidString(item.category) and item.category or "經集部",
                featured = (item.featured == true),
                path = StringUtil.assertValidString(item.path)
                        and item.path
                    or string.format("T-wPunction/%s/%s_000.txt", item.work, item.work),
            })
        end
    end
    index_cache = items
    return items, nil
end

function Cbeta.updateLocalIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex("cbeta_index.json", Cbeta.INDEX_URL)
    if not ok then
        return false, nil, err
    end
    Cbeta.clearCache()
    return true, meta, nil
end

function Cbeta.buildTxtUrl(work, juan)
    if not StringUtil.assertValidString(work) then
        return nil
    end
    local num = tonumber(juan) or 0
    return string.format("%sT-wPunction/%s/%s_%03d.txt", Cbeta.RAW_BASE, work, work, num)
end

local function makeBookEntry(item, juan)
    local is_single_juan = (juan and juan > 0)
    local display_title = is_single_juan and string.format("%s（卷%d）", item.title, juan) or item.title
    local id = is_single_juan and string.format("cbeta_%s_%03d", item.work, juan) or ("cbeta_" .. item.work)
    local juan_desc = is_single_juan and string.format("第 %d 卷 / 共 %d 卷", juan, item.juans)
        or ((item.juans > 1) and string.format("全經共 %d 卷", item.juans) or "全經 1 卷")
    local desc = string.format(
        "經號：%s · %s\n作譯者：%s\n部類：%s",
        item.work,
        juan_desc,
        (item.byline ~= "") and item.byline or "佚名",
        item.category
    )
    if item.alias ~= "" then
        desc = desc .. "（通稱：" .. item.alias .. "）"
    end
    return Book.new(Cbeta.ID, {
        id = id,
        work = item.work,
        juan = is_single_juan and juan or 0,
        juans = item.juans,
        title = display_title,
        display_title = display_title,
        authors = (item.byline ~= "") and item.byline or "CBETA 中華電子佛典",
        language = "中文",
        file_type = "html",
        is_local_html = true,
        cbeta_category = item.category,
        description = desc,
        url = Cbeta.buildTxtUrl(item.work, is_single_juan and juan or 0),
    }, id)
end

local function findWork(items, work_code)
    for __, it in ipairs(items) do
        if it.work == work_code then
            return it
        end
    end
    return nil
end

function Cbeta:needsOnline(url)
    return false
end

function Cbeta:browse(url)
    local items, err = Cbeta.loadIndex()
    if not items then
        return nil, err
    end

    -- 第 1 層：精選常用經典置頂＋各部類
    if not url or url == "" then
        local counts = { featured = 0 }
        for __, it in ipairs(items) do
            if it.featured then
                counts.featured = counts.featured + 1
            end
            counts[it.category] = (counts[it.category] or 0) + 1
        end
        local folders = {}
        for __, cat in ipairs(CATEGORY_ORDER) do
            local cnt = counts[cat.id] or 0
            if cnt > 0 then
                table.insert(folders, {
                    id = "cbeta_cat_" .. cat.id,
                    title = string.format("%s（%d）", cat.title, cnt),
                    summary = cat.summary,
                    url = "cbeta:cat:" .. cat.id,
                    is_folder = true,
                })
            end
        end
        return {
            title = "CBETA 中華電子佛典",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    -- 大部頭經典分卷選單（> 10 卷）
    local work_code = url:match("^cbeta:work:([A-Za-z0-9]+)$")
    if work_code then
        local item = findWork(items, work_code)
        if not item then
            return nil, "找不到指定的佛典經號：" .. tostring(work_code)
        end
        local books = {}
        for j = 1, item.juans do
            table.insert(books, makeBookEntry(item, j))
        end
        return {
            title = string.format("%s（共 %d 卷）", item.title, item.juans),
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    local cat_id = url:match("^cbeta:cat:(.+)$")
    if cat_id then
        local folders = {}
        local books = {}
        for __, it in ipairs(items) do
            local matched = (cat_id == "featured") and it.featured or (it.category == cat_id)
            if matched then
                if it.juans > Cbeta.MULTI_JUAN_THRESHOLD then
                    table.insert(folders, {
                        id = "cbeta_work_" .. it.work,
                        title = string.format("%s（%d 卷 · 按卷下載）", it.title, it.juans),
                        summary = string.format("%s · %s · %s", it.work, it.byline, it.category),
                        url = "cbeta:work:" .. it.work,
                        is_folder = true,
                    })
                else
                    table.insert(books, makeBookEntry(it, 0))
                end
            end
        end
        local cat_title = cat_id
        for __, cat in ipairs(CATEGORY_ORDER) do
            if cat.id == cat_id then
                cat_title = cat.title
                break
            end
        end
        return {
            title = "CBETA · " .. cat_title,
            folders = folders,
            books = books,
            next_url = nil,
        },
            nil
    end

    return nil, "無效的 CBETA 路徑"
end

-- 本機繁簡雙向搜尋（支援經名、通稱、經號與作譯者）
function Cbeta:search(query, page)
    if (tonumber(page) or 1) > 1 then
        return {}, nil, nil, {}
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil, {}
    end
    local items, err = Cbeta.loadIndex()
    if not items then
        return nil, err
    end
    local needles = {}
    for __, v in ipairs(ZhUtil.expandQuery(trimmed)) do
        table.insert(needles, v:lower())
    end
    local books = {}
    local folders = {}
    for __, it in ipairs(items) do
        local hay = (it.title .. " " .. it.alias .. " " .. it.work .. " " .. it.byline .. " " .. it.category):lower()
        local matched = false
        for __, n in ipairs(needles) do
            if hay:find(n, 1, true) then
                matched = true
                break
            end
        end
        if matched then
            if it.juans > Cbeta.MULTI_JUAN_THRESHOLD then
                table.insert(folders, {
                    id = "cbeta_work_" .. it.work,
                    title = string.format("%s（%d 卷 · 按卷下載）", it.title, it.juans),
                    summary = string.format("%s · %s · %s", it.work, it.byline, it.category),
                    url = "cbeta:work:" .. it.work,
                    is_folder = true,
                })
            else
                table.insert(books, makeBookEntry(it, 0))
            end
        end
    end
    return books, nil, nil, folders
end

-- 清理 CBETA 行首資訊（例如 T08n0235_p0748c16║）與多餘空白
local function cleanCbetaLine(raw_line)
    if type(raw_line) ~= "string" then
        return ""
    end
    local s = raw_line:gsub("^\239\187\191", ""):gsub("\r", "")
    s = s:gsub("^[A-Za-z0-9]+_p%d+[a-z]%d+[║　%s]*", "")
    s = s:gsub("^%s*║%s*", "")
    return StringUtil.trim(s)
end

local function isJuanHeading(line)
    return line:find("^卷第[一二三四五六七八九十百千零0-9]+") ~= nil
        or line:find("^第[一二三四五六七八九十百千零0-9]+卷$") ~= nil
end

local function isPinHeading(line)
    if #line > 72 then
        return false
    end
    return line:find("^第[一二三四五六七八九十百千零0-9]+品") ~= nil
        or line:find("品第[一二三四五六七八九十百千零0-9]+$") ~= nil
        or line:find("普門品$") ~= nil
end

-- 將超長單行純文字（如 DILA-edu/CBETA-txt T-wPunction）於自然句讀處切分為易讀段落
local function splitLongProse(line)
    if #line <= 420 then
        return { line }
    end
    local paragraphs = {}
    local buf = ""
    local pos = 1
    local len = #line
    while pos <= len do
        -- 尋找下一個句號／引號結尾
        local s1, e1 = line:find("。」", pos, true)
        local s2, e2 = line:find("？」", pos, true)
        local s3, e3 = line:find("！」", pos, true)
        local s4, e4 = line:find("。", pos, true)
        local best_e = nil
        for __, e in ipairs({ e1 or 0, e2 or 0, e3 or 0, e4 or 0 }) do
            if e > 0 and (not best_e or e < best_e) then
                best_e = e
            end
        end
        if not best_e then
            buf = buf .. line:sub(pos)
            break
        end
        buf = buf .. line:sub(pos, best_e)
        pos = best_e + 1
        local ends_quote = buf:sub(-6) == "。」" or buf:sub(-6) == "？」" or buf:sub(-6) == "！」"
        if (#buf >= 280) or (ends_quote and #buf >= 160) then
            table.insert(paragraphs, StringUtil.trim(buf))
            buf = ""
        end
    end
    if StringUtil.trim(buf) ~= "" then
        table.insert(paragraphs, StringUtil.trim(buf))
    end
    return paragraphs
end

-- 低記憶體逐行串流解析 CBETA TXT（避免整檔讀入單一字串造成 OOM）
function Cbeta.parseTxtFile(txt_path, meta)
    local fh_test, open_err = io.open(txt_path, "rb")
    if not fh_test then
        return nil, "無法讀取佛典暫存檔：" .. tostring(open_err)
    end
    fh_test:close()

    local body_parts = {}
    local prev_blank = true
    for raw_line in io.lines(txt_path) do
        local line = cleanCbetaLine(raw_line)
        if line == "" then
            prev_blank = true
        else
            if isJuanHeading(line) then
                table.insert(body_parts, "<h1>" .. escapeHtml(line) .. "</h1>")
            elseif isPinHeading(line) then
                table.insert(body_parts, "<h2>" .. escapeHtml(line) .. "</h2>")
            elseif #line > 420 then
                for __, para in ipairs(splitLongProse(line)) do
                    table.insert(body_parts, "<p>" .. escapeHtml(para) .. "</p>")
                end
            else
                local cls = prev_blank and "" or ' class="verse"'
                table.insert(body_parts, "<p" .. cls .. ">" .. escapeHtml(line) .. "</p>")
            end
            prev_blank = false
        end
    end

    if #body_parts == 0 then
        return nil, "佛典內容為空"
    end
    return table.concat(body_parts, "\n"), nil
end

function Cbeta.renderSutraHtml(book, body_html)
    local juan = tonumber(book.juan) or 0
    local juans = tonumber(book.juans) or 1
    local cover_meta = {}
    if StringUtil.assertValidString(book.work) then
        table.insert(cover_meta, "經號：" .. book.work)
    end
    if StringUtil.assertValidString(book.authors) then
        table.insert(cover_meta, "作譯者：" .. book.authors)
    end
    if juan > 0 then
        table.insert(cover_meta, string.format("卷次：第 %d 卷（共 %d 卷）", juan, juans))
    elseif juans > 1 then
        table.insert(cover_meta, string.format("全經共 %d 卷", juans))
    end
    table.insert(cover_meta, "CBETA 非商業免費流通授權")

    return HtmlBook.renderArticleHtml({
        title = book.display_title or book.title or "佛典",
        authors = StringUtil.assertValidString(book.authors) and book.authors or "CBETA 中華電子佛典協會",
        article_source_title = "CBETA 中華電子佛典",
        cover_brand = "CBETA 中華電子佛典",
        cover_meta_lines = cover_meta,
        source_line = Cbeta.SOURCE_FOOTER,
        footer_note = Cbeta.COPYRIGHT_NOTE,
        license_line = "授權：CBETA 中華電子佛典協會非商業免費流通授權",
        body_html = body_html,
    })
end

function Cbeta:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local txt_url = Cbeta.buildTxtUrl(book and book.work, book and book.juan)
    if not txt_url then
        return nil, "缺少有效的 CBETA 經號"
    end

    local raw_tmp = dest_path .. ".raw.tmp"
    local downloaded_path, dl_err = Http.download(txt_url, raw_tmp, {
        file_type = "txt",
        timeout = FETCH_TIMEOUT,
        overwrite = true,
        part_path = raw_tmp .. ".part",
    })
    if not downloaded_path then
        os.remove(raw_tmp)
        os.remove(raw_tmp .. ".part")
        return nil, dl_err or "下載佛典純文字檔失敗"
    end

    local body_html, parse_err = Cbeta.parseTxtFile(downloaded_path, book)
    os.remove(downloaded_path)
    os.remove(raw_tmp)
    os.remove(raw_tmp .. ".part")
    if not body_html then
        return nil, parse_err or "解析佛典內容失敗"
    end

    local html, render_err = Cbeta.renderSutraHtml(book, body_html)
    body_html = nil
    collectgarbage("step")
    if not html then
        return nil, render_err or "轉製佛典 HTML 失敗"
    end

    return Http.saveContent(html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = opts.overwrite == true,
    })
end

return Cbeta
