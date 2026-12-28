-- 法務部全國法規資料庫（現行法規）：輕量分層索引瀏覽 ＋ 低記憶體逐行串流 HTML 解析
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local DataGov = require("kaijuan.api.datagov")
local Http = require("kaijuan.util.http")
local IndexStore = require("kaijuan.util.index_store")
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")
local Cache = require("kaijuan.util.cache")

local MojLaw = Source:extend {
    ID = "moj_law",
    NAME = "全國法規資料庫",
    CAN_BROWSE = true,
    REQUIRES_NETWORK_FOR_SAVE = true,
}

MojLaw.LAW_ALL_BASE = "https://law.moj.gov.tw/LawClass/LawAll.aspx?pcode="
MojLaw.RAW_BASE = "https://raw.githubusercontent.com/aminztw/kaijuan.koplugin/main/data/moj_law/"
MojLaw.LOCAL_DIR_RELPATH = "data/moj_law"
MojLaw.SOURCE_FOOTER = "資料來源：法務部全國法規資料庫（law.moj.gov.tw）"
MojLaw.COPYRIGHT_NOTE = "依《著作權法》第 9 條，憲法、法律、命令或公文不得為著作權之標的。"

local FETCH_TIMEOUT = 30
local DATA_CACHE_TTL = 600
local core_cache = nil
local manifest_cache = nil
local order_cache = Cache.new(DATA_CACHE_TTL, 16)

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

local function decodeEntities(text)
    if type(text) ~= "string" or text == "" then
        return ""
    end
    local s = text
    s = s:gsub("&#12288;", " ")
    s = s:gsub("&#160;", " ")
    s = s:gsub("&nbsp;", " ")
    s = s:gsub("&lt;", "<")
    s = s:gsub("&gt;", ">")
    s = s:gsub("&quot;", '"')
    s = s:gsub("&#39;", "'")
    s = s:gsub("&amp;", "&")
    return s
end

local function cleanInlineText(html_snippet)
    if type(html_snippet) ~= "string" then
        return ""
    end
    local plain = html_snippet:gsub("<[^>]+>", " ")
    plain = decodeEntities(plain)
    plain = plain:gsub("\r", ""):gsub("\n", " "):gsub("%s+", " ")
    return StringUtil.trim(plain)
end

local function localBaseDir()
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
    return (root or ".") .. "/" .. MojLaw.LOCAL_DIR_RELPATH
end

local function readLocalFile(filename)
    local fh = io.open(localBaseDir() .. "/" .. filename, "rb")
    if not fh then
        return nil
    end
    local body = fh:read("*a")
    fh:close()
    return body
end

function MojLaw.clearCache()
    core_cache = nil
    manifest_cache = nil
    order_cache:clear()
end

function MojLaw.buildLawUrl(pcode)
    if not StringUtil.assertValidString(pcode) then
        return nil
    end
    local clean = StringUtil.trim(pcode):upper()
    if not clean:match("^[A-Z0-9]+$") then
        return nil
    end
    return MojLaw.LAW_ALL_BASE .. clean
end

local function normalizeRecord(raw)
    if type(raw) ~= "table" then
        return nil
    end
    local pcode = StringUtil.assertValidString(raw.p) and StringUtil.trim(raw.p):upper() or nil
    local title = StringUtil.assertValidString(raw.t) and StringUtil.trim(raw.t) or nil
    if not pcode or not title then
        return nil
    end
    return {
        pcode = pcode,
        title = title,
        category = StringUtil.assertValidString(raw.c) and raw.c or "其他",
        modified_date = StringUtil.assertValidString(raw.m) and raw.m or "",
    }
end

local function parseRecordList(body)
    local raw = stripBom(body)
    local ok, decoded = pcall(JSON.decode, raw)
    raw = nil
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析法規索引 JSON"
    end
    local out = {}
    for __, item in ipairs(decoded) do
        local rec = normalizeRecord(item)
        if rec then
            table.insert(out, rec)
        end
    end
    decoded = nil
    collectgarbage("step")
    return out, nil
end

