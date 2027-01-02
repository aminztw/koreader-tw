<div align="center">

# KOReader TW

**打開閱讀器，回到台灣紙本書的呼吸。**

給 Kindle、Kobo、BOOX 與 HyRead 的繁中版 KOReader。<br />
直排標點置中、18 款免費字體、教育部直排辭典、離線大千注音與免費中文文獻庫——<br />
**一條線都不用接，連上 Wi-Fi，全部到位。**

[![Release](https://img.shields.io/github/v/release/aminztw/koreader-tw?label=Release&style=flat-square&color=2f363d)](https://github.com/aminztw/koreader-tw/releases/latest)
[![Platforms](https://img.shields.io/badge/Platforms-Kindle%20%7C%20Kobo%20%7C%20Android%20%7C%20PocketBook-586069?style=flat-square)](#快速安裝)
[![License](https://img.shields.io/badge/License-AGPL--3.0-586069?style=flat-square)](COPYING)

[⬇️ 下載穩定版](https://github.com/aminztw/koreader-tw/releases/latest) · [🚀 三分鐘開讀](#快速安裝) · [📖 五個閱讀瞬間](#五個閱讀瞬間) · [🔄 線上更新](#線上更新) · [❓ 常見疑問](#常見問題與回報) · [🛠️ 完整安裝指南](doc/INSTALL.md) · [🌐 English](#english)

<br />

<img src="doc/screenshots/zh-tw-hero.png" width="880" alt="KOReader TW 實機畫面：繁中直排、開卷文獻庫與教育部直排辭典" />

</div>

---

原版 KOReader 功能很強大，只是對台灣讀者來說，總少了最後幾哩路：要自己傳中文字體、轉教育部辭典、想辦法裝注音、還要研究直排標點怎麼轉正。

**KOReader TW 把這些準備工作一次做完。** 順著你打開一本書的五個瞬間，看看它怎麼安靜地把閱讀這件事還給你。

<a id="五個閱讀瞬間"></a>
## 一、翻開書，先對上紙本的節奏

中文與日文小說，還是由右往左、由上而下最順眼。

- **台灣標點乖乖置中**：直排中文時 `、。，．：；` 自動置中，引號『』、書名號《》與破折號各自轉正；日文書維持原樣，每本書也可單獨開關。
- **英數縱中橫**：`5G`、`3D`、`AI` 與第 `12` 章自動合排成一格，長句英文維持橫向旋轉，不用手動改樣式表。
- **輕點左上角 1 秒切換**：原生直排書自動直排；橫排書點一下左上角就能在橫直之間來回切換，而且每本書會記得你的習慣。
- **漫畫右往左翻**：帶方向標記的 EPUB／CBZ／CBR／CBT 自動套用，其餘也能在手勢設定一鍵切換。

<p align="center">
  <img src="doc/screenshots/zh-tw-vertical.png" width="280" alt="繁中直排、台灣標點置中與英數縱中橫實機截圖" />
</p>

## 二、換一套字，像換一種紙張——連簡體書也能一秒變繁體

字體是電子書的紙張。內建 **Noto Sans CJK TC** 開箱即清晰，連上 Wi-Fi 還能直接挑 **18 款免費開源字體**，裝完當場試讀，並預設與 Kindle／Kobo 原廠書櫃共用空間、不佔兩份容量。

### 簡體電子書，不用轉檔直接變繁體

收到簡體小說不想開電腦轉碼？套上內建的 **簡轉繁字型**（共有 8 款可選），原本的 `头发 / 软件 / 鼠标 / 屏幕 / 视频`，翻頁當下立刻化作熟悉的繁體中文與台灣用語。

| 原樣簡體書（未套簡轉繁） | 套用「白鷺楷（-TW）」即時轉繁體與台灣用語 |
| :---: | :---: |
| <img src="doc/screenshots/zh-tw-s2t-before.png" width="260" alt="簡體電子書原始顯示畫面" /> | <img src="doc/screenshots/zh-tw-s2t-after.png" width="260" alt="套用白鷺楷（-TW）後即時顯示繁體中文與台灣用語" /> |

*(支援多字詞彙連字的 `-TW` 台灣用語版與 `888` 系列，在本版 KOReader TW 的橫排與直排模式皆已完美渲染不疊字；若偏好保留原書詞彙，詳情頁也提供 `-T`／標準字形版自由切換。)*

### 同一首詩，六種紙本表情

| <img src="doc/screenshots/font-genryu.png" width="220" alt="源流明體實書樣張" /> | <img src="doc/screenshots/font-bailukai.png" width="220" alt="白鷺楷實書樣張" /> | <img src="doc/screenshots/font-notosans.png" width="220" alt="Noto Sans CJK TC 實書樣張" /> |
| :---: | :---: | :---: |
| **源流明體（TW）**<br />純繁紙本明體・長篇小說 | **白鷺楷（簡轉繁）**<br />紮實楷書・散文與簡體書 | **Noto Sans CJK TC**<br />開箱內建・現代清晰黑體 |
| <img src="doc/screenshots/font-chenyu.png" width="220" alt="辰宇落雁體實書樣張" /> | <img src="doc/screenshots/font-twkai.png" width="220" alt="全字庫正楷體實書樣張" /> | <img src="doc/screenshots/font-bpmf.png" width="220" alt="字嗨注音標楷實書樣張" /> |
| **辰宇落雁體**<br />台灣原創鋼筆手寫・詩集 | **全字庫正楷（CNS 11643）**<br />官方正字・可加裝 Ext-B 補字包 | **字嗨注音標楷**<br />課本筆順附注音・親子共讀 |

> **給孩子與古籍讀者**：親子共讀直接套上 4 款注音字型之一，還沒認得的字看旁邊就能念；讀古籍、佛典或族譜遇上罕見字方塊，還能一鍵替全字庫正宋／正楷加裝 **Ext-B 補字包**（自動設為備援字型，不覆蓋原本字體）。

<details>
<summary>看看內建「繁中字型管理」介面</summary>

| <img src="doc/screenshots/zh-tw-tcfontman-home.png" width="240" alt="繁中字型管理主畫面" /> | <img src="doc/screenshots/zh-tw-tcfontman-detail.png" width="240" alt="繁中字型管理詳情與即時試讀" /> |
| :---: | :---: |
| **大字卡片分類篩選**<br />從 `工具 → 繁中字型管理` 開啟 | **裝好當場試讀**<br />不用跳出去開書就能看效果 |

</details>

## 三、遇見生字不打斷閱讀，連辭典都是直排的

從 `搜尋 → 隨身辭典`、閱讀反白選單或手勢就能喚出全螢幕辭典。連上 Wi-Fi 一鍵下載《重編（萌典）》、《簡編本》、《成語典》、《小字典》四部教育部官方辭典，支援繁簡互通、異體字、兒化音與英文詞形還原（`running → run`）。

**更特別的是：讀直排書時，辭典也能一鍵切換直排**——注音聲調貼在韻母右側，由右往左翻頁。下載完的字典還能一鍵同步到 **Kobo** 原生書櫃，或匯出給 **BOOX、HyRead** 原生系統共用。

| <img src="doc/screenshots/zh-tw-pocket-dictionary.png" width="220" alt="隨身辭典橫排釋義" /> | <img src="doc/screenshots/zh-tw-pocket-dictionary-vertical.png" width="220" alt="教育部辭典直排模式" /> | <img src="doc/screenshots/zh-tw-pocket-dictionary-manage.png" width="220" alt="管理字典與四部教育部辭典下載頁" /> |
| :---: | :---: | :---: |
| **橫排釋義**<br />查詢「圖書館」與注音拼音 | **直排釋義**<br />聲調靠右、由右至左翻頁 | **一鍵安裝四部官方辭典**<br />裝完離線查、可同步原生系統 |

## 四、寫筆記、找段落，終於不用再拼拼音

在閱讀器上查書、寫筆記，打自己習慣的注音就好。內建 **離線大千注音鍵盤（ㄅ）**，不用連網就能流暢選字、記住常用詞彙；密碼與數字欄位會自動切回英文。

- **首排上滑打數字、右側滑動打全形標點**，打錯聲韻調直接覆寫。
- 空白鍵旁一鍵切換 **`繁 / 简`**，查簡體書名也不必換鍵盤。

<p align="center">
  <img src="doc/screenshots/zh-tw-zhuyin.png" width="260" alt="離線大千注音鍵盤與繁簡切換實機截圖" />
</p>

## 五、讀完這本，下一座圖書館就在手邊

想找下一本書，不用再打開電腦接線。從 `搜尋 → 開卷文獻庫` 連上 Wi-Fi，就能瀏覽多座免費合法中文書源：臺灣政府書庫（故宮展覽、古蹟導覽、臺北市出版品）、中研院**開放博物館**、**國家文化記憶庫**、全國法規資料庫、考選部歷屆試題、維基開放書庫、寶島書庫、古騰堡中文書庫、公開數位圖書館與**宗教經典書庫**（CBETA、道教、聖經與古蘭經），書源會持續擴充。

- **繁簡雙向搜尋＋免打字分類快篩**：查 `紅樓夢` 或 `红楼梦` 都會同時比對去重，已下載書目自動標記 `✓ 已下載`。
- **同關鍵字快速重搜**：10 分鐘內重複同一搜尋會直接使用結果，書源、繁簡設定變更或點「更新本地索引」後會重新查詢。
- **維基目錄可逐篇閱讀**：唐詩選集、古文選本或版本索引會先顯示「逐篇瀏覽／選擇版本」，不再把只有目錄連結的主頁誤當成完整 EPUB；已是完整書頁的作品仍整本下載。
- **離線潔淨排版**：展覽、法規與佛典自動轉成直橫排通用的**純 CSS 書封與潔淨 HTML**，沒有廣告、側邊欄與雜亂樣式。
- **支援自家私人書庫**：也能連接家裡的 **Calibre／Calibre-Web／Kavita／Komga** OPDS 書庫。

| <img src="doc/screenshots/zh-tw-kaijuan-browse.png" width="220" alt="開卷文獻庫逛書架彩色頁面" /> | <img src="doc/screenshots/zh-tw-kaijuan-openmuseum.png" width="220" alt="開放博物館主題展示與快篩" /> | <img src="doc/screenshots/zh-tw-kaijuan-cover.png" width="220" alt="純 CSS 直排離線書封" /> |
| :---: | :---: | :---: |
| **逛書架**<br />持續擴充的合法中文書源 | **開放博物館**<br />中研院特展與免打字快篩 | **純 CSS 離線書封**<br />潔淨直排閱讀、清楚標示授權 |

## 黑白極致銳利，彩機自動上色

所有介面都在電子紙上重新調校：在黑白 Kindle／Kobo 上維持 **100% 純淨高對比**；在 **Kaleido 3 彩色電子紙**（如 HyRead Gaze Pro XC、Kobo Libra Colour、BOOX Note Air C）上則會自動啟用專屬主題色條與柔和狀態標籤，也可以在設定裡一鍵切回純黑白模式。

---

<a id="快速安裝"></a>
## 選你的裝置，三分鐘開讀

| 裝置 | 最快裝法 | 完整說明 |
| --- | --- | --- |
| **Kindle** | 越獄（[Véra 教學](https://github.com/aminztw/vera-tw)）→ 開 **kTerm** 跑下方一行指令 | [Kindle 安裝與離線方式](doc/INSTALL.md#kindle-安裝) |
| **Kobo** | 不用越獄，接電腦 USB 跑下方一行指令 | [Kobo 安裝與防消失修復](doc/INSTALL.md#kobo-安裝) |
| **Android / BOOX / HyRead** | 到 [Releases](https://github.com/aminztw/koreader-tw/releases/latest) 下載 `arm64` 或 32 位元 APK | [Android 與簽章提醒](doc/INSTALL.md#android-與其他裝置) |
| **其他閱讀器** | PocketBook、Cervantes、reMarkable 依機型下載 ZIP | [完整機型對照表](doc/INSTALL.md#完整機型與安裝包對照表) |

**Kindle（kTerm）一行安裝：**

```sh
curl -fL https://aminztw.github.io/ko | sh
```

**Kobo（接 USB 後）一行安裝：**

```sh
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.sh | sh
```

```powershell
# Windows PowerShell
irm https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.ps1 | iex
```

> [!TIP]
> Kobo 已先內建修正 **4.45 / 4.46 藍牙離開掉選單**與 **MTK 機型冷啟動 Wi-Fi 重開機**問題；其他平台細節、KPM 套件來源與手動安裝見 **[完整安裝指南 `doc/INSTALL.md`](doc/INSTALL.md)**。

<a id="線上更新"></a>
## 線上更新

已在使用本分支者，直接從閱讀器選單「**更新 → 檢查更新**」升級即可，免重裝、保留所有書籍與設定。頻道切換、從原版遷移或舊版 zsync 單檔遷移請見 [線上更新與舊版遷移](doc/INSTALL.md#線上更新與舊版遷移)。

## 獨立外掛（給原版 KOReader 使用者）

以下四支外掛已全數內建於 KOReader TW；若你仍使用原版 KOReader，也能單獨安裝：

| 外掛 | 簡介 | 狀態 |
| --- | --- | --- |
| [bopomofo.koplugin](https://github.com/aminztw/bopomofo.koplugin) | 離線大千注音鍵盤，支援繁簡切換與選字記憶 | 本分支已內建 |
| [pocketdictionary.koplugin](https://github.com/aminztw/pocketdictionary.koplugin) | 離線教育部與多語辭典，支援直排模式與原生書櫃同步 | 已內建；獨立版支援外掛內更新 |
| [tcfontman.koplugin](https://github.com/aminztw/tcfontman.koplugin) | 連 Wi-Fi 下載 18 款繁中、簡轉繁、注音與全字庫字型 | 本分支已內建 |
| [kaijuan.koplugin](https://github.com/aminztw/kaijuan.koplugin) | 開卷文獻庫：持續擴充的免費合法中文書源與私人 OPDS 書庫 | 本分支已內建 |

<a id="常見問題與回報"></a>
## 常見疑問

<details>
<summary>裝完後會影響原本的書、進度或原廠書櫃嗎？</summary>

不會。一鍵安裝與線上更新都會保留原有書籍與設定；Kindle／Kobo 的字型與辭典甚至可以和原廠書櫃共用。
</details>

<details>
<summary>Kobo 系統自動更新後，啟動選單不見了怎麼辦？</summary>

只要接上電腦跑一次修復指令（`--repair-only`／`-RepairOnly`）即可立刻恢復，原本的 KOReader 與閱讀紀錄都不會消失，詳見 [Kobo 安裝與修復](doc/INSTALL.md#kobo-安裝)。
</details>

<details>
<summary>從舊版或原版升級，沒看到注音鍵盤或左上角直排手勢？</summary>

升級會尊重並保留你的舊設定。到「裝置 → 鍵盤 → 鍵盤配置」選「中文（注音） (ㄅ)」，並在「手勢管理員 → 點擊角落 → 左上角」加入「切換直排閱讀」即可。
</details>

<details>
<summary>直排書的標點符號還是橫著躺？</summary>

確認字型有支援 `vert`/`vrt2`（例如內建的 **Noto Sans CJK TC** 或 `tcfontman` 裡的源流明體／全字庫），並把「字距調整」保持在「最佳」。
</details>

<details>
<summary>Android 裝新版時提示簽章不同、無法覆蓋？</summary>

代表原本安裝的是原版或不同簽章版本；請先備份設定與資料，解除安裝舊版後再裝新 APK。
</details>

<details>
<summary>想回報問題或查看進階除錯？</summary>

更多排解對照表見 [進階設定與疑難排解](doc/INSTALL.md#進階設定與疑難排解)。回報問題請附上裝置型號、韌體與 KOReader 版本及重現步驟：[前往 Issues](https://github.com/aminztw/koreader-tw/issues)。
</details>

---

<p align="center">
  <em>好的閱讀器不該刷存在感——它只需要安靜地把字排好、把字典備妥、把下一本書留在手邊。</em><br />
  <strong>裝好之後，就忘記這些設定吧。專心讀書。</strong>
</p>

## 致謝與上游專案

本分支建立於 [KOReader](https://github.com/koreader/koreader) 與 [m-tky/koreader-tategumi](https://github.com/m-tky/koreader-tategumi) 的基礎之上，並持續追蹤上游更新。若遇到本分支專屬的問題，請回報至[本專案 Issues](https://github.com/aminztw/koreader-tw/issues)，避免打擾上游維護者。版本異動見[繁中更新紀錄](CHANGELOG.zh-TW.md)。

**授權說明**：本專案與四支內建繁中子外掛程式碼皆採 **GNU AGPLv3** 授權（見 [`COPYING`](COPYING) 與各外掛目錄內 `LICENSE`）；OpenCC 轉換表採 Apache 2.0，字型、教育部辭典與各開放書源內容則依其原始授權（SIL OFL、OGDL-TW-1.0、CC BY-ND 3.0 TW 等）分開適用。

---

<a id="english"></a>
## 🌐 English

**KOReader TW** brings a cohesive, ready-to-read Traditional Chinese experience to Kindle, Kobo, BOOX, HyRead, and PocketBook—no cables, font hunting, or manual dictionary conversion required.

- **Paper-like vertical reading**: Traditional Chinese (`zh-TW`) default UI with **Noto Sans CJK TC**, vertical EPUB (`writing-mode: vertical-rl`) with Taiwan centered punctuation (`vert`/`vrt2`), automatic tate-chu-yoko (`5G`, `3D`, `12`), one-tap top-left H/V toggle, and right-to-left manga order.
- **Bundled ecosystem**:
  - [tcfontman.koplugin](https://github.com/aminztw/tcfontman.koplugin) — Wi-Fi catalog of **18 free open-source fonts** (including live S2T conversion fonts, GenRyuMin 2 TW, CNS 11643 TW-Sung/TW-Kai with Ext-B fallback packs, and Bopomofo kids fonts).
  - [pocketdictionary.koplugin](https://github.com/aminztw/pocketdictionary.koplugin) — One-tap downloads of 4 official MOE dictionaries with **vertical lookup layout** on KOReader TW and native Kobo/BOOX/HyRead dictionary sync.
  - [bopomofo.koplugin](https://github.com/aminztw/bopomofo.koplugin) — Offline Daqian Bopomofo keyboard with instant Traditional/Simplified toggle and word memory.
  - [kaijuan.koplugin](https://github.com/aminztw/kaijuan.koplugin) — A growing collection of free legal Chinese catalogs (Taiwan Gov Library, Academia Sinica Open Museum, Taiwan Cultural Memory Bank, MOJ Laws, MOEX past exams, Wikimedia, epub.tw, Gutenberg, Internet Archive, and religious classics) with clean pure-CSS offline covers plus private OPDS support.
- **Color & B&W tuned**: Crisp pure black-and-white on monochrome e-ink; subtle Kaleido 3 color accents automatically enabled on color panels (toggleable back to B&W).
- **Links**: [Latest stable](https://github.com/aminztw/koreader-tw/releases/latest) · [Development (nightly)](https://github.com/aminztw/koreader-tw/releases/tag/nightly) · [Install guide (zh-TW)](doc/INSTALL.md) · [Changelog (zh-TW)](CHANGELOG.zh-TW.md) · [Issues](https://github.com/aminztw/koreader-tw/issues)
- **Upstream**: Core vertical rendering is tracked from [m-tky/koreader-tategumi](https://github.com/m-tky/koreader-tategumi) and [KOReader](https://github.com/koreader/koreader). Please file fork-specific issues here.
- **License**: **GNU AGPLv3** for KOReader TW and all four bundled plugins ([`COPYING`](COPYING)); OpenCC data (Apache 2.0), fonts, MOE dictionaries, and catalog contents remain under their respective upstream licenses.
