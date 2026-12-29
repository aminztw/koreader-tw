-- 開放博物館（openmuseum.tw）：主題展示輕量索引、授權白名單過濾與離線潔淨 HTML 轉檔
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local HtmlBook = require("kaijuan.util.htmlbook")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")

local OpenMuseum = Source:extend {
    ID = "openmuseum",
    NAME = "開放博物館",
    CAN_BROWSE = true,
    REQUIRES_NETWORK_FOR_SAVE = true,
    SELF_EXPANDS_ZH = true,
}

OpenMuseum.BASE_URL = "https://openmuseum.tw"
OpenMuseum.EXHIBITION_URL_PREFIX = "https://openmuseum.tw/muse/exhibition/"
OpenMuseum.INDEX_URL = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/openmuseum_index.json"
OpenMuseum.LOCAL_INDEX_RELPATH = "data/openmuseum_index.json"
OpenMuseum.RESTRICTED_NOTICE = "部分展品受授權限制未收錄"

OpenMuseum.CATEGORIES = {
    { id = "all", title = "全部" },
    { id = "history", title = "歷史考古" },
    { id = "art_culture", title = "藝術文化" },
    { id = "nature", title = "自然科學" },
    { id = "photo_life", title = "攝影生活" },
}

local CATEGORY_LABELS = {
    history = "歷史考古",
    art_culture = "藝術文化",
    nature = "自然科學",
    photo_life = "攝影生活",
}

local FETCH_TIMEOUT = 30
local index_cache = nil

local escapeHtml = HtmlBook.escapeHtml
local decodeHtmlEntities = HtmlBook.decodeHtmlEntities
local stripDangerousTags = HtmlBook.stripDangerousTags

local function htmlToPlainText(html)
    if type(html) ~= "string" or html == "" then
        return ""
    end
    local s = stripDangerousTags(html)
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[lL][iI]>", "\n")
    s = s:gsub("</[hH][1-6]>", "\n")
    s = s:gsub("<[^>]+>", " ")
    s = decodeHtmlEntities(s)
    s = s:gsub("[ \t\r]+", " ")
    s = s:gsub("\n%s+", "\n")
    s = s:gsub("%s+\n", "\n")
    s = s:gsub("\n\n+", "\n")
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function textToParagraphsHtml(raw)
    local plain = htmlToPlainText(raw)
    if plain == "" then
        return ""
    end
    local parts = {}
    for line in (plain .. "\n"):gmatch("([^\n]*)\n") do
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" then
            table.insert(parts, "<p>" .. escapeHtml(trimmed) .. "</p>")
        end
    end
    return table.concat(parts, "\n")
end

-- 將互動式時間軸／地圖故事／翻牌或 embed_html 區塊安全降級為純文字 <ul><li>
function OpenMuseum.degradeInteractiveHtml(raw)
    if type(raw) ~= "string" or raw == "" then
        return ""
    end
    local cleaned = stripDangerousTags(raw)
    local plain = htmlToPlainText(cleaned)
    if plain == "" then
        return '<p class="om-note">（原頁面包含互動展示元素，離線閱讀已略過）</p>'
    end
    local items = {}
    for line in (plain .. "\n"):gmatch("([^\n]*)\n") do
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" then
            table.insert(items, "<li>" .. escapeHtml(trimmed) .. "</li>")
        end
    end
    if #items == 0 then
        return '<p class="om-note">（原頁面包含互動展示元素，離線閱讀已略過）</p>'
    end
    return "<ul>\n" .. table.concat(items, "\n") .. "\n</ul>"
end

-- 單件展品授權判定（與 Python fetch_openmuseum.py 白名單一致）
function OpenMuseum.classifyExhibitLicense(raw)
    if type(raw) ~= "string" then
        return nil, false
    end
    local s = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return nil, false
    end
    local sl = s:lower()

    for __, marker in ipairs({
        "著作權利所有",
        "僅能瀏覽",
        "僅限本站",
        "可用於本站",
        "禁止改作",
        "-nd",
        "by-nd",
        "not evaluated",
        "undetermined",
        "all rights reserved",
        "權利不明",
    }) do
        if sl:find(marker, 1, true) then
            return nil, false
        end
    end

    if s:find("公眾領域標章", 1, true) or sl:find("public domain mark", 1, true) or sl:match("%f[%w]pdm%f[%W]") then
        return "PDM", true
    end
    if s:find("公眾領域貢獻", 1, true) or sl:find("cc0", 1, true) or sl:find("zero", 1, true) then
        return "CC0", true
    end
    if s:find("政府資料開放授權", 1, true) or sl:find("ogdl", 1, true) then
        return "OGDL-TW-1.0", true
    end
    if sl:find("創用cc", 1, true) or sl:find("cc by", 1, true) or sl:find("cc-by", 1, true) then
        local has_nc = s:find("非商業性", 1, true) or sl:find("nc", 1, true)
        local has_sa = s:find("相同方式分享", 1, true) or sl:find("sa", 1, true)
        if has_nc and has_sa then
            return "CC BY-NC-SA", true
        elseif has_nc then
            return "CC BY-NC", true
        elseif has_sa then
            return "CC BY-SA", true
        elseif s:find("姓名標示", 1, true) or sl:find("by", 1, true) then
            return "CC BY", true
        end
    end

    return nil, false