function MojLaw.loadCoreLaws()
    if core_cache then
        return core_cache, nil
    end
    local manifest_src = nil
    local __, msrc = IndexStore.loadBest({
        builtin_path = localBaseDir() .. "/manifest.json",
        cache_path = IndexStore.cachePath("moj_law/manifest.json"),
    })
    manifest_src = msrc
    local body = IndexStore.loadBest({
        builtin_path = localBaseDir() .. "/laws_core.json",
        cache_path = IndexStore.cachePath("moj_law/laws_core.json"),
        is_array = true,
        allow_cache_when_array = (manifest_src == "cache"),
    })
    if not body then
        local remote, err, status = Http.getBody(MojLaw.RAW_BASE .. "laws_core.json", { timeout = FETCH_TIMEOUT })
        if not remote or (status and status >= 400) then
            return nil, err or "找不到本機憲法與法律索引檔"
        end
        body = remote
    end
    local list, perr = parseRecordList(body)
    if not list then
        return nil, perr
    end
    core_cache = list
    return list, nil
end

function MojLaw.loadManifest()
    if manifest_cache then
        return manifest_cache, nil
    end
    local body = IndexStore.loadBest({
        builtin_path = localBaseDir() .. "/manifest.json",
        cache_path = IndexStore.cachePath("moj_law/manifest.json"),
    })
    if not body then
        local remote, err, status = Http.getBody(MojLaw.RAW_BASE .. "manifest.json", { timeout = FETCH_TIMEOUT })
        if not remote or (status and status >= 400) then
            return nil, err or "無法載入法規命令總目"
        end
        body = remote
    end
    local ok, decoded = pcall(JSON.decode, stripBom(body))
    if not ok or type(decoded) ~= "table" then
        return nil, "無法解析法規命令總目 JSON"
    end
    manifest_cache = decoded
    return decoded, nil
end

function MojLaw.updateLocalIndex()
    local ok_m, meta_m, err_m = IndexStore.updateRemoteIndex(
        "moj_law/manifest.json",
        MojLaw.RAW_BASE .. "manifest.json"
    )
    if not ok_m then
        return false, nil, err_m
    end
    local ok_c, meta_c, err_c = IndexStore.updateRemoteIndex(
        "moj_law/laws_core.json",
        MojLaw.RAW_BASE .. "laws_core.json",
        { is_array = true }
    )
    if not ok_c then
        return false, nil, err_c
    end
    MojLaw.clearCache()
    return true, {
        count = meta_c.count,
        generated_at = meta_m.generated_at,
        schema_version = meta_m.schema_version,
    },
        nil
end

function MojLaw.loadOrderGroup(filename)
    if not StringUtil.assertValidString(filename) or not filename:match("^orders_[%w_]+%.json$") then
        return nil, "無效的法規命令索引檔名"
    end
    local cached = order_cache:get(filename)
    if cached then
        return cached, nil
    end
    local body = readLocalFile(filename)
    local http_err = nil
    if not body then
        local remote, err, status = Http.getBody(MojLaw.RAW_BASE .. filename, { timeout = FETCH_TIMEOUT })
        if remote and (not status or status < 400) then
            body = remote
        else
            http_err = err or string.format("法規命令索引回應錯誤（HTTP %s）", tostring(status))
        end
    end
    if not body then
        return nil, http_err or "無法載入法規命令分類索引"
    end
    local list, perr = parseRecordList(body)
    if not list then
        return nil, perr
    end
    order_cache:set(filename, list)
    return list, nil
end

local function recordToBook(rec, is_order)
    local mod_str = (rec.modified_date ~= "") and ("修正日期：" .. rec.modified_date) or "現行法規"
    local level_label = is_order and "法規命令" or "憲法與法律"
    local desc = string.format("類別：%s · %s\n法規代碼：%s · %s", level_label, rec.category, rec.pcode, mod_str)
    local id = "moj_" .. rec.pcode
    return Book.new(MojLaw.ID, {
        id = id,
        pcode = rec.pcode,
        title = rec.title,
        display_title = rec.title,
        authors = "法務部全國法規資料庫",
        language = "中文",
        file_type = "html",
        is_local_html = true,
        law_category = rec.category,
        law_level = level_label,
        modified_date = rec.modified_date,
        description = desc,
        url = MojLaw.buildLawUrl(rec.pcode),
    }, id)
end

local function recordsToBooks(records, is_order)
    local books = {}
    for __, rec in ipairs(records or {}) do
        table.insert(books, recordToBook(rec, is_order))
    end
    return books
