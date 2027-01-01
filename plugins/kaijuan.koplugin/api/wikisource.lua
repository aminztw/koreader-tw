-- 維基開放書庫（表驅動）：整合維基文庫、維基導遊、維基教科書、維基百科
local JSON = require("json")
local Source = require("kaijuan.api.source")
local Book = require("kaijuan.api.book")
local Http = require("kaijuan.util.http")
local StringUtil = require("kaijuan.util.stringutil")
local Settings = require("kaijuan.settings.settings")
local Cache = require("kaijuan.util.cache")
local Updater = require("kaijuan.util.updater")
local IndexStore = require("kaijuan.util.index_store")
local bit = require("bit")

local Wikisource = Source:extend {
    ID = "wikisource",
    NAME = "維基開放書庫",
    CAN_BROWSE = true,
    REQUIRES_NETWORK_FOR_SAVE = true,
}

local WS_EXPORT_BASE = "https://ws-export.wmcloud.org/"
local RESULTS_PER_PAGE = 20
local CROSS_SITE_LIMIT = 5
local CATEGORY_LIMIT = 30
local EXPORT_TIMEOUT = 90
local PARSE_TIMEOUT = 45
local SEARCH_TIMEOUT = 20
local CROSS_SITE_TIMEOUT = 8
local PREFIX_SEARCH_LIMIT = 50
local CATEGORY_CACHE_TTL = 300
local STRUCTURE_CACHE_TTL = 24 * 3600

Wikisource.CC_LICENSE_LABEL = "CC BY-SA 4.0（創用 CC 姓名標示-相同方式分享 4.0 國際）"
Wikisource.WIKI_NOISE_CSS = table.concat({
    ".navbox, .vertical-navbox, .sistersitebox, .ambox, .tmbox, .ombox,",
    ".cmbox, .fmbox, .mbox-small, .metadata, .mw-empty-elt, .noprint,",
    ".mw-editsection { display: none; }",
}, " ")