end

function OpenMuseum.safeFileTitle(title)
    local cleaned = ZhUtil.cleanFileName(title or "開放博物館展覽", 80)
    return (cleaned ~= "") and cleaned or "開放博物館展覽"
end

function OpenMuseum.exhibitionHash(id_or_hash)
    if type(id_or_hash) ~= "string" then
        return nil
    end
    local h = id_or_hash:match("^om_([0-9a-f]+)$") or id_or_hash:match("^([0-9a-f]+)$")
    if h and #h == 32 then
        return h
    end
    return nil
end

function OpenMuseum.exhibitionUrl(id_or_hash)
    local h = OpenMuseum.exhibitionHash(id_or_hash)
    if not h then
        return nil
    end
    return OpenMuseum.EXHIBITION_URL_PREFIX .. h
end

function OpenMuseum.extractExhibitionJson(page_html)
    if type(page_html) ~= "string" then
        return nil, "展覽頁面內容為空"
    end
    local start_idx = page_html:find("field-name-field-exhibition-josn", 1, true)
    if not start_idx then
        return nil, "找不到展覽結構資料（field-exhibition-josn）"
    end
    local sub = page_html:sub(start_idx)
    local raw_json = sub:match('<div class="field%-item[^"]*">%s*({.-})%s*</div>')
    if not raw_json then
        return nil, "無法擷取展覽 JSON 區塊"
    end
    local decoded_str = decodeHtmlEntities(raw_json)
    local ok, data = pcall(JSON.decode, decoded_str)
    if not ok or type(data) ~= "table" then
        return nil, "無法解析展覽 JSON 資料"
    end
    return data, nil
end

