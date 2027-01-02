# KOReader-TW 更新紀錄

繁體中文版依版號由新到舊排列。日期以台灣時間為準，正式版採用 GitHub 發布日期，僅有 Git 標籤的版本採用標籤日期。[下載最新正式版](https://github.com/aminztw/koreader-tw/releases/latest)。

## 未發行（開發版）

## v2027.01.02-zh_TW（2027-01-02）

- 改善繁中直排縱中橫：恢復自動縱中橫預設啟用，新增逐書選項，並同步上游與 `crengine` 修正縱排括號間距及數字置中。
- 新增 Kobo 原生教育部辭典注音支援：Kobo 專用 DictHTML 套件只為注音欄位指定 Noto Sans CJK TC；安裝時若 Kobo 尚無此字型，會嘗試從 KOReader 內建字型複製到 Kobo `fonts/`。字型缺少或複製失敗不會阻擋字典安裝，並會提示注音可能無法顯示。
- 同步內建外掛 `pocketdictionary.koplugin` 至 `v1.5.11`：Kobo 原生注音字典套件採欄位限定字型樣式，安裝時非阻斷式準備 Noto Sans CJK TC；已於 Kobo 韌體 `4.46.23852` 驗證書內查詞與全螢幕字典均可顯示注音。
- 調整繁中新閱讀設定：介面語言為繁中且未設定全域閱讀字型時，自動採用內建 `Noto Sans CJK TC`，不覆蓋使用者既有字型；來源只標示泛稱 `zh` 的 EPUB／HTML 會採用 `zh-TW` 排版規則，明確標示 `zh-Hans` 的簡體內容仍保留簡中規則。
- 同步內建外掛 `pocketdictionary.koplugin` 至 `v1.5.10`：修正官方辭典分頁底部裁切與卡片高度，讓第一頁穩定顯示 5 本辭典，補強教育部台語／客語辭典的 CJK Ext-B 罕字 fallback，並加深已安裝辭典卡片框線。
- 同步內建外掛 `tcfontman.koplugin` 至 `v1.2.8`：修復黑白電子紙安裝／更新按鈕圓角黑角，統一為淺灰底、黑框黑字，改善篩選與分頁選中樣式，並記錄 CNS 11643 全字庫字型來源版本。
- 同步內建外掛 `kaijuan.koplugin` 至 `v1.8.3`：修復黑白電子紙下載按鈕圓角黑角，改用淺灰底、黑框黑字，彩色螢幕配色維持原樣。
- 同步內建外掛 `kaijuan.koplugin` 至 `v1.8.2`：新增宗教經典書庫、國家文化記憶庫與外掛本體原子 OTA 更新；相同搜尋 10 分鐘內重複使用結果，完整寶島書庫目錄快取 6 小時；更新本地索引會清除兩種快取。維基文庫目錄／版本頁會自動提供「逐篇瀏覽／選擇版本」，例如《唐詩三百首》可逐首匯出，完整標記 `edition=yes` 的書仍整本下載。索引 workflow 會保留成功產出的書源、阻擋筆數驟減超過 10% 的縮水索引，且不再因只有 `generated_at` 變動而建立空提交。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2027.01.02-zh_TW)

## v2026.12.31-zh_TW（2026-12-31）

