-- 純 Lua 領域資料與文字格式化工具（零 KOReader 相依，可單獨於 LuaJIT 測試）
local StringUtil = require("kaijuan.util.stringutil")

local Format = {}

Format.RECOMMENDED_QUERIES = {
    "紅樓夢",
    "三國演義",
    "西遊記",
    "論語",
    "唐詩三百首",
    "聊齋誌異",
}

Format.SOURCE_INFO = {
    epubtw = {
        display_name = "寶島書庫",
        short_name = "寶島書庫",
        badge = "台灣精選免費繁中書 · 創用 CC",
        summary = "台灣精選創用 CC 與公領域繁中書",
        download_tip = "提示：書目來自寶島書庫（epub.tw），皆為創用 CC 或公開授權繁體中文電子書。",
    },
    wikisource = {
        display_name = "維基開放書庫",
        short_name = "維基文庫",
        badge = "維基文庫・導遊・教科書・百科",
        summary = "古籍名著、旅遊攻略、開放教材與專題長文",
        download_tip = "提示：維基文庫即時打包電子書（約 10～60 秒）；導遊、教科書與百科會自動轉為離線潔淨 HTML。",
        download_waiting_note = "維基書庫處理中，請稍候",
    },
    gutenberg = {
        display_name = "古騰堡中文書庫",
        short_name = "古騰堡",
        badge = "免費公領域 · 可直接逛書架",
        summary = "國際公領域經典中文書，翻頁即讀",
        download_tip = "提示：來自古騰堡中文書庫公領域館藏，免費合法下載。",
    },
    archive = {
        display_name = "公開數位圖書館",
        short_name = "數位圖書館",
        badge = "免費免借閱 · 海量公開中文書",
        summary = "海量免借閱中文書與古籍掃描本",
        download_tip = "提示：來自公開數位圖書館公開館藏，免借閱、免費下載。",
    },
    datagov = {
        display_name = "臺灣政府書庫",
        short_name = "政府書庫",
        badge = "台灣官方免費公開 · OGDL 授權",
        summary = "古蹟導覽、博物特展、科普故事與政府書刊",
        download_tip = "授權說明：資料來自政府資料開放平臺（data.gov.tw），"
            .. "依「政府資料開放授權條款－第1版」（https://data.gov.tw/license）公開釋出，已於上方標示提供機關。",
    },
    moj_law = {
        display_name = "全國法規資料庫",
        short_name = "法規資料庫",
        badge = "中華民國現行法規 · 著作權法第 9 條",
        summary = "現行憲法、六法與各機關法規命令",
        download_tip = "資料來源：法務部全國法規資料庫（law.moj.gov.tw）。"
            .. "依《著作權法》第 9 條，憲法、法律、命令不得為著作權之標的。",
    },
    moex = {
        display_name = "考選部歷屆試題",
        short_name = "考選部",
        badge = "考畢試題與答案 · 著作權法第 9 條",
        summary = "高普初考、公務人員特考與專技歷屆 PDF",
        download_tip = "資料來源：考選部考畢試題查詢平臺（依《著作權法》第 9 條公有領域自由利用）。"
            .. "建議開啟 KOReader 自動裁邊或頁面重排（Reflow）閱讀。",
    },
    openmuseum = {
        display_name = "開放博物館",
        short_name = "開放博物館",
        badge = "中研院數位文化中心 · 開放授權特展",
        summary = "中研院開放特展：歷史考古、藝術文化與自然科學",
        download_tip = "資料來源：開放博物館（openmuseum.tw）。僅收錄符合開放授權門檻之主題展示，"
            .. "單件受授權限制展品已自動略過；含 NC 條款者僅供個人非商業閱讀。",
    },
    tcmb = {
        display_name = "國家文化記憶庫",
        short_name = "文化記憶庫",
        badge = "文化部開放資料 · 9 大主題",
        summary = "全臺在地文史、民俗信仰與常民生活記憶（支援分頁合輯）",
        download_tip = "資料來源：文化部國家文化記憶庫（tcmb.culture.tw）。僅收錄開放授權條目（OGDL-TW-1.0／CC 授權），"
            .. "每頁提供單篇與合輯離線 HTML，篇內保留提供機關與原始網址；含 NC 條款者僅供個人非商業閱讀。",
    },
    cbeta = {
        display_name = "CBETA 中華電子佛典",
        short_name = "CBETA",
        badge = "佛典經典 · 非商業免費流通",
        summary = "金剛經、心經、法華經等精選佛典（長經按卷讀）",
        download_tip = "資料來源：CBETA 中華電子佛典協會（非商業免費流通授權，取自 DILA-edu/CBETA-txt）。",
    },
    scriptures = {
        display_name = "宗教經典書庫",
        short_name = "宗教經典",
        badge = "佛典・道藏・聖經・古蘭經 · 開放授權",
        summary = "CBETA 佛典、正統道藏、和合本聖經 66 卷與古蘭經 114 章",
        download_tip = "資料來源：佛教取自 CBETA（DILA-edu/CBETA-txt 非商業免費流通）；"
            .. "道藏與 1919 和合本聖經取自中文維基文庫（公有領域／CC BY-SA 4.0）；"
            .. "古蘭經全本 EPUB 與按章取自 QuranEnc.com（v1.0.8 原文未改動），另有百年公有領域古譯本。",
    },
}

