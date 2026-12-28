-- 維基文庫（Chinese Wikisource）：透過 MediaWiki API 搜尋，透過 WS-Export 匯出乾淨 EPUB 3 / TXT
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local StringUtil = require("kaijuan.util.stringutil")
local Settings = require("kaijuan.settings.settings")
local Cache = require("kaijuan.util.cache")

local Wikisource = Source:extend {
    ID = "wikisource",
    NAME = "維基文庫",
    CAN_BROWSE = true,
}

local API_BASE = "https://zh.wikisource.org/w/api.php"
local WS_EXPORT_BASE = "https://ws-export.wmcloud.org/"
local RESULTS_PER_PAGE = 20
local CATEGORY_LIMIT = 30
local EXPORT_TIMEOUT = 90
local CATEGORY_CACHE_TTL = 300

local category_cache = Cache.new(CATEGORY_CACHE_TTL, 32)

function Wikisource.clearCache()
    category_cache:clear()
end

function Wikisource:needsOnline(url)
    if not url or url == "" then
        return false
    end
    local key = url:match("^wikisource:([%w_]+)$")
    if key and Wikisource.CURATED_LISTS and Wikisource.CURATED_LISTS[key] then
        return false
    end
    return true
end

Wikisource.BROWSE_CATEGORIES = {
    {
        key = "classics",
        title = "必讀古典名著",
        summary = "20 部精選中文古典名著，免等待直接挑選下載",
    },
    {
        key = "cat:Category:章回小說",
        title = "古典小說",
        summary = "明清古典章回演義與通俗小說",
    },
    {
        key = "cat:Category:詩集",
        title = "古典詩集",
        summary = "歷代詩人詩集與經典詩選",
    },
    {
        key = "cat:Category:詞集",
        title = "宋詞與詞集",
        summary = "歷代詞集與經典詞選",
    },
    {
        key = "cat:Category:正史",
        title = "古代歷史",
        summary = "歷代官修與重要史書典籍",
    },
    {
        key = "cat:Category:子部",
        title = "諸子百家",
        summary = "諸子思想、兵法、筆記與雜著",
    },
    {
        key = "confucian_daoist",
        title = "儒道經典",
        summary = "論語、孟子、大學、中庸、道德經、莊子、周易等經典",
    },
    {
        key = "tcm_classics",
        title = "中醫典籍",
        summary = "黃帝內經（素問、靈樞）、傷寒論、金匱要略、本草綱目等",
    },
    {
        key = "taiwan_gazetteers",
        title = "臺灣方志",
        summary = "臺灣通史、臺灣府志、淡水廳志、彰化縣志等歷史方志",
    },
    {
        key = "military_strategy",
        title = "兵法謀略",
        summary = "孫子兵法、三十六計、鬼谷子、六韜、三略、吳子等",
    },
    {
        key = "notes_essays",
        title = "筆記隨筆",
        summary = "世說新語、夢溪筆談、浮生六記、菜根譚、幽夢影等",
    },
    {
        key = "science_travel",
        title = "科技與遊記",
        summary = "天工開物、齊民要術、徐霞客遊記、水經注、茶經等",
    },
    {
        key = "classical_opera",
        title = "古典戲曲",
        summary = "西廂記、牡丹亭、桃花扇、長生殿、竇娥冤、琵琶記",
    },
    {
        key = "vernacular_lit",
        title = "公版白話文學",
        summary = "賴和、呂赫若、魯迅、徐志摩、郁達夫、朱自清等公版名篇",
    },
}