- 修復 `crengine` CJK 多字 OpenType 簡轉繁連寫群組切分問題（`base` 升級至 `02697002`／`crengine` `f5ff812f`）：修正 `BailuKai-TW`、`FanWunMing-TW`、`FanWunHak-TW`、`888LXGW` 等多字詞轉換字型在直排與橫排下的字元重疊與間距異常。
- 同步內建外掛 `pocketdictionary.koplugin` 至 `v1.5.5`（同步自 [aminztw/pocketdictionary.koplugin](https://github.com/aminztw/pocketdictionary.koplugin)）：修復 Android 裝置透過 `sdcv` 橋接只查詢首個候選詞的問題（改為優先透過 `rawSdcv` 一次查詢繁簡轉換、異體字、兒化音與英文詞形還原等所有候選詞），設定頁與使用指南改為分頁避免底部裁切，修復設定頁更新器子程序呼叫，並統一授權標示為 **GNU AGPLv3**。
- 同步內建外掛 `tcfontman.koplugin` 至 `v1.2.6`（同步自 [aminztw/tcfontman.koplugin](https://github.com/aminztw/tcfontman.koplugin)）：新增**源流明體（`GenRyuMin 2 TW`）**與國發會 **CNS 11643 全字庫正宋體／正楷體**（含可選 **Ext-B** 古籍罕字 `fallback_font` 補字包），改版為全螢幕卡片化設定頁，更新簡轉繁多字連寫（`-TW`）與穩定通用版（`-T`）相容提示，並改採 **GNU AGPLv3** 授權。
- 同步內建外掛 `kaijuan.koplugin` 至 `v1.6.5`（同步自 [aminztw/kaijuan.koplugin](https://github.com/aminztw/kaijuan.koplugin)）：新增中研院**開放博物館**、考選部歷屆試題近五年免打字年度快篩與考名精簡、逛書架「**☆ 常逛**」捷徑與「**↺ 上次瀏覽**」、精簡書架頂欄與一鍵回首頁／書源頂層、7 天本地索引更新提示、設定頁分頁防底部裁切，並改採 **GNU AGPLv3** 授權（明確區分書源資料原始授權）。
- 全生態系統一採用 **GNU AGPLv3** 授權（主專案與四支內建外掛程式碼皆一致；OpenCC、字型、教育部辭典與外部書源內容仍依各自原始授權適用），並於各獨立外掛主頁補齊「KOReader TW 繁中閱讀外掛家族」互導區塊。
- 強化安裝與自動化安全性：為 Kindle、Kobo 與 KPM 安裝腳本補齊 HTTPS 強制檢查、SHA-256 校驗與 NickelMenu 版本釘選，並將發佈與同步 GitHub Actions 釘選至不可變 commit SHA。
- 全面翻新文件與展示：改寫主頁 `README.md`、拆分獨立安裝指南 `doc/INSTALL.md`，並換上 HyRead Gaze Pro XC 彩色電子紙實機截圖與主視覺合圖。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.31-zh_TW)

## v2026.12.29-zh_TW（2026-12-29）

- 同步內建外掛 `kaijuan.koplugin` 至 `v1.4.2`（同步自 [aminztw/kaijuan.koplugin](https://github.com/aminztw/kaijuan.koplugin)）：更名為「開卷文獻庫」，新增**全國法規資料庫**與 **CBETA 中華電子佛典**書源、放寬臺灣政府書庫索引上限至 504 筆並新增探索分類免打字快篩列、動態顯示內建書源數與更新新手指南；同步更新實機截圖、`README.md`、Issue 模板、繁中翻譯、`.luacheckrc` 規則與單元測試。
- 同步上游 `m-tky/koreader-tategumi`（PR #114 / `5983038b8`）與 `m-tky/koreader-base`（PR #54 / `18dab584`）：涵蓋 `DocSettings` 側檔資料載入安全性修正、CoverBrowser 快取資料庫免載入記憶體壓縮與關閉競態修正、Statistics／VocabBuilder WAL checkpoint、SSH 外掛自訂繫結 IP（並補齊 3 條繁中翻譯）、PocketBook 前光與閒置 Wi-Fi 修正、`lunasvg`/`blitbuffer` 修正與 `dropbear`/`tesseract`/`sdl3`/`djvulibre`/`libjpeg-turbo` 底層升級；同時修正 `CHANGELOG.zh-TW.md` 舊版錨點連結。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.29-zh_TW)

## v2026.12.27-zh_TW（2026-12-27）

- 內建開卷書房外掛 `kaijuan.koplugin`（同步自 [aminztw/kaijuan.koplugin](https://github.com/aminztw/kaijuan.koplugin) `v1.1.0`）：可從「搜尋 → 開卷書房」連 Wi-Fi 搜尋、逛書架與下載臺灣政府書庫（`data.gov.tw`／`data.boch.gov.tw` 政府出版品、博物館特展與全臺古蹟文資導覽，含長書單子分類、電子紙免打字快篩與 7 大探索主題）、寶島書庫（epub.tw）、維基文庫、古騰堡中文書庫與公開數位圖書館等五大免費合法中文書源，也支援連接自家 Calibre／Calibre-Web／Kavita／Komga 私人 OPDS 書庫、繁簡雙向自動搜尋與書架本地過濾、依高度動態分頁排版、已下載標記、空間預檢、點螢幕取消下載、Kobo 無 `curl` 相容、最近下載續讀與外掛版本檢查；同步補齊同步腳本、自動同步工作流程、單元測試與說明文件。
- 同步內建繁中字型管理外掛至 `tcfontman.koplugin` `v1.0.1`：於 Kobo 共用模式新增 TTF／OTF 英文家族名稱解析（`readFontFamilyName`），並在安裝完成訊息、納入既有字型提示與詳情頁顯示 Kobo 原生「Aa 字型」選單英文名稱。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.27-zh_TW)

## v2026.12.26-zh_TW（2026-12-26）

- 內建繁中字型管理外掛 `tcfontman.koplugin`（同步自 [aminztw/tcfontman.koplugin](https://github.com/aminztw/tcfontman.koplugin) `v1.0.0`）：可從「工具 → 繁中字型管理」連 Wi-Fi 下載並校驗 15 款免費開源字體（含簡轉繁、純繁體與注音字體，裝好可當場試讀，並支援與 Kindle／Kobo 原廠書櫃共用或改存 KOReader 專用資料夾），同步補齊同步腳本、自動同步工作流程與單元測試。
- 同步內建隨身辭典外掛至 `pocketdictionary.koplugin` `v1.4.0`（下載流程改為 `curl`／`wget` 退回鏈、磁碟空間預檢與 E-Ink 原地進度條，並支援 `v1.3.0+` 外掛內線上更新與修正語系檔重複鍵）。
- 同步內建注音鍵盤外掛至 `bopomofo.koplugin` `v2.0.3`（補齊 `_meta.lua` 版號與 `plugin-manifest.json` 發布清單）。
- 改版主頁 `README.md`（精簡新手導覽、補上繁中字型管理截圖與 [Véra 繁中越獄教學](https://github.com/aminztw/vera-tw) 連結），並將直排排版輔助程式獨立為 `readertypeset_tw.lua`、共用正式版／測試版 OTA 建置流程與新增每日自動同步內建外掛 PR 工作流程。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.26-zh_TW)

## v2026.12.24-zh_TW（2026-12-24）

- 修正 Kobo MediaTek（MTK）機型（Clara Colour／Clara BW／Libra Colour／Elipsa 2E，`wlan_drv_gen4m`）在重開機後未先於原生介面開啟 Wi-Fi 時，從 KOReader 冷啟動 Wi-Fi 觸發 kernel panic 重開機的問題：於 `platform/kobo/enable-wifi.sh` 自動檢查並安全啟動 `wmt_loader`／`wmt_launcher`（以 `/` 為工作目錄避免阻礙 USB 掛載）並加上節點保護判斷。
- 修正於「隨身辭典」下載、複製、刪除或重新整理字典後，KOReader 原生「搜尋 → 字典設定 → 管理字典」未即時重掃 `data/dict/` 快取、需重啟才看得到新字典的問題（新增 `RefreshDictionaries` 事件連動刷新）。
- 新增台灣繁體中文「直排標點置中」模式（`crengine` 支援 `-cr-hint: centered-vert-punct` 與 OpenType `vert`／`vrt2` 優先替換）：將 `、。，．：；` 以全形字格垂直與水平置中排版（支援繁中字型原生置中指標，並對非繁中／日文字型自動置中補位）；繁中介面開啟非日文書與繁中標記書籍預設啟用、日文書維持日文靠右上排版，並可在「文件設定 → 直排標點置中」依書切換。
- 內建獨立離線辭典外掛 `pocketdictionary.koplugin`（同步自 [aminztw/pocketdictionary.koplugin](https://github.com/aminztw/pocketdictionary.koplugin) `v1.2.0`），支援全螢幕查詞、一鍵下載教育部官方辭典、離線繁簡／異體字／兒化音與英文詞形還原，並整合 **Kobo 原生字典**（一鍵下載 `.kobo/custom-dict/dicthtml-TW.zip` 免改設定檔、免補丁，且含離線 Wi-Fi 防呆避免重開機）與 **Android 原生 StarDict 字典匯出**（BOOX `/storage/emulated/0/dicts`、HyRead `/storage/emulated/0/Dict` 及可選 `.dict.dz` 解壓），同時新增同步腳本與單元測試；若先前曾手動安裝舊版 `zhdict.koplugin/`，請刪除舊資料夾 `plugins/zhdict.koplugin/`。
- 同步內建注音外掛至 `bopomofo.koplugin` `v2.0.2`（強化 Android 鍵盤組字防呆與清理），修正 MuPDF 連續 `<ruby>` 注音換行與 `crengine` 直排嵌套容器軸向解析，並補強正式版／測試版 CI 重試、草稿說明擷取與本機測試腳本。
- 專案倉庫更名為 `aminztw/koreader-tw`，並將繁體中文安裝指南直接整合至主頁 `README.md`；同步更新 OTA、KPM-TW、安裝腳本與文件連結（既有的 Kindle `kpm-tw` 使用者若更新套件來源失敗，請重新執行 `curl -fL https://aminztw.github.io/kpm | sh`）。
- 內建 CJK 字型替換為同源的 `NotoSansCJKtc-Regular.otf`（`Noto Sans CJK TC` `v2.004`），幾乎不增加安裝包體積，全新安裝預設套用並自動遷移舊版 `Noto Sans CJK SC` 設定，同時涵蓋介面、直排 EPUB、PDF／字典與 Kobo USBMS。
- 補齊書籤瀏覽器與新聞下載器 26 條繁體中文翻譯；繁中 `.mo` 詞庫改於建置時由 `.po` 即時編譯。
- 將直排效能最佳化直接納入 `crengine` 原始碼，使測試版、單元測試與正式版全平台使用一致引擎，並將 CRE 磁碟排版快取上限恢復為預設 64 MB。
- 對齊上游 `platform/android/luajit-launcher` 子模組版本，移除重複的舊版建置工作流程與未使用死碼，並精簡 `Push / PR` CI 矩陣至模擬器與實際發佈平台。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.24-zh_TW)

## v2026.12.19-zh_TW（2026-12-19）

- 內建注音外掛更名為 `bopomofo.koplugin`（同步自獨立外掛 [aminztw/bopomofo.koplugin](https://github.com/aminztw/bopomofo.koplugin) `v2.0.1`），鍵盤識別碼改為 `zh_TW_bopomofo`，並自動遷移舊版 `zh_TW_zhuyin` 設定與選字記憶；若從 `v2026.12.18-zh_TW` 覆蓋升級，請刪除舊資料夾 `plugins/zhuyin.koplugin/`。
- 強化注音輸入體驗與反應速度：新增同音節內同位修正（打錯聲母／介音／韻母／聲調可直接覆寫）、多音節漸進選字、首排上滑輸入數字（含鍵面提示）與 `，`／`。` 滑動常用全形標點，並最佳化候選查詢、詞彙快取與畫面重繪效能。
- 更新繁中說明文件、注音鍵盤模擬器截圖與注音單元測試。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.19-zh_TW)

## v2026.12.18-zh_TW（2026-12-18）

- 注音輸入法改為內建外掛 `zhuyin.koplugin`（同步自獨立外掛 [aminztw/zhuyin.koplugin](https://github.com/aminztw/zhuyin.koplugin) `v1.0.0`），並還原上游鍵盤核心檔修改；全新安裝維持預設使用「中文（注音） (ㄅ)」，既有設定與選字記憶完整保留。
- 新增 Kobo USB 跨平台一鍵安裝／修復腳本（支援 macOS／Linux／Windows）與 Kobo 退出防呆說明，並重新整理繁中安裝指南與加入模擬器截圖。
- 同步上游 `m-tky/koreader-base` CJK 詞典切詞修正與每週自動同步上游流程。
- 升級分支 GitHub Actions 工作流程至 Node 24 版本並新增 `zhuyin.koplugin` 同步腳本。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.18-zh_TW)

## v2026.12.13-2-zh_TW（2026-12-13）

- 改善「英數縱中橫」對英文句子的判斷。例如 `I have 3D books.` 中的 `I` 和 `3D` 會沿用英文排版，中文「支援 5G 網路」中的 `5G` 仍會合排。
- 補上「英數縱中橫」選項與說明的日文及簡體中文翻譯。
- 補齊取消操作及雲端上傳、下載提示的繁中翻譯。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.13-2-zh_TW)

## v2026.12.13-1-zh_TW（2026-12-13）

- 直排閱讀時新增「英數縱中橫」，會將一至兩個半形英數字元（例如 12、AI、3D、A1、5G）自動合排在一格，可按書籍關閉。
- 手動切換直排時此功能預設開啟，並支援 KindleHF OTA 更新。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.13-1-zh_TW)

## v2026.12.12-1-zh_TW（2026-12-12）

- 新安裝的預設手勢可單點閱讀畫面左上角。在 EPUB 等可重排文件中切換橫排與直排，在 PDF、CBZ 等固定版面文件中切換快速翻頁模式。已有手勢設定會沿用原先的綁定。
- 已安裝的使用者可在「輕觸與手勢 → 手勢管理員 → 點擊角落 → 左上角」加入「切換直排閱讀」。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.12-1-zh_TW)

## v2026.12.12-zh_TW（2026-12-12）

- 手動開啟直排閱讀時，左側翻到下一頁；切回橫排時，恢復該書原本的翻頁方向。切換維持原地重排。
- 中文更新頻道改稱「開發測試版」，由維護者按需發佈。「回報錯誤」會顯示本倉庫的 Issues 網址。
- 開發測試版的 Kindle Basic 5 日誌已確認 OTA 安裝後的橫排、直排、橫排翻頁方向。大型 EPUB 首次直排仍可能需要較長的分頁時間。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.12-zh_TW)

## v2026.12.11-20-zh_TW（2026-12-11）

- 注音鍵盤名稱改為「中文（ㄅ）」。選擇過的候選會優先顯示，繁體與簡體各自記憶。可在鍵盤配置設定中停用或清除記憶。
- 同步 tategumi `5a8ecd788` 和 KOReader `ec89bf09b`，包含目錄長按展開與收合、KOSync 離線進度處理、閱讀紀錄刪除修正和 Kobo 韌體 6.0 的退出修正。
- 保留繁中的直排譯文，其他語系優先使用官方譯文，再由外加譯文補缺。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.11-20-zh_TW)