local KIND_LABELS = {
    calibre = "Calibre 書庫",
    ["calibre-web"] = "Calibre-Web 書庫",
    opds = "自訂 OPDS 書庫",
}

function Format.utf8Truncate(text, max_chars)
    if type(text) ~= "string" then
        return ""
    end
    local limit = math.max(1, math.floor(tonumber(max_chars) or 10))
    local count = 0
    local i = 1
    local len = #text
    while i <= len do
        local b = text:byte(i)
        local step = 1
        if b >= 240 then
            step = 4
        elseif b >= 224 then
            step = 3
        elseif b >= 192 then
            step = 2
        end
        count = count + 1
        if count > limit then
            return text:sub(1, i - 1) .. "…"
        end
        i = i + step
    end
    return text
end

local function utf8Chars(text)
    local chars = {}
    if type(text) ~= "string" then
        return chars
    end
    local i = 1
    local len = #text
    while i <= len do
        local b = text:byte(i)
        local step = 1
        if b >= 240 then
            step = 4
        elseif b >= 224 then
            step = 3
        elseif b >= 192 then
            step = 2
        end
        table.insert(chars, text:sub(i, i + step - 1))
        i = i + step
    end
    return chars
end

function Format.shortenPath(path, max_chars)
    if type(path) ~= "string" or path == "" then
        return ""
    end
    local limit = math.max(8, math.floor(tonumber(max_chars) or 36))
    local chars = utf8Chars(path)
    if #chars <= limit then
        return path
    end

    local segments = {}
    for seg in path:gmatch("[^/]+") do
        table.insert(segments, seg)
    end
    if #segments >= 2 then
        local tail = segments[#segments]
        for idx = #segments - 1, 1, -1 do
            local candidate = "…/" .. segments[idx] .. "/" .. tail
            if #utf8Chars(candidate) <= limit then
                tail = segments[idx] .. "/" .. tail
            else
                break
            end
        end
        local shortened = "…/" .. tail
        if #utf8Chars(shortened) <= limit then
            return shortened
        end
    end

    local keep = math.max(1, limit - 1)
    local start_idx = #chars - keep + 1
    return "…" .. table.concat(chars, "", start_idx, #chars)
end

function Format.getSourceInfo(source_id, source)
    if Format.SOURCE_INFO[source_id] then
        return Format.SOURCE_INFO[source_id]
    end
    local name = (source and source.NAME) or tostring(source_id or "未知書庫")
    local kind = (source and source.library and source.library.kind) or "opds"
    local kind_label = KIND_LABELS[kind] or KIND_LABELS.opds
    local url = (source and source.library and source.library.url) or ""
    return {
        display_name = name,
        short_name = Format.utf8Truncate(name, 5),
        badge = kind_label .. " · 私人書庫",
        summary = url ~= "" and Format.shortenPath(url, 38) or "使用者新增的自訂 OPDS 書庫。",
        download_tip = "提示：此書來自你的私人書庫（" .. name .. "）。",
    }
end

function Format.paginate(items, page, per_page)
    local list = type(items) == "table" and items or {}
    local size = math.max(1, math.floor(tonumber(per_page) or 4))
    local total_pages = math.max(1, math.ceil(#list / size))
    local cur = math.floor(tonumber(page) or 1)
    if cur < 1 then
        cur = 1
    elseif cur > total_pages then
        cur = total_pages
    end
    local start_idx = (cur - 1) * size + 1
    local end_idx = math.min(#list, start_idx + size - 1)
    local slice = {}
    for i = start_idx, end_idx do
        table.insert(slice, list[i])
    end
    return {
        items = slice,
        page = cur,
        total_pages = total_pages,
    }
end

-- 依實際可用高度、卡片實測高度與間距，計算每頁最多可完整容納幾筆（至少 1 筆）
function Format.computePerPage(body_h, card_h, card_gap)
    local avail = math.max(0, tonumber(body_h) or 0)
    local ch = math.max(1, tonumber(card_h) or 1)
    local gap = math.max(0, tonumber(card_gap) or 0)
    local count = math.floor((avail + gap) / (ch + gap))
    return math.max(1, count)
end

-- 依每張卡片實際高度動態分頁（適合目錄卡與書籍卡混排清單，避免底部大塊留白）
function Format.paginateByHeight(items, page, body_h, card_gap, get_height)
    local list = type(items) == "table" and items or {}
    if #list == 0 then
        return {
            items = {},
            page = 1,
            total_pages = 1,
        }
    end
    local avail = math.max(0, tonumber(body_h) or 0)
    local gap = math.max(0, tonumber(card_gap) or 0)
    local pages = {}
    local start_idx = 1
    local used = 0
    for idx, item in ipairs(list) do
        local raw_h = (type(get_height) == "function") and get_height(item, idx) or get_height
        local h = math.max(1, tonumber(raw_h) or 1)
        if idx == start_idx then
            used = h
        elseif used + gap + h <= avail then
            used = used + gap + h
        else
            table.insert(pages, { start_idx, idx - 1 })
            start_idx = idx
            used = h
        end
    end
    table.insert(pages, { start_idx, #list })

    local total_pages = #pages
    local cur = math.floor(tonumber(page) or 1)
    if cur < 1 then
        cur = 1
    elseif cur > total_pages then
        cur = total_pages
    end
    local range = pages[cur]
    local slice = {}
    for i = range[1], range[2] do
        table.insert(slice, list[i])
    end
    return {
        items = slice,
        page = cur,
        total_pages = total_pages,
    }
end

function Format.formatBookSubtitle(book, source_info)
    local raw_authors = (book and StringUtil.assertValidString(book.authors)) and StringUtil.trim(book.authors) or nil
    local authors = (raw_authors and raw_authors ~= "未知作者") and raw_authors or nil
    local sname = source_info and source_info.short_name or (book and book.source) or nil
    local joined = StringUtil.joinDetails(authors, sname)
    if joined == "" then
        return raw_authors or ""
    end
    return joined
end

function Format.formatBookMeta(book)
    if not book then
        return ""
    end
    local fmt = StringUtil.assertValidString(book.file_type) and book.file_type:upper() or nil
    if book.is_indirect then
        return (fmt or "EPUB") .. " · 外部頁面取得"
    end
    local size = StringUtil.assertValidString(book.file_size) and book.file_size or nil
    local year = StringUtil.assertValidString(book.year) and book.year or nil
    if fmt and not size and not year then
        return fmt .. " · 免費下載"
    end
    return StringUtil.joinDetails(fmt, size, year)
end

-- 將常見網路與 HTTP 錯誤轉成新手容易理解的繁體中文說明
function Format.friendlyError(err)
    local msg = tostring(err or "")
    if msg == "" then
        return "發生未知錯誤，請稍後再試。"
    end
    local lower = msg:lower()
    if lower:find("429", 1, true) then
        return "書庫目前連線較忙（請求過於頻繁），請稍候幾秒再試。"
    elseif
        lower:find("500", 1, true)
        or lower:find("502", 1, true)
        or lower:find("503", 1, true)
        or lower:find("504", 1, true)
    then
        return "書庫伺服器暫時忙碌或維護中，請稍後再試。"
    elseif lower:find("401", 1, true) or lower:find("403", 1, true) then
        return "書庫需要登入或驗證失敗，請檢查帳號與密碼。"
    elseif lower:find("404", 1, true) then
        return "找不到此書籍或目錄（HTTP 404），可能已被移除或改名。"
            .. "建議點首頁右上角選單「更新本地索引」或檢查外掛更新。"
    elseif
        lower:find("permission denied", 1, true)
        or lower:find("eacces", 1, true)
        or lower:find("read-only file system", 1, true)
    then
        return "沒有寫入資料夾的權限（Permission denied）。"
            .. "Android 裝置請至系統設定開啟 KOReader「所有檔案存取權限」，或更換下載資料夾。"
    elseif
        lower:find("certificate", 1, true)
        or lower:find("ssl", 1, true)
        or lower:find("handshake", 1, true)
    then
        return "安全連線（SSL/TLS）驗證失敗，請確認閱讀器日期與時間是否正確。"
    elseif
        msg:find("無法連線", 1, true)
        or lower:find("timeout", 1, true)
        or lower:find("timed out", 1, true)
        or lower:find("wantread", 1, true)
        or lower:find("wantwrite", 1, true)
        or lower:find("sink timeout", 1, true)
        or lower:find("closed", 1, true)
        or lower:find("host not found", 1, true)
        or lower:find("no route to host", 1, true)
        or lower:find("connection refused", 1, true)
        or lower:find("could not resolve", 1, true)
        or lower:find("network", 1, true)
    then
        return "無法連上網路或連線逾時，請確認已開啟 Wi-Fi 後再試。"
    end
    return msg
end

return Format