end

-- 常用核心六法（置頂一鍵直達）
local CORE_SIX_LAWS_PCODES = {
    "A0000001", -- 中華民國憲法
    "A0000002", -- 中華民國憲法增修條文
    "B0000001", -- 民法
    "B0010001", -- 民事訴訟法
    "C0000001", -- 中華民國刑法
    "C0010001", -- 刑事訴訟法
    "A0030055", -- 行政程序法
    "A0030154", -- 行政訴訟法
    "A0030020", -- 訴願法
    "I0020004", -- 國家賠償法
    "J0080001", -- 公司法
    "N0030001", -- 勞動基準法
    "I0050021", -- 個人資料保護法
    "J0070017", -- 著作權法
    "J0170001", -- 消費者保護法
    "K0040012", -- 道路交通管理處罰條例
}

local function matchAnyKeyword(text, keywords)
    for __, kw in ipairs(keywords) do
        if text:find(kw, 1, true) then
            return true
        end
    end
    return false
end

-- 保留於「憲法與公法」之憲政／司法核心組織法（其餘部會／署局組織法抽離至 org_laws）
local CORE_CONST_ORG_TITLES = {
    ["中央行政機關組織基準法"] = true,
    ["總統府組織法"] = true,
    ["行政院組織法"] = true,
    ["立法院組織法"] = true,
    ["司法院組織法"] = true,
    ["考試院組織法"] = true,
    ["監察院組織法"] = true,
    ["法院組織法"] = true,
    ["行政法院組織法"] = true,
    ["懲戒法院組織法"] = true,
    ["智慧財產及商業法院組織法"] = true,
    ["少年及家事法院組織法"] = true,
}

local function isGeneralOrgLaw(rec)
    local t = rec.title or ""
    if CORE_CONST_ORG_TITLES[t] then
        return false
    end
    return t:find("組織法", 1, true)
        or t:find("組織條例", 1, true)
        or t:find("組織通則", 1, true)
        or t:find("設置條例", 1, true)
end

-- 依台灣法律人習慣的六法／法域體系分類（實體＋程序合併；一般機關組織法另行抽離）
local function classifyLegalDomain(rec)
    if isGeneralOrgLaw(rec) then
        return "org_laws"
    end
    local p = rec.pcode or ""
    local t = rec.title or ""
    local c = rec.category or ""
    local prefix = p:sub(1, 1)

    if
        prefix == "B"
        or matchAnyKeyword(t, {
            "民事訴訟",
            "強制執行",
            "非訟事件",
            "家事事件",
            "破產法",
            "消費者債務清理",
            "提存法",
            "公證法",
            "仲裁法",
            "鄉鎮市調解",
            "信託法",
        })
    then
        return "civil"
    end
    if
        prefix == "C"
        or prefix == "I"
        or matchAnyKeyword(t, {
            "刑事訴訟",
            "少年事件",
            "監獄行刑",
            "羈押法",
            "保安處分",
            "犯罪被害",
            "洗錢防制",
            "詐欺犯罪",
            "組織犯罪",
            "毒品危害",
            "槍砲彈藥",
            "貪污治罪",
        })
    then
        return "criminal"
    end
    if
        prefix == "P"
        or matchAnyKeyword(t, {
            "著作權",
            "專利",
            "商標",
            "營業秘密",
            "積體電路",
            "個人資料保護",
            "資通安全",
            "電子簽章",
            "電信",
            "人工智慧",
        })
    then
        return "ip_tech"
    end
    if
        prefix == "G"
        or prefix == "J"
        or matchAnyKeyword(t, {
            "公司法",
            "票據法",
            "海商法",
            "保險法",
            "證券交易",
            "銀行法",
            "期貨交易",
            "公平交易",
            "消費者保護",
            "商業登記",
            "企業併購",
        })
    then
        return "commercial_tax"
    end
    if
        prefix == "N"
        or prefix == "L"
        or matchAnyKeyword(t, {
            "勞動",
            "勞工",
            "工會",
            "就業",
            "職業安全",
            "性別平等工作",
            "健康保險",
            "社會救助",
            "老人福利",
            "身心障礙",
            "兒童及少年福利",
            "長期照顧",
            "國民年金",
        })
    then
        return "labor_social"
    end
    if
        c == "憲法"
        or c == "總統"
        or c == "立法"
        or c == "監察"
        or c == "考試"
        or c == "司法"
        or c == "國民大會"
        or prefix == "A"
        or prefix == "S"
        or prefix == "T"
        or matchAnyKeyword(t, {
            "行政程序",
            "行政訴訟",
            "行政罰",
            "行政執行",
            "訴願",
            "國家賠償",
            "地方制度",
            "中央法規標準",
            "政府採購",
            "公職人員",
            "公民投票",
        })
    then
        return "public"
    end
    return "admin_other"