Wikisource.WIKIMEDIA_SITES = {
    {
        id = "wikisource",
        domain = "zh.wikisource.org",
        name = "維基文庫",
        tag = "[文庫]",
        subtitle = "古籍・詩詞・史書",
        export_mode = "wsexport",
        file_prefix = "",
        featured_queries = {},
    },
    {
        id = "wikivoyage",
        domain = "zh.wikivoyage.org",
        name = "維基導遊",
        tag = "[導遊]",
        subtitle = "城市・景點攻略",
        export_mode = "clean_html",
        file_prefix = "[導遊] ",
        categories = {
            {
                key = "tw",
                title = "臺灣熱門城市與離島",
                summary = "臺北、臺南、高雄、花蓮、澎湖、金門等 12 地攻略",
                items = {
                    { title = "臺北", description = "臺灣首都城市導覽、景點與美食攻略" },
                    { title = "新北", description = "九份、淡水、平溪與北海岸行程" },
                    { title = "桃園", description = "大溪老街、石門水庫與機場周邊旅遊" },
                    { title = "臺中", description = "藝文特區、夜市美食與山海線景點" },
                    { title = "南投", description = "日月潭、清境農場、溪頭與合歡山" },
                    { title = "嘉義", description = "阿里山門戶、文化路夜市與木都風情" },
                    { title = "臺南", description = "府城古蹟、小吃與文化散步路線" },
                    { title = "高雄", description = "港都景點、藝術特區與交通資訊" },
                    { title = "屏東", description = "墾丁國家公園、小琉球與南國海岸" },
                    { title = "花蓮", description = "太魯閣、東海岸與縱谷自然旅遊指南" },
                    { title = "澎湖", description = "離島跳島、古厝聚落與花火季節攻略" },
                    { title = "金門", description = "戰地史蹟、閩南建築與在地風物" },
                },
            },
            {
                key = "jp",
                title = "日本熱門城市與地區",
                summary = "東京、京都、大阪、北海道、沖繩等 12 地攻略",
                items = {
                    { title = "東京", description = "日本首都分區景點、交通與住宿攻略" },
                    { title = "京都", description = "日本古都寺社、嵐山與四季散策指南" },
                    { title = "大阪", description = "關西美食、道頓堀與周邊一日遊" },
                    { title = "奈良", description = "東大寺、奈良公園與歷史古蹟巡禮" },
                    { title = "神戶", description = "港灣異人館、有馬溫泉與六甲山夜景" },
                    { title = "北海道", description = "札幌、小樽、富良野與四季旅遊路線" },
                    { title = "札幌", description = "雪祭、時計台、湯咖哩與近郊景點" },
                    { title = "沖繩", description = "那霸市區、海島自駕與文化景點" },
                    { title = "福岡", description = "博多拉麵、屋台文化與九州交通樞紐" },
                    { title = "金澤", description = "兼六園、東茶屋街與北陸工藝文化" },
                    { title = "名古屋", description = "名古屋城、中部旅遊與特色美食" },
                    { title = "橫濱", description = "港未來、中華街與鎌倉一日順遊" },
                },
            },
            {
                key = "asia",
                title = "亞洲精選旅遊",
                summary = "首爾、曼谷、新加坡、香港、河內等 10 地攻略",
                items = {
                    { title = "首爾", description = "景福宮、弘大、明洞與漢江散策" },
                    { title = "釜山", description = "海雲台、甘川洞文化村與港灣海鮮" },
                    { title = "曼谷", description = "寺廟巡禮、水上市場與城市夜市" },
                    { title = "清邁", description = "泰北古城、咖啡廳與山區文化體驗" },
                    { title = "新加坡", description = "花園城市、濱海灣與多元文化街區" },
                    { title = "吉隆坡", description = "雙子星塔、老城區與馬來華人美食" },
                    { title = "香港", description = "維港天際線、離島郊山與茶餐廳文化" },
                    { title = "澳門", description = "世遺歷史城區與葡式建築風情" },
                    { title = "河內", description = "三十六古街、還劍湖與越北文化" },
                    { title = "峇里島", description = "烏布稻田、海神廟與南洋度假攻略" },
                },
            },
            {
                key = "world",
                title = "歐美與大洋洲",
                summary = "倫敦、巴黎、羅馬、紐約、雪梨等 10 地攻略",
                items = {
                    { title = "倫敦", description = "大英博物館、西敏寺與泰晤士河畔" },
                    { title = "巴黎", description = "羅浮宮、艾菲爾鐵塔與塞納河左岸" },
                    { title = "羅馬", description = "古羅馬競技場、梵蒂岡與廣場文化" },
                    { title = "巴塞隆納", description = "高第建築巡禮、蘭布拉大道與地中海" },
                    { title = "布拉格", description = "查理大橋、舊城廣場與波希米亞風情" },
                    { title = "維也納", description = "音樂之都、皇宮建築與百年咖啡館" },
                    { title = "紐約", description = "曼哈頓地標、中央公園與世界級博物館" },
                    { title = "舊金山", description = "金門大橋、叮噹車與灣區海岸風光" },
                    { title = "溫哥華", description = "史丹利公園、山海景觀與多元社區" },
                    { title = "雪梨", description = "雪梨歌劇院、港灣大橋與藍山國家公園" },
                },
            },
            {
                key = "cat:Category:台灣城市",
                title = "線上分類：臺灣城市",
                summary = "即時瀏覽維基導遊更多臺灣城市條目（需連網）",
            },
            {
                key = "cat:Category:日本城市",
                title = "線上分類：日本城市",
                summary = "即時瀏覽維基導遊更多日本城市條目（需連網）",
            },
        },
    },
    {
        id = "wikibooks",
        domain = "zh.wikibooks.org",
        name = "維基教科書",
        tag = "[教科書]",
        subtitle = "開放教材・學習指南",
        export_mode = "clean_html",
        file_prefix = "[教科書] ",
        categories = {
            {
                key = "cs",
                title = "程式與科技",
                summary = "Python、C語言、Linux、HTML、Git 等 10 本開放教材",
                items = {
                    { title = "Python", description = "Python 程式設計入門與實作教材" },
                    { title = "C語言", description = "C 語言基礎語法、指標與系統程式設計" },
                    { title = "C++", description = "物件導向、STL 與現代 C++ 程式設計" },
                    { title = "Java", description = "Java 核心語法與物件導向開發指南" },
                    { title = "JavaScript", description = "網頁前端腳本語言入門教材" },
                    { title = "HTML", description = "網頁標記語言基礎與排版實務" },
                    { title = "CSS", description = "網頁樣式設計、版面配置與響應式排版" },
                    { title = "Linux", description = "Linux 作業系統操作與指令學習手冊" },
                    { title = "Git", description = "分散式版本控制系統操作指南" },
                    { title = "SQL", description = "關聯式資料庫查詢語法與設計入門" },
                },
            },
            {
                key = "stem",
                title = "數理與自然",
                summary = "微積分、線性代數、物理、化學等 8 本教材",
                items = {
                    { title = "微積分", description = "極限、微分、積分與應用基礎" },
                    { title = "線性代數", description = "矩陣、向量空間與線性變換講義" },
                    { title = "機率與統計", description = "機率分佈、統計推論與資料分析" },
                    { title = "離散數學", description = "邏輯、集合、圖論與組合計數" },
                    { title = "普通物理學", description = "力學、熱學、電磁學與光學基礎" },
                    { title = "有機化學", description = "有機化合物結構、命名與反應原理" },
                    { title = "生物學", description = "細胞、遺傳、演化與生態學導論" },
                    { title = "天文學", description = "太陽系、恆星演化與宇宙結構簡介" },
                },
            },
            {
                key = "lang",
                title = "語言學習",
                summary = "日語、英語、韓語、法語等 8 本語言教材",
                items = {
                    { title = "日語", description = "五十音、基礎文法與日常會話教材" },
                    { title = "英語", description = "英文文法、閱讀與常用句型學習指南" },
                    { title = "韓語", description = "韓文字母、發音規則與生活會話" },
                    { title = "法語", description = "法語發音、詞性變化與基礎會話" },
                    { title = "德語", description = "德語語法、名詞格位與日常表達" },
                    { title = "西班牙語", description = "西語發音、動詞變位與入門閱讀" },
                    { title = "拉丁語", description = "古典拉丁文文法與詞彙入門" },
                    { title = "世界語", description = "國際輔助語語法結構與速成教材" },
                },
            },
            {
                key = "humanities",
                title = "人文與實用",
                summary = "經濟學、心理學、哲學、食譜等 8 本指南",
                items = {
                    { title = "經濟學", description = "個體與總體經濟學基礎概念" },
                    { title = "心理學", description = "認知、發展、社會心理學導論" },
                    { title = "哲學", description = "西洋與東方哲學基本議題與流派" },
                    { title = "邏輯學", description = "命題邏輯、推理原則與常見謬誤" },
                    { title = "音樂理論", description = "樂理、音程、和弦與節奏基礎" },
                    { title = "攝影", description = "曝光三角、構圖技巧與光影實務" },
                    { title = "中醫基礎理論", description = "陰陽五行、臟象與經絡概念入門" },
                    { title = "食譜", description = "各式家常料理與烘焙做法整理" },
                },
            },
        },
    },
    {
        id = "wikipedia",
        domain = "zh.wikipedia.org",
        name = "維基百科",
        tag = "[百科]",
        subtitle = "知識・專題長文",
        export_mode = "clean_html",
        file_prefix = "[百科] ",
        categories = {
            {
                key = "tw",
                title = "臺灣人文與地理",
                summary = "臺灣歷史、玉山、阿里山、故宮、高鐵等 12 篇專題",
                items = {
                    { title = "臺灣歷史", description = "從史前時期到當代的臺灣歷史總覽" },
                    { title = "臺灣原住民族", description = "各族群分布、語言與文化傳統" },
                    { title = "玉山", description = "臺灣與東北亞最高峰的地理與生態" },
                    { title = "阿里山", description = "森林鐵路、雲海日出與高山人文" },
                    { title = "太魯閣國家公園", description = "立霧溪大理石峽谷與自然生態" },
                    { title = "日月潭", description = "臺灣最大天然湖泊與邵族文化" },
                    { title = "國立故宮博物院", description = "典藏華夏文物藝術的歷史與館藏介紹" },
                    { title = "台灣高速鐵路", description = "臺灣南北高速鐵路建設與營運歷程" },
                    { title = "臺灣鐵路", description = "環島鐵路系統百年發展與路線介紹" },
                    { title = "臺灣茶文化", description = "烏龍茶、東方美人與臺灣製茶工藝" },
                    { title = "臺灣小吃", description = "融合多元族群與地方物產的飲食文化" },
                    { title = "臺北101", description = "建築結構、阻尼器與臺北城市地標" },
                },
            },
            {
                key = "history",
                title = "世界歷史與文明",
                summary = "絲綢之路、文藝復興、大航海時代等 10 篇長文",
                items = {
                    { title = "絲綢之路", description = "連結歐亞文明的古代貿易與文化走廊" },
                    { title = "日本戰國時代", description = "群雄割據、織豐政權與關原之戰" },
                    { title = "明治維新", description = "十九世紀日本現代化改革與社會轉型" },
                    { title = "文藝復興", description = "歐洲十四至十七世紀的人文與藝術革新" },
                    { title = "大航海時代", description = "十五至十七世紀的全球航路探索與交流" },
                    { title = "工業革命", description = "蒸汽機、工廠制度與現代社會誕生" },
                    { title = "古希臘", description = "城邦制度、哲學、民主與奧林匹克" },
                    { title = "羅馬帝國", description = "橫跨歐亞非的帝國政治、法律與建築" },
                    { title = "古埃及", description = "尼羅河文明、金字塔與象形文字" },
                    { title = "鄭和下西洋", description = "明初大規模航海遠征與亞非貿易往來" },
                },
            },
            {
                key = "science",
                title = "科學與技術",
                summary = "量子力學、相對論、人工智慧、黑洞等 10 篇長文",
                items = {
                    { title = "量子力學", description = "微觀物理世界的基本理論與發展史" },
                    { title = "相對論", description = "愛因斯坦的狹義與廣義相對論概要" },
                    { title = "人工智慧", description = "人工智慧技術脈絡、應用與倫理討論" },
                    { title = "黑洞", description = "事件視界、形成機制與天文觀測" },
                    { title = "演化", description = "自然選擇、物種起源與現代演化理論" },
                    { title = "DNA", description = "脫氧核糖核酸結構、複製與遺傳密碼" },
                    { title = "半導體", description = "電晶體、積體電路與現代電子產業基石" },
                    { title = "網際網路", description = "全球電腦網路架構、協定與演進歷程" },
                    { title = "氣候變遷", description = "全球暖化科學證據、影響與減緩策略" },
                    { title = "疫苗", description = "免疫原理、發展歷史與公共衛生意義" },
                },
            },
            {
                key = "culture",
                title = "文化、藝術與生活",
                summary = "茶、咖啡、圍棋、浮世繪、建築等 10 篇長文",
                items = {
                    { title = "茶", description = "茶樹栽培、製茶工藝與世界茶文化" },
                    { title = "咖啡", description = "咖啡品種、烘焙萃取與全球歷史" },
                    { title = "圍棋", description = "古老策略棋藝的規則、美學與發展" },
                    { title = "浮世繪", description = "江戶時代木版畫藝術與對西洋繪畫影響" },
                    { title = "書法", description = "漢字書寫藝術、字體演變與歷代名家" },
                    { title = "印刷術", description = "雕版、活字印刷對知識傳播的革命" },
                    { title = "爵士樂", description = "即興演奏、藍調根源與二十世紀音樂史" },
                    { title = "電影史", description = "從無聲電影到數位影像的藝術演變" },
                    { title = "睡眠", description = "睡眠週期、生理機能與健康研究" },
                    { title = "冥想", description = "正念與各傳統靜心方法的歷史與研究" },
                },
            },
            {
                key = "cat:Category:典範條目",
                title = "線上分類：典範條目",
                summary = "維基百科最高品質長文，適合電子紙深讀（需連網）",
            },
            {
                key = "cat:Category:優良條目",
                title = "線上分類：優良條目",
                summary = "經過同儕評選的高品質專題條目（需連網）",
            },
        },
    },
}

