-- 開卷全螢幕主畫面：單一清爽入口，整合「找書」、「逛書架」、「我的書庫」三分頁
local Settings = require("kaijuan.settings.settings")
local Sources = require("kaijuan.api.sources")
local Libraries = require("kaijuan.api.libraries")
local StringUtil = require("kaijuan.util.stringutil")
local IndexStore = require("kaijuan.util.index_store")
local Updater = require("kaijuan.util.updater")
local GuideView = require("kaijuan.ui.guideview")
local SearchDialog = require("kaijuan.ui.searchdialog")
local BrowserView = require("kaijuan.ui.browserview")
local LibraryDialog = require("kaijuan.ui.librarydialog")
local SettingsDialog = require("kaijuan.ui.settingsdialog")
local Format = require("kaijuan.ui.format")
local UIKit = require("kaijuan.ui.uikit")

local HomeView = {}

local function fileExists(path)
    if type(path) ~= "string" or path == "" then
        return false
    end
    local f = io.open(path, "rb")
    if not f then
        return false
    end
    f:close()
    return true
end

local function removeSavedShelf(entry, kind)
    if kind == "last" then
        Settings:clearLastShelf()
    elseif entry then
        Settings:removePinnedShelf(entry.source_id, entry.url)
    end
end

local function formatShelfEntryLabel(entry)
    local title = (entry.title and entry.title ~= "") and entry.title or entry.source_name or entry.source_id
    if entry.source_name and entry.source_name ~= "" and title ~= entry.source_name then
        return string.format("%s · %s", entry.source_name, title)
    end
    return title
end

function HomeView.openSavedShelf(deps, entry, on_open_book, on_changed, kind)
    deps = deps or UIKit.loadDeps()
    if type(entry) ~= "table" or not StringUtil.assertValidString(entry.source_id) then
        return nil
    end
    local label = formatShelfEntryLabel(entry)
    local src = Sources.get(entry.source_id)
    if not src then
        deps.UIManager:show(deps.ConfirmBox:new {
            text = string.format("找不到「%s」的書源（可能已移除或停用）。\n是否要移除這個捷徑？", label),
            ok_text = "移除捷徑",
            cancel_text = "取消",
            ok_callback = function()
                removeSavedShelf(entry, kind)
                if type(on_changed) == "function" then
                    on_changed()
                end
            end,
        })
        return nil
    end
    local target_url = (entry.url and entry.url ~= "") and entry.url or nil
    return BrowserView.browseSource(src, target_url, on_open_book, {
        on_downloaded = on_changed,
        on_shelves_changed = on_changed,
        on_error = function(err)
            deps.UIManager:show(deps.ConfirmBox:new {
                text = string.format(
                    "無法開啟「%s」：\n%s\n\n是否要移除這個捷徑？",
                    label,
                    UIKit.friendlyError(err)
                ),
                ok_text = "移除捷徑",
                cancel_text = "保留",
                ok_callback = function()
                    removeSavedShelf(entry, kind)
                    if type(on_changed) == "function" then
                        on_changed()
                    end
                end,
            })
        end,
    })
end

local function showManagePinnedShelves(deps, on_open_book, on_changed)
    local pinned = Settings:getPinnedShelves()
    if #pinned == 0 then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "目前還沒有常逛分類收藏。",
        })
        return nil
    end
    local dialog
    local buttons = {}
    for __, item in ipairs(pinned) do
        local entry = item
        local label = formatShelfEntryLabel(entry)
        table.insert(buttons, {
            {
                text = label .. "（點此移除）",
                callback = function()
                    deps.UIManager:close(dialog)
                    deps.UIManager:show(deps.ConfirmBox:new {
                        text = string.format("確定要移除常逛分類「%s」嗎？", label),
                        ok_text = "確認移除",
                        cancel_text = "取消",
                        ok_callback = function()
                            Settings:removePinnedShelf(entry.source_id, entry.url)
                            if type(on_changed) == "function" then
                                on_changed()
                            end
                        end,
                    })
                end,
            },
        })
    end
    table.insert(buttons, {
        {
            text = "全部清除",
            callback = function()
                deps.UIManager:close(dialog)
                deps.UIManager:show(deps.ConfirmBox:new {
                    text = "確定要清除所有常逛分類收藏嗎？",
                    ok_text = "全部清除",
                    cancel_text = "取消",
                    ok_callback = function()
                        Settings:clearPinnedShelves()
                        if type(on_changed) == "function" then
                            on_changed()
                        end
                    end,
                })
            end,
        },
        {
            text = "關閉",
            callback = function()
                deps.UIManager:close(dialog)
            end,
        },
    })
    dialog = deps.ButtonDialog:new {
        title = "管理／移除常逛分類",
        title_align = "left",
        buttons = buttons,
    }
    deps.UIManager:show(dialog)
    return dialog
end