end

local CORE_SUBCATEGORIES = {
    { id = "six_laws", title = "常用核心六法", summary = "憲法、民刑法、訴訟法、行政法、公司法、勞基法等一鍵直達" },
    { id = "public", title = "憲法與公法（行政法）", summary = "憲法、憲法訴訟、行政程序／訴訟、地方制度與五院組織" },
    { id = "civil", title = "民事法（實體＋程序）", summary = "民法、民事訴訟、強制執行、家事事件、破產、信託" },
    { id = "criminal", title = "刑事法（實體＋程序）", summary = "刑法、刑事訴訟、少年事件、監獄行刑、洗錢防制" },
    { id = "commercial_tax", title = "商事與財稅金融法", summary = "公司、票據、海商、保險、證交、銀行、公平交易與稅法" },
    { id = "ip_tech", title = "智慧財產與科技法", summary = "著作權、專利、商標、營業秘密、個資、資安與電信" },
    { id = "labor_social", title = "勞動與社會法", summary = "勞基法、勞保、就保、職安、工會、健保與社福長照" },
    { id = "admin_other", title = "其他專業行政法", summary = "內政地政、建築營建、交通、教育文化、農業、環境、國防外交" },
    { id = "org_laws", title = "機關組織與設置法", summary = "各部會、署局與法人機構之組織法、組織條例與設置條例" },
    { id = "all", title = "全部憲法與法律", summary = "瀏覽全部現行憲法與法律，可點右上「過濾」秒搜" },
}

local DOMAIN_FILTER_CHIPS = {
    commercial_tax = { "稅", "銀行", "保險", "證券", "金融", "公司", "商業" },
    labor_social = { "勞動", "勞工", "就業", "職業", "健康", "醫療", "衛生", "福利" },
    admin_other = { "地政", "建築", "警察", "教育", "大學", "文化", "交通", "農業", "環境", "國防" },
}