Wikisource.SITE_MAP = {}
for __, site in ipairs(Wikisource.WIKIMEDIA_SITES) do
    Wikisource.SITE_MAP[site.id] = site
end

local category_cache = Cache.new(CATEGORY_CACHE_TTL, 32)
local structure_cache = Cache.new(STRUCTURE_CACHE_TTL, 24)
local cached_ua = nil

function Wikisource.getSite(site_id)
    if type(site_id) == "string" and Wikisource.SITE_MAP[site_id] then
        return Wikisource.SITE_MAP[site_id]
    end
    return Wikisource.SITE_MAP.wikisource
end

function Wikisource.getUserAgent()
    if cached_ua then
        return cached_ua
    end
    local ver = "1.4.2"
    if Updater and type(Updater.getCurrentVersion) == "function" then
        local ok, v = pcall(Updater.getCurrentVersion)
        if ok and StringUtil.assertValidString(v) then
            ver = v
        end
    end
    cached_ua = string.format("kaijuan.koplugin/%s (https://github.com/aminztw/kaijuan.koplugin)", ver)
    return cached_ua
end

function Wikisource.clearCache()
    category_cache:clear()
    structure_cache:clear()
    cached_ua = nil
end

local function wikiHttpOpts(timeout)
    local ua = Wikisource.getUserAgent()
    return {
        timeout = timeout or SEARCH_TIMEOUT,
        user_agent = ua,
        headers = { ["User-Agent"] = ua },
    }
end

local function siteApiBase(site_id)
    local site = Wikisource.getSite(site_id)
    return "https://" .. site.domain .. "/w/api.php"
end

local function buildCanonicalUrl(site, page_title)
    return string.format("https://%s/wiki/%s", site.domain, StringUtil.urlEncode(page_title))
end

local function formatWikiDisplayTitle(site, page_title, override_display)
    local base = override_display or page_title
    if site.id == "wikisource" then
        return base
    end
    return site.tag .. " " .. base
end

local function formatWikiFileTitle(site, page_title)
    return (site.file_prefix or "") .. page_title
end

local function preferredFormat()
    for __, ft in ipairs(Settings:getPreferredFileTypes()) do
        if ft == "epub" or ft == "txt" then
            return ft
        end
    end
    return "epub"