## v2026.12.11-zh_TW（2026-12-09）

- 整合 tategumi `f52fb7f61` 和 KOReader `e2c4915a3`。實體鍵盤插拔時會調整螢幕鍵盤的顯示與輸入焦點，日文詞典中的文字選取也已修正。
- 閱讀時若拖移方向轉成斜向，頁面會繼續捲動。Kindle 喚醒時，前光狀態在裝置恢復後才決定。
- 繁中版的「開發版」更新頻道改用本倉庫的測試套件，由維護者手動發布。若舊版仍指向上游，請依[繁中安裝指南](README.md#線上更新)先手動更新一次。
- 模擬器的 163 組測試通過，包含注音與直排。此版略過真機 OTA 驗收。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.11-zh_TW)

## v2026.12.10-zh_TW（2026-12-07）

- 釐清檔案開啟與搜尋選項，以及書籍詮釋資料的掃描、儲存位置和搬移結果。
- 統一「已讀完」、「暫停閱讀」、「全畫面更新」、「字型微調」和「OPDS 書目」等介面用語。
- 修正時間同步提示的單位，說明可能需要數秒。全文搜尋選項簡化為「忽略變音符號」。
- 釐清 PDF 批次移除劃線的範圍，以及 Wi-Fi 連線與 OPDS 驗證提示。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.10-zh_TW)

