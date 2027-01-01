-- 搜尋對話框與執行器：自動記錄最近搜尋、顯示等待提示並串接篩選與載入更多
local StringUtil = require("kaijuan.util.stringutil")
local Cache = require("kaijuan.util.cache")
local MultiSearch = require("kaijuan.api.multisearch")
local Sources = require("kaijuan.api.sources")
local Settings = require("kaijuan.settings.settings")
local BrowserView = require("kaijuan.ui.browserview")
local UIKit = require("kaijuan.ui.uikit")

local SearchDialog = {}

-- 搜尋在 Trapper 子程序執行，書源模組內的記憶體快取無法回到主程序，因此結果快取放在主程序這一層
local RESULT_CACHE_TTL_SECONDS = 600
local RESULT_CACHE_MAX_ENTRIES = 8
local result_cache = Cache.new(RESULT_CACHE_TTL_SECONDS, RESULT_CACHE_MAX_ENTRIES)

function SearchDialog.clearCache()
    result_cache:clear()
end

-- 快取鍵涵蓋所有會改變結果的條件：關鍵字、啟用書源、繁簡雙向擴展、繁簡偏好
function SearchDialog.cacheKey(query, enabled)
    return table.concat({
        query,
        table.concat(enabled, ","),
        Settings:getExpandZhSearch() and "1" or "0",
        Settings:getScript(),
    }, "\31")
end

-- 執行多書源搜尋並開啟卡片式結果頁
function SearchDialog.executeSearch(query, on_open_book, on_browse_folder, opts)
    opts = opts or {}
    local deps = UIKit.loadDeps()
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "請輸入書名或作者關鍵字。",
        })
        return nil
    end

    local enabled = Settings:getEnabledSources()
    if #enabled == 0 then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "目前沒有啟用任何書源。\n請點首頁右上角選單 →「文獻庫設定」開啟至少一個來源。",
        })
        return nil
    end

    Settings:addSearchHistory(trimmed)
    if type(opts.on_history_changed) == "function" then
        opts.on_history_changed()
    end

    local waiting_text = string.format("正在搜尋《%s》…", trimmed)
    if Settings:getExpandZhSearch() then
        waiting_text = waiting_text .. "\n已開啟繁簡雙向查詢，請稍候"
    end

    local browse_folder_fn = on_browse_folder
        or function(folder)
            local src = folder and folder.source_id and Sources.get(folder.source_id)
            if src and src.CAN_BROWSE then
                BrowserView.browseSource(src, folder.url, on_open_book, {
                    on_downloaded = opts.on_downloaded,
                })
            else
                deps.UIManager:show(deps.InfoMessage:new {
                    text = "找不到對應的書庫，無法開啟此目錄。",
                })
            end
        end

    local load_more_fn = function(next_pages, on_complete)
        return UIKit.runAsyncTask(deps, {
            message = "正在載入更多書籍…",
            work = function()
                return MultiSearch.loadMore(next_pages)
            end,
            on_done = function(completed, more)
                if not completed then
                    return nil
                end
                if type(on_complete) == "function" then
                    on_complete(more)
                end
                return more
            end,
        })
    end

    local function showResults(result)
        return BrowserView.showSearchResults("搜尋：" .. trimmed, result, on_open_book, browse_folder_fn, load_more_fn, {
            on_downloaded = opts.on_downloaded,
            on_new_search = function()
                SearchDialog.show(on_open_book, on_browse_folder, {
                    initial_query = trimmed,
                    on_history_changed = opts.on_history_changed,
                    on_downloaded = opts.on_downloaded,
                })
            end,
        })
    end

    -- 命中快取時直接顯示，不需連網也不必等待
    local cache_key = SearchDialog.cacheKey(trimmed, enabled)
    local cached = result_cache:get(cache_key)
    if cached then
        return showResults(cached)
    end

    local offline_only_sources = {
        datagov = true,
        moj_law = true,
        moex = true,
        openmuseum = true,
        tcmb = true,
        cbeta = true,
        scriptures = true,
    }
    local need_online = false
    for __, sid in ipairs(enabled) do
        if not offline_only_sources[sid] then
            need_online = true
            break
        end
    end

    return UIKit.runAsyncTask(deps, {
        message = waiting_text,
        require_online = need_online,
        work = function()
            return MultiSearch.search(trimmed)
        end,
        on_done = function(completed, result)
            if not completed then
                deps.UIManager:show(deps.InfoMessage:new {
                    text = "已取消搜尋。",
                    timeout = 2,
                })
                return nil
            end
            -- 有書源失敗的結果不快取，避免暫時性錯誤被保留
            if type(result) == "table" and #(result.errors or {}) == 0 then
                result_cache:set(cache_key, result)
            end
            return showResults(result)
        end,
    })
end

function SearchDialog.show(on_open_book, on_browse_folder, opts)
    opts = opts or {}
    local deps = UIKit.loadDeps()
    local dialog
    dialog = deps.InputDialog:new {
        title = "搜尋合法中文書",
        input = opts.initial_query or "",
        input_hint = "輸入書名或作者（繁簡皆可）",
        buttons = {
            {
                {
                    text = "取消",
                    callback = function()
                        deps.UIManager:close(dialog)
                    end,
                },
                {
                    text = "搜尋",
                    is_enter_default = true,
                    callback = function()
                        local query = StringUtil.trim(dialog:getInputText() or "")
                        if query == "" then
                            deps.UIManager:show(deps.InfoMessage:new {
                                text = "請輸入書名或作者關鍵字。",
                            })
                            return
                        end
                        if #Settings:getEnabledSources() == 0 then
                            deps.UIManager:show(deps.InfoMessage:new {
                                text = "目前沒有啟用任何書源。\n請先到「設定」啟用至少一個書源。",
                            })
                            return
                        end
                        deps.UIManager:close(dialog)
                        SearchDialog.executeSearch(query, on_open_book, on_browse_folder, opts)
                    end,
                },
            },
        },
    }
    deps.UIManager:show(dialog)
    if type(dialog.onShowKeyboard) == "function" then
        dialog:onShowKeyboard()
    end
    return dialog
end

return SearchDialog