Wikisource.CLASSICS = {
    { title = "紅樓夢", authors = "曹雪芹", description = "中國四大古典名著之一，描寫賈、史、王、薛四大家族興衰。" },
    { title = "三國演義", authors = "羅貫中", description = "中國四大古典名著之一，演繹東漢末年至西晉初年的歷史風雲。" },
    { title = "西遊記", authors = "吳承恩", description = "中國四大古典名著之一，記述玄奘師徒四人西天取經的故事。" },
    { title = "水滸傳", authors = "施耐庵", description = "中國四大古典名著之一，描寫梁山泊一百零八將的傳奇事蹟。" },
    { title = "聊齋誌異", authors = "蒲松齡", description = "清代文言短篇小說巔峰之作，多記狐仙鬼怪與人間世態。" },
    { title = "儒林外史", authors = "吳敬梓", description = "清代長篇諷刺小說，刻畫科舉制度下的讀書人群像。" },
    { title = "封神演義", authors = "許仲琳", description = "明代神魔長篇小說，記述武王伐紂與諸神演義。" },
    { title = "老殘遊記", authors = "劉鶚", description = "晚清四大譴責小說之一，記錄遊醫老殘的見聞與感懷。" },
    { title = "浮生六記", authors = "沈復", description = "清代自傳體散文名著，記述作者與芸娘的日常情趣。" },
    { title = "鏡花緣", authors = "李汝珍", description = "清代神話長篇小說，充滿海外奇聞與豐富學識趣味。" },
    { title = "道德經", authors = "老子", description = "道家哲學經典，闡述道與德的宇宙觀與處世智慧。" },
    { title = "論語", authors = "孔子及弟子", description = "儒家核心經典，記錄孔子與弟子的言行問答。" },
    { title = "孟子", authors = "孟子", description = "儒家四書之一，提出性善論與仁政民本思想。" },
    { title = "莊子", authors = "莊周", description = "道家重要典籍，以汪洋恣肆的寓言展現逍遙精神。" },
    { title = "孫子兵法", authors = "孫武", description = "中國現存最早且影響深遠的古代兵學經典。" },
    { title = "史記", authors = "司馬遷", description = "中國第一部紀傳體通史，被譽為史家之絕唱。" },
    { title = "資治通鑑", authors = "司馬光", description = "中國著名編年體通史，涵蓋戰國至五代逾千年歷史。" },
    { title = "世說新語", authors = "劉義慶", description = "南朝志人小說集，記錄魏晉名士的言行風采。" },
    { title = "唐詩三百首", authors = "蘅塘退士 編", description = "最廣為流傳的唐詩選本，適合入門與反覆吟詠。" },
    { title = "古文觀止", authors = "吳楚材、吳調侯 編", description = "清代古文精選讀本，囊括先秦至明代名篇。" },
}

Wikisource.CONFUCIAN_DAOIST = {
    { title = "論語", authors = "孔子及弟子", description = "儒家四書之一，記錄孔子與弟子的言行問答。" },
    { title = "孟子", authors = "孟子", description = "儒家四書之一，闡揚仁政與性善學說。" },
    { title = "大學", authors = "曾子 傳", description = "儒家四書之一，論述格物致知、修身齊家治國平天下之道。" },
    { title = "中庸", authors = "子思 述", description = "儒家四書之一，闡發不偏不倚、至誠盡性之理。" },
    { title = "道德經", authors = "老子", description = "道家哲學核心經典，論述道法自然與無為而治。" },
    { title = "莊子", authors = "莊周", description = "道家重要典籍，以寓言展現逍遙遊與齊物思想。" },
    { title = "周易", authors = "周文王 等", description = "群經之首（易經），以陰陽八卦闡釋萬物變化之理。" },
    { title = "列子", authors = "列禦寇", description = "道家典籍，保存豐富先秦寓言與哲思。" },
}

Wikisource.TCM_CLASSICS = {
    {
        title = "黃帝內經素問",
        display_title = "黃帝內經（素問）",
        authors = "託名黃帝、岐伯",
        description = "中醫理論奠基經典，論述陰陽五行、藏象經絡與養生之道。",
    },
    {
        title = "黃帝內經靈樞",
        display_title = "黃帝內經（靈樞）",
        authors = "託名黃帝、岐伯",
        description = "中醫經典《黃帝內經》另一部，詳述經絡俞穴與針灸學說。",
    },
    { title = "傷寒論", authors = "張仲景", description = "東漢中醫臨床經典，確立六經辨證與經方體系。" },
    { title = "金匱要略", authors = "張仲景", description = "中國現存最早論述內科雜病診治之中醫典籍。" },
    { title = "神農本草經", authors = "託名神農", description = "中國現存最早本草學專著，載錄三百六十五種藥物。" },
    { title = "本草綱目", authors = "李時珍", description = "明代本草學巨著，系統分類記述歷代藥物與方劑。" },
    { title = "難經", authors = "扁鵲", description = "闡發《黃帝內經》疑難之八十一問答，重視脈診與經絡。" },
}