## v2026.12.9-zh_TW（2026-12-06）

- 每排候選鍵平分剩餘寬度，增加觸控空間。
- 展開候選面板時最多顯示五排，每排最多八個，最下方保留返回、翻頁與收起鍵盤的控制鍵。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.9-zh_TW)

## v2026.12.8-zh_TW（2026-12-06）

- 繁中鍵盤的注音、英文與符號層都將換行鍵加寬為兩格，右側保留 `↓⌨` 收起鍵盤。
- 英文和符號層移除繁簡與左右游標鍵，保留較寬的空白鍵。可直接點選輸入框來定位游標。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.8-zh_TW)

## v2026.12.7-zh_TW（2026-12-06）

- 繁體中文注音鍵盤改為四排等寬鍵。組字時可用空白鍵標一聲，底列右側新增收起鍵盤按鈕。
- 候選每排最多 8 個，有更多候選時可展開多排選字，再回到注音鍵盤繼續輸入。
- 修正 v2026.12.6-zh_TW 的候選未顯示和組字預覽缺失，收起鍵盤改用 `↓⌨`。v2026.12.6-zh_TW 已撤下。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.7-zh_TW)

## v2026.12.5-zh_TW（2026-12-06）

- 新增「切換直排閱讀」，可在可重排文件的快捷鍵總目錄綁定鍵盤快捷鍵或手勢。
- 調整開啟檔案與書籍中繼資料動作的繁中用字。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.5-zh_TW)