end

function Wikisource:needsOnline(url)
    if not url or url == "" then
        return false
    end
    local site_id, sub_key = url:match("^wikisource:site:([%w_]+):(.+)$")
    if site_id and Wikisource.SITE_MAP[site_id] then
        if sub_key:match("^cat:") then
            return true
        end
        return false
    end
    local site_only = url:match("^wikisource:site:([%w_]+)$")
    if site_only and Wikisource.SITE_MAP[site_only] then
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

function Wikisource.buildSearchUrl(query, page, script, site_id, limit)
    local site = Wikisource.getSite(site_id)
    page = page or 1
    limit = tonumber(limit) or RESULTS_PER_PAGE
    local offset = (page - 1) * limit
    local params = {
        "action=query",
        "list=search",
        "srsearch=" .. StringUtil.urlEncode(query),
        "srnamespace=0",
        "srlimit=" .. tostring(limit),
        "format=json",
        "utf8=1",
    }
    if offset > 0 then
        table.insert(params, "sroffset=" .. tostring(offset))
    end
    if script == "zh-hant" or script == "zh-hans" then
        table.insert(params, "variant=" .. script)
    end
    return siteApiBase(site.id) .. "?" .. table.concat(params, "&")
end

function Wikisource.buildParseUrl(page_title, site_id)
    local site = Wikisource.getSite(site_id)
    local params = {
        "action=parse",
        "page=" .. StringUtil.urlEncode(page_title),
        "prop=text|displaytitle",
        "redirects=1",
        "disableeditsection=1",
        "format=json",
        "utf8=1",
        "variant=zh-tw",
    }
    return siteApiBase(site.id) .. "?" .. table.concat(params, "&")
end

function Wikisource.buildStructureUrl(page_title, site_id)
    local site = Wikisource.getSite(site_id)
    local params = {
        "action=parse",
        "page=" .. StringUtil.urlEncode(page_title),
        "prop=wikitext|sections",
        "redirects=1",
        "format=json",
        "utf8=1",
    }
    return siteApiBase(site.id) .. "?" .. table.concat(params, "&")
end

function Wikisource.buildPrefixSearchUrl(page_title, site_id)
    local site = Wikisource.getSite(site_id)
    local params = {
        "action=query",
        "list=prefixsearch",
        "pssearch=" .. StringUtil.urlEncode(page_title .. "/"),
        "pslimit=" .. tostring(PREFIX_SEARCH_LIMIT),
        "format=json",
        "utf8=1",
    }
    return siteApiBase(site.id) .. "?" .. table.concat(params, "&")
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

local function makeWikiBook(site, fields, fallback_id)
    local page_title = fields.page_title or fields.title
    local is_clean = (site.export_mode == "clean_html")
    local file_type = is_clean and "html" or (fields.file_type or preferredFormat())
    local raw_display = fields.display_title or page_title
    local book_fields = {
        id = fields.id or fallback_id,
        wiki_site = site.id,
        wiki_domain = site.domain,
        wiki_name = site.name,
        wiki_tag = site.tag,
        export_mode = site.export_mode,
        page_title = page_title,
        title = formatWikiFileTitle(site, page_title),
        authors = fields.authors or (is_clean and site.name or nil),
        language = "中文",
        file_type = file_type,
        file_size = fields.file_size,
        description = fields.description,
        is_local_html = is_clean or nil,
        is_chapter = fields.is_chapter or nil,
        source_url = buildCanonicalUrl(site, page_title),
    }
    local book = Book.new(Wikisource.ID, book_fields, fallback_id)
    book.display_title = formatWikiDisplayTitle(site, page_title, raw_display)
    return book
end

function Wikisource.parseSearchResults(body, file_type, site_id, limit)
    local site = Wikisource.getSite(site_id)
    local ok, data = pcall(JSON.decode, body)
    if not ok or type(data) ~= "table" or type(data.query) ~= "table" or type(data.query.search) ~= "table" then
        return nil, "無法解析" .. site.name .. "回應"
    end

    local effective_type = (site.export_mode == "clean_html") and "html" or (file_type or preferredFormat())
    local id_prefix = (site.id == "wikisource") and "ws_" or (site.id .. "_")
    local books = {}
    local seen = {}
    for __, item in ipairs(data.query.search) do
        if type(item) == "table" and StringUtil.assertValidString(item.title) then
            local title = item.title
            local is_disambig = title:find("消歧義", 1, true) or title:find("消歧义", 1, true)
            local pageid = tonumber(item.pageid) or title
            local dedup_key = site.id .. ":" .. tostring(pageid)
            if not is_disambig and not seen[dedup_key] then
                seen[dedup_key] = true
                local author = (site.id == "wikisource") and extractAuthor(item.snippet) or site.name
                local size_bytes = tonumber(item.size)
                local id = id_prefix .. tostring(pageid)
                table.insert(
                    books,
                    makeWikiBook(site, {
                        id = id,
                        page_title = title,
                        authors = author,
                        file_type = effective_type,
                        file_size = Book.formatSize(size_bytes),
                        description = item.snippet and StringUtil.stripTags(item.snippet) or nil,
                    }, id)
                )
            end
        end
    end

    local page_limit = tonumber(limit) or RESULTS_PER_PAGE
    local next_page = nil
    if type(data["continue"]) == "table" and tonumber(data["continue"].sroffset) then
        local sroffset = tonumber(data["continue"].sroffset)
        next_page = math.floor(sroffset / page_limit) + 1
    end
    return books, nil, next_page
end

function Wikisource.searchSite(site_id, query, page, limit, timeout)
    local site = Wikisource.getSite(site_id)
    page = page or 1
    limit = tonumber(limit) or RESULTS_PER_PAGE
    query = StringUtil.trim(query or "")
    if query == "" then
        return {}, nil, nil
    end
    local url = Wikisource.buildSearchUrl(query, page, Settings:getScript(), site.id, limit)
    local body, err, status = Http.getBody(url, wikiHttpOpts(tonumber(timeout) or SEARCH_TIMEOUT))
    if not body or (status and status >= 400) then
        return nil, err or string.format("%s回應錯誤（HTTP %s）", site.name, tostring(status))
    end
    local ft = (site.export_mode == "clean_html") and "html" or preferredFormat()
    return Wikisource.parseSearchResults(body, ft, site.id, limit)