Wikisource.TAIWAN_GAZETTEERS = {
    { title = "臺灣通史", authors = "連橫", description = "記述隋代至清代甲午割臺前之臺灣歷史通史。" },
    { title = "臺灣府志", authors = "蔣毓英 等纂", description = "清領時期首部臺灣官修府志，記錄建置、風土與物產。" },
    { title = "淡水廳志", authors = "陳培桂 纂", description = "詳載清代北臺灣淡水廳之疆域、街莊、風俗與文獻。" },
    { title = "彰化縣志", authors = "周璽 等纂", description = "記述清代中部彰化縣沿革、水利、教育與人物事蹟。" },
    { title = "澎湖廳志", authors = "林豪 纂", description = "記錄清代澎湖群島海防、聚落與漁業民生史料。" },
    { title = "噶瑪蘭廳志", authors = "陳淑均 纂", description = "詳記清代宜蘭（噶瑪蘭）開墾、地理與族群史料。" },
}

Wikisource.MILITARY_STRATEGY = {
    { title = "孫子兵法", authors = "孫武", description = "中國現存最早之古代兵學經典，論述謀攻、形勢與用間之道。" },
    { title = "三十六計", authors = "佚名", description = "彙整歷代戰例而成之兵法謀略集，共六套三十六計。" },
    { title = "鬼谷子", authors = "鬼谷子", description = "戰國縱橫家代表典籍，闡述揣摩、遊說與權變之術。" },
    { title = "六韜", authors = "託名呂尚", description = "先秦兵書，分文、武、龍、虎、豹、犬六韜。" },
    { title = "三略", authors = "託名黃石公", description = "武經七書之一，融合道家柔弱勝剛強與治軍謀略。" },
    { title = "吳子", authors = "吳起", description = "戰國兵家名著，重視政治修明、治軍紀律與將帥修養。" },
    { title = "百戰奇略", authors = "劉基 等", description = "明代兵學總集，分類論述百種作戰原則與歷史戰例。" },
}

Wikisource.NOTES_ESSAYS = {
    { title = "世說新語", authors = "劉義慶", description = "南朝志人小說集，生動記錄魏晉名士的言行風采。" },
    { title = "夢溪筆談", authors = "沈括", description = "北宋科學與人文筆記巨著，涵蓋天文、物理、醫藥與典章。" },
    { title = "浮生六記", authors = "沈復", description = "清代自傳體散文名著，記述作者與芸娘的日常情趣。" },
    { title = "菜根譚", authors = "洪應明", description = "明代格言隨筆集，融匯儒釋道修身處世智慧。" },
    { title = "幽夢影", authors = "張潮", description = "清代小品文集，以詩意警句談論生活美學與性情。" },
    { title = "圍爐夜話", authors = "王永彬", description = "清代修身勸善隨筆集，與《菜根譚》並稱。" },
    { title = "陶庵夢憶", authors = "張岱", description = "明末清初散文名著，追憶晚明江南風物與人生繁華。" },
    { title = "閱微草堂筆記", authors = "紀昀", description = "清代文言志怪筆記集，議論精闢、文風簡練。" },
}

Wikisource.SCIENCE_TRAVEL = {
    { title = "天工開物", authors = "宋應星", description = "明代農業與手工業百科全書，記錄古代工藝技術。" },
    { title = "齊民要術", authors = "賈思勰", description = "北魏農學巨著，現存最早完整系統的古代農書。" },
    { title = "徐霞客遊記", authors = "徐宏祖", description = "明代地理探險遊記，詳實紀錄中國山川地貌與溶洞。" },
    { title = "水經注", authors = "酈道元", description = "北魏歷史地理名著，兼具科學考據與寫景文學價值。" },
    { title = "茶經", authors = "陸羽", description = "世界現存最早之茶學專著，詳述製茶、煮茶與品飲。" },
    { title = "隨園食單", authors = "袁枚", description = "清代美食與烹飪名著，詳載食材挑選與火候心法。" },
    { title = "考工記", authors = "佚名", description = "先秦手工業與設計規範典籍，記載車輿器物營造制度。" },
}