## v2026.12.4-zh_TW（2026-12-04）

- 鍵盤配置選單中的注音鍵盤改名為「繁體中文」。
- 將 `繁`／`简` 切換鍵移到地球鍵與空白鍵之間，縮短空白鍵，並增加上方注音輸入列的顯示空間。

安裝包已下架。[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.4-zh_TW)

## v2026.12.3-zh_TW（2026-12-04）

- 鍵盤配置改名為「中文（注音）」，在候選欄按 `繁`／`简` 即可切換輸出字形。
- 切換時會保留正在輸入的注音，立即更新候選字詞，並記住上次選擇。首次使用預設輸出繁體。
- 新增離線簡體詞組轉換，保留台灣詞頻排序，並在候選翻頁前移除重複字形。
- 功能分支的 GCC 與 Clang 前端測試已通過。Kobo 和 KindleHF 測試包已建置並核對內容，發布時真機驗收尚未完成。

安裝包已下架。[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.3-zh_TW)

## v2026.12.2-zh_TW（2026-12-04）

- 未選過鍵盤布局時，各平台的螢幕鍵盤預設使用「繁體中文（注音）」。
- 保留使用者已選的布局。密碼與數字欄位沿用原本的輸入行為。

安裝包已下架。[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.2-zh_TW)

## v2026.12.1-zh_TW（2026-12-03）