function HomeView.showPinnedShelves(on_open_book, on_changed)
    local deps = UIKit.loadDeps()
    local pinned = Settings:getPinnedShelves()
    if #pinned == 0 then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "目前還沒有常逛分類收藏。\n進入任何分類後點右上角「☆ 常逛」即可加入。",
        })
        return nil
    end
    local dialog
    local buttons = {}
    for __, item in ipairs(pinned) do
        local entry = item
        table.insert(buttons, {
            {
                text = formatShelfEntryLabel(entry),
                callback = function()
                    deps.UIManager:close(dialog)
                    HomeView.openSavedShelf(deps, entry, on_open_book, on_changed, "pinned")
                end,
            },
        })
    end
    table.insert(buttons, {
        {
            text = "管理／移除常逛分類",
            callback = function()
                deps.UIManager:close(dialog)
                showManagePinnedShelves(deps, on_open_book, on_changed)
            end,
        },
        {
            text = "關閉",
            callback = function()
                deps.UIManager:close(dialog)
            end,
        },
    })
    dialog = deps.ButtonDialog:new {
        title = "★ 常逛分類（點一下快速前往）",
        title_align = "left",
        buttons = buttons,
    }
    deps.UIManager:show(dialog)
    return dialog
end

function HomeView.showRecentDownloads(on_open_book, on_changed)
    local deps = UIKit.loadDeps()
    local recent = Settings:getRecentDownloads()
    if #recent == 0 then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "目前還沒有下載紀錄。",
        })
        return nil
    end

    local dialog
    local buttons = {}
    for __, item in ipairs(recent) do
        local entry = item
        local src = Sources.get(entry.source)
        local sinfo = UIKit.getSourceInfo(entry.source, src)
        local book_title = StringUtil.assertValidString(entry.title) and entry.title or "未命名書籍"
        local subtitle = StringUtil.joinDetails(
            StringUtil.assertValidString(entry.authors) and entry.authors or nil,
            sinfo.short_name
        )
        local exists = fileExists(entry.path)
        local label = string.format("《%s》", book_title)
        if subtitle ~= "" then
            label = label .. "\n" .. subtitle
        end
        if not exists then
            label = "[已移除] " .. label
        end
        table.insert(buttons, {
            {
                text = label,
                callback = function()
                    deps.UIManager:close(dialog)
                    if fileExists(entry.path) then
                        if type(on_open_book) == "function" then
                            on_open_book(entry.path)
                        end
                    else
                        Settings:removeRecentDownload(entry.path)
                        if type(on_changed) == "function" then
                            on_changed()
                        end
                        deps.UIManager:show(deps.InfoMessage:new {
                            text = "找不到此書檔，已從紀錄移除：\n" .. UIKit.shortenPath(entry.path, 42),
                        })
                    end
                end,
            },
        })
    end

    table.insert(buttons, {
        {
            text = "清除紀錄",
            callback = function()
                Settings:clearRecentDownloads()
                deps.UIManager:close(dialog)
                if type(on_changed) == "function" then
                    on_changed()
                end
                deps.UIManager:show(deps.InfoMessage:new {
                    text = "已清除最近下載紀錄。",
                    timeout = 2,
                })
            end,
        },
        {
            text = "關閉",
            callback = function()
                deps.UIManager:close(dialog)
            end,
        },
    })

    dialog = deps.ButtonDialog:new {
        title = "最近下載的書籍（點一下立即閱讀）",
        title_align = "left",
        buttons = buttons,
    }
    deps.UIManager:show(dialog)
    return dialog
end

local function countEnabledSources()
    local all_ids = Sources.allIds()
    local enabled = Settings:getEnabledSources()
    local valid_set = {}
    for __, sid in ipairs(all_ids) do
        valid_set[sid] = true
    end
    local count = 0
    local seen = {}
    for __, sid in ipairs(enabled) do
        if valid_set[sid] and not seen[sid] then
            seen[sid] = true
            count = count + 1
        end
    end
    return count, #all_ids
end

local function collectBrowsableSources()
    local out = {}
    for __, sid in ipairs(Sources.allIds()) do
        local src = Sources.get(sid)
        if src and src.CAN_BROWSE then
            table.insert(out, { id = sid, source = src })
        end
    end
    return out
end

