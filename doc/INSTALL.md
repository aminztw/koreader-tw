# KOReader TW 完整安裝、更新與疑難排解指南

本頁收錄 **Kindle、Kobo、Android、PocketBook、Cervantes、reMarkable** 的完整安裝步驟、進階設定、Kobo 防選單消失修復、線上更新與舊版遷移方式。想快速看產品亮點可回 [主頁 README](../README.md)。

## 目錄

- [Kindle 安裝](#kindle-安裝)
- [Kobo 安裝](#kobo-安裝)
- [Android 與其他裝置](#android-與其他裝置)
- [完整機型與安裝包對照表](#完整機型與安裝包對照表)
- [線上更新與舊版遷移](#線上更新與舊版遷移)
- [進階設定與疑難排解](#進階設定與疑難排解)

---

<a id="kindle-安裝"></a>
## Kindle 安裝

適用已完成 [Véra 越獄](https://github.com/aminztw/vera-tw)（內建 KPM，還沒越獄可先看這份繁中教學）且連上 Wi-Fi 的 Kindle PW2 以上機型（含 KindleHF）；會自動判斷機型並保留原有書籍與設定：

1. 在 Kindle 首頁搜尋列依序執行以安裝終端機：

   ```text
   ;kpm update
   ;kpm install kterm
   ```

2. 從書庫開啟 **kTerm**（或搜尋列輸入 `;kpm launch kterm`），執行：

   ```sh
   curl -fL https://aminztw.github.io/ko | sh
   ```

   *(若螢幕鍵盤找不到 `|` 符號，改分兩行輸入：`curl -fL https://aminztw.github.io/ko -o /tmp/k` → `sh /tmp/k`。)*

3. 看到安裝完成訊息後，輸入 `exit` 按 Enter（或兩指輕點畫面選 **Quit**）離開 kTerm，回到書庫點開 **KOReaderTW** 即可。

### 方式 A：USB 傳單一腳本（免打指令、免解壓 ZIP）

先用電腦 USB 將 [GitHub Releases](https://github.com/aminztw/koreader-tw/releases/latest) 附帶的 `install-kindle.sh` 傳入 Kindle 的 `documents/`，退出連線後在書庫點開 **Install KOReaderTW**，即會自動下載並安裝最新版（原始碼可查核 [scripts/install-kindle.sh](../scripts/install-kindle.sh)）。

### 方式 B：使用繁中版 KPM 來源（`kpm-tw`）

本分支另外維護獨立的 [kpm-tw/](../kpm-tw/README.md) 套件來源（與上游 `kpm/` 分開）。因 Amazon 搜尋列目前會攔截網址中的 `:` 與 `.`（[KindleModding/KPM#5](https://github.com/KindleModding/KPM/issues/5)），首次加入需在 **kTerm** 執行一次：

```sh
curl -fL https://aminztw.github.io/kpm | sh
```

若鍵盤不好找 `|` 符號，改用兩行指令：

```sh
curl -fL https://aminztw.github.io/kpm -o /tmp/a
sh /tmp/a
```

> 完整指令等同於：`/var/local/kmc/bin/kpm add-repo "https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/kpm-tw/manifest.json"`

離開 kTerm 後，即可在首頁搜尋列安裝穩定版或開發測試版：

```text
;kpm install koreader-tw
;kpm install koreader-tw-nightly
```

### 方式 C：離線 USB 手動解壓複製（適合無 Wi-Fi、KUAL 或 PW1／K4／K5 舊機型）

1. 確認越獄已完成，依機型與韌體下載對應 ZIP（`kindlehf` 適用 5.16.3 以上；`kindlepw2` 適用 PW2 起且 5.16.3 以前）。已有 KOReader 時，先退出程式並備份目錄與設定。
2. 在電腦解壓縮 ZIP，將 `koreader/` 和附帶的 `documents/`（若使用 KUAL 才需一併複製 `extensions/`）拖到 Kindle 磁碟根目錄，合併同名資料夾並保留原有書籍：

   ```text
   Kindle 磁碟
   ├── documents/
   │   ├── KOReader-TW.sh（ZIP 有附才會出現）
   │   └── …（原有書籍和其他檔案）
   ├── extensions/（使用 KUAL 或相容啟動器時才需複製）
   └── koreader/
       ├── koreader.sh
       └── …（其餘程式檔案與子資料夾，全部保留）
   ```

3. 安全退出 USB 後，在書庫點開 **KOReaderTW**（或透過 KUAL）啟動。

---

<a id="kobo-安裝"></a>
## Kobo 安裝

接上電腦 USB 後執行一行指令即可完成安裝或修復（保留既有書籍、設定與閱讀進度）：

1. **接上 USB**：在 Kobo 螢幕點選「連接電腦」。
2. **執行一行指令**：

   - **macOS / Linux（終端機）**：

     ```sh
     curl -fsSL https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.sh | sh
     ```

   - **Windows（PowerShell）**：

     ```powershell
     irm https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.ps1 | iex
     ```

3. **安全退出與開機**：在電腦退出 `KOBOeReader` 磁碟後拔線，讓 Kobo 自動重開機。**進主畫面後請先靜置超過 30 秒再操作**，之後點右下角選單裡的 **KOReader** 即可啟動。

### 只修復 NickelMenu 與設定（不重新下載 KOReader）

- **macOS / Linux（終端機）**：

  ```sh
  curl -fsSL https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.sh | sh -s -- --repair-only
  ```

- **Windows（PowerShell）**：

  ```powershell
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/scripts/install-kobo.ps1))) -RepairOnly
  ```

  *(也可先下載再執行 `.\install-kobo.ps1 -RepairOnly`。)*

一鍵腳本會自動偵測 Kobo 磁碟與韌體版本（4.x 與 5.x／6.x 分流對應 `kobo`／`kobov5` 及對應版 NickelMenu）、建立或遷移 `.adds/nm/config`、修正 `ExcludeSyncFolders`、安裝 `9-exit-to-reboot.lua` 補丁，並在 macOS 自動清除 `._*` 殘留檔。原始碼可查核 [scripts/install-kobo.sh](../scripts/install-kobo.sh) 與 [scripts/install-kobo.ps1](../scripts/install-kobo.ps1)。

### 手動安裝與設定重點

建議使用 **NickelMenu** 啟動 KOReader，避免依賴容易隨韌體更新失效的 KFMon。

1. 依韌體版本下載對應安裝包（一般 4.x 韌體選 `koreader-kobo-`，5.x / 6.x 選 `koreader-kobov5-`），解壓後將整個 `koreader/` 放到 Kobo 磁碟的 `.adds/koreader/`（確認內含 `.adds/koreader/koreader.sh`）。
2. 4.x 韌體請從 [NickelMenu Releases](https://github.com/pgaskin/NickelMenu/releases) 下載最新版 `KoboRoot.tgz` 放入 `.kobo/`；若裝置使用 5.x / 6.x（Qt6）韌體，請改用支援 Qt6 的社群分支（如 [nicoverbruggen/NickelMenu](https://github.com/nicoverbruggen/NickelMenu/releases) 的 `Kobo.tgz`）。使用 macOS Safari 下載時，請確認沒有被自動解壓成 `.tar`，檔名必須維持 `.tgz`。
3. 設定檔必須放在 **`.adds/nm/`** 內（例如 `.adds/nm/config`，純文字、無副檔名），不可放在 `.adds/` 外層：

   ```text
   menu_item : main : 啟動 KOReader : cmd_spawn : quiet : exec /mnt/onboard/.adds/koreader/koreader.sh
   ```

   若有設定自訂圖示（`experimental :menu_main_15505_icon`），請確認指定的圖片檔確實存在，否則請省略該行。
4. 安全退出 USB 後裝置會自動重開機並安裝 NickelMenu。**進主畫面後請先等待超過 30 秒再操作或重新開機**，避免誤觸 NickelMenu 的 failsafe 自我保護機制而自動卸載。

### 排除隱藏資料夾掃描（`ExcludeSyncFolders`）

編輯 `.kobo/Kobo/Kobo eReader.conf`，在 `[FeatureSettings]` 底下加入設定，避免原生書庫把 `.adds/` 內的系統圖片與檔案掃進書架：

```ini
[FeatureSettings]
ExcludeSyncFolders=(\\.(?!kobo|adobe).+|([^.][^/]*/)+\\..+)
```

注意兩個 `\\.` 反斜線不可遺漏；若少了開頭的 `\\.`，會連一般放書的資料夾也一併排除。

### 新版韌體（4.45 / 4.46+）開藍牙離開導致 NickelMenu 消失

在支援藍牙的機型（如 Clara Colour、Clara BW、Libra Colour）上，開啟藍牙後若從 KOReader 直接點選「離開（Exit）」切回原生介面，容易觸發系統重載異常，連帶觸發 NickelMenu 的 failsafe 而讓選單消失（`.adds/koreader/` 與閱讀紀錄通常仍在）。

- **操作避開**：離開 KOReader 時改選「**重新啟動裝置**」，或離開前先關閉藍牙。
- **補丁避開（推薦）**：在 `.adds/koreader/patches/` 新增 `9-exit-to-reboot.lua`，於所有結束回原生系統的路徑（包含一般「離開」、OTA 更新啟動腳本後點「Quit」等）自動改為安全重新開機，同時保留「重新啟動 KOReader」與線上更新流程：

  ```lua
  local Device = require("device")
  local UIManager = require("ui/uimanager")
  local logger = require("logger")

  if Device:isKobo() and Device:canReboot() then
      local rc = UIManager._exit_code
      if rc == nil or rc == 0 then
          logger.info("9-exit-to-reboot: converting exit code", rc, "to clean reboot")
          Device:reboot()
          os.exit(88, true)
      end
  end
  ```

### MTK 機型（Clara Colour／Clara BW／Libra Colour／Elipsa 2E）冷啟動 Wi-Fi 重開機

採用 MediaTek（MTK）晶片（`wlan_drv_gen4m`）的 Kobo 機型開機時不會自動初始化 Wi-Fi 韌體，需先啟動 `/usr/bin/wmt_loader` 與 `/usr/bin/wmt_launcher`；若重開機後未曾在 Kobo 原生介面開啟過 Wi-Fi，直接從 KOReader 冷啟動 Wi-Fi 可能觸發 kernel panic 並直接重開機回主畫面。

- **本分支已內建修正**：`platform/kobo/enable-wifi.sh` 已自動檢查並於 `/` 目錄啟動 `wmt_loader`／`wmt_launcher`（避免佔用 `/mnt/onboard` 影響 USB 掛載），並於 `/proc/driver/wmt_dbg` 與 `/dev/wmtWifi` 就緒後才送出開啟指令。
- **舊版避開方式**：若仍使用尚未更新的舊版，每次重開機後請先在 Kobo 原生介面開啟一次 Wi-Fi，再進入 KOReader。

### 官方韌體自動更新與 macOS 殘留檔

- **韌體自動更新**：Kobo 連上 Wi-Fi 同步時若自動更新韌體，會覆寫系統分區並清除 NickelMenu。遇到選單消失時，只要跑一次上方的修復指令（`--repair-only`／`-RepairOnly`），或手動將新版 `KoboRoot.tgz`（4.x）／`Kobo.tgz`（5.x–6.x）重新放進 `.kobo/` 並安全退出 USB 即可恢復，原有的 KOReader 設定與閱讀進度不會遺失。
- **macOS `._*` 隱藏檔**：在 macOS 複製或編輯 Kobo 檔案時，會在 `.adds/nm/` 等目錄留下 `._*` AppleDouble 檔案，可能造成 NickelMenu 設定解析錯誤。安全退出 USB 前，建議在終端機清理：

  ```sh
  dot_clean -m /Volumes/KOBOeReader
  find /Volumes/KOBOeReader/.adds /Volumes/KOBOeReader/.kobo -name '._*' -delete
  ```

---

<a id="android-與其他裝置"></a>
## Android 與其他裝置

- **Android（含 BOOX、HyRead）**：到 [GitHub Releases](https://github.com/aminztw/koreader-tw/releases/latest) 展開 **Assets**，依裝置處理器下載 `koreader-android-arm64-` 或 `koreader-android-`（32 位元 ARM）的 APK 直接安裝。若曾裝過原版而因簽章不同無法覆蓋，請先備份資料、解除安裝舊版再安裝。
- **PocketBook / Cervantes / reMarkable**：請對照下方完整表格，依機型下載對應 ZIP 並參考官方安裝指南。

<a id="完整機型與安裝包對照表"></a>
## 完整機型與安裝包對照表

到 [GitHub Releases](https://github.com/aminztw/koreader-tw/releases/latest) 展開 **Assets（下載檔案）**，下載檔名含有版本號的 ZIP 或 APK：

| 裝置 | 安裝包檔名開頭 | 適用條件 |
| --- | --- | --- |
| KindleHF | `koreader-kindlehf-` | 韌體 5.16.3 以上 |
| Kindle PW2 | `koreader-kindlepw2-` | 第二代 Paperwhite（PW2）起的觸控機型，使用 5.16.3 以前的韌體 |
| 一般 Kindle | `koreader-kindle-` | Kindle 4、Kindle Touch（K5）、第一代 Paperwhite（PW1） |
| Kindle legacy | `koreader-kindle-legacy-` | 目前和一般 Kindle 相同；更舊的 K2、DX、K3 請先核對上游相容性 |
| Kobo | `koreader-kobo-`、`koreader-kobov5-` | 4.x 選 `kobo`；5.x / 6.x 選 `kobov5` |
| Android（含 BOOX、HyRead） | `koreader-android-arm64-`、`koreader-android-` | 分別對應 ARM64 和 32 位元 ARM |
| PocketBook | `koreader-pocketbook-`、`koreader-pocketbookhf-` | 依機型選擇一般版或 HF 版 |
| Cervantes | `koreader-cervantes-` | 使用對應 ZIP |
| reMarkable | `koreader-remarkable-`、`koreader-remarkable-aarch64-` | 分別對應 armhf 和 aarch64 |

官方平台說明：[Kindle 機型與安裝指南](https://github.com/koreader/koreader/wiki/Installation-on-Kindle-devices#err-there-are-four-kindle-packages-to-choose-from-which-do-i-pick) · [Kobo 安裝](https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices) · [Android 安裝](https://github.com/koreader/koreader/wiki/Installation-on-Android-devices)

---

<a id="線上更新與舊版遷移"></a>
## 線上更新與舊版遷移

- **內建線上更新**：在閱讀器選單點「**更新 → 檢查更新**」即可升級。可在「更新 → 設定 → 更新頻道」切換：
  - **穩定版（Stable）**：日常推薦，對應[最新正式版](https://github.com/aminztw/koreader-tw/releases/latest)。
  - **開發測試版（Development）**：測試新功能時使用，由維護者按需建置發佈；若列表沒有開發測試版，請切回穩定版。
- **從原版切換過來**：退出 KOReader 並備份設定與閱讀進度後，將本分支對應安裝包覆蓋到原安裝位置（Android 若簽章不同需先備份再重裝）。
- **版本異動紀錄**：請查閱[繁中更新紀錄](../CHANGELOG.zh-TW.md)與[發佈列表](https://github.com/aminztw/koreader-tw/releases)。

### 進階：使用舊版原版（zsync）OTA 單檔遷移方式

僅適用仍在運作舊版 zsync 線上更新的檔案部署型裝置（不適用新版 kotasync 或 Android APK）：

1. 退出 KOReader，先完整備份原有 `koreader/` 目錄（含設定與閱讀進度）。
2. 下載一次性遷移檔 **[otamanager.lua](https://github.com/aminztw/koreader-tw/releases/latest/download/otamanager.lua)**（或另存 [tools/migration/otamanager.lua](https://raw.githubusercontent.com/aminztw/koreader-tw/koreader-tw/product/tools/migration/otamanager.lua)，檔名須維持 `otamanager.lua`）。
3. 複製覆蓋裝置上的 `<koreader>/frontend/ui/otamanager.lua`（請勿使用倉庫內一般版的 `frontend/ui/otamanager.lua`）。
4. 重啟 KOReader 後點「**更新 → 檢查更新**」，確認更新至本分支穩定版即可；升級完成後會自動換回一般更新器。

---

<a id="進階設定與疑難排解"></a>
## 進階設定與疑難排解

### 直排排版限制與舊版升級手動綁定手勢

- **排版限制**：同一本書可在不同頁混用橫直排，同頁混排仍可能異常；若段首縮排重複，可將樣式表「段落首行縮排」設為 `0`。
- **舊版補綁左上角手勢**：升級會保留舊手勢；可到「輕觸與手勢 → 手勢管理員 → 點擊角落 → 左上角」加入「切換直排閱讀」。

### 關閉或清除注音選字記憶

1. 到「裝置 → 鍵盤 → 鍵盤配置設定」，開啟「中文（注音） (zh_TW_bopomofo)」。
2. 取消勾選「記住注音選字」，或選「清除注音選字紀錄」。

### 常見問題對照表

| 現象 | 先檢查 |
| --- | --- |
| Kindle 書庫沒有 **KOReaderTW** | ZIP 是否附啟動器、`KOReader-TW.sh` 是否在 `documents/`、越獄環境是否支援 scriptlet |
| Kobo 的 NickelMenu 選單消失 | 韌體自動更新或開藍牙直接 Exit 觸發 failsafe；跑一次修復指令（`--repair-only`／`-RepairOnly`）即可恢復（見 [Kobo 安裝](#kobo-安裝)） |
| 點開後立即退出 | 安裝包是否對應機型與韌體，`koreader/koreader.sh` 路徑是否正確（勿多包一層資料夾） |
| 直排標點仍是橫向 | 確認使用 **Noto Sans CJK TC** 或支援 `vert`/`vrt2` 的字型，並將「字距調整」設為「最佳」 |
| 升級後沒看到注音或左上角手勢 | 升級會保留舊設定；請在鍵盤配置設「中文（注音） (ㄅ)」為預設，或手動綁定左上角「切換直排閱讀」 |
| 從舊版覆蓋升級有舊外掛殘留 | 若曾有 `plugins/zhuyin.koplugin/`（`v2026.12.18-zh_TW`）或手動裝過 `plugins/zhdict.koplugin/`，直接刪除舊資料夾即可，設定與紀錄會保留 |
| Android 無法覆蓋安裝 | 確認 APK 架構；若提示簽章不同，先備份資料再解除安裝舊版重裝 |

回報問題請附上裝置型號、韌體版本、KOReader 版本、安裝包檔名與重現步驟（Kindle 請註明啟動方式）：[前往回報](https://github.com/aminztw/koreader-tw/issues)。