Wikisource.CLASSICAL_OPERA = {
    { title = "西廂記", authors = "王實甫", description = "元代雜劇巔峰之作，描寫張生與崔鶯鶯的愛情故事。" },
    { title = "牡丹亭", authors = "湯顯祖", description = "明代傳奇代表作，以杜麗娘與柳夢梅展現「至情」主題。" },
    { title = "桃花扇", authors = "孔尚任", description = "清代歷史傳奇，藉侯方域與李香君悲歡寫南明興亡。" },
    { title = "長生殿", authors = "洪昇", description = "清代傳奇名作，鋪陳唐明皇與楊貴妃的愛情與安史之亂。" },
    { title = "竇娥冤", authors = "關漢卿", description = "元雜劇悲劇代表作，揭露古代司法冤抑與民間反抗。" },
    { title = "琵琶記", authors = "高明", description = "元末明初南戲名著，刻畫蔡伯喈與趙五娘的悲歡離合。" },
}

Wikisource.VERNACULAR_LIT = {
    { title = "一桿「稱仔」", authors = "賴和", description = "臺灣新文學經典小說，控訴日治時期殖民統治與不公。" },
    { title = "惹事", authors = "賴和", description = "賴和代表短篇小說，描寫地方知識份子與弱勢處境。" },
    { title = "牛車", authors = "呂赫若", description = "臺灣日治時期寫實主義代表作，刻畫農村底層命運。" },
    { title = "阿Q正傳", authors = "魯迅", description = "中國現代文學經典中篇小說，剖析國民性與時代困境。" },
    { title = "狂人日記", authors = "魯迅", description = "中國現代第一篇白話短篇小說，收錄於《吶喊》。" },
    { title = "吶喊", authors = "魯迅", description = "魯迅首部短篇小說集，收錄多篇五四時期代表作。" },
    { title = "再別康橋", authors = "徐志摩", description = "現代新詩名篇，以輕盈節奏抒寫離愁與眷戀。" },
    { title = "沉淪", authors = "郁達夫", description = "五四時期自敘傳體小說，刻畫留學生的孤獨與壓抑。" },
    { title = "故都的秋", authors = "郁達夫", description = "現代散文名篇，細膩描繪北平秋色的清靜與悲涼。" },
    { title = "背影", authors = "朱自清", description = "華文散文經典，透過車站背影刻畫深沉父愛。" },
    { title = "荷塘月色", authors = "朱自清", description = "現代抒情散文名篇，描寫清幽靜謐的夏夜荷塘。" },
}

Wikisource.CURATED_LISTS = {
    classics = Wikisource.CLASSICS,
    confucian_daoist = Wikisource.CONFUCIAN_DAOIST,
    tcm_classics = Wikisource.TCM_CLASSICS,
    taiwan_gazetteers = Wikisource.TAIWAN_GAZETTEERS,
    military_strategy = Wikisource.MILITARY_STRATEGY,
    notes_essays = Wikisource.NOTES_ESSAYS,
    science_travel = Wikisource.SCIENCE_TRAVEL,
    classical_opera = Wikisource.CLASSICAL_OPERA,
    vernacular_lit = Wikisource.VERNACULAR_LIT,
}

local function preferredFormat()
    for __, ft in ipairs(Settings:getPreferredFileTypes()) do
        if ft == "epub" or ft == "txt" then
            return ft
        end
    end
    return "epub"
end

function Wikisource.buildSearchUrl(query, page, script)
    page = page or 1
    local offset = (page - 1) * RESULTS_PER_PAGE
    local params = {
        "action=query",
        "list=search",
        "srsearch=" .. StringUtil.urlEncode(query),
        "srnamespace=0",
        "srlimit=" .. tostring(RESULTS_PER_PAGE),
        "format=json",
    }
    if offset > 0 then
        table.insert(params, "sroffset=" .. tostring(offset))
    end
    if script == "zh-hant" or script == "zh-hans" then
        table.insert(params, "variant=" .. script)
    end
    return API_BASE .. "?" .. table.concat(params, "&")
end

