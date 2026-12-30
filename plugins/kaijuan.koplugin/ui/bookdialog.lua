-- 書籍詳情全螢幕視圖與下載流程：驗證檔案完整性後提供一鍵「立即閱讀」
local Book = require("kaijuan.api.book")
local Sources = require("kaijuan.api.sources")
local Settings = require("kaijuan.settings.settings")
local FileCheck = require("kaijuan.util.filecheck")
local Http = require("kaijuan.util.http")
local Progress = require("kaijuan.ui.progress")
local StringUtil = require("kaijuan.util.stringutil")
local UIKit = require("kaijuan.ui.uikit")

local BookDialog = {}

-- 執行書籍下載、驗證完整性，成功後彈出「立即閱讀 / 繼續找書」確認框
function BookDialog.downloadBook(book, on_open_book, on_downloaded, download_opts)
    download_opts = download_opts or {}
    local is_update = download_opts.overwrite == true
    local deps = UIKit.loadDeps()
    local source = Sources.get(book.source)
    if not source then
        deps.UIManager:show(deps.InfoMessage:new {
            text = "找不到對應的書源：" .. tostring(book.source),
        })
        return nil, "找不到對應的書源"
    end

    local title = book.display_title or book.title or "書籍"
    local is_local = (book.is_local_html == true) and (type(source.saveBook) == "function")
    local need_online = (not is_local) or (source.REQUIRES_NETWORK_FOR_SAVE == true)
    local source_info = UIKit.getSourceInfo(book.source, source)
    local dl_message
    if is_update then
        dl_message = is_local and string.format("正在更新《%s》閱讀檔…", title)
            or string.format("正在更新下載《%s》…", title)
    else
        dl_message = is_local and string.format("正在產生《%s》閱讀檔…", title)
            or string.format("正在下載《%s》…", title)
    end
    if not is_local and source_info.download_waiting_note then
        dl_message = dl_message .. "\n" .. source_info.download_waiting_note
    end

    local download_dir = Settings:getDownloadDir()
    local group_by_source = Settings:getGroupBySource()
    local target_dir = Book.targetDir(book, download_dir, group_by_source)
    Book.ensureDir(target_dir)
    local dest_path = (is_update and StringUtil.assertValidString(download_opts.target_path))
            and download_opts.target_path
        or Book.path(book, download_dir, group_by_source)
    local part_path = dest_path .. ".part"
    local pid_file = dest_path .. ".pid"
    local total_bytes = book.bytes or Book.parseSize(book.file_size)

    local ok_space, space_info = FileCheck.checkDownloadSpace(download_dir, total_bytes)
    if not ok_space and space_info then
        deps.UIManager:show(deps.InfoMessage:new {
            text = string.format(
                "下載資料夾剩餘空間不足，已取消下載。\n\n需要：約 %s\n剩餘：%s\n位置：%s",
                Progress.formatBytes(space_info.required_bytes),
                Progress.formatBytes(space_info.free_bytes),
                UIKit.shortenPath(download_dir, 40)
            ),
        })
        return nil, "剩餘空間不足"
    end

    local probe_path = target_dir .. "/.kaijuan_write_probe_" .. tostring(os.time())
    local probe_fh, probe_err = io.open(probe_path, "wb")
    if not probe_fh then
        deps.UIManager:show(deps.InfoMessage:new {
            text = string.format(
                "無法寫入下載資料夾，已取消下載。\n\n位置：%s\n原因：%s\n\n"
                    .. "若為 Android 閱讀器，請先至「系統設定 → 應用程式 → KOReader → 權限」"
                    .. "開啟「所有檔案存取權限」，或在「文獻庫設定 → 下載資料夾」改選可寫入的目錄。",
                UIKit.shortenPath(target_dir, 44),
                UIKit.friendlyError(probe_err)
            ),
        })
        return nil, "無法寫入下載資料夾：" .. tostring(probe_err)
    end
    probe_fh:close()
    os.remove(probe_path)

    return UIKit.runAsyncTask(deps, {
        message = dl_message,
        require_online = need_online,
        watch = (not is_local) and {
            part_path = part_path,
            total_bytes = total_bytes,
        } or nil,
        on_cancel_cleanup = function()
            if not is_local then
                Http.killPidFile(pid_file)
            end
            os.remove(part_path)
        end,
        work = function()
            if is_local then
                return source:saveBook(book, dest_path, part_path, { overwrite = is_update })
            end
            local download_url, resolve_err, opts = source:resolveDownload(book)
            if not download_url then
                return nil, resolve_err
            end
            opts = opts or {}
            opts.file_type = opts.file_type or book.file_type
            opts.part_path = part_path
            opts.pid_file = pid_file
            opts.overwrite = is_update
            return Http.download(download_url, dest_path, opts)
        end,
        on_done = function(completed, saved_path, dl_err)
            if not completed then
                deps.UIManager:show(deps.InfoMessage:new {
                    text = is_update and "已取消更新。" or "已取消下載。",
                    timeout = 2,
                })
                return nil, is_update and "已取消更新" or "已取消下載"
            end
            if not saved_path then
                local friendly = UIKit.friendlyError(dl_err)
                local fail_msg = is_update and ("更新失敗：\n" .. friendly .. "\n\n已保留原本的檔案。")
                    or ("下載失敗：\n" .. friendly)
                deps.UIManager:show(deps.InfoMessage:new {
                    text = fail_msg,
                })
                return nil, dl_err
            end
            Settings:addRecentDownload({
                title = title,
                authors = book.authors or "",
                path = saved_path,
                source = book.source or "",
                downloaded_at = os.time(),
            })
            if type(on_downloaded) == "function" then
                on_downloaded(saved_path)
            end
            local done_msg = is_update
                    and string.format(
                        "更新完成！\n\n《%s》已覆蓋更新：\n%s",
                        title,
                        UIKit.shortenPath(saved_path, 48)
                    )
                or string.format(
                    "下載完成！\n\n《%s》已存入書櫃：\n%s",
                    title,
                    UIKit.shortenPath(saved_path, 48)
                )
            deps.UIManager:show(deps.ConfirmBox:new {
                text = done_msg,
                ok_text = "立即閱讀",
                cancel_text = "繼續找書",
                ok_callback = function()
                    if type(on_open_book) == "function" then
                        on_open_book(saved_path)
                    end
                end,
            })
            return saved_path, nil
        end,
    })