local function orderedBlocks(data)
    local blocks = {}
    for __, v in pairs(data) do
        if type(v) == "table" and type(v.type) == "string" then
            table.insert(blocks, v)
        end
    end
    table.sort(blocks, function(a, b)
        local wa = tonumber(a.weight) or 9999
        local wb = tonumber(b.weight) or 9999
        if wa ~= wb then
            return wa < wb
        end
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    return blocks
end

local function renderExhibitObject(obj)
    if type(obj) ~= "table" then
        return "", false
    end
    local _, allowed = OpenMuseum.classifyExhibitLicense(obj.fileLicence)
    if not allowed then
        return "", true
    end
    local title = htmlToPlainText(obj.title or "")
    local desc = htmlToPlainText(obj.desc or "")
    if title == "" and desc == "" then
        return "", false
    end
    local bits = {}
    if title ~= "" then
        table.insert(bits, "<strong>" .. escapeHtml(title) .. "</strong>")
    end
    if desc ~= "" then
        table.insert(bits, escapeHtml(desc))
    end
    return "<li>" .. table.concat(bits, "：") .. "</li>", false
end

-- 將單檔展覽 JSON 轉成極簡離線潔淨 HTML（複用 DataGov.renderArticleHtml 純 CSS 書封）
function OpenMuseum.buildOfflineHtml(id_or_hash, data_or_html, meta)
    meta = meta or {}
    local data = data_or_html
    if type(data_or_html) == "string" then
        local parsed, perr = OpenMuseum.extractExhibitionJson(data_or_html)
        if not parsed then
            return nil, perr
        end
        data = parsed
    end
    if type(data) ~= "table" then
        return nil, "無效的展覽資料"
    end

    local front = type(data.front) == "table" and data.front or {}
    local thanks = type(data.thanks) == "table" and data.thanks or {}
    local title = htmlToPlainText(front.title or "")
    if title == "" then
        title = meta.title or meta.t or "開放博物館主題展示"
    end
    local agency = meta.authors or meta.a or "開放博物館"
    local license_code = meta.license or meta.l or ""
    local orig_url = OpenMuseum.exhibitionUrl(id_or_hash) or OpenMuseum.BASE_URL

    local body_parts = {}
    local skipped_restricted = 0

    -- 首頁前言
    table.insert(body_parts, '<section id="intro">')
    table.insert(body_parts, "<h1>" .. escapeHtml(title) .. "</h1>")
    local front_desc = textToParagraphsHtml(front.desc or "")
    if front_desc ~= "" then
        table.insert(body_parts, front_desc)
    end
    table.insert(body_parts, "</section>")

    -- 依 weight 排序輸出內容章節
    for __, block in ipairs(orderedBlocks(data)) do
        local btype = block.type
        if btype ~= "front" and btype ~= "thanks" and btype ~= "divider" then
            local btitle = htmlToPlainText(block.title or "")
            local bhtml = {}

            if btype == "embed_html" then
                table.insert(bhtml, OpenMuseum.degradeInteractiveHtml(block.embed_html or ""))
            elseif btype == "timeline" then
                table.insert(bhtml, OpenMuseum.degradeInteractiveHtml(block.desc or ""))
            else
                if block.desc and block.desc ~= "" then
                    local phtml = textToParagraphsHtml(block.desc)
                    if phtml ~= "" then
                        table.insert(bhtml, phtml)
                    end
                end
            end

            local obj_items = {}
            if type(block.primaryObj) == "table" then
                local item_html, restricted = renderExhibitObject(block.primaryObj)
                if restricted then
                    skipped_restricted = skipped_restricted + 1
                elseif item_html ~= "" then
                    table.insert(obj_items, item_html)
                end
            end
            if type(block.multiObjs) == "table" then
                for __, obj in ipairs(block.multiObjs) do
                    local item_html, restricted = renderExhibitObject(obj)
                    if restricted then
                        skipped_restricted = skipped_restricted + 1
                    elseif item_html ~= "" then
                        table.insert(obj_items, item_html)
                    end
                end
            end
            if #obj_items > 0 then
                table.insert(bhtml, "<ul>\n" .. table.concat(obj_items, "\n") .. "\n</ul>")
            end

            if btitle ~= "" or #bhtml > 0 then
                table.insert(body_parts, "<section>")
                if btitle ~= "" then
                    table.insert(body_parts, "<h2>" .. escapeHtml(btitle) .. "</h2>")
                end
                if #bhtml > 0 then
                    table.insert(body_parts, table.concat(bhtml, "\n"))
                end
                table.insert(body_parts, "</section>")
            end
        end
    end

    if skipped_restricted > 0 then
        table.insert(
            body_parts,
            string.format(
                '<p class="om-note">%s（共 %d 件）。</p>',
                escapeHtml(OpenMuseum.RESTRICTED_NOTICE),
                skipped_restricted
            )
        )
    end

    -- 顯名與誌謝頁尾
    local footer_parts = { '<footer id="license">' }
    local thanks_desc = htmlToPlainText(thanks.desc or "")
    if thanks_desc ~= "" and thanks_desc ~= "請輸入誌謝內容" then
        table.insert(footer_parts, "<p><strong>誌謝團隊：</strong>" .. escapeHtml(thanks_desc) .. "</p>")
    end
    table.insert(footer_parts, "<p>策展館所：" .. escapeHtml(agency) .. "</p>")
    table.insert(
        footer_parts,
        '<p>原始展覽網址：<a href="' .. escapeHtml(orig_url) .. '">' .. escapeHtml(orig_url) .. "</a></p>"
    )
    if license_code ~= "" then
        local lic_note = "授權條款：" .. escapeHtml(license_code) .. "（顯名引用：開放博物館 / " .. escapeHtml(agency) .. "）"
        if license_code:find("NC", 1, true) then
            lic_note = lic_note .. "，僅供個人非商業閱讀。"
        end
        table.insert(footer_parts, "<p>" .. lic_note .. "</p>")
    end
    table.insert(footer_parts, "</footer>")

    local cover_meta = {
        "策展館所：" .. agency,
    }
    if license_code ~= "" then
        table.insert(cover_meta, "授權：" .. license_code)
    end
    if StringUtil.assertValidString(meta.updated) then
        table.insert(cover_meta, "更新日期：" .. meta.updated)
    end

    return HtmlBook.renderArticleHtml({
        title = title,
        authors = agency,
        article_source_title = "開放博物館",
        cover_brand = "開放博物館｜" .. agency,
        cover_meta_lines = cover_meta,
        extra_css = ".om-note{color:#555;border-left:2px solid #888;padding-left:0.8em;margin:1em 0;}"
            .. " ul{margin:0.6em 0;padding-left:1.4em;} li{margin:0.35em 0;line-height:1.6;}",
        body_html = table.concat(body_parts, "\n"),
        custom_footer_html = table.concat(footer_parts, "\n"),
    })
end

function OpenMuseum.clearCache()
    index_cache = nil
end

function OpenMuseum.loadIndex()
    if index_cache then
        return index_cache, nil
    end
    local body, __, __, decoded = IndexStore.loadBest({
        builtin_path = IndexStore.resolvePluginPath(OpenMuseum.LOCAL_INDEX_RELPATH),
        cache_path = IndexStore.cachePath("openmuseum_index.json"),
    })
    if not body then
        local remote, err, status = Http.getBody(OpenMuseum.INDEX_URL, { timeout = 15 })
        if remote and (not status or status < 400) then
            body = remote
            decoded = nil
        else
            return nil, err or "找不到本機開放博物館索引檔"
        end
    end
    if type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        local ok, parsed = pcall(JSON.decode, IndexStore.stripBom(body))
        if not ok or type(parsed) ~= "table" or type(parsed.items) ~= "table" then
            return nil, "無法解析開放博物館索引 JSON"
        end
        decoded = parsed
    end
    index_cache = decoded
    return decoded, nil
end

function OpenMuseum.updateLocalIndex()
    local ok, meta, err = IndexStore.updateRemoteIndex(
        "openmuseum_index.json",
        OpenMuseum.INDEX_URL,
        { timeout = FETCH_TIMEOUT }
    )
    if not ok then
        return false, nil, err
    end
    OpenMuseum.clearCache()
    return true, meta, nil
end

local function makeBook(item)
    local title = item.t or "開放博物館展覽"
    local agency = item.a or "開放博物館"
    local lic = item.l or ""
    local cat_label = CATEGORY_LABELS[item.c] or "主題展示"
    local desc_parts = {
        string.format("策展館所：%s · %s", agency, cat_label),
    }
    if lic ~= "" then
        local lline = "授權：" .. lic
        if lic:find("NC", 1, true) then
            lline = lline .. "（僅供個人非商業閱讀）"
        end
        table.insert(desc_parts, lline)
    end
    if StringUtil.assertValidString(item.s) then
        table.insert(desc_parts, item.s)
    end
    return Book.new(OpenMuseum.ID, {
        id = item.id,
        title = title,
        display_title = title,
        file_title = OpenMuseum.safeFileTitle(title),
        authors = agency,
        language = "中文",
        file_type = "html",
        is_local_html = true,
        license = lic,
        updated = item.u or "",
        description = table.concat(desc_parts, "\n"),
        download_url = OpenMuseum.exhibitionUrl(item.id),
    }, item.id)
end

function OpenMuseum:needsOnline(_url)
    return false
end

function OpenMuseum:browse(url)
    local idx_data, err = OpenMuseum.loadIndex()
    if not idx_data then
        return nil, err
    end

    local cat_id = "all"
    if type(url) == "string" then
        cat_id = url:match("^openmuseum:cat:([%w_]+)$") or "all"
    end

    local all_items = idx_data.items or {}
    local cat_counts = { all = #all_items }
    local books = {}
    for __, item in ipairs(all_items) do
        if item.c then
            cat_counts[item.c] = (cat_counts[item.c] or 0) + 1
        end
        if cat_id == "all" or item.c == cat_id then
            table.insert(books, makeBook(item))
        end
    end

    local chips = {}
    for __, cat in ipairs(OpenMuseum.CATEGORIES) do
        table.insert(chips, {
            label = cat.title,
            count = cat_counts[cat.id] or 0,
            url = "openmuseum:cat:" .. cat.id,
            active = (cat.id == cat_id),
        })
    end

    local title = (cat_id == "all") and "開放博物館 · 主題展示"
        or ("開放博物館 · " .. (CATEGORY_LABELS[cat_id] or cat_id))

    return {
        title = title,
        folders = {},
        books = books,
        filter_chips = chips,
        next_url = nil,
    },
        nil
end

function OpenMuseum:search(query, page)
    if (tonumber(page) or 1) > 1 then
        return {}, nil, nil
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil
    end
    local idx_data, err = OpenMuseum.loadIndex()
    if not idx_data then
        return nil, err
    end

    local needles = {}
    for __, variant in ipairs(ZhUtil.expandQuery(trimmed)) do
        table.insert(needles, variant:lower())
    end
    local books = {}
    for __, item in ipairs(idx_data.items or {}) do
        local hay = table.concat({
            item.t or "",
            item.a or "",
            item.s or "",
            item.l or "",
        }, " "):lower()
        local matched = false
        for __, needle in ipairs(needles) do
            if hay:find(needle, 1, true) then
                matched = true
                break
            end
        end
        if matched then
            table.insert(books, makeBook(item))
        end
    end
    return books, nil, nil
end

function OpenMuseum:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local url = book and (book.download_url or OpenMuseum.exhibitionUrl(book.id))
    if not url then
        return nil, "缺少有效的開放博物館展覽網址"
    end
    local page_html, err, status = Http.getBody(url, { timeout = FETCH_TIMEOUT })
    if not page_html or (status and status >= 400) then
        return nil, err or "無法下載開放博物館展覽頁面"
    end
    local offline_html, build_err = OpenMuseum.buildOfflineHtml(book.id, page_html, book)
    if not offline_html then
        return nil, build_err or "轉換離線 HTML 失敗"
    end

    return Http.saveContent(offline_html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = (opts.overwrite == true),
    })
end

return OpenMuseum