function Wikisource.buildExportUrl(page_title, file_type)
    local fmt = (file_type == "txt") and "txt" or "epub-3"
    return string.format(
        "%s?format=%s&lang=zh&page=%s",
        WS_EXPORT_BASE,
        fmt,
        StringUtil.urlEncode(page_title)
    )
end

local function extractAuthor(snippet)
    if not StringUtil.assertValidString(snippet) then
        return nil
    end
    local plain = StringUtil.stripTags(snippet)
    local after = plain:match("作者：%s*(.+)") or plain:match("作者:%s*(.+)")
    if not after then
        return nil
    end
    local author = after
    local ws_idx = author:find("%s")
    if ws_idx then
        author = author:sub(1, ws_idx - 1)
    end
    for __, sep in ipairs({ "　", "，", ",", "。", "；", ";", "（", "(" }) do
        local idx = author:find(sep, 1, true)
        if idx then
            author = author:sub(1, idx - 1)
        end
    end
    author = StringUtil.trim(author)
    return StringUtil.assertValidString(author) and author or nil
end

function Wikisource.parseSearchResults(body, file_type)
    local ok, data = pcall(JSON.decode, body)
    if not ok or type(data) ~= "table" or type(data.query) ~= "table" or type(data.query.search) ~= "table" then
        return nil, "無法解析維基文庫回應"
    end

    file_type = file_type or preferredFormat()
    local books = {}
    for __, item in ipairs(data.query.search) do
        if type(item) == "table" and StringUtil.assertValidString(item.title) then
            local title = item.title
            local is_disambig = title:find("消歧義", 1, true) or title:find("消歧义", 1, true)
            if not is_disambig then
                local pageid = tonumber(item.pageid) or title
                local author = extractAuthor(item.snippet)
                local size_bytes = tonumber(item.size)
                local id = "ws_" .. tostring(pageid)
                table.insert(
                    books,
                    Book.new(Wikisource.ID, {
                        id = id,
                        page_title = title,
                        title = title,
                        authors = author,
                        language = "中文",
                        file_type = file_type,
                        file_size = Book.formatSize(size_bytes),
                        description = item.snippet and StringUtil.stripTags(item.snippet) or nil,
                    }, id)
                )
            end
        end
    end

    local next_page = nil
    if type(data["continue"]) == "table" and tonumber(data["continue"].sroffset) then
        local sroffset = tonumber(data["continue"].sroffset)
        next_page = math.floor(sroffset / RESULTS_PER_PAGE) + 1
    end
    return books, nil, next_page
end

function Wikisource:search(query, page)
    page = page or 1
    query = StringUtil.trim(query)
    if query == "" then
        return {}, nil, nil
    end
    local url = Wikisource.buildSearchUrl(query, page, Settings:getScript())
    local body, err, status = Http.getBody(url)
    if not body or (status and status >= 400) then
        return nil, err or string.format("維基文庫回應錯誤（HTTP %s）", tostring(status))
    end
    return Wikisource.parseSearchResults(body, preferredFormat())
end

function Wikisource.buildCategoryUrl(category_title, cmcontinue, script)
    local params = {
        "action=query",
        "list=categorymembers",
        "cmtitle=" .. StringUtil.urlEncode(category_title),
        "cmnamespace=0",
        "cmtype=page",
        "cmlimit=" .. tostring(CATEGORY_LIMIT),
        "format=json",
    }
    if StringUtil.assertValidString(cmcontinue) then
        table.insert(params, "cmcontinue=" .. StringUtil.urlEncode(cmcontinue))
    end
    if script == "zh-hant" or script == "zh-hans" then
        table.insert(params, "variant=" .. script)
    end
    return API_BASE .. "?" .. table.concat(params, "&")
end