end

local function buildBookDetailViewClass(deps)
    local View = UIKit.createScreenClass(deps, {
        paginated = false,
        defaults = {
            book = nil,
            on_open_book = nil,
            on_downloaded = nil,
            saved_path = nil,
        },
    })

    function View:startDownload(download_opts)
        BookDialog.downloadBook(self.book, self.on_open_book, function(path)
            self.saved_path = path
            if type(self.on_downloaded) == "function" then
                self.on_downloaded(path)
            end
            self:refresh()
        end, download_opts)
    end

    function View:buildLayout()
        local sc = deps.sc
        local sw = deps.Device.screen:getWidth()
        local sh = deps.Device.screen:getHeight()
        self.dimen = deps.Geom:new { w = sw, h = sh }

        local side_pad = sc(18)
        local content_w = sw - (side_pad * 2)
        local book = self.book or {}
        local source = Sources.get(book.source)
        local source_info = UIKit.getSourceInfo(book.source, source)

        local header_block = UIKit.createHeader(deps, {
            content_w = content_w,
            title = "書籍詳情",
            center_title = true,
            accent_color = UIKit.getSourceColor(deps, book.source),
            show_parent = self,
            left_button = {
                text = "← 返回",
                width = sc(96),
                callback = function()
                    self:onClose()
                end,
            },
            right_buttons = {
                {
                    text = "關閉",
                    width = sc(76),
                    callback = function()
                        UIKit.closeAllScreens(deps)
                    end,
                },
            },
        })

        -- 書籍重點摘要卡（頂部狀態膠囊＋彩機左側書源色條）
        local theme = UIKit.getTheme(deps)
        local source_color = UIKit.getSourceColor(deps, book.source)
        local use_ribbon = theme.is_color and (source_color and true or false)
        local card_pad = sc(14)
        local ribbon_w = use_ribbon and sc(6) or 0
        local ribbon_gap = use_ribbon and sc(10) or 0
        local card_inner_w = content_w - (card_pad * 2) - sc(4) - ribbon_w - ribbon_gap

        local badge_items = {
            align = "center",
            UIKit.createStatusBadge(deps, source_info.short_name or source_info.display_name, "primary"),
        }
        if StringUtil.assertValidString(book.file_type) then
            table.insert(badge_items, deps.HorizontalSpan:new { width = sc(6) })
            table.insert(badge_items, UIKit.createStatusBadge(deps, book.file_type:upper(), "gold"))
        end
        if self.saved_path then
            table.insert(badge_items, deps.HorizontalSpan:new { width = sc(6) })
            table.insert(badge_items, UIKit.createStatusBadge(deps, "✓ 已下載", "success"))
        end

        local meta_line = StringUtil.joinDetails(source_info.display_name, UIKit.formatBookMeta(book))
        local card_text_col = deps.VerticalGroup:new {
            align = "left",
            deps.HorizontalGroup:new(badge_items),
            deps.VerticalSpan:new { width = sc(8) },
            deps.TextBoxWidget:new {
                text = book.display_title or book.title or "未命名書籍",
                face = deps.getFace(23, true),
                bold = true,
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                width = card_inner_w,
                alignment = "left",
            },
            deps.VerticalSpan:new { width = sc(8) },
            deps.TextBoxWidget:new {
                text = "作者：" .. (StringUtil.assertValidString(book.authors) and book.authors or "未知作者"),
                face = deps.getFace(19, false),
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                width = card_inner_w,
                alignment = "left",
            },
            deps.VerticalSpan:new { width = sc(6) },
            deps.TextBoxWidget:new {
                text = meta_line,
                face = deps.getFace(17, false),
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                width = card_inner_w,
                alignment = "left",
            },
        }
        local card_body = card_text_col
        if use_ribbon then
            local csz = card_text_col:getSize()
            local ribbon_h = math.max((csz and tonumber(csz.h)) or sc(60), sc(60))
            card_body = deps.HorizontalGroup:new {
                align = "center",
                UIKit.createColorBar(deps, ribbon_w, ribbon_h, source_color, sc(2)),
                deps.HorizontalSpan:new { width = ribbon_gap },
                card_text_col,
            }
        end
        local summary_card = UIKit.createCardFrame(
            deps,
            content_w,
            card_body,
            {
                padding = card_pad,
                bordersize = sc(2),
                color = source_color or theme.border_strong,
            }
        )

        -- 底部全寬動作按鈕（避免文字被壓縮）
        local btn_items = { align = "center" }
        local multi_atts = (type(book.multi_attachments) == "table" and #book.multi_attachments > 0)
                and book.multi_attachments
            or book.moex_attachments
        if type(multi_atts) == "table" and #multi_atts > 0 then
            local dl_dir = Settings:getDownloadDir()
            local grp = Settings:getGroupBySource()
            for idx, att in ipairs(multi_atts) do
                local chosen = att
                local existing = Book.existingPath(chosen.book, dl_dir, grp)
                local btn_text = existing and (chosen.read_label or ("閱讀" .. tostring(chosen.label)))
                    or (chosen.action_label or ("下載" .. tostring(chosen.label)))
                local is_primary = (chosen.highlight == true) or (idx == 1 and not existing)
                local btn_tone = (chosen.highlight == true) and "accent" or (existing and "success" or nil)
                table.insert(
                    btn_items,
                    UIKit.createButton(deps, {
                        text = btn_text,
                        width = content_w,
                        height = sc(48),
                        text_font_size = 19,
                        min_font_size = 16,
                        primary = is_primary,
                        tone = btn_tone,
                        show_parent = self,
                        callback = function()
                            local cur_existing = Book.existingPath(chosen.book, dl_dir, grp)
                            if cur_existing then
                                if type(self.on_open_book) == "function" then
                                    self.on_open_book(cur_existing)
                                end
                            else
                                BookDialog.downloadBook(chosen.book, self.on_open_book, function(path)
                                    if type(self.on_downloaded) == "function" then
                                        self.on_downloaded(path)
                                    end
                                    self:refresh()
                                end)
                            end
                        end,
                    })
                )
                if idx < #multi_atts then
                    table.insert(btn_items, deps.VerticalSpan:new { width = sc(8) })
                end
            end
        elseif book.is_indirect then
            table.insert(
                btn_items,
                UIKit.createButton(deps, {
                    text = "返回列表",
                    width = content_w,
                    height = sc(52),
                    text_font_size = 20,
                    min_font_size = 17,
                    primary = true,
                    show_parent = self,
                    callback = function()
                        self:onClose()
                    end,
                })
            )
        elseif self.saved_path then
            table.insert(
                btn_items,
                UIKit.createButton(deps, {
                    text = "立即閱讀",
                    width = content_w,
                    height = sc(52),
                    text_font_size = 20,
                    min_font_size = 17,
                    primary = true,
                    tone = "success",
                    show_parent = self,
                    callback = function()
                        if type(self.on_open_book) == "function" then
                            self.on_open_book(self.saved_path)
                        end
                    end,
                })
            )
            table.insert(btn_items, deps.VerticalSpan:new { width = sc(10) })
            table.insert(
                btn_items,
                UIKit.createButton(deps, {
                    text = "重新下載（更新）",
                    width = content_w,
                    height = sc(48),
                    text_font_size = 19,
                    min_font_size = 16,
                    primary = false,
                    show_parent = self,
                    callback = function()
                        self:startDownload({ overwrite = true, target_path = self.saved_path })
                    end,
                })
            )
        else
            local fmt_label = StringUtil.assertValidString(book.file_type) and book.file_type:upper() or "EPUB"
            local dl_label = "立即下載（" .. fmt_label .. "）"
            if StringUtil.assertValidString(book.file_size) then
                dl_label = string.format("立即下載（%s · %s）", fmt_label, book.file_size)
            end
            table.insert(
                btn_items,
                UIKit.createButton(deps, {
                    text = dl_label,
                    width = content_w,
                    height = sc(52),
                    text_font_size = 20,
                    min_font_size = 17,
                    primary = true,
                    show_parent = self,
                    callback = function()
                        self:startDownload()
                    end,
                })
            )
        end

        local bottom_area = deps.VerticalGroup:new {
            align = "center",
            deps.LineWidget:new {
                dimen = deps.Geom:new { w = content_w, h = sc(1) },
                background = UIKit.getTheme(deps).divider,
            },
            deps.VerticalSpan:new { width = sc(10) },
            deps.VerticalGroup:new(btn_items),
            deps.VerticalSpan:new { width = sc(14) },
        }

        -- 簡介與下載提醒（超出可用高度時自動切換為 ScrollTextWidget）
        local desc_parts = {}
        if StringUtil.assertValidString(book.description) then
            table.insert(desc_parts, "書籍簡介\n" .. book.description)
        end
        if book.is_indirect then
            table.insert(
                desc_parts,
                "取得方式："
                    .. (book.indirect_title or "前往外部網頁取得")
                    .. "\n網址："
                    .. tostring(book.indirect_url or "")
                    .. "\n\n此書由外部平台提供，無法在閱讀器內直接下載；請於手機或電腦開啟上方網址取得書檔。"
            )
        else
            if StringUtil.assertValidString(source_info.download_tip) then
                table.insert(desc_parts, source_info.download_tip)
            end
            table.insert(desc_parts, "儲存資料夾：" .. UIKit.shortenPath(Settings:getDownloadDir(), 42))
            if self.saved_path then
                table.insert(desc_parts, "已下載至：" .. UIKit.shortenPath(self.saved_path, 42))
            end
        end
        local desc_text = table.concat(desc_parts, "\n\n")

        local top_section = deps.VerticalGroup:new {
            align = "center",
            header_block,
            deps.VerticalSpan:new { width = sc(14) },
            summary_card,
            deps.VerticalSpan:new { width = sc(14) },
        }

        local avail_desc_h = math.max(sc(100), sh - top_section:getSize().h - bottom_area:getSize().h - sc(16))
        local desc_box = deps.TextBoxWidget:new {
            text = desc_text,
            face = deps.getFace(19, false),
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
            width = content_w,
            alignment = "left",
        }
        local desc_block = desc_box
        if desc_box:getSize().h > avail_desc_h and deps.ScrollTextWidget then
            desc_block = deps.ScrollTextWidget:new {
                text = desc_text,
                face = deps.getFace(19, false),
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                width = content_w,
                height = avail_desc_h,
                dialog = self,
            }
        end

        local main_col = deps.VerticalGroup:new {
            align = "center",
            top_section,
            desc_block,
        }

        self[1] = UIKit.createFullScreenScaffold(deps, sw, sh, side_pad, main_col, bottom_area)
    end

    return View
end

function BookDialog.show(book, on_open_book, on_downloaded)
    local deps = UIKit.loadDeps()
    local View = buildBookDetailViewClass(deps)
    local existing_path = (book and not book.is_indirect)
            and Book.existingPath(book, Settings:getDownloadDir(), Settings:getGroupBySource())
        or nil
    local view = View:new {
        book = book,
        on_open_book = on_open_book,
        on_downloaded = on_downloaded,
        saved_path = existing_path,
    }
    deps.UIManager:show(view)
    return view
end

BookDialog._buildBookDetailViewClass = buildBookDetailViewClass

return BookDialog