end

function Wikisource.searchAllSites(query, limit_per_site)
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return { books = {}, folders = {}, errors = {}, queries = {}, next_pages = {} }
    end
    local limit = tonumber(limit_per_site) or CROSS_SITE_LIMIT
    local books = {}
    local errors = {}
    local seen = {}

    for __, site in ipairs(Wikisource.WIKIMEDIA_SITES) do
        local found, err = Wikisource.searchSite(site.id, trimmed, 1, limit, CROSS_SITE_TIMEOUT)
        if found then
            for __, b in ipairs(found) do
                local key = tostring(b.wiki_site or site.id) .. ":" .. tostring(b.id or b.page_title)
                if not seen[key] then
                    seen[key] = true
                    table.insert(books, b)
                end
            end
        elseif err then
            table.insert(errors, {
                source_id = site.id,
                name = site.name,
                error = err,
            })
        end
    end

    return {
        books = books,
        folders = {},
        errors = errors,
        queries = { trimmed },
        next_pages = {},
    }
end

-- 全域搜尋預設僅查維基文庫，避免拖慢電子紙裝置
function Wikisource:search(query, page)
    return Wikisource.searchSite("wikisource", query, page, RESULTS_PER_PAGE)
end

function Wikisource.buildCategoryUrl(category_title, cmcontinue, script, site_id)
    local params = {
        "action=query",
        "list=categorymembers",
        "cmtitle=" .. StringUtil.urlEncode(category_title),
        "cmnamespace=0",
        "cmtype=page",
        "cmlimit=" .. tostring(CATEGORY_LIMIT),
        "format=json",
        "utf8=1",
    }
    if StringUtil.assertValidString(cmcontinue) then
        table.insert(params, "cmcontinue=" .. StringUtil.urlEncode(cmcontinue))
    end
    if script == "zh-hant" or script == "zh-hans" then
        table.insert(params, "variant=" .. script)
    end
    return siteApiBase(site_id or "wikisource") .. "?" .. table.concat(params, "&")
end