function Wikisource.parseCategoryResults(body, file_type)
    local ok, data = pcall(JSON.decode, body)
    if
        not ok
        or type(data) ~= "table"
        or type(data.query) ~= "table"
        or type(data.query.categorymembers) ~= "table"
    then
        return nil, "無法解析維基文庫分類回應"
    end

    file_type = file_type or preferredFormat()
    local books = {}
    for __, item in ipairs(data.query.categorymembers) do
        if type(item) == "table" and StringUtil.assertValidString(item.title) then
            local title = item.title
            local is_subpage = title:find("/", 1, true) ~= nil
            local is_disambig = title:find("消歧義", 1, true) or title:find("消歧义", 1, true)
            if not is_subpage and not is_disambig then
                local pageid = tonumber(item.pageid) or title
                local id = "ws_" .. tostring(pageid)
                table.insert(
                    books,
                    Book.new(Wikisource.ID, {
                        id = id,
                        page_title = title,
                        title = title,
                        language = "中文",
                        file_type = file_type,
                    }, id)
                )
            end
        end
    end

    local next_cont = nil
    if type(data["continue"]) == "table" and StringUtil.assertValidString(data["continue"].cmcontinue) then
        next_cont = data["continue"].cmcontinue
    end
    return books, nil, next_cont
end

local function findCategoryTitle(cat_key)
    for __, cat in ipairs(Wikisource.BROWSE_CATEGORIES) do
        if cat.key == cat_key then
            return cat.title
        end
    end
    return cat_key:gsub("^cat:Category:", "")
end

function Wikisource:browse(url)
    if not url or url == "" then
        local folders = {}
        for __, cat in ipairs(Wikisource.BROWSE_CATEGORIES) do
            table.insert(folders, {
                id = "ws_cat_" .. cat.key,
                title = cat.title,
                summary = cat.summary,
                url = "wikisource:" .. cat.key,
                is_folder = true,
            })
        end
        return {
            title = "維基文庫中文書架",
            folders = folders,
            books = {},
            next_url = nil,
        },
            nil
    end

    local file_type = preferredFormat()
    local curated_key = url:match("^wikisource:([%w_]+)$")
    local curated_list = curated_key and Wikisource.CURATED_LISTS[curated_key] or nil
    if curated_list then
        local books = {}
        for i, item in ipairs(curated_list) do
            local id_prefix = (curated_key == "classics") and "ws_classic_" or ("ws_" .. curated_key .. "_")
            local id = id_prefix .. tostring(i)
            table.insert(
                books,
                Book.new(Wikisource.ID, {
                    id = id,
                    page_title = item.title,
                    title = item.display_title or item.title,
                    authors = item.authors,
                    description = item.description,
                    language = "中文",
                    file_type = file_type,
                }, id)
            )
        end
        return {
            title = "維基文庫 · " .. findCategoryTitle(curated_key),
            folders = {},
            books = books,
            next_url = nil,
        },
            nil
    end

    local rest = url:match("^wikisource:cat:(.+)$")
    if not rest then
        return nil, "無效的維基文庫書架路徑"
    end

    local category_title, cmcontinue = rest:match("^(.-)|cont:(.+)$")
    if not category_title then
        category_title = rest
        cmcontinue = nil
    end

    local script = Settings:getScript()
    local cache_key = url .. "|" .. tostring(script) .. "|" .. tostring(file_type)
    local cached = category_cache:get(cache_key)
    if cached then
        return cached, nil
    end

    local api_url = Wikisource.buildCategoryUrl(category_title, cmcontinue, script)
    local body, err, status = Http.getBody(api_url)
    if not body or (status and status >= 400) then
        return nil, err or string.format("維基文庫回應錯誤（HTTP %s）", tostring(status))
    end

    local books, parse_err, next_cont = Wikisource.parseCategoryResults(body, file_type)
    if not books then
        return nil, parse_err
    end

    local next_url = next_cont and ("wikisource:cat:" .. category_title .. "|cont:" .. next_cont) or nil
    local result = {
        title = "維基文庫 · " .. findCategoryTitle("cat:" .. category_title),
        folders = {},
        books = books,
        next_url = next_url,
    }
    category_cache:set(cache_key, result)
    return result, nil
end

function Wikisource:resolveDownload(book)
    local page_title = book.page_title or book.display_title or book.title
    if not StringUtil.assertValidString(page_title) then
        return nil, "缺少維基文庫條目標題"
    end
    local file_type = (book.file_type == "txt") and "txt" or "epub"
    local url = Wikisource.buildExportUrl(page_title, file_type)
    return url, nil, {
        timeout = EXPORT_TIMEOUT,
        file_type = file_type,
    }
end

return Wikisource