local function computeFilterChips(books, candidates)
    if type(candidates) ~= "table" or #candidates == 0 then
        return nil
    end
    local chips = {}
    for __, label in ipairs(candidates) do
        local count = 0
        for __, b in ipairs(books) do
            local title = b.display_title or b.title or ""
            if title:find(label, 1, true) then
                count = count + 1
            end
        end
        if count > 0 then
            table.insert(chips, { label = label, count = count })
        end
    end
    return (#chips > 0) and chips or nil
end

local function findCoreSubcategory(sub_id)
    for __, sub in ipairs(CORE_SUBCATEGORIES) do
        if sub.id == sub_id then
            return sub
        end
    end
    return nil
end

local function filterCoreBySubcategory(items, sub_id)
    if sub_id == "six_laws" then
        local by_pcode = {}
        for __, rec in ipairs(items) do
            by_pcode[rec.pcode] = rec
        end
        local picked = {}
        for __, pc in ipairs(CORE_SIX_LAWS_PCODES) do
            if by_pcode[pc] then
                table.insert(picked, by_pcode[pc])
            end
        end
        return picked
    end
    if sub_id == "all" then
        return items
    end
    local filtered = {}
    for __, rec in ipairs(items) do
        if classifyLegalDomain(rec) == sub_id then
            table.insert(filtered, rec)
        end
    end
    return filtered
end

function MojLaw:needsOnline(url)
    if not url or url == "" then
        return false
    end
    if url:match("^moj:core") then
        return false
    end
    if url == "moj:orders" then
        return manifest_cache == nil and readLocalFile("manifest.json") == nil
    end
    local fname = url:match("^moj:order:(orders_[%w_]+%.json)$")
    if fname and (order_cache:get(fname) or readLocalFile(fname) ~= nil) then
        return false
    end
    return true
end

function MojLaw:browse(url)
    -- 第 1 層：置頂「憲法與法律」（免連線），其次為「法規命令」（按需載入）
    if not url or url == "" then
        local core_items = MojLaw.loadCoreLaws()
        local core_count = core_items and #core_items or 0
        local folders = {
            {
                id = "moj_core",
                title = string.format("憲法與法律（%d）", core_count),
                summary = "免連線瀏覽現行憲法、民法、刑法、勞動基準法等核心法律",
                url = "moj:core",
                is_folder = true,
            },
            {
                id = "moj_orders",
                title = "法規命令（依主管機關）",
                summary = "依內政部、衛福部、經濟部、勞動部等機關分檔按需載入",
                url = "moj:orders",
                is_folder = true,
            },
        }
        return {
            title = "全國法規資料庫（現行法規）",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    if url == "moj:core" then
        local items, err = MojLaw.loadCoreLaws()
        if not items then
            return nil, err
        end
        local counts = {}
        for __, rec in ipairs(items) do
            local dom = classifyLegalDomain(rec)
            counts[dom] = (counts[dom] or 0) + 1
        end
        local six_count = #filterCoreBySubcategory(items, "six_laws")
        local folders = {}
        for __, sub in ipairs(CORE_SUBCATEGORIES) do
            local cnt = 0
            if sub.id == "six_laws" then
                cnt = six_count
            elseif sub.id == "all" then
                cnt = #items
            else
                cnt = counts[sub.id] or 0
            end
            if cnt > 0 then
                table.insert(folders, {
                    id = "moj_core_" .. sub.id,
                    title = string.format("%s（%d）", sub.title, cnt),
                    summary = sub.summary,
                    url = "moj:core:" .. sub.id,
                    is_folder = true,
                })
            end
        end
        return {
            title = "憲法與法律（六法體系）",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local core_cat = url:match("^moj:core:(.+)$")
    if core_cat then
        local items, err = MojLaw.loadCoreLaws()
        if not items then
            return nil, err
        end
        local sub = findCoreSubcategory(core_cat)
        local filtered = filterCoreBySubcategory(items, core_cat)
        local books = recordsToBooks(filtered, false)
        local label = sub and sub.title or core_cat
        return {
            title = "憲法與法律 · " .. label,
            folders = {},
            books = books,
            next_url = nil,
            filter_chips = computeFilterChips(books, DOMAIN_FILTER_CHIPS[core_cat]),
        },
            nil
    end

    if url == "moj:orders" then
        local manifest, err = MojLaw.loadManifest()
        if not manifest then
            return nil, err
        end
        local folders = {}
        for __, grp in ipairs(manifest.order_groups or {}) do
            table.insert(folders, {
                id = "moj_ord_" .. tostring(grp.id),
                title = string.format("%s（%d）", grp.name or grp.id, tonumber(grp.count) or 0),
                summary = string.format("現行法規命令 · 單檔約 %d KB", math.ceil((tonumber(grp.bytes) or 0) / 1024)),
                url = "moj:order:" .. tostring(grp.file),
                is_folder = true,
            })
        end
        return {
            title = "法規命令（依主管機關）",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local order_file = url:match("^moj:order:(orders_[%w_]+%.json)$")
    if order_file then
        local items, err = MojLaw.loadOrderGroup(order_file)
        if not items then
            return nil, err
        end
        local label = order_file
        if manifest_cache and type(manifest_cache.order_groups) == "table" then
            for __, grp in ipairs(manifest_cache.order_groups) do
                if grp.file == order_file and StringUtil.assertValidString(grp.name) then
                    label = grp.name
                    break
                end
            end
        end
        return {
            title = "法規命令 · " .. label,
            folders = {},
            books = recordsToBooks(items, true),
            next_url = nil,
        },
            nil
    end

    return nil, "無效的全國法規資料庫路徑"
end

-- 在本機憲法與法律索引進行繁簡雙向離線搜尋
function MojLaw:search(query, page)
    if (tonumber(page) or 1) > 1 then
        return {}, nil, nil, {}
    end
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return {}, nil, nil, {}
    end
    local items, err = MojLaw.loadCoreLaws()
    if not items then
        return nil, err
    end
    local needles = {}
    for __, v in ipairs(ZhUtil.expandQuery(trimmed)) do
        table.insert(needles, v:lower())
    end
    local books = {}
    for __, rec in ipairs(items) do
        local hay = (rec.title .. " " .. rec.category .. " " .. rec.pcode):lower()
        local matched = false
        for __, n in ipairs(needles) do
            if hay:find(n, 1, true) then
                matched = true
                break
            end
        end
        if matched then
            table.insert(books, recordToBook(rec, false))
        end
    end
    return books, nil, nil, {}
end

local function isPartHeading(raw_cls, text)
    if raw_cls and raw_cls:find("char%-1") then
        return true
    end
    if text:find("^第%s*[一二三四五六七八九十百千零0-9]+%s*編") then
        return true
    end
    return false
end

local function flushArticle(body_parts, current_no, current_lines)
    if not current_no and #current_lines == 0 then
        return
    end
    if current_no and current_no ~= "" then
        table.insert(body_parts, '<div class="meta"><strong>' .. escapeHtml(current_no) .. "</strong></div>")
    end
    for __, ln in ipairs(current_lines) do
        table.insert(body_parts, "<p>" .. escapeHtml(ln) .. "</p>")
    end
end

-- 低記憶體逐行串流解析 LawAll.aspx HTML（使用 io.lines 避免整檔讀入單一字串導致 OOM）
-- 回傳 body_html, extracted_meta, err
function MojLaw.parseLawHtmlFile(html_path, meta)
    meta = meta or {}
    local fh_test, open_err = io.open(html_path, "rb")
    if not fh_test then
        return nil, nil, "無法讀取法規暫存檔：" .. tostring(open_err)
    end
    fh_test:close()

    local body_parts = {}
    local extracted = {
        modified_date = meta.modified_date or "",
        category = meta.law_category or "",
    }

    local in_content = false
    local content_depth = 0
    local current_no = nil
    local current_lines = {}
    local await_meta_key = nil
    local article_count = 0

    for line in io.lines(html_path) do
        if not in_content then
            -- 擷取上方 metadata 表的修正／公布日期與法規類別
            if await_meta_key then
                local td_val = line:match("<td[^>]*>(.-)</td>")
                if td_val then
                    local cleaned = cleanInlineText(td_val)
                    if cleaned ~= "" then
                        if await_meta_key == "date" and extracted.modified_date == "" then
                            extracted.modified_date = cleaned
                        elseif await_meta_key == "cat" and extracted.category == "" then
                            extracted.category = cleaned
                        end
                    end
                    await_meta_key = nil
                end
            elseif line:find("修正日期：", 1, true) or line:find("公布日期：", 1, true) then
                local inline_td = line:match("<td[^>]*>(.-)</td>")
                if inline_td and extracted.modified_date == "" then
                    extracted.modified_date = cleanInlineText(inline_td)
                else
                    await_meta_key = "date"
                end
            elseif line:find("法規類別：", 1, true) then
                local inline_td = line:match("<td[^>]*>(.-)</td>")
                if inline_td and extracted.category == "" then
                    extracted.category = cleanInlineText(inline_td)
                else
                    await_meta_key = "cat"
                end
            end

            if line:find('class="law%-reg%-content"') or line:find("class='law%-reg%-content'") then
                in_content = true
                content_depth = 1
                local opens = 0
                local closes = 0
                for __ in line:gmatch("<div[%s>]") do
                    opens = opens + 1
                end
                for __ in line:gmatch("</div>") do
                    closes = closes + 1
                end
                content_depth = math.max(1, opens - closes)
            end
        else
            -- 編／章／節／款／目標題
            local h_cls, h_inner = line:match('<div%s+class="h3%s*([^"]*)">(.-)</div>')
            if h_inner then
                flushArticle(body_parts, current_no, current_lines)
                current_no = nil
                current_lines = {}
                local heading_text = cleanInlineText(h_inner)
                if heading_text ~= "" then
                    local tag = isPartHeading(h_cls, heading_text) and "h1" or "h2"
                    table.insert(body_parts, string.format("<%s>%s</%s>", tag, escapeHtml(heading_text), tag))
                end
            end

            -- 條號（col-no）
            local col_no = line:match('<div%s+class="col%-no"[^>]*>(.-)</div>')
            if col_no then
                flushArticle(body_parts, current_no, current_lines)
                current_no = nil
                current_lines = {}
                local no_text = cleanInlineText(col_no)
                if no_text ~= "" then
                    current_no = no_text
                    article_count = article_count + 1
                else
                    current_no = ""
                end
            end

            -- 條文各段落（div class="line-..."）
            for ln_inner in line:gmatch('<div%s+class="line%-[^"]*">(.-)</div>') do
                local ln_text = cleanInlineText(ln_inner)
                if ln_text ~= "" then
                    table.insert(current_lines, ln_text)
                end
            end

            -- 處理前言等直接寫在 law-article 同一行且未包 line- 的文字
            if not line:find('class="line%-') then
                local direct_art = line:match('<div%s+class="law%-article"[^>]*>(.-)</div>')
                if direct_art then
                    local direct_text = cleanInlineText(direct_art)
                    if direct_text ~= "" then
                        table.insert(current_lines, direct_text)
                    end
                end
            end

            -- 追蹤 law-reg-content 的巢狀 div 深度，離開區塊時立即結束
            local opens = 0
            local closes = 0
            for __ in line:gmatch("<div[%s>]") do
                opens = opens + 1
            end
            for __ in line:gmatch("</div>") do
                closes = closes + 1
            end
            content_depth = content_depth + opens - closes
            if content_depth <= 0 then
                flushArticle(body_parts, current_no, current_lines)
                current_no = nil
                current_lines = {}
                break
            end
        end
    end

    if in_content then
        flushArticle(body_parts, current_no, current_lines)
    end

    if #body_parts == 0 then
        return nil, extracted, "無法於法規頁面擷取有效條文內容"
    end

    extracted.article_count = article_count
    return table.concat(body_parts, "\n"), extracted, nil
end

function MojLaw.renderLawHtml(book, body_html, extracted)
    extracted = extracted or {}
    local pcode = StringUtil.assertValidString(book.pcode) and book.pcode:upper() or ""
    local mod_date = StringUtil.assertValidString(extracted.modified_date) and extracted.modified_date
        or (book.modified_date or "")
    local cat = StringUtil.assertValidString(extracted.category) and extracted.category
        or (book.law_category or "現行法規")
    local cover_meta = {}
    if pcode ~= "" then
        table.insert(cover_meta, "法規代碼：" .. pcode)
    end
    if cat ~= "" then
        table.insert(cover_meta, "類別：" .. cat)
    end
    if mod_date ~= "" then
        table.insert(cover_meta, "修正日期：" .. mod_date)
    end
    table.insert(cover_meta, "政府資料開放授權條款 OGDL-TW-1.0")

    local html, err = DataGov.renderArticleHtml({
        title = book.display_title or book.title or "中華民國現行法規",
        authors = "法務部全國法規資料庫",
        article_source_title = "中華民國現行法規",
        cover_brand = "中華民國現行法規",
        cover_meta_lines = cover_meta,
        source_line = MojLaw.SOURCE_FOOTER,
        footer_note = MojLaw.COPYRIGHT_NOTE,
        body_html = body_html,
    })
    return html, err
end

function MojLaw:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local law_url = MojLaw.buildLawUrl(book and book.pcode)
    if not law_url then
        return nil, "缺少有效的法規代碼（pcode）"
    end

    local raw_tmp = dest_path .. ".raw.tmp"
    local downloaded_path, dl_err = Http.download(law_url, raw_tmp, {
        file_type = "html",
        timeout = FETCH_TIMEOUT,
        overwrite = true,
        part_path = raw_tmp .. ".part",
    })
    if not downloaded_path then
        os.remove(raw_tmp)
        os.remove(raw_tmp .. ".part")
        return nil, dl_err or "下載法規頁面失敗"
    end

    local body_html, extracted, parse_err = MojLaw.parseLawHtmlFile(downloaded_path, book)
    os.remove(downloaded_path)
    os.remove(raw_tmp)
    os.remove(raw_tmp .. ".part")
    if not body_html then
        return nil, parse_err or "解析法規條文失敗"
    end

    local html, render_err = MojLaw.renderLawHtml(book, body_html, extracted)
    body_html = nil
    collectgarbage("step")
    if not html then
        return nil, render_err or "轉製法規 HTML 失敗"
    end

    return Http.saveContent(html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = opts.overwrite == true,
    })
end

return MojLaw
