-- 統一卡片式瀏覽視圖：搜尋結果篩選與載入更多 + OPDS 多層書架導覽（含返回堆疊）
local StringUtil = require("kaijuan.util.stringutil")
local ZhUtil = require("kaijuan.util.zhutil")
local Book = require("kaijuan.api.book")
local Sources = require("kaijuan.api.sources")
local Settings = require("kaijuan.settings.settings")
local BookDialog = require("kaijuan.ui.bookdialog")
local UIKit = require("kaijuan.ui.uikit")

local BrowserView = {}

local function recordLastShelf(source, url, title, on_shelves_changed)
    if source and StringUtil.assertValidString(source.ID) then
        Settings:setLastShelf({
            source_id = source.ID,
            url = url or "",
            title = title or source.NAME or "",
            source_name = source.NAME or "",
        })
    end
    if type(on_shelves_changed) == "function" then
        on_shelves_changed()
    end
end

function BrowserView.openBookWithMediaWikiChoices(deps, book, source, on_open_book, refresh_cb, download_direct)
    local fallback = function()
        if download_direct then
            BookDialog.downloadBook(book, on_open_book, refresh_cb)
        else
            BookDialog.show(book, on_open_book, refresh_cb)
        end
    end
    if
        not (
            book
            and not book.is_chapter
            and source
            and (
                type(source.fetchPageStructure) == "function"
                or (book.wiki_site == "wikibooks" and type(source.fetchSubpages) == "function")
            )
        )
    then
        fallback()
        return
    end
    UIKit.runAsyncTask(deps, {
        message = "正在檢查《" .. (book.page_title or book.display_title or "維基頁面") .. "》內容結構…",
        require_online = true,
        work = function()
            if book.wiki_site == "wikibooks" and type(source.fetchSubpages) == "function" then
                local chapters, err = source.fetchSubpages("wikibooks", book.page_title)
                return (chapters and #chapters > 0) and { kind = "collection", entries = chapters } or nil, err
            end
            return source.fetchPageStructure(book.wiki_site or "wikisource", book.page_title)
        end,
        on_done = function(completed, structure)
            if not completed then
                return
            end
            if
                not structure
                or (structure.kind ~= "collection" and structure.kind ~= "versions")
                or type(structure.entries) ~= "table"
                or #structure.entries == 0
            then
                fallback()
                return
            end
            local choice_dialog
            local choice_label = structure.kind == "versions" and "選擇版本" or "逐篇瀏覽"
            choice_dialog = deps.ButtonDialog:new {
                title = (structure.kind == "versions" and "此頁包含多個版本" or "此頁是分篇目錄"),
                title_align = "left",
                buttons = {
                    {
                        {
                            text = string.format("%s（%d）", choice_label, #structure.entries),
                            callback = function()
                                deps.UIManager:close(choice_dialog)
                                BrowserView.showSearchResults(
                                    tostring(book.display_title or book.page_title) .. " · " .. choice_label,
                                    {
                                        books = structure.entries,
                                        folders = {},
                                        errors = {},
                                        next_pages = {},
                                    },
                                    on_open_book,
                                    nil,
                                    nil,
                                    { on_downloaded = refresh_cb }
                                )
                            end,
                        },
                    },
                    {
                        {
                            text = download_direct and "仍下載整頁" or "仍查看整頁",
                            callback = function()
                                deps.UIManager:close(choice_dialog)
                                fallback()
                            end,
                        },
                    },
                    {
                        {
                            text = "取消",
                            callback = function()
                                deps.UIManager:close(choice_dialog)
                            end,
                        },
                    },
                },
            }
            deps.UIManager:show(choice_dialog)
        end,
    })
end

BrowserView.openBookWithChapters = BrowserView.openBookWithMediaWikiChoices

local function canChooseMediaWikiEntries(book, source)
    return book
        and book.wiki_site
        and not book.is_chapter
        and source
        and (
            type(source.fetchPageStructure) == "function"
            or (book.wiki_site == "wikibooks" and type(source.fetchSubpages) == "function")
        )
end

-- 純資料輔助：依關鍵字本地過濾書架目錄與書目（支援繁簡雙向，不發網路請求）
function BrowserView.filterShelfItems(data, query)
    data = data or {}
    local raw_folders = data.folders or {}
    local raw_books = data.books or {}
    local trimmed = StringUtil.trim(query or "")
    if trimmed == "" then
        return { folders = raw_folders, books = raw_books }
    end

    local queries = ZhUtil.expandQuery(trimmed)
    local needles = {}
    for __, q in ipairs(queries) do
        table.insert(needles, q:lower())
    end

    local function matches(...)
        for i = 1, select("#", ...) do
            local field = select(i, ...)
            if type(field) == "string" and field ~= "" then
                local lower = field:lower()
                for __, needle in ipairs(needles) do
                    if lower:find(needle, 1, true) then
                        return true
                    end
                end
            end
        end
        return false
    end

    local folders = {}
    for __, folder in ipairs(raw_folders) do
        if matches(folder.title, folder.summary, folder.search_text) then
            table.insert(folders, folder)
        end
    end

    local books = {}
    for __, book in ipairs(raw_books) do
        if matches(book.display_title, book.title, book.authors, book.description, book.year) then
            table.insert(books, book)
        end
    end

    return { folders = folders, books = books }
end

-- 純資料輔助：依書源篩選搜尋結果，並回傳可顯示的書源分頁標籤
function BrowserView.filterResultItems(result, source_filter)
    result = result or {}
    local active = source_filter or "all"
    local counts = {}
    local source_order = {}

    local function recordSource(sid)
        sid = sid or "unknown"
        if not counts[sid] then
            counts[sid] = 0
            table.insert(source_order, sid)
        end
        counts[sid] = counts[sid] + 1
    end

    local all_folders = result.folders or {}
    local all_books = result.books or {}
    local items = {}

    for __, folder in ipairs(all_folders) do
        local sid = folder.source_id or "unknown"
        recordSource(sid)
        if active == "all" or active == sid then
            table.insert(items, { kind = "folder", data = folder, source_id = sid })
        end
    end

    for __, book in ipairs(all_books) do
        local sid = book.source or "unknown"
        recordSource(sid)
        if active == "all" or active == sid then
            table.insert(items, { kind = "book", data = book, source_id = sid })
        end
    end

    local total_count = #all_folders + #all_books
    local source_tabs = {
        { id = "all", label = string.format("全部 (%d)", total_count), count = total_count },
    }
    for __, sid in ipairs(source_order) do
        local src = Sources.get(sid)
        local info = UIKit.getSourceInfo(sid, src)
        table.insert(source_tabs, {
            id = sid,
            label = string.format("%s (%d)", info.short_name, counts[sid]),
            count = counts[sid],
        })
    end

    return items, source_tabs
end

-- 純資料輔助：合併「載入更多」結果並去重
function BrowserView.mergeMoreResults(current_result, more_result)
    current_result = current_result or {}
    more_result = more_result or {}

    local books = {}
    local folders = {}
    local errors = {}
    local seen_books = {}
    local seen_folders = {}

    local function addFolder(folder)
        local sid = folder.source_id or "unknown"
        local key = sid .. ":" .. tostring(folder.url or folder.id or folder.title)
        if not seen_folders[key] then
            seen_folders[key] = true
            table.insert(folders, folder)
            return true
        end
        return false
    end

    local function addBook(book)
        local sid = book.source or "unknown"
        local key = sid .. ":" .. tostring(book.id or book.title)
        if not seen_books[key] then
            seen_books[key] = true
            table.insert(books, book)
            return true
        end
        return false
    end

    for __, folder in ipairs(current_result.folders or {}) do
        addFolder(folder)
    end
    for __, book in ipairs(current_result.books or {}) do
        addBook(book)
    end
    for __, e in ipairs(current_result.errors or {}) do
        table.insert(errors, e)
    end

    local added_count = 0
    for __, folder in ipairs(more_result.folders or {}) do
        if addFolder(folder) then
            added_count = added_count + 1
        end
    end
    for __, book in ipairs(more_result.books or {}) do
        if addBook(book) then
            added_count = added_count + 1
        end
    end
    for __, e in ipairs(more_result.errors or {}) do
        table.insert(errors, e)
    end

    return {
        books = books,
        folders = folders,
        errors = errors,
        queries = current_result.queries,
        next_pages = more_result.next_pages or {},
    },
        added_count
end

local function buildFolderCard(deps, width, folder, show_parent, on_open)
    local sc = deps.sc
    local desc_text = StringUtil.assertValidString(folder.summary)
            and StringUtil.trim(StringUtil.collapseWhitespace(folder.summary))
        or "分類目錄 · 點此瀏覽內容"
    local sid = folder.source_id
        or (type(show_parent) == "table" and show_parent.source and show_parent.source.ID)
        or nil
    return UIKit.createActionCard(deps, {
        width = width,
        pad_v = sc(6),
        btn_height = sc(40),
        btn_text = "開啟",
        btn_primary = false,
        accent_color = sid and UIKit.getSourceColor(deps, sid) or nil,
        show_parent = show_parent,
        on_button = on_open,
        on_tap = on_open,
        build_left = function(left_w)
            return deps.VerticalGroup:new {
                align = "left",
                deps.TextWidget:new {
                    text = "◆ " .. (folder.title or "未命名目錄"),
                    face = deps.getFace(19, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(2) },
                deps.TextWidget:new {
                    text = desc_text,
                    face = deps.getFace(16, false),
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
            }
        end,
    })
end

local function buildBookCard(deps, width, book, show_parent, on_open_detail, on_quick_download)
    local sc = deps.sc
    local source = Sources.get(book.source)
    local source_info = UIKit.getSourceInfo(book.source, source)
    local subtitle = UIKit.formatBookSubtitle(book, source_info)
    local meta = UIKit.formatBookMeta(book)
    local existing_path = (not book.is_indirect)
            and Book.existingPath(book, Settings:getDownloadDir(), Settings:getGroupBySource())
        or nil
    local meta_widget
    if existing_path then
        local badge = UIKit.createStatusBadge(deps, "✓ 已下載", "success")
        local bsz = badge and badge.getSize and badge:getSize()
        local bw = (bsz and tonumber(bsz.w)) or sc(64)
        local badge_gap = sc(6)
        local meta_max_w = math.max(sc(40), 1000)
        meta_widget = { badge = badge, gap = badge_gap, bw = bw, meta = meta, max_w = meta_max_w }
    end

    local is_indirect = book.is_indirect == true
    local btn_text = is_indirect and "查看" or (existing_path and "閱讀" or "下載")
    local btn_primary = (not is_indirect) and (not existing_path)
    local btn_cb
    if is_indirect then
        btn_cb = on_open_detail
    elseif existing_path then
        btn_cb = function()
            if type(show_parent) == "table" and show_parent.on_open_book then
                show_parent.on_open_book(existing_path)
            else
                on_open_detail()
            end
        end
    else
        btn_cb = on_quick_download
    end

    return UIKit.createActionCard(deps, {
        width = width,
        pad_v = sc(6),
        btn_height = sc(40),
        btn_text = btn_text,
        btn_primary = btn_primary,
        btn_tone = existing_path and "success" or nil,
        accent_color = UIKit.getSourceColor(deps, book.source),
        show_parent = show_parent,
        on_button = btn_cb,
        on_tap = on_open_detail,
        build_left = function(left_w)
            local meta_row
            if meta_widget then
                meta_row = deps.HorizontalGroup:new {
                    align = "center",
                    meta_widget.badge,
                    deps.HorizontalSpan:new { width = meta_widget.gap },
                    deps.TextWidget:new {
                        text = meta_widget.meta,
                        face = deps.getFace(15, true),
                        bold = true,
                        fgcolor = deps.Blitbuffer.COLOR_BLACK,
                        max_width = math.max(sc(40), left_w - meta_widget.bw - meta_widget.gap),
                    },
                }
            else
                meta_row = deps.TextWidget:new {
                    text = meta,
                    face = deps.getFace(15, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                }
            end
            return deps.VerticalGroup:new {
                align = "left",
                deps.TextWidget:new {
                    text = book.display_title or book.title or "未命名書籍",
                    face = deps.getFace(19, true),
                    bold = true,
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(1) },
                deps.TextWidget:new {
                    text = subtitle,
                    face = deps.getFace(16, false),
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = left_w,
                },
                deps.VerticalSpan:new { width = sc(1) },
                meta_row,
            }
        end,
    })
end

-- 分別取樣最多一張目錄卡與一張書籍卡的實際渲染高度（不額外疊加假邊距），供混排動態分頁使用
local function measureCardHeights(deps, content_w, items, show_parent)
    local sample_folder = nil
    local sample_book = nil
    for __, entry in ipairs(items or {}) do
        if entry.kind == "folder" and not sample_folder then
            sample_folder = entry.data
        elseif entry.kind == "book" and not sample_book then
            sample_book = entry.data
        end
        if sample_folder and sample_book then
            break
        end
    end

    local folder_h = nil
    local book_h = nil
    local max_h = 0
    local noop = function() end
    if sample_folder then
        local card = buildFolderCard(deps, content_w, sample_folder, show_parent, noop)
        local sz = card and card.getSize and card:getSize()
        if sz and tonumber(sz.h) and sz.h > 0 then
            folder_h = sz.h
            if folder_h > max_h then
                max_h = folder_h
            end
        end
    end
    if sample_book then
        local card = buildBookCard(deps, content_w, sample_book, show_parent, noop, noop)
        local sz = card and card.getSize and card:getSize()
        if sz and tonumber(sz.h) and sz.h > 0 then
            book_h = sz.h
            if book_h > max_h then
                max_h = book_h
            end
        end
    end
    if max_h <= 0 then
        max_h = deps.sc(100)
    end
    return {
        folder = folder_h or max_h,
        book = book_h or max_h,
        max = max_h,
    }
end

local function buildResultsViewClass(deps)
    local View = UIKit.createScreenClass(deps, {
        paginated = true,
        defaults = {
            title = "搜尋結果",
            result = nil,
            source_filter = "all",
            page = 1,
            on_open_book = nil,
            on_downloaded = nil,
            on_browse_folder = nil,
            on_load_more = nil,
            on_new_search = nil,
        },
    })

    function View:onInit()
        self.result = self.result or { books = {}, folders = {}, errors = {}, next_pages = {} }
    end

    function View:hasMore()
        return self.result
            and self.result.next_pages
            and next(self.result.next_pages) ~= nil
            and type(self.on_load_more) == "function"
    end

    function View:loadMore()
        if not self:hasMore() then
            return
        end
        local handled = false
        local function applyMore(more)
            if handled or type(more) ~= "table" then
                return
            end
            handled = true
            local merged, added_count = BrowserView.mergeMoreResults(self.result, more)
            self.result = merged
            if added_count > 0 then
                self.page = self.page + 1
            end
            self:refresh()
        end
        local sync_more = self.on_load_more(self.result.next_pages, applyMore)
        if type(sync_more) == "table" then
            applyMore(sync_more)
        end
    end

    function View:openSourceFilterDialog(source_tabs)
        local dialog
        local buttons = {}
        for i = 1, #(source_tabs or {}), 2 do
            local row = {}
            for j = i, math.min(i + 1, #source_tabs) do
                local st = source_tabs[j]
                local prefix = (st.id == self.source_filter) and "✓ " or ""
                table.insert(row, {
                    text = prefix .. tostring(st.label or st.id),
                    callback = function()
                        deps.UIManager:close(dialog)
                        if self.source_filter ~= st.id then
                            self.source_filter = st.id
                            self.page = 1
                            self:refresh()
                        end
                    end,
                })
            end
            table.insert(buttons, row)
        end
        table.insert(buttons, {
            {
                text = "取消",
                callback = function()
                    deps.UIManager:close(dialog)
                end,
            },
        })
        dialog = deps.ButtonDialog:new {
            title = "依書源篩選搜尋結果",
            title_align = "left",
            buttons = buttons,
        }
        deps.UIManager:show(dialog)
        return dialog
    end

    function View:showErrorDetails()
        local lines = {}
        for __, e in ipairs((self.result and self.result.errors) or {}) do
            table.insert(
                lines,
                string.format("• %s：%s", tostring(e.name or e.source_id), UIKit.friendlyError(e.error))
            )
        end
        deps.UIManager:show(deps.InfoMessage:new {
            text = "以下書源暫時無法連線：\n\n" .. table.concat(lines, "\n"),
        })
    end

    function View:buildLayout()
        local sc = deps.sc
        local sw = deps.Device.screen:getWidth()
        local sh = deps.Device.screen:getHeight()
        self.dimen = deps.Geom:new { w = sw, h = sh }

        local side_pad = sc(16)
        local content_w = sw - (side_pad * 2)

        local items, source_tabs = BrowserView.filterResultItems(self.result, self.source_filter)
        -- 若篩選後只剩單一書源結果不存在，退回全部
        local filter_valid = (self.source_filter == "all")
        for __, st in ipairs(source_tabs) do
            if st.id == self.source_filter then
                filter_valid = true
                break
            end
        end
        if not filter_valid then
            self.source_filter = "all"
            items, source_tabs = BrowserView.filterResultItems(self.result, "all")
        end

        local total_all = #(self.result.folders or {}) + #(self.result.books or {})
        local subtitle = (self.source_filter == "all")
                and string.format("共 %d 筆結果", total_all)
            or string.format("目前篩選 %d 筆（全部 %d 筆）", #items, total_all)

        local right_btns = {}
        if type(self.on_new_search) == "function" then
            table.insert(right_btns, {
                text = "重搜",
                width = sc(72),
                callback = function()
                    UIKit.unregisterScreen(self)
                    deps.UIManager:close(self)
                    self.on_new_search()
                end,
            })
        end
        table.insert(right_btns, {
            text = "關閉",
            width = sc(72),
            callback = function()
                UIKit.closeAllScreens(deps)
            end,
        })

        local header_block = UIKit.createHeader(deps, {
            content_w = content_w,
            title = self.title,
            subtitle = subtitle,
            show_parent = self,
            left_button = {
                text = "← 返回",
                width = sc(96),
                callback = function()
                    self:onClose()
                end,
            },
            right_buttons = right_btns,
        })

        -- 若有 2 個以上書源回傳結果，顯示書源篩選列（超過 3 個書源時第 4 格顯示「更多 ▾」）
        local filter_bar = nil
        local filter_h = 0
        if #source_tabs > 2 then
            local show_tabs = {}
            if #source_tabs <= 4 then
                for i = 1, #source_tabs do
                    table.insert(show_tabs, { key = source_tabs[i].id, label = source_tabs[i].label })
                end
            else
                local active_idx = nil
                for i = 2, #source_tabs do
                    if source_tabs[i].id == self.source_filter then
                        active_idx = i
                        break
                    end
                end
                table.insert(show_tabs, { key = source_tabs[1].id, label = source_tabs[1].label })
                table.insert(show_tabs, { key = source_tabs[2].id, label = source_tabs[2].label })
                if active_idx and active_idx > 3 then
                    table.insert(show_tabs, {
                        key = source_tabs[active_idx].id,
                        label = source_tabs[active_idx].label,
                    })
                else
                    table.insert(show_tabs, { key = source_tabs[3].id, label = source_tabs[3].label })
                end
                table.insert(show_tabs, { key = "__more__", label = "更多 ▾" })
            end
            filter_bar = UIKit.createSegmentedBar(deps, {
                items = show_tabs,
                active_key = self.source_filter,
                content_w = content_w,
                gap = sc(6),
                height = sc(38),
                font_size = 17,
                min_font_size = 14,
                show_parent = self,
                on_select = function(chosen_id)
                    if chosen_id == "__more__" then
                        self:openSourceFilterDialog(source_tabs)
                        return
                    end
                    if self.source_filter ~= chosen_id then
                        self.source_filter = chosen_id
                        self.page = 1
                        self:refresh()
                    end
                end,
            })
            filter_h = filter_bar:getSize().h + sc(8)
        end

        -- 若有部分書源連線失敗，顯示可點擊的提示橫幅
        local err_bar = nil
        local err_h = 0
        local errs = (self.result and self.result.errors) or {}
        if #errs > 0 then
            local banner_btn = UIKit.createButton(deps, {
                text = string.format("注意：%d 個書源暫時無法連線（點此查看詳情）", #errs),
                width = content_w,
                height = sc(38),
                text_font_size = 16,
                min_font_size = 14,
                bold = false,
                tone = "accent",
                bordersize = sc(1),
                border_color = deps.Blitbuffer.COLOR_DARK_GRAY,
                show_parent = self,
                callback = function()
                    self:showErrorDetails()
                end,
            })
            err_bar = banner_btn
            err_h = err_bar:getSize().h + sc(8)
        end

        local footer_h = UIKit.measureFooterHeight(deps, content_w)
        local top_used_h = header_block:getSize().h + sc(8) + filter_h + err_h
        local body_h = math.max(sc(180), sh - top_used_h - footer_h - sc(6))

        local card_gap = sc(6)
        local heights = (#items > 0) and measureCardHeights(deps, content_w, items, self)
            or { folder = sc(100), book = sc(100), max = sc(100) }
        local paged = UIKit.paginateByHeight(items, self.page, body_h, card_gap, function(entry)
            return heights[entry.kind] or heights.max
        end)
        self.page = paged.page
        self.total_pages = paged.total_pages
        self.per_page = (#paged.items > 0) and #paged.items or UIKit.computePerPage(body_h, heights.max, card_gap)

        local cards_col = deps.VerticalGroup:new { align = "center" }
        if #paged.items == 0 then
            cards_col = UIKit.createEmptyStateCard(deps, {
                content_w = content_w,
                title = "找不到符合的書籍",
                body = "試試看換個較短的書名或作者關鍵字，或到「設定」確認已開啟想要的書源。",
                top_span = sc(24),
                padding = sc(24),
                show_parent = self,
                button = (type(self.on_new_search) == "function") and {
                    text = "重新搜尋",
                    width = sc(180),
                    height = sc(46),
                    callback = function()
                        deps.UIManager:close(self)
                        self.on_new_search()
                    end,
                } or nil,
            })
        else
            for idx, entry in ipairs(paged.items) do
                local card
                if entry.kind == "folder" then
                    local folder = entry.data
                    card = buildFolderCard(deps, content_w, folder, self, function()
                        if type(self.on_browse_folder) == "function" then
                            self.on_browse_folder(folder)
                        end
                    end)
                else
                    local book = entry.data
                    local refresh_cb = function(path)
                        if type(self.on_downloaded) == "function" then
                            self.on_downloaded(path)
                        end
                        self:refresh()
                    end
                    card = buildBookCard(deps, content_w, book, self, function()
                        local src = book and book.source and Sources.get(book.source)
                        if
                            book
                            and canChooseMediaWikiEntries(book, src)
                        then
                            BrowserView.openBookWithMediaWikiChoices(
                                deps,
                                book,
                                src,
                                self.on_open_book,
                                refresh_cb,
                                false
                            )
                        else
                            BookDialog.show(book, self.on_open_book, refresh_cb)
                        end
                    end, function()
                        local src = book and book.source and Sources.get(book.source)
                        if
                            book
                            and canChooseMediaWikiEntries(book, src)
                        then
                            BrowserView.openBookWithMediaWikiChoices(
                                deps,
                                book,
                                src,
                                self.on_open_book,
                                refresh_cb,
                                true
                            )
                        else
                            BookDialog.downloadBook(book, self.on_open_book, refresh_cb)
                        end
                    end)
                end
                table.insert(cards_col, card)
                if idx < #paged.items then
                    table.insert(cards_col, deps.VerticalSpan:new { width = card_gap })
                end
            end
        end

        local can_load_more = (self.page >= self.total_pages) and self:hasMore()
        local footer = UIKit.createFooterPagination(deps, {
            content_w = content_w,
            page = self.page,
            total_pages = self.total_pages,
            right_text = can_load_more and "載入更多" or "下一頁",
            right_primary = can_load_more,
            right_enabled = can_load_more or (self.page < self.total_pages),
            show_parent = self,
            on_prev = function()
                self:onPrevPage()
            end,
            on_next = function()
                if can_load_more then
                    self:loadMore()
                else
                    self:onNextPage()
                end
            end,
            on_jump_page = function(target)
                self.page = target
                self:refresh()
            end,
        })

        local main_items = {
            align = "center",
            header_block,
            deps.VerticalSpan:new { width = sc(8) },
        }
        if filter_bar then
            table.insert(main_items, filter_bar)
            table.insert(main_items, deps.VerticalSpan:new { width = sc(8) })
        end
        if err_bar then
            table.insert(main_items, err_bar)
            table.insert(main_items, deps.VerticalSpan:new { width = sc(8) })
        end
        table.insert(main_items, cards_col)

        self[1] = UIKit.createFullScreenScaffold(deps, sw, sh, side_pad, deps.VerticalGroup:new(main_items), footer)
    end

    return View
end

-- 顯示多書源搜尋結果
function BrowserView.showSearchResults(title, result, on_open_book, on_browse_folder, on_load_more, opts)
    opts = opts or {}
    local deps = UIKit.loadDeps()
    local View = buildResultsViewClass(deps)
    local view = View:new {
        title = title or "搜尋結果",
        result = result,
        on_open_book = on_open_book,
        on_downloaded = opts.on_downloaded,
        on_browse_folder = on_browse_folder,
        on_load_more = on_load_more,
        on_new_search = opts.on_new_search,
    }
    deps.UIManager:show(view)
    return view
end

local function buildShelfViewClass(deps)
    local View = UIKit.createScreenClass(deps, {
        paginated = true,
        defaults = {
            source = nil,
            current = nil,
            stack = nil,
            page = 1,
            filter_query = "",
            on_open_book = nil,
            on_downloaded = nil,
        },
        on_close = function(self)
            return self:goBackOrClose()
        end,
    })

    function View:onInit()
        self.stack = self.stack or {}
        self.filter_query = self.filter_query or ""
    end

    function View:applyFilterChip(chip)
        if not chip then
            return
        end
        if chip.url and self.source and type(self.source.browse) == "function" then
            local function finish(data, err)
                if data then
                    local new_title = data.title or (self.current and self.current.title)
                    self.current = {
                        url = chip.url,
                        title = new_title,
                        data = data,
                    }
                    self.filter_query = ""
                    self.page = 1
                    recordLastShelf(self.source, chip.url, new_title, self.on_shelves_changed)
                    self:refresh()
                elseif err then
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = "載入篩選清單失敗：\n" .. UIKit.friendlyError(err),
                    })
                end
            end
            local need_online = false
            if type(self.source.needsOnline) == "function" then
                need_online = self.source:needsOnline(chip.url)
            end
            if need_online then
                UIKit.runAsyncTask(deps, {
                    message = "正在載入篩選清單…",
                    require_online = true,
                    work = function()
                        return self.source:browse(chip.url)
                    end,
                    on_done = function(completed, data, err)
                        if completed then
                            finish(data, err)
                        end
                    end,
                })
            else
                finish(self.source:browse(chip.url))
            end
            return
        end
        self.filter_query = chip.label
        self.page = 1
        self:refresh()
    end

    function View:openQuickFilterDialog(chips)
        local dialog
        local buttons = {}
        for i = 1, #chips, 2 do
            local row = {}
            for j = i, math.min(i + 1, #chips) do
                local chip = chips[j]
                table.insert(row, {
                    text = chip.count and string.format("%s（%d）", chip.label, chip.count) or tostring(chip.label or ""),
                    callback = function()
                        deps.UIManager:close(dialog)
                        self:applyFilterChip(chip)
                    end,
                })
            end
            table.insert(buttons, row)
        end
        table.insert(buttons, {
            {
                text = "輸入自訂關鍵字…",
                callback = function()
                    deps.UIManager:close(dialog)
                    self:openFilterDialog()
                end,
            },
            {
                text = "取消",
                callback = function()
                    deps.UIManager:close(dialog)
                end,
            },
        })
        dialog = deps.ButtonDialog:new {
            title = "依類型快速過濾（免打字）",
            title_align = "left",
            buttons = buttons,
        }
        deps.UIManager:show(dialog)
        return dialog
    end

    function View:openFilterDialog()
        local dialog
        dialog = deps.InputDialog:new {
            title = "過濾目前書架清單",
            input = self.filter_query or "",
            input_hint = "輸入關鍵字（比對標題、機關、摘要，繁簡皆可）",
            buttons = {
                {
                    {
                        text = "清除",
                        callback = function()
                            deps.UIManager:close(dialog)
                            self.filter_query = ""
                            self.page = 1
                            self:refresh()
                        end,
                    },
                    {
                        text = "取消",
                        callback = function()
                            deps.UIManager:close(dialog)
                        end,
                    },
                    {
                        text = "過濾",
                        is_enter_default = true,
                        callback = function()
                            local q = StringUtil.trim(dialog:getInputText() or "")
                            deps.UIManager:close(dialog)
                            self.filter_query = q
                            self.page = 1
                            self:refresh()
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

    local function showDataGovHelp()
        deps.UIManager:show(deps.InfoMessage:new {
            text = "怎麼新增其他政府公開資料？（3 步驟）\n\n"
                .. "① 用手機或電腦打開 data.gov.tw 搜尋想看的資料\n"
                .. "② 看網頁網址最後那串數字\n"
                .. "　 例：data.gov.tw/dataset/175492 → 數字是 175492\n"
                .. "③ 回到這裡點「＋ 新增其他政府資料集」填入數字即可\n\n"
                .. "小提醒：一般閱讀直接逛精選分類就非常夠看，這個功能是留給進階補充使用的。",
        })
    end

    function View:openManageDataGovDatasets()
        local list = Settings:getDataGovDatasets()
        if #list == 0 then
            deps.UIManager:show(deps.InfoMessage:new {
                text = "目前還沒有自行新增的政府資料集。",
            })
            return nil
        end
        local dialog
        local buttons = {}
        for __, item in ipairs(list) do
            local entry = item
            table.insert(buttons, {
                {
                    text = string.format("%s（點此移除）", entry.title),
                    callback = function()
                        deps.UIManager:close(dialog)
                        deps.UIManager:show(deps.ConfirmBox:new {
                            text = string.format("確定要移除《%s》嗎？\n（只會從書架移除，不會刪除已下載的書檔）", entry.title),
                            ok_text = "確認移除",
                            cancel_text = "取消",
                            ok_callback = function()
                                Settings:removeDataGovDataset(entry.id)
                                local refreshed = self.source and self.source:browse(nil)
                                if refreshed then
                                    self.current.data = refreshed
                                end
                                self.filter_query = ""
                                self.page = 1
                                self:refresh()
                            end,
                        })
                    end,
                },
            })
        end
        table.insert(buttons, {
            {
                text = "關閉",
                callback = function()
                    deps.UIManager:close(dialog)
                end,
            },
        })
        dialog = deps.ButtonDialog:new {
            title = "管理已新增的政府資料集",
            title_align = "left",
            buttons = buttons,
        }
        deps.UIManager:show(dialog)
        return dialog
    end

    function View:openDataGovCustomMenu()
        if not (self.source and type(self.source.discover) == "function") then
            return nil
        end
        local custom_list = Settings:getDataGovDatasets()
        local dialog
        local buttons = {
            {
                {
                    text = "探索全臺官方書刊（從清單挑選）",
                    callback = function()
                        deps.UIManager:close(dialog)
                        self:openFolder({
                            title = "探索全臺官方書刊",
                            url = "datagov:explore",
                        })
                    end,
                },
            },
            {
                {
                    text = "＋ 手動輸入資料集編號新增",
                    callback = function()
                        deps.UIManager:close(dialog)
                        self:openAddDataGovDialog()
                    end,
                },
            },
            {
                {
                    text = "怎麼查資料集編號？（3 步驟教學）",
                    callback = function()
                        deps.UIManager:close(dialog)
                        showDataGovHelp()
                    end,
                },
            },
        }
        if #custom_list > 0 then
            table.insert(buttons, {
                {
                    text = string.format("管理／移除已加入的資料集 (%d)", #custom_list),
                    callback = function()
                        deps.UIManager:close(dialog)
                        self:openManageDataGovDatasets()
                    end,
                },
            })
        end
        table.insert(buttons, {
            {
                text = "關閉",
                callback = function()
                    deps.UIManager:close(dialog)
                end,
            },
        })
        dialog = deps.ButtonDialog:new {
            title = "自訂臺灣政府書庫（進階）\n一般閱讀直接逛下方精選分類即可。\n"
                .. "若想補充其他 data.gov.tw 公開資料，可從這裡新增或管理。",
            title_align = "left",
            buttons = buttons,
        }
        deps.UIManager:show(dialog)
        return dialog
    end

    function View:openAddDataGovDialog()
        if not (self.source and type(self.source.discover) == "function") then
            return nil
        end
        local dialog
        dialog = deps.InputDialog:new {
            title = "新增臺灣政府書庫資料集（進階）",
            input_hint = "填寫 data.gov.tw 網址最後的數字（例：175492）",
            buttons = {
                {
                    {
                        text = "看教學",
                        callback = function()
                            showDataGovHelp()
                        end,
                    },
                    {
                        text = "取消",
                        callback = function()
                            deps.UIManager:close(dialog)
                        end,
                    },
                    {
                        text = "新增",
                        is_enter_default = true,
                        callback = function()
                            local input = StringUtil.trim(dialog:getInputText() or "")
                            deps.UIManager:close(dialog)
                            UIKit.runAsyncTask(deps, {
                                message = "正在驗證資料集與授權資訊…",
                                work = function()
                                    return self.source.discover(input)
                                end,
                                on_done = function(completed, entry, err)
                                    if not completed then
                                        return
                                    end
                                    if not entry then
                                        deps.UIManager:show(deps.InfoMessage:new {
                                            text = "無法加入資料集：\n" .. UIKit.friendlyError(err),
                                        })
                                        return
                                    end
                                    local added, add_err = Settings:addDataGovDataset(entry)
                                    if not added then
                                        deps.UIManager:show(deps.InfoMessage:new {
                                            text = "儲存失敗：\n" .. tostring(add_err),
                                        })
                                        return
                                    end
                                    local refreshed = self.source:browse(nil)
                                    if refreshed then
                                        self.current.data = refreshed
                                    end
                                    self.filter_query = ""
                                    self.page = 1
                                    self:refresh()
                                    deps.UIManager:show(deps.InfoMessage:new {
                                        text = string.format("已加入《%s》至「我的收藏與自訂」。", added.title),
                                        timeout = 3,
                                    })
                                end,
                            })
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

    function View:openFolder(folder)
        local need_online = true
        if self.source and type(self.source.needsOnline) == "function" then
            need_online = self.source:needsOnline(folder.url)
        end
        UIKit.runAsyncTask(deps, {
            message = "正在載入書架目錄…",
            require_online = need_online,
            work = function()
                return self.source:browse(folder.url)
            end,
            on_done = function(completed, data, err)
                if not completed then
                    return
                end
                if not data then
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = "載入目錄失敗：\n" .. UIKit.friendlyError(err),
                    })
                    return
                end
                table.insert(self.stack, {
                    url = self.current.url,
                    title = self.current.title,
                    data = self.current.data,
                    page = self.page,
                })
                local new_title = data.title or folder.title or self.source.NAME
                self.current = {
                    url = folder.url,
                    title = new_title,
                    data = data,
                }
                self.filter_query = ""
                self.page = 1
                recordLastShelf(self.source, folder.url, new_title, self.on_shelves_changed)
                self:refresh()
            end,
        })
    end

    function View:goBackOrClose()
        if self.stack and #self.stack > 0 then
            local prev = table.remove(self.stack)
            self.current = {
                url = prev.url,
                title = prev.title,
                data = prev.data,
            }
            self.filter_query = ""
            self.page = prev.page or 1
            self:refresh()
            return true
        end
        UIKit.unregisterScreen(self)
        deps.UIManager:close(self)
        return true
    end

    function View:goToHome()
        local closed = UIKit.returnToHome(deps)
        if closed == 0 then
            UIKit.unregisterScreen(self)
            deps.UIManager:close(self)
        end
        return true
    end

    function View:goToSourceRoot()
        if not (self.stack and #self.stack > 0) then
            return false
        end
        local root = self.stack[1]
        self.stack = {}
        self.current = {
            url = root.url,
            title = root.title,
            data = root.data,
        }
        self.filter_query = ""
        self.page = root.page or 1
        self:refresh()
        return true
    end

    function View:openOverflowMenu()
        local data = (self.current and self.current.data) or { folders = {}, books = {} }
        local raw_count = #(data.folders or {}) + #(data.books or {})
        local has_filter = StringUtil.trim(self.filter_query or "") ~= ""
        local depth = #(self.stack or {})
        local source_info = UIKit.getSourceInfo(self.source and self.source.ID, self.source)
        local can_add_custom = (depth == 0) and self.source and (type(self.source.discover) == "function")
        local bookmark = data.bookmark_entry
        local has_dataset_bookmark = type(bookmark) == "table" and StringUtil.assertValidString(bookmark.id)
        local items = {}

        if raw_count > 0 then
            if has_filter then
                table.insert(items, {
                    id = "clear_filter",
                    icon = "appbar.search",
                    text = "清除過濾：「" .. UIKit.utf8Truncate(self.filter_query, 10) .. "」",
                    callback = function()
                        self.filter_query = ""
                        self.page = 1
                        self:refresh()
                    end,
                })
            end
            table.insert(items, {
                id = "filter",
                icon = "appbar.search",
                text = "過濾目前清單",
                callback = function()
                    self:openFilterDialog()
                end,
            })
        end

        if has_dataset_bookmark then
            local is_saved = false
            for __, existing in ipairs(Settings:getDataGovDatasets()) do
                if existing.id == bookmark.id then
                    is_saved = true
                    break
                end
            end
            table.insert(items, {
                id = "dataset_bookmark",
                icon = is_saved and "star.full" or "star.empty",
                text = is_saved and "取消收藏此資料集" or "收藏此資料集",
                callback = function()
                    if is_saved then
                        Settings:removeDataGovDataset(bookmark.id)
                    else
                        Settings:addDataGovDataset(bookmark)
                    end
                    if self.stack and self.stack[1] and self.source then
                        local refreshed = self.source:browse(nil)
                        if refreshed then
                            self.stack[1].data = refreshed
                        end
                    end
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = is_saved and "已從「我的收藏與自訂」移除。"
                            or "已收藏至「我的收藏與自訂」！",
                        timeout = 2,
                    })
                    self:refresh()
                end,
            })
        elseif
            self.source
            and StringUtil.assertValidString(self.source.ID)
            and (depth > 0 or StringUtil.assertValidString(self.current and self.current.url))
        then
            local cur_url = (self.current and self.current.url) or ""
            local cur_title = (self.current and self.current.title) or self.source.NAME or ""
            local is_pinned = Settings:isShelfPinned(self.source.ID, cur_url)
            table.insert(items, {
                id = "pin_shelf",
                icon = is_pinned and "star.full" or "star.empty",
                text = is_pinned and "取消常逛收藏" or "加入常逛分類",
                callback = function()
                    if is_pinned then
                        Settings:removePinnedShelf(self.source.ID, cur_url)
                        deps.UIManager:show(deps.InfoMessage:new {
                            text = "已取消常逛收藏。",
                            timeout = 2,
                        })
                    else
                        local added, add_err = Settings:addPinnedShelf({
                            source_id = self.source.ID,
                            url = cur_url,
                            title = cur_title,
                            source_name = self.source.NAME or "",
                        })
                        if not added then
                            deps.UIManager:show(deps.InfoMessage:new {
                                text = tostring(add_err),
                            })
                            return
                        end
                        deps.UIManager:show(deps.InfoMessage:new {
                            text = "已加入「★ 常逛分類」！",
                            timeout = 2,
                        })
                    end
                    if type(self.on_shelves_changed) == "function" then
                        self.on_shelves_changed()
                    end
                    self:refresh()
                end,
            })
        end

        if can_add_custom then
            table.insert(items, {
                id = "custom_datagov",
                icon = "appbar.tools",
                text = "自訂政府資料集",
                callback = function()
                    self:openDataGovCustomMenu()
                end,
            })
        end
        if self.source and type(self.source.searchSite) == "function" then
            table.insert(items, {
                id = "wiki_search",
                icon = "appbar.search",
                text = "搜尋維基書庫",
                callback = function()
                    self:openWikiSearchDialog(data.wiki_site)
                end,
            })
        end
        if depth >= 2 then
            table.insert(items, {
                id = "source_root",
                icon = "back.top",
                text = string.format("回到「%s」頂層", source_info.short_name),
                callback = function()
                    self:goToSourceRoot()
                end,
            })
        end
        if depth > 0 then
            table.insert(items, {
                id = "home",
                icon = "home",
                text = "回到開卷首頁",
                callback = function()
                    self:goToHome()
                end,
            })
        end
        table.insert(items, {
            id = "close",
            icon = "close",
            text = "關閉開卷文獻庫",
            callback = function()
                UIKit.closeAllScreens(deps)
            end,
        })
        return UIKit.showAnchoredMenu(deps, { items = items })
    end

    function View:loadMore()
        local data = self.current and self.current.data
        if not (data and data.next_url) then
            return
        end
        UIKit.runAsyncTask(deps, {
            message = "正在載入更多書籍…",
            work = function()
                return self.source:browse(data.next_url)
            end,
            on_done = function(completed, more, err)
                if not completed then
                    return
                end
                if not more then
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = "載入更多失敗：\n" .. UIKit.friendlyError(err),
                    })
                    return
                end
                local merged, added_count = BrowserView.mergeMoreResults({
                    folders = data.folders or {},
                    books = data.books or {},
                }, {
                    folders = more.folders or {},
                    books = more.books or {},
                })
                self.current.data = {
                    title = data.title,
                    folders = merged.folders,
                    books = merged.books,
                    next_url = more.next_url,
                }
                if added_count > 0 then
                    self.page = self.page + 1
                end
                self:refresh()
            end,
        })
    end

    function View:openWikiSearchDialog(wiki_site)
        if not (self.source and type(self.source.searchSite) == "function") then
            return nil
        end
        local site_info = (wiki_site and type(self.source.getSite) == "function")
                and self.source.getSite(wiki_site)
            or nil
        local label = site_info and site_info.name or "維基開放書庫（跨 4 站，每站最多 5 筆）"
        local dialog
        dialog = deps.InputDialog:new {
            title = "搜尋" .. label,
            input_hint = "輸入條目或書名關鍵字",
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
                                return
                            end
                            deps.UIManager:close(dialog)
                            UIKit.runAsyncTask(deps, {
                                message = "正在搜尋《" .. query .. "》…",
                                require_online = true,
                                work = function()
                                    if site_info then
                                        local found, err, next_page = self.source.searchSite(site_info.id, query, 1)
                                        if not found then
                                            return {
                                                books = {},
                                                folders = {},
                                                errors = {
                                                    { source_id = site_info.id, name = site_info.name, error = err },
                                                },
                                                queries = { query },
                                                next_pages = {},
                                            }
                                        end
                                        return {
                                            books = found,
                                            folders = {},
                                            errors = {},
                                            queries = { query },
                                            next_pages = next_page and {
                                                [self.source.ID] = { query = query, page = next_page },
                                            } or {},
                                        }
                                    end
                                    return self.source.searchAllSites(query, 5)
                                end,
                                on_done = function(completed, result)
                                    if not completed or not result then
                                        return
                                    end
                                    local res_title = (site_info and site_info.name or "維基開放書庫")
                                        .. "："
                                        .. query
                                    BrowserView.showSearchResults(
                                        res_title,
                                        result,
                                        self.on_open_book,
                                        nil,
                                        nil,
                                        {
                                            on_downloaded = self.on_downloaded,
                                            on_new_search = function()
                                                self:openWikiSearchDialog(wiki_site)
                                            end,
                                        }
                                    )
                                end,
                            })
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

    function View:openBookWithChapters(book, refresh_cb, download_direct)
        BrowserView.openBookWithChapters(deps, book, self.source, self.on_open_book, refresh_cb, download_direct)
    end

    function View:buildLayout()
        local sc = deps.sc
        local sw = deps.Device.screen:getWidth()
        local sh = deps.Device.screen:getHeight()
        self.dimen = deps.Geom:new { w = sw, h = sh }

        local side_pad = sc(16)
        local content_w = sw - (side_pad * 2)
        local data = (self.current and self.current.data) or { folders = {}, books = {} }
        local raw_count = #(data.folders or {}) + #(data.books or {})
        local filtered = BrowserView.filterShelfItems(data, self.filter_query)
        local has_filter = StringUtil.trim(self.filter_query or "") ~= ""

        local items = {}
        if data.books_first == true then
            for __, book in ipairs(filtered.books) do
                table.insert(items, { kind = "book", data = book })
            end
            for __, folder in ipairs(filtered.folders) do
                table.insert(items, { kind = "folder", data = folder })
            end
        else
            for __, folder in ipairs(filtered.folders) do
                table.insert(items, { kind = "folder", data = folder })
            end
            for __, book in ipairs(filtered.books) do
                table.insert(items, { kind = "book", data = book })
            end
        end

        local depth = #(self.stack or {})
        local source_info = UIKit.getSourceInfo(self.source and self.source.ID, self.source)
        local subtitle
        if has_filter then
            subtitle = string.format("過濾後 %d / %d 個項目", #items, raw_count)
        elseif depth > 0 then
            subtitle = string.format("%s › 第 %d 層 · %d 筆", source_info.short_name, depth + 1, #items)
        else
            subtitle = string.format("%d 個項目", #items)
        end

        local right_buttons = {}
        if depth > 0 then
            table.insert(right_buttons, {
                icon = "home",
                fallback_text = "首頁",
                width = sc(44),
                height = sc(44),
                icon_size = sc(26),
                bordersize = 0,
                callback = function()
                    self:goToHome()
                end,
            })
        end
        table.insert(right_buttons, {
            icon = "appbar.menu",
            fallback_text = "☰",
            width = sc(44),
            height = sc(44),
            icon_size = sc(28),
            bordersize = 0,
            callback = function()
                self:openOverflowMenu()
            end,
        })

        local header_block = UIKit.createHeader(deps, {
            content_w = content_w,
            title = (self.current and self.current.title) or (self.source and self.source.NAME) or "書架",
            subtitle = subtitle,
            accent_color = UIKit.getSourceColor(deps, self.source and self.source.ID),
            show_parent = self,
            left_button = {
                text = (depth > 0) and "← 上一層" or "← 返回",
                width = (depth > 0) and sc(98) or sc(86),
                callback = function()
                    self:goBackOrClose()
                end,
            },
            right_buttons = right_buttons,
        })

        local extra_bars = {}
        local extra_h = 0

        if has_filter then
            local filter_bar = UIKit.createButton(deps, {
                text = string.format("過濾：「%s」（符合 %d 筆 · 點此清除）", self.filter_query, #items),
                width = content_w,
                height = sc(38),
                text_font_size = 16,
                min_font_size = 14,
                bold = false,
                tone = "primary",
                bordersize = sc(1),
                border_color = deps.Blitbuffer.COLOR_DARK_GRAY,
                show_parent = self,
                callback = function()
                    self.filter_query = ""
                    self.page = 1
                    self:refresh()
                end,
            })
            table.insert(extra_bars, filter_bar)
            extra_h = extra_h + filter_bar:getSize().h + sc(8)
        elseif type(data.filter_chips) == "table" and #data.filter_chips > 0 then
            local chips = data.filter_chips
            local cur_url = self.current and self.current.url
            local function isChipActive(chip)
                if chip.url then
                    return chip.url == cur_url
                end
                return self.filter_query == chip.label
            end
            local display_chips = {}
            local show_more = (#chips > 4)
            if not show_more then
                for i = 1, #chips do
                    table.insert(display_chips, chips[i])
                end
            else
                local active_idx = nil
                for i = 1, #chips do
                    if isChipActive(chips[i]) then
                        active_idx = i
                        break
                    end
                end
                table.insert(display_chips, chips[1])
                table.insert(display_chips, chips[2])
                if active_idx and active_idx > 3 then
                    table.insert(display_chips, chips[active_idx])
                else
                    table.insert(display_chips, chips[3])
                end
                table.insert(display_chips, { _more = true, label = "更多 ▾" })
            end
            local chip_gap = sc(6)
            local chip_n = #display_chips
            local chip_w = math.floor((content_w - (chip_gap * (chip_n - 1))) / chip_n)
            local row_items = { align = "center" }
            for i, entry in ipairs(display_chips) do
                local chosen = entry
                local w = (i == chip_n) and (content_w - (chip_w * (chip_n - 1)) - (chip_gap * (chip_n - 1))) or chip_w
                local active = (not chosen._more) and isChipActive(chosen)
                local raw_label = tostring(chosen.label or "")
                local label = active and ("✓ " .. raw_label) or raw_label
                local pill = UIKit.createButton(deps, {
                    text = label,
                    width = w,
                    height = sc(38),
                    text_font_size = 15,
                    min_font_size = 13,
                    bold = active,
                    radius = sc(16),
                    primary = active,
                    tone = active and nil or "chip",
                    bordersize = sc(1),
                    border_color = active and UIKit.getTheme(deps).primary or UIKit.getTheme(deps).border,
                    show_parent = self,
                    callback = function()
                        if chosen._more then
                            self:openQuickFilterDialog(chips)
                        else
                            self:applyFilterChip(chosen)
                        end
                    end,
                })
                table.insert(row_items, pill)
                if i < chip_n then
                    table.insert(row_items, deps.HorizontalSpan:new { width = chip_gap })
                end
            end
            local quick_bar = deps.HorizontalGroup:new(row_items)
            table.insert(extra_bars, quick_bar)
            extra_h = extra_h + quick_bar:getSize().h + sc(8)
        end

        local footer_h = UIKit.measureFooterHeight(deps, content_w)
        local body_h = math.max(sc(180), sh - header_block:getSize().h - sc(8) - extra_h - footer_h - sc(6))
        local card_gap = sc(6)
        local heights = (#items > 0) and measureCardHeights(deps, content_w, items, self)
            or { folder = sc(100), book = sc(100), max = sc(100) }
        local paged = UIKit.paginateByHeight(items, self.page, body_h, card_gap, function(entry)
            return heights[entry.kind] or heights.max
        end)
        self.page = paged.page
        self.total_pages = paged.total_pages
        self.per_page = (#paged.items > 0) and #paged.items or UIKit.computePerPage(body_h, heights.max, card_gap)

        local cards_col = deps.VerticalGroup:new { align = "center" }
        if #paged.items == 0 then
            if has_filter then
                cards_col = UIKit.createEmptyStateCard(deps, {
                    content_w = content_w,
                    title = string.format("找不到符合「%s」的項目", self.filter_query),
                    body = "可以試試較短的關鍵字，或清除過濾條件檢視全部內容。",
                    top_span = sc(24),
                    padding = sc(24),
                    show_parent = self,
                    button = {
                        text = "清除過濾",
                        width = sc(160),
                        height = sc(44),
                        callback = function()
                            self.filter_query = ""
                            self.page = 1
                            self:refresh()
                        end,
                    },
                })
            else
                cards_col = UIKit.createEmptyStateCard(deps, {
                    content_w = content_w,
                    title = "此目錄目前沒有內容",
                    body = "你可以返回上一層瀏覽其他分類或書架。",
                    top_span = sc(24),
                    padding = sc(24),
                })
            end
        else
            for idx, entry in ipairs(paged.items) do
                local card
                if entry.kind == "folder" then
                    local folder = entry.data
                    card = buildFolderCard(deps, content_w, folder, self, function()
                        self:openFolder(folder)
                    end)
                else
                    local book = entry.data
                    local refresh_cb = function(path)
                        if type(self.on_downloaded) == "function" then
                            self.on_downloaded(path)
                        end
                        self:refresh()
                    end
                    card = buildBookCard(deps, content_w, book, self, function()
                        local src = book and book.source and Sources.get(book.source)
                        if
                            book
                            and canChooseMediaWikiEntries(book, src)
                        then
                            BrowserView.openBookWithMediaWikiChoices(
                                deps,
                                book,
                                src,
                                self.on_open_book,
                                refresh_cb,
                                false
                            )
                        else
                            BookDialog.show(book, self.on_open_book, refresh_cb)
                        end
                    end, function()
                        local src = book and book.source and Sources.get(book.source)
                        if
                            book
                            and canChooseMediaWikiEntries(book, src)
                        then
                            BrowserView.openBookWithMediaWikiChoices(
                                deps,
                                book,
                                src,
                                self.on_open_book,
                                refresh_cb,
                                true
                            )
                        else
                            BookDialog.downloadBook(book, self.on_open_book, refresh_cb)
                        end
                    end)
                end
                table.insert(cards_col, card)
                if idx < #paged.items then
                    table.insert(cards_col, deps.VerticalSpan:new { width = card_gap })
                end
            end
        end

        local can_load_more = (self.page >= self.total_pages) and (data.next_url ~= nil)
        local footer = UIKit.createFooterPagination(deps, {
            content_w = content_w,
            page = self.page,
            total_pages = self.total_pages,
            right_text = can_load_more and "載入更多" or "下一頁",
            right_primary = can_load_more,
            right_enabled = can_load_more or (self.page < self.total_pages),
            show_parent = self,
            on_prev = function()
                self:onPrevPage()
            end,
            on_next = function()
                if can_load_more then
                    self:loadMore()
                else
                    self:onNextPage()
                end
            end,
            on_jump_page = function(target)
                self.page = target
                self:refresh()
            end,
        })

        local main_items = {
            align = "center",
            header_block,
            deps.VerticalSpan:new { width = sc(8) },
        }
        for __, bar in ipairs(extra_bars) do
            table.insert(main_items, bar)
            table.insert(main_items, deps.VerticalSpan:new { width = sc(8) })
        end
        table.insert(main_items, cards_col)

        self[1] = UIKit.createFullScreenScaffold(deps, sw, sh, side_pad, deps.VerticalGroup:new(main_items), footer)
    end

    return View
end

-- 瀏覽單一支援 browse() 的書源（OPDS 多層資料夾堆疊）
function BrowserView.browseSource(source, initial_url, on_open_book, opts)
    opts = opts or {}
    local deps = UIKit.loadDeps()
    local need_online = true
    if source and type(source.needsOnline) == "function" then
        need_online = source:needsOnline(initial_url)
    end
    return UIKit.runAsyncTask(deps, {
        message = "正在載入書架目錄…",
        require_online = need_online,
        work = function()
            return source:browse(initial_url)
        end,
        on_done = function(completed, data, err)
            if not completed then
                return nil
            end
            if not data then
                if type(opts.on_error) == "function" then
                    opts.on_error(err)
                else
                    deps.UIManager:show(deps.InfoMessage:new {
                        text = "載入目錄失敗：\n" .. UIKit.friendlyError(err),
                    })
                end
                return nil
            end
            local cur_title = data.title or source.NAME
            recordLastShelf(source, initial_url, cur_title, opts.on_shelves_changed)
            local View = buildShelfViewClass(deps)
            local view = View:new {
                source = source,
                current = {
                    url = initial_url,
                    title = cur_title,
                    data = data,
                },
                stack = {},
                page = 1,
                on_open_book = on_open_book,
                on_downloaded = opts.on_downloaded,
                on_shelves_changed = opts.on_shelves_changed,
            }
            deps.UIManager:show(view)
            return view
        end,
    })
end

BrowserView._buildResultsViewClass = buildResultsViewClass
BrowserView._buildShelfViewClass = buildShelfViewClass

return BrowserView