function Wikisource.parseCategoryResults(body, file_type, site_id)
    local site = Wikisource.getSite(site_id or "wikisource")
    local ok, data = pcall(JSON.decode, body)
    if
        not ok
        or type(data) ~= "table"
        or type(data.query) ~= "table"
        or type(data.query.categorymembers) ~= "table"
    then
        return nil, "無法解析" .. site.name .. "分類回應"
    end

    local effective_type = (site.export_mode == "clean_html") and "html" or (file_type or preferredFormat())
    local id_prefix = (site.id == "wikisource") and "ws_" or (site.id .. "_")
    local books = {}
    for __, item in ipairs(data.query.categorymembers) do
        if type(item) == "table" and StringUtil.assertValidString(item.title) then
            local title = item.title
            local is_subpage = title:find("/", 1, true) ~= nil
            local is_disambig = title:find("消歧義", 1, true) or title:find("消歧义", 1, true)
            if not is_subpage and not is_disambig then
                local pageid = tonumber(item.pageid) or title
                local id = id_prefix .. tostring(pageid)
                table.insert(
                    books,
                    makeWikiBook(site, {
                        id = id,
                        page_title = title,
                        file_type = effective_type,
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

function Wikisource.parsePrefixSearchResults(body, parent_title, site_id)
    local site = Wikisource.getSite(site_id or "wikibooks")
    local ok, data = pcall(JSON.decode, body)
    if
        not ok
        or type(data) ~= "table"
        or type(data.query) ~= "table"
        or type(data.query.prefixsearch) ~= "table"
    then
        return nil, "無法解析子頁面清單"
    end

    local prefix = tostring(parent_title or "") .. "/"
    local chapters = {}
    local seen = {}
    for __, item in ipairs(data.query.prefixsearch) do
        if type(item) == "table" and StringUtil.assertValidString(item.title) then
            local title = item.title
            local pageid = tonumber(item.pageid) or title
            local dedup_key = site.id .. ":" .. tostring(pageid)
            if title ~= parent_title and title:sub(1, #prefix) == prefix and not seen[dedup_key] then
                seen[dedup_key] = true
                local label = title:sub(#prefix + 1)
                local id = site.id .. "_" .. tostring(pageid)
                table.insert(
                    chapters,
                    makeWikiBook(site, {
                        id = id,
                        page_title = title,
                        display_title = label ~= "" and label or title,
                        authors = site.name,
                        description = parent_title .. " · 章節",
                        is_chapter = true,
                    }, id)
                )
            end
        end
    end
    return chapters, nil
end

local function collectionTarget(raw_target, parent_title)
    local target = StringUtil.trim(raw_target or "")
    target = target:gsub("^:", "")
    if target == "" or target:sub(1, 1) == "#" then
        return nil
    end
    if target:sub(1, 1) == "/" then
        target = tostring(parent_title or "") .. target
    end
    local lower = target:lower()
    for __, namespace in ipairs({
        "category:",
        "file:",
        "image:",
        "template:",
        "help:",
        "portal:",
        "wikisource:",
        "author:",
        "作者:",
        "維基文庫:",
    }) do
        if lower:sub(1, #namespace) == namespace then
            return nil
        end
    end
    return target
end

local function parseCollectionLine(line, parent_title)
    local links = {}
    local search_at = 1
    while true do
        local link_start, link_end, raw = line:find("%[%[(.-)%]%]", search_at)
        if not link_start then
            break
        end
        local target, label = raw:match("^([^|]+)|?(.*)$")
        local clean_target = collectionTarget(target, parent_title)
        if clean_target then
            links[#links + 1] = {
                target = clean_target,
                label = StringUtil.trim(label or ""),
            }
        end
        search_at = link_end + 1
    end
    return links
end

function Wikisource.parsePageStructure(body, page_title, site_id)
    local site = Wikisource.getSite(site_id or "wikisource")
    local ok, data = pcall(JSON.decode, body)
    local wikitext = ok
        and type(data) == "table"
        and type(data.parse) == "table"
        and type(data.parse.wikitext) == "table"
        and data.parse.wikitext["*"]
    if type(wikitext) ~= "string" then
        return nil, "無法解析維基頁面結構"
    end

    local entries = {}
    local seen = {}
    local list_lines = 0
    local meaningful_lines = 0
    local subpage_entries = 0
    local section = ""

    for line in wikitext:gmatch("[^\r\n]+") do
        local trimmed = StringUtil.trim(line)
        local heading = trimmed:match("^=+%s*(.-)%s*=+$")
        if heading and heading ~= "" then
            section = StringUtil.stripTags(heading):gsub("%[%[", ""):gsub("%]%]", "")
        elseif
            trimmed ~= ""
            and trimmed:sub(1, 1) ~= "|"
            and trimmed:sub(1, 1) ~= "}"
            and trimmed:sub(1, 2) ~= "{{"
            and trimmed:sub(1, 2) ~= "{|"
        then
            local is_list = trimmed:match("^[%*#;:]+") ~= nil
            meaningful_lines = meaningful_lines + 1
            local links = is_list and parseCollectionLine(trimmed, page_title) or {}
            if #links > 0 then
                list_lines = list_lines + 1
                -- 實際內容通常是行末最後一個 wikilink；前面可能先連作者或版本。
                local item = links[#links]
                local target_without_fragment = item.target:match("^(.-)#") or item.target
                if not seen[item.target] and target_without_fragment ~= tostring(page_title or "") then
                    seen[item.target] = true
                    if target_without_fragment:sub(1, #(page_title or "") + 1) == tostring(page_title or "") .. "/" then
                        subpage_entries = subpage_entries + 1
                    end
                    local label = item.label
                    if label == "" then
                        label = item.target:match("([^/#]+)#?[^/]*$") or item.target
                    end
                    local description = tostring(page_title)
                    if section ~= "" then
                        description = section .. " · " .. description
                    end
                    local id = site.id .. "_collection_" .. tostring(#entries + 1)
                    entries[#entries + 1] = makeWikiBook(site, {
                        id = id,
                        page_title = item.target,
                        display_title = label,
                        description = description,
                        authors = site.name,
                        is_chapter = true,
                    }, id)
                end
            end
        end
    end

    local edition_export = wikitext:match("edition%s*=%s*yes") ~= nil
    local has_collection_header = wikitext:find("Collection header", 1, true) ~= nil
        or wikitext:find("album header", 1, true) ~= nil
    local has_versions_header = wikitext:find("{{versions", 1, true) ~= nil
    local density = list_lines / math.max(meaningful_lines, 1)
    local is_collection = #entries >= 8
        and ((has_collection_header and not edition_export) or density >= 0.80 or subpage_entries >= 8)

    if edition_export then
        return { kind = "book", entries = {} }, nil
    end
    if has_versions_header and #entries >= 2 then
        return { kind = "versions", entries = entries }, nil
    end
    if is_collection then
        return { kind = "collection", entries = entries }, nil
    end
    return { kind = "book", entries = {} }, nil
end

function Wikisource.fetchPageStructure(site_id, page_title)
    site_id = site_id or "wikisource"
    local key = site_id .. "\n" .. tostring(page_title or "")
    local cached = structure_cache:get(key)
    if cached then
        return cached, nil
    end
    local hash = 5381
    for byte in key:gmatch(".") do
        hash = bit.bxor(bit.lshift(hash, 5) + hash, byte:byte())
    end
    local cache_rel = string.format("wikisource_structure/%08x.json", bit.band(hash, 0x7fffffff))
    local disk_body = IndexStore.readCachedText(cache_rel)
    if disk_body then
        local disk_ok, disk_data = pcall(JSON.decode, disk_body)
        local age = disk_ok and os.time() - (tonumber(disk_data.saved_at) or 0)
        if
            disk_ok
            and type(disk_data) == "table"
            and disk_data.site_id == site_id
            and disk_data.page_title == tostring(page_title)
            and type(disk_data.structure) == "table"
            and age and age >= 0
            and age < STRUCTURE_CACHE_TTL
        then
            structure_cache:set(key, disk_data.structure)
            return disk_data.structure, nil
        end
    end
    local url = Wikisource.buildStructureUrl(page_title, site_id)
    local body, err, status = Http.getBody(url, wikiHttpOpts(PARSE_TIMEOUT))
    if not body or (status and status >= 400) then
        return nil, err or string.format("無法分析頁面結構（HTTP %s）", tostring(status))
    end
    local structure, parse_err = Wikisource.parsePageStructure(body, page_title, site_id)
    if structure then
        structure_cache:set(key, structure)
        local save_ok, save_body = pcall(JSON.encode, {
            saved_at = os.time(),
            site_id = site_id,
            page_title = tostring(page_title),
            structure = structure,
        })
        if save_ok and type(save_body) == "string" then
            IndexStore.writeCachedText(cache_rel, save_body)
        end
    end
    return structure, parse_err
end

function Wikisource.fetchSubpages(site_id, page_title)
    if not StringUtil.assertValidString(page_title) then
        return {}, nil
    end
    local url = Wikisource.buildPrefixSearchUrl(page_title, site_id or "wikibooks")
    local body, err, status = Http.getBody(url, wikiHttpOpts(SEARCH_TIMEOUT))
    if not body or (status and status >= 400) then
        return nil, err or string.format("無法取得子頁面清單（HTTP %s）", tostring(status))
    end
    return Wikisource.parsePrefixSearchResults(body, page_title, site_id or "wikibooks")
end

-- 分層 HTML 清洗：平層安全移除 script/style/noscript/註解/媒體/嵌入標籤、事件屬性與 <a> 外殼（絕不使用正則刪巢狀 div）
function Wikisource.cleanWikiHtml(raw_html)
    if type(raw_html) ~= "string" then
        return ""
    end
    local s = raw_html
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[Ss][Cc][Rr][Ii][Pp][Tt][^>]*>.-</[Ss][Cc][Rr][Ii][Pp][Tt]>", "")
    s = s:gsub("<[Ss][Tt][Yy][Ll][Ee][^>]*>.-</[Ss][Tt][Yy][Ll][Ee]>", "")
    s = s:gsub("<[Nn][Oo][Ss][Cc][Rr][Ii][Pp][Tt][^>]*>.-</[Nn][Oo][Ss][Cc][Rr][Ii][Pp][Tt]>", "")
    s = s:gsub("<[Ii][Mm][Gg][^>]*/?>", "")
    s = s:gsub("<[Ii][Ff][Rr][Aa][Mm][Ee][^>]*>.-</[Ii][Ff][Rr][Aa][Mm][Ee]>", "")
    s = s:gsub("<[Ii][Ff][Rr][Aa][Mm][Ee][^>]*/?>", "")
    s = s:gsub("<[Aa][Uu][Dd][Ii][Oo][^>]*>.-</[Aa][Uu][Dd][Ii][Oo]>", "")
    s = s:gsub("<[Aa][Uu][Dd][Ii][Oo][^>]*/?>", "")
    s = s:gsub("<[Vv][Ii][Dd][Ee][Oo][^>]*>.-</[Vv][Ii][Dd][Ee][Oo]>", "")
    s = s:gsub("<[Vv][Ii][Dd][Ee][Oo][^>]*/?>", "")
    s = s:gsub("<[Oo][Bb][Jj][Ee][Cc][Tt][^>]*>.-</[Oo][Bb][Jj][Ee][Cc][Tt]>", "")
    s = s:gsub("<[Oo][Bb][Jj][Ee][Cc][Tt][^>]*/?>", "")
    s = s:gsub("<[Ee][Mm][Bb][Ee][Dd][^>]*/?>", "")
    s = s:gsub("<[Ff][Oo][Rr][Mm][^>]*>.-</[Ff][Oo][Rr][Mm]>", "")
    s = s:gsub("<[Ff][Oo][Rr][Mm][^>]*/?>", "")
    s = s:gsub("<[Ss][Vv][Gg][^>]*>.-</[Ss][Vv][Gg]>", "")
    s = s:gsub("<[Ss][Vv][Gg][^>]*/?>", "")
    -- 剝除超連結外殼保留純文字，避免電子紙翻頁誤觸外部無效連結
    s = s:gsub("<[Aa]%s[^>]*>", "")
    s = s:gsub("<[Aa]>", "")
    s = s:gsub("</[Aa]>", "")
    -- 縱深防禦：移除殘留的內聯事件屬性（如 onclick="..." / onerror='...'）
    s = s:gsub('%s+[Oo][Nn][%a]+%s*=%s*"[^"]*"', "")
    s = s:gsub("%s+[Oo][Nn][%a]+%s*=%s*'[^']*'", "")
    s = s:gsub("%s+[Oo][Nn][%a]+%s*=%s*[^%s>]+", "")
    return StringUtil.trim(s)
end

function Wikisource.renderCleanHtml(site_or_id, page_title, raw_html, opts)
    opts = opts or {}
    local site = (type(site_or_id) == "table") and site_or_id or Wikisource.getSite(site_or_id)
    local title = StringUtil.assertValidString(opts.display_title) and StringUtil.stripTags(opts.display_title)
        or page_title
    local cleaned_body = Wikisource.cleanWikiHtml(raw_html)
    if cleaned_body == "" then
        return nil, "條目內容為空"
    end

    local source_url = opts.source_url or buildCanonicalUrl(site, page_title)
    local download_date = opts.download_date or os.date("%Y-%m-%d")
    local HtmlBook = require("kaijuan.util.htmlbook")

    return HtmlBook.renderArticleHtml({
        title = title,
        authors = site.name,
        article_source_title = site.name .. "（" .. site.domain .. "）",
        cover_brand = "維基開放書庫｜" .. site.name,
        cover_meta_lines = {
            "條目：" .. title,
            "來源：" .. site.name .. "（" .. site.domain .. "）",
            "下載日期：" .. download_date,
            "授權：" .. Wikisource.CC_LICENSE_LABEL,
        },
        source_line = string.format("條目：%s · 來源：%s（%s）", title, site.name, site.domain),
        footer_note = string.format("原始網址：%s · 下載日期：%s", source_url, download_date),
        license_line = "授權：" .. Wikisource.CC_LICENSE_LABEL,
        extra_css = Wikisource.WIKI_NOISE_CSS,
        body_html = cleaned_body,
    })
end

function Wikisource.parseParseResponse(body, site_id)
    local site = Wikisource.getSite(site_id)
    local ok, data = pcall(JSON.decode, body)
    if not ok or type(data) ~= "table" then
        return nil, nil, "無法解析" .. site.name .. "條目回應"
    end
    if type(data.error) == "table" then
        return nil, nil, tostring(data.error.info or data.error.code or "條目不存在")
    end
    local parsed = data.parse
    if type(parsed) ~= "table" or type(parsed.text) ~= "table" or not StringUtil.assertValidString(parsed.text["*"]) then
        return nil, nil, "條目內文為空或格式異常"
    end
    local display = StringUtil.assertValidString(parsed.displaytitle) and StringUtil.stripTags(parsed.displaytitle)
        or parsed.title
    return parsed.text["*"], display, nil
end

local function findCategoryTitle(cat_key)
    for __, cat in ipairs(Wikisource.BROWSE_CATEGORIES) do
        if cat.key == cat_key then
            return cat.title
        end
    end
    return cat_key:gsub("^cat:Category:", "")
end

local function wikisourceCategoryFolders()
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
    return folders
end

function Wikisource:browse(url)
    if not url or url == "" then
        local folders = {}
        for __, site in ipairs(Wikisource.WIKIMEDIA_SITES) do
            table.insert(folders, {
                id = "wiki_site_" .. site.id,
                title = site.name,
                summary = site.subtitle,
                url = "wikisource:site:" .. site.id,
                is_folder = true,
                wiki_site = site.id,
            })
        end
        return {
            title = "維基開放書庫",
            folders = folders,
            books = {},
            next_url = nil,
            wiki_site = nil,
        },
            nil
    end

    local sub_site_id, sub_rest = url:match("^wikisource:site:([%w_]+):(.+)$")
    if sub_site_id then
        local site = Wikisource.SITE_MAP[sub_site_id]
        if not site then
            return nil, "無效的維基站點路徑"
        end
        local cat_rest = sub_rest:match("^cat:(.+)$")
        if cat_rest then
            local category_title, cmcontinue = cat_rest:match("^(.-)|cont:(.+)$")
            if not category_title then
                category_title = cat_rest
                cmcontinue = nil
            end
            local script = Settings:getScript()
            local file_type = (site.export_mode == "clean_html") and "html" or preferredFormat()
            local cache_key = url .. "|" .. tostring(script) .. "|" .. tostring(file_type)
            local cached = category_cache:get(cache_key)
            if cached then
                return cached, nil
            end
            local api_url = Wikisource.buildCategoryUrl(category_title, cmcontinue, script, site.id)
            local body, err, status = Http.getBody(api_url, wikiHttpOpts(SEARCH_TIMEOUT))
            if not body or (status and status >= 400) then
                return nil, err or string.format("%s回應錯誤（HTTP %s）", site.name, tostring(status))
            end
            local books, parse_err, next_cont = Wikisource.parseCategoryResults(body, file_type, site.id)
            if not books then
                return nil, parse_err
            end
            local next_url = next_cont
                    and ("wikisource:site:" .. site.id .. ":cat:" .. category_title .. "|cont:" .. next_cont)
                or nil
            local cat_label = category_title:gsub("^Category:", "")
            local result = {
                title = site.name .. " · " .. cat_label,
                folders = {},
                books = books,
                next_url = next_url,
                wiki_site = site.id,
            }
            category_cache:set(cache_key, result)
            return result, nil
        end

        for __, cat in ipairs(site.categories or {}) do
            if cat.key == sub_rest and type(cat.items) == "table" then
                local books = {}
                for i, item in ipairs(cat.items) do
                    local id = site.id .. "_" .. cat.key .. "_" .. tostring(i)
                    table.insert(
                        books,
                        makeWikiBook(site, {
                            id = id,
                            page_title = item.title,
                            authors = site.name,
                            description = item.description,
                        }, id)
                    )
                end
                return {
                    title = site.name .. " · " .. cat.title,
                    folders = {},
                    books = books,
                    next_url = nil,
                    wiki_site = site.id,
                },
                    nil
            end
        end
        return nil, "無效的" .. site.name .. "分類路徑"
    end

    local site_id = url:match("^wikisource:site:([%w_]+)$")
    if site_id then
        local site = Wikisource.SITE_MAP[site_id]
        if not site then
            return nil, "無效的維基站點路徑"
        end
        if site.id == "wikisource" then
            return {
                title = "維基開放書庫 · 維基文庫",
                folders = wikisourceCategoryFolders(),
                books = {},
                next_url = nil,
                wiki_site = "wikisource",
            },
                nil
        end
        local folders = {}
        for __, cat in ipairs(site.categories or {}) do
            table.insert(folders, {
                id = site.id .. "_cat_" .. cat.key,
                title = cat.title,
                summary = cat.summary,
                url = "wikisource:site:" .. site.id .. ":" .. cat.key,
                is_folder = true,
                wiki_site = site.id,
            })
        end
        return {
            title = "維基開放書庫 · " .. site.name,
            folders = folders,
            books = {},
            next_url = nil,
            wiki_site = site.id,
        },
            nil
    end

    local file_type = preferredFormat()
    local curated_key = url:match("^wikisource:([%w_]+)$")
    local curated_list = curated_key and Wikisource.CURATED_LISTS[curated_key] or nil
    if curated_list then
        local ws_site = Wikisource.getSite("wikisource")
        local books = {}
        for i, item in ipairs(curated_list) do
            local id_prefix = (curated_key == "classics") and "ws_classic_" or ("ws_" .. curated_key .. "_")
            local id = id_prefix .. tostring(i)
            table.insert(
                books,
                makeWikiBook(ws_site, {
                    id = id,
                    page_title = item.title,
                    display_title = item.display_title or item.title,
                    authors = item.authors,
                    description = item.description,
                    file_type = file_type,
                }, id)
            )
        end
        return {
            title = "維基文庫 · " .. findCategoryTitle(curated_key),
            folders = {},
            books = books,
            next_url = nil,
            wiki_site = "wikisource",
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
    local body, err, status = Http.getBody(api_url, wikiHttpOpts(SEARCH_TIMEOUT))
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
        wiki_site = "wikisource",
    }
    category_cache:set(cache_key, result)
    return result, nil
end

function Wikisource:resolveDownload(book)
    local site = Wikisource.getSite(book and book.wiki_site or "wikisource")
    if site.export_mode ~= "wsexport" then
        return nil, site.name .. "僅支援離線潔淨 HTML 模式，不使用 WS Export"
    end
    local page_title = book.page_title or book.display_title or book.title
    if not StringUtil.assertValidString(page_title) then
        return nil, "缺少維基文庫條目標題"
    end
    local file_type = (book.file_type == "txt") and "txt" or "epub"
    local url = Wikisource.buildExportUrl(page_title, file_type)
    return url, nil, {
        timeout = EXPORT_TIMEOUT,
        file_type = file_type,
        user_agent = Wikisource.getUserAgent(),
    }
end

function Wikisource:saveBook(book, dest_path, part_path, opts)
    opts = opts or {}
    local site = Wikisource.getSite(book and book.wiki_site or "wikisource")
    if site.export_mode ~= "clean_html" then
        return nil, "此站點不支援離線 HTML 轉存模式"
    end
    local page_title = book.page_title or book.display_title or book.title
    if not StringUtil.assertValidString(page_title) then
        return nil, "缺少條目標題"
    end

    local parse_url = Wikisource.buildParseUrl(page_title, site.id)
    local body, err, status = Http.getBody(parse_url, wikiHttpOpts(PARSE_TIMEOUT))
    if not body or (status and status >= 400) then
        return nil, err or string.format("%s回應錯誤（HTTP %s）", site.name, tostring(status))
    end

    local raw_html, parsed_title, parse_err = Wikisource.parseParseResponse(body, site.id)
    if not raw_html then
        return nil, parse_err
    end

    local html, render_err = Wikisource.renderCleanHtml(site, page_title, raw_html, {
        display_title = parsed_title or page_title,
        source_url = book.source_url,
    })
    if not html then
        return nil, render_err
    end

    return Http.saveContent(html, dest_path, {
        file_type = "html",
        part_path = part_path,
        overwrite = opts.overwrite == true,
    })
end

return Wikisource