- 新增可在「鍵盤布局」設定啟用的「繁體中文（注音）」。
- 支援大千鍵位、五種聲調，以及可點選與翻頁的候選字詞。
- 內附以小麥注音 3.1.1 資料生成的繁體中文詞庫，可離線查詢。
- GCC 與 Clang 模擬器的前端測試已通過，包含注音詞庫和鍵盤測試。KindleHF 和 Kobo 測試包已建置，發布時真機驗收尚未完成。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.12.1-zh_TW)

## v2026.11.8-zh_TW（2026-11-29）

- 修正在直排 EPUB 中使用芫荽等字型時，雙破折號（——）仍橫向顯示的問題。
- 隨安裝包提供自訂繁中詞庫，涵蓋檔案排序、目錄與 OPDS 同步等介面。
- KindleHF 和 Kindle PW2 安裝包附有 KOReaderTW 書庫啟動器，含自訂封面與快速啟動。支援 scriptlet 的 Véra 裝置可從書庫開啟，無須設定 KPM。
- 直排 EPUB 支援頁內註腳，並修正按鍵選取跨越振假名時的行為。修正 Kindle Oasis 2／3 橫向模式下的實體翻頁鍵方向。
- 各裝置可使用 KOReader 內的「更新 → 檢查更新」取得專案的穩定版。Android APK 使用本專案的發布金鑰簽署。

手動安裝前請退出 KOReader，備份設定與閱讀進度，再依機型選擇 ZIP 或 APK。安裝詳情可參考[該版的繁中安裝指南](https://github.com/aminztw/koreader-tw/blob/v2026.11.8-zh_TW/README.zh-TW.md)。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.8-zh_TW)

## v2026.11.7-zh_TW（2026-11-29）

- 整合繁中介面翻譯、Kindle 書庫啟動器、直排閱讀修正與穩定版 OTA。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.7-zh_TW)

## v2026.11.6-zh_TW（2026-11-29）

- 支援直排 EPUB 的頁內註腳。
- 修正按鍵選取跨越振假名時的行為。
- 修正 Kindle Oasis 2／3 在橫向模式下的實體翻頁鍵方向。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.6-zh_TW)

## v2026.11.5-zh_TW（2026-11-28）

- KindleHF 和 Kindle PW2 的書庫啟動器改以「KOReaderTW」顯示，附自訂封面並使用快速啟動。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.5-zh_TW)

## v2026.11.4-zh_TW（2026-11-28）

- KindleHF 和 Kindle PW2 安裝包新增 KOReader-TW 書庫啟動器。
- 擴充繁中指南，說明各平台的安裝包選擇、Véra 手動安裝、備份與遷移、OTA 更新及排錯。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.4-zh_TW)

## v2026.11.3-zh_TW（2026-11-28）

- 補齊 36 個繁體中文詞條，包含目錄、封面裁切、QR 碼、OPDS 同步和當機紀錄匯出。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11.3-zh_TW)

## v2026.11-zh_TW（2026-11-09）

- 提供台灣繁體中文介面。此標籤對應的版本已包含 KindleHF 和 Kobo 的建置流程。

[Git 標籤](https://github.com/aminztw/koreader-tw/tree/v2026.11-zh_TW)