local function buildShelfCard(deps, width, entry, show_parent, on_open)
    local sc = deps.sc
    local info = UIKit.getSourceInfo(entry.id, entry.source)
    return UIKit.createActionCard(deps, {
        width = width,
        pad_v = sc(6),
        btn_height = sc(38),
        btn_min_width = sc(82),
        btn_ratio = 0.19,
        btn_text = "進入 ›",
        btn_primary = false,
        btn_tone = "chip",
        accent_color = UIKit.getSourceColor(deps, entry.id),
        show_parent = show_parent,
        on_button = on_open,
        on_tap = on_open,
        build_left = function(left_w)
            return deps.VerticalGroup:new {
                align = "left",
                deps.TextWidget:new {
                    text = info.display_name,
                    face = deps.getFace(19, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(2) },
                deps.TextWidget:new {
                    text = info.summary,
                    face = deps.getFace(15, false),
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
            }
        end,
    })
end

local function buildLibraryCard(deps, width, lib, show_parent, on_browse, on_manage)
    local sc = deps.sc
    local sid = Libraries.sourceId(lib)
    local src = Sources.get(sid)
    local info = UIKit.getSourceInfo(sid, src)
    return UIKit.createActionCard(deps, {
        width = width,
        btn_min_width = sc(96),
        btn_ratio = 0.24,
        btn_text = "逛書庫",
        btn_primary = true,
        btn_min_font_size = 15,
        accent_color = UIKit.getSourceColor(deps, sid),
        show_parent = show_parent,
        on_button = on_browse,
        on_tap = on_manage,
        build_left = function(left_w)
            return deps.VerticalGroup:new {
                align = "left",
                deps.TextWidget:new {
                    text = lib.name or lib.url,
                    face = deps.getFace(20, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(2) },
                deps.TextWidget:new {
                    text = info.badge,
                    face = deps.getFace(16, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(2) },
                deps.TextWidget:new {
                    text = UIKit.shortenPath(lib.url or "", 34),
                    face = deps.getFace(15, false),
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
            }
        end,
    })
end

local function buildHomeViewClass(deps)
    local View = UIKit.createScreenClass(deps, {
        paginated = true,
        defaults = {
            tab = "search",
            page = 1,
            on_open_book = nil,
        },
    })

    function View:switchTab(tab_name)
        if self.tab ~= tab_name then
            self.tab = tab_name
            self.page = 1
            self:refresh()
        end
    end

    function View:openSearch(initial_query)
        SearchDialog.show(self.on_open_book, nil, {
            initial_query = initial_query,
            on_history_changed = function()
                self:refresh()
            end,
            on_downloaded = function()
                self:refresh()
            end,
        })
    end

    function View:runQuickSearch(query)
        SearchDialog.executeSearch(query, self.on_open_book, nil, {
            on_history_changed = function()
                self:refresh()
            end,
            on_downloaded = function()
                self:refresh()
            end,
        })
    end

    function View:updateLocalIndexes()
        -- 在啟動子程序前清除主程序與磁碟快取，取消更新也不會留下舊搜尋結果。
        SearchDialog.clearCache()
        require("kaijuan.api.epubtw").clearCache()
        return UIKit.runAsyncTask(deps, {
            message = "正在更新本地書庫索引…",
            require_online = true,
            work = function()
                local DataGov = require("kaijuan.api.datagov")
                local MojLaw = require("kaijuan.api.moj_law")
                local Moex = require("kaijuan.api.moex")
                local OpenMuseum = require("kaijuan.api.openmuseum")
                local Cbeta = require("kaijuan.api.cbeta")
                local Scriptures = require("kaijuan.api.scriptures")
                local lines = {}
                local ok_cnt = 0
                for __, job in ipairs({
                    { name = "臺灣政府書庫", fn = DataGov.updateLocalIndex },
                    { name = "臺北市出版品書庫", fn = DataGov.updateTaipeiPubIndex },
                    { name = "全國法規資料庫", fn = MojLaw.updateLocalIndex },
                    { name = "考選部歷屆試題", fn = Moex.updateLocalIndex },
                    { name = "開放博物館", fn = OpenMuseum.updateLocalIndex },
                    { name = "CBETA 佛典", fn = Cbeta.updateLocalIndex },
                    { name = "宗教經典書庫", fn = Scriptures.updateLocalIndex },
                }) do
                    local ok, meta, err = job.fn()
                    if ok and meta then
                        ok_cnt = ok_cnt + 1
                        local date_str = (meta.generated_at and meta.generated_at ~= "")
                                and (" · " .. meta.generated_at:sub(1, 10))
                            or ""
                        table.insert(lines, string.format("✓ %s：%d 筆%s", job.name, meta.count or 0, date_str))
                    else
                        table.insert(lines, string.format("× %s：%s", job.name, UIKit.friendlyError(err)))
                    end
                end
                return ok_cnt, table.concat(lines, "\n")
            end,
            on_done = function(completed, ok_cnt, summary)
                if not completed then
                    return
                end
                if ok_cnt and ok_cnt > 0 then
                    Settings:setLastIndexUpdate(os.time())
                    self:refresh()
                end
                local header = (ok_cnt and ok_cnt > 0) and "本地索引更新結果：\n\n" or "更新本地索引失敗：\n\n"
                deps.UIManager:show(deps.InfoMessage:new {
                    text = header .. tostring(summary or ""),
                })
            end,
        })
    end

    function View:installPluginUpdate(info)
        return UIKit.runAsyncTask(deps, {
            message = string.format("正在下載並驗證開卷文獻庫 v%s…", tostring(info.version or "")),
            require_online = true,
            work = function()
                return Updater.installUpdate(info)
            end,
            on_done = function(completed, ok, res)
                if not completed then
                    return
                end
                if not ok then
                    local reason = tostring(res or "unknown")
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = string.format(
                            "自動更新失敗：%s\n\n原外掛檔案未受影響。您也可以手動下載更新：\n%s",
                            reason,
                            Updater.RELEASES_URL
                        ),
                    })
                    return
                end
                deps.UIManager:show(deps.InfoMessage:new {
                    text = string.format(
                        "已成功更新至開卷文獻庫 v%s！\n\n請重新啟動 KOReader 以載入新版本。\n（個人設定、最近下載與書庫索引皆已保留）",
                        tostring((type(res) == "table" and res.version) or info.version or "")
                    ),
                })
            end,
        })
    end

    function View:checkForUpdate()
        return UIKit.runAsyncTask(deps, {
            message = "正在檢查開卷文獻庫最新版本…",
            require_online = true,
            work = function()
                return Updater.check()
            end,
            on_done = function(completed, info, err)
                if not completed then
                    return
                end
                if not info then
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = "檢查更新失敗：\n" .. UIKit.friendlyError(err),
                    })
                    return
                end
                if not info.has_update then
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = string.format("目前已是最新版本（v%s）！", info.current_version),
                        timeout = 3,
                    })
                    return
                end
                local lines = {
                    string.format("發現新版本：v%s（目前 v%s）", info.version, info.current_version),
                }
                if info.notes and info.notes ~= "" then
                    table.insert(lines, "\n" .. info.notes)
                end
                if info.zip_size_bytes and info.zip_size_bytes > 0 then
                    table.insert(
                        lines,
                        string.format("\n安裝包大小：約 %d KB", math.ceil(info.zip_size_bytes / 1024))
                    )
                end
                local can_ota = deps.ConfirmBox ~= nil
                    and info.zip_url_safe == true
                    and type(info.zip_sha256) == "string"
                    and #info.zip_sha256 == 64
                    and Updater.canSelfUpdate()
                if can_ota then
                    table.insert(lines, "\n是否立即下載並自動更新？（完成後需重啟 KOReader）")
                    deps.UIManager:show(deps.ConfirmBox:new {
                        text = table.concat(lines, ""),
                        ok_text = "立即更新",
                        cancel_text = "稍後再說",
                        ok_callback = function()
                            self:installPluginUpdate(info)
                        end,
                    })
                    return
                end
                table.insert(lines, "\n請至以下頁面下載更新：\n" .. Updater.RELEASES_URL)
                deps.UIManager:show(deps.InfoMessage:new {
                    text = table.concat(lines, ""),
                })
            end,
        })
    end

    function View:openOverflowMenu()
        local items = {
            {
                id = "guide",
                icon = "info",
                text = "使用說明",
                callback = function()
                    GuideView.show()
                end,
            },
            {
                id = "settings",
                icon = "appbar.settings",
                text = "文獻庫設定",
                callback = function()
                    SettingsDialog.show(function()
                        self:refresh()
                    end)
                end,
            },
        }
        local recent = Settings:getRecentDownloads()
        if #recent > 0 then
            table.insert(items, {
                id = "recent",
                icon = "appbar.filebrowser",
                text = string.format("最近下載（%d 本）", #recent),
                callback = function()
                    HomeView.showRecentDownloads(self.on_open_book, function()
                        self:refresh()
                    end)
                end,
            })
        end
        table.insert(items, {
            id = "update_indexes",
            icon = "cre.render.reload",
            text = "更新本地索引",
            callback = function()
                self:updateLocalIndexes()
            end,
        })
        table.insert(items, {
            id = "check_update",
            icon = "appbar.tools",
            text = "檢查外掛更新",
            callback = function()
                self:checkForUpdate()
            end,
        })
        table.insert(items, {
            id = "exit",
            icon = "close",
            text = "關閉開卷文獻庫",
            callback = function()
                UIKit.closeAllScreens(deps)
            end,
        })
        return UIKit.showAnchoredMenu(deps, { items = items })
    end

    function View:buildIndexUpdateBanner(content_w)
        if self.index_banner_dismissed then
            return nil
        end
        local nm = deps.NetworkMgr
        local is_online = nm and type(nm.isOnline) == "function" and nm:isOnline() == true
        if not is_online then
            return nil
        end
        if not Settings:shouldSuggestIndexUpdate(nil, nil, IndexStore.getNewestBundledTimestamp()) then
            return nil
        end
        local sc = deps.sc
        local theme = UIKit.getTheme(deps)
        local dismiss_w = sc(40)
        local gap = sc(6)
        local update_btn = UIKit.createButton(deps, {
            text = "書庫索引已超過 7 天未更新 · 點此同步最新資料",
            width = math.max(sc(160), content_w - dismiss_w - gap),
            height = sc(38),
            text_font_size = 15,
            min_font_size = 13,
            bold = false,
            radius = sc(18),
            tone = "chip",
            border_color = theme.border,
            show_parent = self,
            callback = function()
                self:updateLocalIndexes()
            end,
        })
        local close_btn = UIKit.createButton(deps, {
            text = "×",
            width = dismiss_w,
            height = sc(38),
            text_font_size = 18,
            min_font_size = 14,
            bold = false,
            radius = sc(18),
            tone = "chip",
            border_color = theme.border,
            show_parent = self,
            callback = function()
                Settings:snoozeIndexUpdate(os.time())
                self.index_banner_dismissed = true
                self:refresh()
            end,
        })
        return deps.HorizontalGroup:new {
            align = "center",
            update_btn,
            deps.HorizontalSpan:new { width = gap },
            close_btn,
        }
    end

    function View:buildWelcomeBanner(content_w)
        if Settings:isWelcomeSeen() then
            return nil
        end
        local sc = deps.sc
        local btn_w = sc(92)
        local pad_h = sc(10)
        local text_w = math.max(sc(140), content_w - (pad_h * 2) - btn_w - sc(10) - sc(2))
        local tip = deps.TextBoxWidget:new {
            text = "新手上路：直接點下方書名試搜，或點右上角選單看 3 步驟「使用說明」！",
            face = deps.getFace(17, false),
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
            width = text_w,
            alignment = "left",
        }
        local ok_btn = UIKit.createButton(deps, {
            text = "知道了",
            width = btn_w,
            height = sc(38),
            text_font_size = 16,
            min_font_size = 14,
            padding_h = sc(4),
            show_parent = self,
            callback = function()
                Settings:setWelcomeSeen(true)
                self:refresh()
            end,
        })
        return UIKit.createCardFrame(
            deps,
            content_w,
            deps.HorizontalGroup:new {
                align = "center",
                tip,
                deps.HorizontalSpan:new { width = sc(10) },
                ok_btn,
            },
            {
                padding_left = pad_h,
                padding_right = pad_h,
                padding_top = sc(8),
                padding_bottom = sc(8),
                color = UIKit.getTheme(deps).is_color and UIKit.getTheme(deps).primary or nil,
                background = UIKit.getTheme(deps).notice_bg,
                radius = sc(4),
            }
        )
    end

    function View:buildSearchTab(content_w, enabled_count, total_sources)
        local sc = deps.sc
        local items = { align = "center" }

        -- 醒目搜尋列卡片（整張可點）
        local s_pad_h = sc(14)
        local s_pad_v = sc(12)
        local s_btn_w = sc(96)
        local s_left_w = math.max(sc(140), content_w - (s_pad_h * 2) - s_btn_w - sc(10) - sc(4))
        local search_btn = UIKit.createButton(deps, {
            text = "搜尋",
            width = s_btn_w,
            height = sc(46),
            text_font_size = 19,
            min_font_size = 16,
            primary = true,
            show_parent = self,
            callback = function()
                self:openSearch("")
            end,
        })
        local search_prompt = deps.TextWidget:new {
            text = "輸入書名或作者（繁簡皆可）…",
            face = deps.getFace(19, false),
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
            max_width = s_left_w,
        }
        local search_card = UIKit.createTappableCard(deps, {
            width = content_w,
            child = deps.HorizontalGroup:new {
                align = "center",
                deps.LeftContainer:new {
                    dimen = deps.Geom:new { w = s_left_w, h = search_btn:getSize().h },
                    search_prompt,
                },
                deps.HorizontalSpan:new { width = sc(10) },
                deps.RightContainer:new {
                    dimen = deps.Geom:new { w = s_btn_w, h = search_btn:getSize().h },
                    search_btn,
                },
            },
            action_btn = search_btn,
            on_tap = function()
                self:openSearch("")
            end,
            frame_opts = {
                padding_left = s_pad_h,
                padding_right = s_pad_h,
                padding_top = s_pad_v,
                padding_bottom = s_pad_v,
                bordersize = sc(2),
                color = UIKit.getTheme(deps).border_strong,
                radius = sc(8),
            },
        })

        table.insert(items, search_card)
        table.insert(items, deps.VerticalSpan:new { width = sc(10) })

        -- 搜尋範圍與最近下載膠囊列
        local theme = UIKit.getTheme(deps)
        local recent = Settings:getRecentDownloads()
        if #recent > 0 then
            local gap = sc(8)
            local row_w = math.min(content_w, sc(480))
            local half_w = math.floor((row_w - gap) / 2)
            local scope_btn = UIKit.createButton(deps, {
                text = string.format("書源範圍 (%d/%d)", enabled_count, total_sources),
                width = half_w,
                height = sc(38),
                text_font_size = 16,
                min_font_size = 13,
                bold = false,
                radius = sc(18),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    SettingsDialog.showSourcePicker(function()
                        self:refresh()
                    end)
                end,
            })
            local recent_btn = UIKit.createButton(deps, {
                text = string.format("最近下載 (%d 本)", #recent),
                width = row_w - half_w - gap,
                height = sc(38),
                text_font_size = 16,
                min_font_size = 13,
                bold = false,
                radius = sc(18),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    HomeView.showRecentDownloads(self.on_open_book, function()
                        self:refresh()
                    end)
                end,
            })
            table.insert(
                items,
                deps.HorizontalGroup:new {
                    align = "center",
                    scope_btn,
                    deps.HorizontalSpan:new { width = gap },
                    recent_btn,
                }
            )
        else
            local scope_btn = UIKit.createButton(deps, {
                text = string.format("搜尋範圍：已啟用 %d / %d 個書源（點此切換）", enabled_count, total_sources),
                width = math.min(content_w, sc(480)),
                height = sc(38),
                text_font_size = 16,
                min_font_size = 14,
                bold = false,
                radius = sc(18),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    SettingsDialog.showSourcePicker(function()
                        self:refresh()
                    end)
                end,
            })
            table.insert(items, scope_btn)
        end
        table.insert(items, deps.VerticalSpan:new { width = sc(16) })

        -- 最近搜尋（最多顯示 6 個標籤）
        local history = Settings:getSearchHistory()
        if #history > 0 then
            local show_hist = {}
            for i = 1, math.min(#history, 6) do
                table.insert(show_hist, history[i])
            end
            local clear_w = sc(72)
            local lbl_w = math.max(sc(100), content_w - clear_w - sc(8))
            local hist_header = deps.HorizontalGroup:new {
                align = "center",
                deps.LeftContainer:new {
                    dimen = deps.Geom:new { w = lbl_w, h = sc(32) },
                    deps.TextWidget:new {
                        text = "最近搜尋",
                        face = deps.getFace(18, true),
                        bold = true,
                        fgcolor = deps.Blitbuffer.COLOR_BLACK,
                        max_width = lbl_w,
                    },
                },
                deps.HorizontalSpan:new { width = sc(8) },
                deps.RightContainer:new {
                    dimen = deps.Geom:new { w = clear_w, h = sc(32) },
                    UIKit.createButton(deps, {
                        text = "清除",
                        width = clear_w,
                        height = sc(30),
                        text_font_size = 15,
                        min_font_size = 13,
                        bold = false,
                        border_color = deps.Blitbuffer.COLOR_DARK_GRAY,
                        show_parent = self,
                        callback = function()
                            Settings:clearSearchHistory()
                            self:refresh()
                        end,
                    }),
                },
            }
            table.insert(items, hist_header)
            table.insert(items, deps.VerticalSpan:new { width = sc(8) })
            table.insert(
                items,
                UIKit.createTagChips(deps, show_hist, content_w, function(q)
                    self:runQuickSearch(q)
                end, self)
            )
            table.insert(items, deps.VerticalSpan:new { width = sc(18) })
        end

        -- 新手試搜推薦
        table.insert(
            items,
            deps.LeftContainer:new {
                dimen = deps.Geom:new { w = content_w, h = sc(28) },
                deps.TextWidget:new {
                    text = "新手試搜推薦（點一下就能找）",
                    face = deps.getFace(18, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = content_w,
                },
            }
        )
        table.insert(items, deps.VerticalSpan:new { width = sc(10) })
        table.insert(
            items,
            UIKit.createTagChips(deps, UIKit.RECOMMENDED_QUERIES, content_w, function(q)
                self:runQuickSearch(q)
            end, self)
        )

        -- 底部狀態列
        local zh_state = Settings:getExpandZhSearch() and "開" or "關"
        local status_text = string.format(
            "下載位置：%s · 繁簡雙向：%s",
            UIKit.shortenPath(Settings:getDownloadDir(), 26),
            zh_state
        )
        local footer = deps.VerticalGroup:new {
            align = "center",
            deps.LineWidget:new {
                dimen = deps.Geom:new { w = content_w, h = sc(1) },
                background = theme.divider,
            },
            deps.VerticalSpan:new { width = sc(8) },
            deps.TextWidget:new {
                text = status_text,
                face = deps.getFace(16, false),
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                max_width = content_w,
            },
            deps.VerticalSpan:new { width = sc(8) },
        }

        self.total_pages = 1
        return deps.VerticalGroup:new(items), footer
    end

    function View:buildBrowseShortcutsBar(content_w)
        local pinned = Settings:getPinnedShelves()
        local last = Settings:getLastShelf()
        if #pinned == 0 and not last then
            return nil
        end
        local sc = deps.sc
        local theme = UIKit.getTheme(deps)
        local bar_h = sc(34)
        local on_changed = function()
            self:refresh()
        end

        if #pinned > 0 and last then
            local gap = sc(8)
            local half_w = math.floor((content_w - gap) / 2)
            local last_title = (last.title ~= "" and last.title) or last.source_name or last.source_id
            local left_btn = UIKit.createButton(deps, {
                text = string.format("★ 常逛分類 (%d)", #pinned),
                width = half_w,
                height = bar_h,
                text_font_size = 16,
                min_font_size = 13,
                bold = false,
                radius = sc(16),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    HomeView.showPinnedShelves(self.on_open_book, on_changed)
                end,
            })
            local right_btn = UIKit.createButton(deps, {
                text = "↺ 上次：" .. Format.utf8Truncate(last_title, 14),
                width = content_w - half_w - gap,
                height = bar_h,
                text_font_size = 16,
                min_font_size = 13,
                bold = false,
                radius = sc(16),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    HomeView.openSavedShelf(deps, last, self.on_open_book, on_changed, "last")
                end,
            })
            return deps.HorizontalGroup:new {
                align = "center",
                left_btn,
                deps.HorizontalSpan:new { width = gap },
                right_btn,
            }
        end

        if #pinned > 0 then
            return UIKit.createButton(deps, {
                text = string.format("★ 常逛分類 (%d) · 點此快速前往", #pinned),
                width = content_w,
                height = bar_h,
                text_font_size = 16,
                min_font_size = 13,
                bold = false,
                radius = sc(16),
                tone = "chip",
                border_color = theme.border,
                show_parent = self,
                callback = function()
                    HomeView.showPinnedShelves(self.on_open_book, on_changed)
                end,
            })
        end

        local last_title = (last.title ~= "" and last.title) or last.source_name or last.source_id
        return UIKit.createButton(deps, {
            text = "↺ 繼續上次瀏覽：" .. Format.utf8Truncate(last_title, 22),
            width = content_w,
            height = bar_h,
            text_font_size = 16,
            min_font_size = 13,
            bold = false,
            radius = sc(16),
            tone = "chip",
            border_color = theme.border,
            show_parent = self,
            callback = function()
                HomeView.openSavedShelf(deps, last, self.on_open_book, on_changed, "last")
            end,
        })
    end

    function View:buildBrowseTab(content_w, full_body_h, paged_body_h, browsable)
        local sc = deps.sc
        local card_gap = sc(6)
        local noop = function() end
        local shortcut_bar = self:buildBrowseShortcutsBar(content_w)
        local shortcut_h = shortcut_bar and (shortcut_bar:getSize().h + sc(6)) or 0
        local adj_full_h = math.max(sc(140), full_body_h - shortcut_h)
        local adj_paged_h = math.max(sc(140), paged_body_h - shortcut_h)

        local per_page = 1
        if #browsable > 0 then
            local sample = buildShelfCard(deps, content_w, browsable[1], self, noop)
            local ssz = sample and sample.getSize and sample:getSize()
            local sample_h = ((ssz and tonumber(ssz.h)) or sc(100)) + sc(2)
            local fit_without_footer = UIKit.computePerPage(adj_full_h, sample_h, card_gap)
            if #browsable <= fit_without_footer then
                per_page = #browsable
            else
                per_page = UIKit.computePerPage(adj_paged_h, sample_h, card_gap)
            end
        end
        self.per_page = per_page

        local paged = UIKit.paginate(browsable, self.page, per_page)
        self.page = paged.page
        self.total_pages = paged.total_pages

        local col = deps.VerticalGroup:new { align = "center" }
        if shortcut_bar then
            table.insert(col, shortcut_bar)
            table.insert(col, deps.VerticalSpan:new { width = sc(6) })
        end
        for idx, entry in ipairs(paged.items) do
            local chosen = entry
            table.insert(
                col,
                buildShelfCard(deps, content_w, chosen, self, function()
                    BrowserView.browseSource(chosen.source, nil, self.on_open_book, {
                        on_downloaded = function()
                            self:refresh()
                        end,
                        on_shelves_changed = function()
                            self:refresh()
                        end,
                    })
                end)
            )
            if idx < #paged.items then
                table.insert(col, deps.VerticalSpan:new { width = card_gap })
            end
        end

        local footer = nil
        if self.total_pages > 1 then
            footer = UIKit.createFooterPagination(deps, {
                content_w = content_w,
                page = self.page,
                total_pages = self.total_pages,
                show_parent = self,
                on_prev = function()
                    self:onPrevPage()
                end,
                on_next = function()
                    self:onNextPage()
                end,
                on_jump_page = function(target)
                    self.page = target
                    self:refresh()
                end,
            })
        end

        return col, footer
    end

    function View:buildLibrariesTab(content_w, body_h, libraries)
        local sc = deps.sc
        if #libraries == 0 then
            self.total_pages = 1
            local empty = UIKit.createEmptyStateCard(deps, {
                content_w = content_w,
                title = "尚未新增私人書庫",
                body = "如果你平常有用 Calibre、Calibre-Web、Kavita 或 Komga 整理電子書，"
                    .. "可以把 OPDS 網址加進來，直接在開卷文獻庫逛書庫與下載。",
                top_span = sc(16),
                padding = sc(22),
                show_parent = self,
                button = {
                    text = "＋ 新增第一個私人書庫",
                    width = math.min(content_w - sc(48), sc(320)),
                    height = sc(50),
                    callback = function()
                        LibraryDialog.showAdd(function()
                            self:refresh()
                        end)
                    end,
                },
            })
            return empty, nil
        end

        local add_btn = UIKit.createButton(deps, {
            text = "＋ 新增私人書庫（OPDS）",
            width = content_w,
            height = sc(46),
            text_font_size = 18,
            min_font_size = 15,
            primary = true,
            show_parent = self,
            callback = function()
                LibraryDialog.showAdd(function()
                    self:refresh()
                end)
            end,
        })

        local card_gap = sc(8)
        local list_h = math.max(sc(160), body_h - add_btn:getSize().h - sc(10))
        local noop = function() end
        local sample = buildLibraryCard(deps, content_w, libraries[1], self, noop, noop)
        local ssz = sample and sample.getSize and sample:getSize()
        local sample_h = ((ssz and tonumber(ssz.h)) or sc(100)) + sc(2)
        local per_page = UIKit.computePerPage(list_h, sample_h, card_gap)
        self.per_page = per_page

        local paged = UIKit.paginate(libraries, self.page, per_page)
        self.page = paged.page
        self.total_pages = paged.total_pages

        local col = deps.VerticalGroup:new {
            align = "center",
            add_btn,
            deps.VerticalSpan:new { width = sc(10) },
        }
        for idx, lib in ipairs(paged.items) do
            local entry = lib
            table.insert(
                col,
                buildLibraryCard(deps, content_w, entry, self, function()
                    local src = Sources.get(Libraries.sourceId(entry))
                    if src then
                        BrowserView.browseSource(src, entry.url, self.on_open_book, {
                            on_downloaded = function()
                                self:refresh()
                            end,
                            on_shelves_changed = function()
                                self:refresh()
                            end,
                        })
                    else
                        deps.UIManager:show(deps.InfoMessage:new {
                            text = "找不到此書庫來源，請嘗試移除後重新新增。",
                        })
                    end
                end, function()
                    LibraryDialog.showManageLibrary(entry, function(src, url)
                        BrowserView.browseSource(src, url, self.on_open_book, {
                            on_downloaded = function()
                                self:refresh()
                            end,
                            on_shelves_changed = function()
                                self:refresh()
                            end,
                        })
                    end, function()
                        self:refresh()
                    end)
                end)
            )
            if idx < #paged.items then
                table.insert(col, deps.VerticalSpan:new { width = card_gap })
            end
        end

        local footer = nil
        if self.total_pages > 1 then
            footer = UIKit.createFooterPagination(deps, {
                content_w = content_w,
                page = self.page,
                total_pages = self.total_pages,
                show_parent = self,
                on_prev = function()
                    self:onPrevPage()
                end,
                on_next = function()
                    self:onNextPage()
                end,
                on_jump_page = function(target)
                    self.page = target
                    self:refresh()
                end,
            })
        end

        return col, footer
    end

    function View:buildLayout()
        local sc = deps.sc
        local sw = deps.Device.screen:getWidth()
        local sh = deps.Device.screen:getHeight()
        self.dimen = deps.Geom:new { w = sw, h = sh }

        local side_pad = sc(16)
        local content_w = sw - (side_pad * 2)

        local enabled_count, total_sources = countEnabledSources()
        local browsable = collectBrowsableSources()
        local libraries = Settings:getLibraries()

        local header_block = UIKit.createHeader(deps, {
            content_w = content_w,
            title = "開卷文獻庫",
            subtitle = string.format("免費合法中文書 · 已啟用 %d 個書源", enabled_count),
            show_parent = self,
            right_buttons = {
                {
                    icon = "appbar.menu",
                    fallback_text = "☰",
                    width = sc(48),
                    height = sc(44),
                    icon_size = sc(28),
                    bordersize = 0,
                    callback = function()
                        self:openOverflowMenu()
                    end,
                },
            },
        })

        local tab_bar = UIKit.createSegmentedBar(deps, {
            items = {
                { key = "search", label = "找書" },
                { key = "browse", label = string.format("逛書架 (%d)", #browsable) },
                {
                    key = "libraries",
                    label = (#libraries > 0) and string.format("我的書庫 (%d)", #libraries) or "我的書庫",
                },
            },
            active_key = self.tab,
            content_w = content_w,
            gap = sc(8),
            height = sc(42),
            font_size = 19,
            min_font_size = 15,
            show_parent = self,
            on_select = function(target)
                self:switchTab(target)
            end,
        })

        local footer_h = UIKit.measureFooterHeight(deps, content_w)
        local welcome_bar = self:buildWelcomeBanner(content_w)
        local welcome_h = welcome_bar and (welcome_bar:getSize().h + sc(10)) or 0
        local index_bar = (not welcome_bar) and self:buildIndexUpdateBanner(content_w) or nil
        local index_h = index_bar and (index_bar:getSize().h + sc(10)) or 0
        local top_used_h = header_block:getSize().h + sc(8) + tab_bar:getSize().h + sc(10) + welcome_h + index_h
        local full_body_h = math.max(sc(180), sh - top_used_h - sc(12))
        local body_h = math.max(sc(180), sh - top_used_h - footer_h - sc(10))

        local body_widget, footer_widget
        if self.tab == "browse" then
            body_widget, footer_widget = self:buildBrowseTab(content_w, full_body_h, body_h, browsable)
        elseif self.tab == "libraries" then
            body_widget, footer_widget = self:buildLibrariesTab(content_w, body_h, libraries)
        else
            body_widget, footer_widget = self:buildSearchTab(content_w, enabled_count, total_sources)
        end

        local main_items = {
            align = "center",
            header_block,
            deps.VerticalSpan:new { width = sc(8) },
            tab_bar,
            deps.VerticalSpan:new { width = sc(10) },
        }
        if welcome_bar then
            table.insert(main_items, welcome_bar)
            table.insert(main_items, deps.VerticalSpan:new { width = sc(10) })
        elseif index_bar then
            table.insert(main_items, index_bar)
            table.insert(main_items, deps.VerticalSpan:new { width = sc(10) })
        end
        table.insert(main_items, body_widget)

        self[1] = UIKit.createFullScreenScaffold(
            deps,
            sw,
            sh,
            side_pad,
            deps.VerticalGroup:new(main_items),
            footer_widget
        )
    end

    return View
end

function HomeView.show(on_open_book, opts)
    opts = opts or {}
    local deps = UIKit.loadDeps()
    UIKit.closeAllScreens(deps)
    local View = buildHomeViewClass(deps)
    local view = View:new {
        tab = opts.initial_tab or "search",
        page = 1,
        on_open_book = on_open_book,
    }
    deps.UIManager:show(view)
    return view
end

HomeView._buildHomeViewClass = buildHomeViewClass

return HomeView
