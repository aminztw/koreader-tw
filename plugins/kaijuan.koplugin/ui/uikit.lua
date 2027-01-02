-- 共用高對比 E-Ink 卡片 UI 元件庫（延遲載入 KOReader 元件層；純文字/計算函式見 ui/format.lua）
local StringUtil = require("kaijuan.util.stringutil")
local Progress = require("kaijuan.ui.progress")
local Format = require("kaijuan.ui.format")

local UIKit = {}

-- 向後相容：重新匯出 ui.format 的所有純函式與常數
for k, v in pairs(Format) do
    UIKit[k] = v
end

-- ========== 延遲載入 KOReader UI 元件層 ==========

local cached_deps = nil
local active_screens = {}

function UIKit.registerScreen(screen)
    if not screen then
        return
    end
    for __, existing in ipairs(active_screens) do
        if existing == screen then
            return
        end
    end
    table.insert(active_screens, screen)
end

function UIKit.unregisterScreen(screen)
    if not screen then
        return
    end
    for i = #active_screens, 1, -1 do
        if active_screens[i] == screen then
            table.remove(active_screens, i)
        end
    end
end

function UIKit.closeAllScreens(deps)
    if #active_screens == 0 then
        return 0
    end
    local screens = {}
    for i, screen in ipairs(active_screens) do
        screens[i] = screen
    end
    active_screens = {}
    local d = deps or UIKit.loadDeps()
    for i = #screens, 1, -1 do
        d.UIManager:close(screens[i])
    end
    return #screens
end

-- 關閉首頁以上的所有堆疊畫面，一鍵回到開卷主畫面
function UIKit.returnToHome(deps)
    if #active_screens <= 1 then
        return 0
    end
    local to_close = {}
    for i = #active_screens, 2, -1 do
        table.insert(to_close, active_screens[i])
        table.remove(active_screens, i)
    end
    local d = deps or UIKit.loadDeps()
    for __, screen in ipairs(to_close) do
        d.UIManager:close(screen)
    end
    return #to_close
end

function UIKit._setDepsForTest(mock_deps)
    cached_deps = mock_deps
    active_screens = {}
end

function UIKit.loadDeps()
    if cached_deps then
        return cached_deps
    end
    local Blitbuffer = require("ffi/blitbuffer")
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    local Button = require("ui/widget/button")
    local ButtonDialog = require("ui/widget/buttondialog")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local ConfirmBox = require("ui/widget/confirmbox")
    local Device = require("device")
    local FocusManager = require("ui/widget/focusmanager")
    local Font = require("ui/font")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local ok_icon, IconWidget = pcall(require, "ui/widget/iconwidget")
    local InfoMessage = require("ui/widget/infomessage")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local InputDialog = require("ui/widget/inputdialog")
    local LeftContainer = require("ui/widget/container/leftcontainer")
    local LineWidget = require("ui/widget/linewidget")
    local MultiInputDialog = require("ui/widget/multiinputdialog")
    local OverlapGroup = require("ui/widget/overlapgroup")
    local ok_path, PathChooser = pcall(require, "ui/widget/pathchooser")
    local ok_net, NetworkMgr = pcall(require, "ui/network/manager")
    local ok_trap, Trapper = pcall(require, "ui/trapper")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local ok_scroll, ScrollTextWidget = pcall(require, "ui/widget/scrolltextwidget")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local TextWidget = require("ui/widget/textwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")

    local function sc(val)
        return (Device.screen and Device.screen.scaleBySize and Device.screen:scaleBySize(val)) or val
    end

    local function getFace(size, bold)
        local ok, f = pcall(Font.getFace, Font, "cfont", size)
        if ok and f then
            return f
        end
        return Font:getFace(bold and "cfont" or "smallinfofont", size)
    end

    cached_deps = {
        Blitbuffer = Blitbuffer,
        BottomContainer = BottomContainer,
        Button = Button,
        ButtonDialog = ButtonDialog,
        CenterContainer = CenterContainer,
        ConfirmBox = ConfirmBox,
        Device = Device,
        FocusManager = FocusManager,
        Font = Font,
        FrameContainer = FrameContainer,
        Geom = Geom,
        GestureRange = GestureRange,
        HorizontalGroup = HorizontalGroup,
        HorizontalSpan = HorizontalSpan,
        IconWidget = ok_icon and IconWidget or nil,
        InfoMessage = InfoMessage,
        InputContainer = InputContainer,
        InputDialog = InputDialog,
        LeftContainer = LeftContainer,
        LineWidget = LineWidget,
        MultiInputDialog = MultiInputDialog,
        NetworkMgr = ok_net and NetworkMgr or nil,
        OverlapGroup = OverlapGroup,
        PathChooser = ok_path and PathChooser or nil,
        RightContainer = RightContainer,
        ScrollTextWidget = ok_scroll and ScrollTextWidget or nil,
        TextBoxWidget = TextBoxWidget,
        TextWidget = TextWidget,
        Trapper = ok_trap and Trapper or nil,
        UIManager = UIManager,
        VerticalGroup = VerticalGroup,
        VerticalSpan = VerticalSpan,
        sc = sc,
        getFace = getFace,
    }
    return cached_deps
end

function UIKit.fitButtonFontSize(deps, text, btn_w, initial_size, min_size, bold, pad_h)
    if not btn_w or not text or text == "" then
        return initial_size
    end
    local max_w = math.max(12, btn_w - (pad_h * 2))
    for sz = initial_size, min_size, -1 do
        local tw = deps.TextWidget:new {
            text = text,
            face = deps.getFace(sz, bold),
            bold = bold,
        }
        local size = tw.getSize and tw:getSize()
        local w = (size and size.w) or (#text * sz)
        if w <= max_w then
            return sz
        end
    end
    return min_size
end

local SOURCE_COLOR_HEX = {
    datagov = "#1A5FA8",
    moj_law = "#2C5266",
    moex = "#C0392B",
    openmuseum = "#2E6F65",
    tcmb = "#8C4A32",
    epubtw = "#9A5B1F",
    wikisource = "#16806E",
    gutenberg = "#5652A3",
    archive = "#6E4C9E",
    cbeta = "#A3681C",
    scriptures = "#7B4B6A",
    _default = "#4A6572",
}

local function resolveColor(bb, hex, fallback)
    if bb and type(bb.colorFromString) == "function" then
        local ok, color = pcall(bb.colorFromString, hex)
        -- Do NOT compare FFI ColorRGB32 cdata with nil (`color ~= nil`),
        -- because Blitbuffer's ColorRGB32.__eq crashes when rhs is nil.
        if ok and color then
            return color
        end
    end
    return fallback
end

function UIKit.isColorUIEnabled(deps)
    if not deps or not deps.Blitbuffer or type(deps.Blitbuffer.colorFromString) ~= "function" then
        return false
    end
    local ok_s, Settings = pcall(require, "kaijuan.settings.settings")
    if ok_s and Settings and type(Settings.getColorUI) == "function" then
        local ok_mode, mode = pcall(Settings.getColorUI, Settings)
        if ok_mode and mode == "bw" then
            return false
        end
    end
    local dev = deps.Device
    if not dev then
        return false
    end
    if dev.screen and type(dev.screen.isColorEnabled) == "function" then
        return dev.screen:isColorEnabled() == true
    end
    if type(dev.hasColorScreen) == "function" then
        return dev:hasColorScreen() == true
    end
    return false
end

function UIKit.getTheme(deps)
    local bb = deps and deps.Blitbuffer or {}
    if not UIKit.isColorUIEnabled(deps) then
        return {
            is_color = false,
            text = bb.COLOR_BLACK,
            bg = bb.COLOR_WHITE,
            border = bb.COLOR_DARK_GRAY,
            border_strong = bb.COLOR_BLACK,
            divider = bb.COLOR_DARK_GRAY,
            primary = bb.COLOR_BLACK,
            primary_bg = nil,
            accent = bb.COLOR_BLACK,
            accent_bg = nil,
            success = bb.COLOR_BLACK,
            success_bg = nil,
            notice_bg = bb.COLOR_LIGHT_GRAY,
            chip_bg = nil,
            source_colors = {},
            brand = nil,
            gold_bg = nil,
        }
    end
    local source_colors = {}
    for k, hex in pairs(SOURCE_COLOR_HEX) do
        source_colors[k] = resolveColor(bb, hex, bb.COLOR_BLACK)
    end
    return {
        is_color = true,
        text = bb.COLOR_BLACK,
        bg = bb.COLOR_WHITE,
        brand = resolveColor(bb, "#1A5FA8", bb.COLOR_BLACK),
        border = resolveColor(bb, "#7A8B99", bb.COLOR_DARK_GRAY),
        border_strong = resolveColor(bb, "#1A5FA8", bb.COLOR_BLACK),
        divider = resolveColor(bb, "#8FA3B3", bb.COLOR_DARK_GRAY),
        primary = resolveColor(bb, "#1A5FA8", bb.COLOR_BLACK),
        primary_bg = resolveColor(bb, "#CBE2F6", bb.COLOR_WHITE),
        accent = resolveColor(bb, "#C0392B", bb.COLOR_BLACK),
        accent_bg = resolveColor(bb, "#FAD6C4", bb.COLOR_WHITE),
        success = resolveColor(bb, "#1B7A5E", bb.COLOR_BLACK),
        success_bg = resolveColor(bb, "#C8EAD6", bb.COLOR_WHITE),
        notice_bg = resolveColor(bb, "#DDEBF8", bb.COLOR_LIGHT_GRAY),
        chip_bg = resolveColor(bb, "#ECF2F7", bb.COLOR_WHITE),
        gold_bg = resolveColor(bb, "#F9ECC2", bb.COLOR_LIGHT_GRAY),
        gold = resolveColor(bb, "#8C6514", bb.COLOR_BLACK),
        source_colors = source_colors,
    }
end

-- 使用 FrameContainer 繪製真彩 RGB32 色條（LineWidget 內部走 paintRect 會被轉成灰階）
function UIKit.createColorBar(deps, width, height, color, radius)
    return deps.FrameContainer:new {
        width = width,
        height = height,
        bordersize = 0,
        padding = 0,
        margin = 0,
        radius = radius or 0,
        background = color,
        deps.CenterContainer:new {
            dimen = deps.Geom:new { w = width, h = height },
            deps.HorizontalSpan:new { width = width },
        },
    }
end

-- 緊湊圓角狀態微膠囊（彩機使用柔和真彩底＋純黑粗字；黑白機使用細黑框白底＋純黑粗字）
function UIKit.createStatusBadge(deps, text, tone)
    local sc = deps.sc
    local bb = deps.Blitbuffer
    local theme = UIKit.getTheme(deps)
    local bg = bb.COLOR_WHITE
    local border_size = sc(1)
    local border_color = bb.COLOR_BLACK
    if theme.is_color then
        border_size = 0
        if tone == "success" then
            bg = theme.success_bg
        elseif tone == "accent" then
            bg = theme.accent_bg
        elseif tone == "gold" then
            bg = theme.gold_bg
        else
            bg = theme.primary_bg
        end
    end
    return deps.FrameContainer:new {
        padding_left = sc(6),
        padding_right = sc(6),
        padding_top = sc(1),
        padding_bottom = sc(1),
        bordersize = border_size,
        color = border_color,
        background = bg,
        radius = sc(10),
        deps.TextWidget:new {
            text = tostring(text or ""),
            face = deps.getFace(14, true),
            bold = true,
            fgcolor = bb.COLOR_BLACK,
        },
    }
end

function UIKit.getSourceColor(deps, source_id)
    local theme = UIKit.getTheme(deps)
    if not theme.is_color then
        return nil
    end
    return theme.source_colors[source_id] or theme.source_colors._default
end

function UIKit.createButton(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local theme = UIKit.getTheme(deps)
    local is_primary = opts.primary == true
    local bold = (opts.bold ~= false)
    local pad_h = opts.padding_h or sc(10)
    local pad_v = opts.padding_v or sc(6)
    local initial_size = opts.text_font_size or 18
    local min_size = opts.min_font_size or 14
    local chosen_size = UIKit.fitButtonFontSize(deps, opts.text or "", opts.width, initial_size, min_size, bold, pad_h)

    local bb = deps.Blitbuffer
    local btn_bg = nil
    local btn_border = opts.border_color or bb.COLOR_BLACK
    local btn_bsize = opts.bordersize or sc(1)

    if theme.is_color then
        local tone = opts.tone
        if tone == "accent" then
            btn_bg = theme.accent_bg
            btn_border = theme.accent
            btn_bsize = opts.bordersize or sc(2)
        elseif tone == "success" then
            btn_bg = theme.success_bg
            btn_border = theme.success
            btn_bsize = opts.bordersize or (is_primary and sc(2) or sc(1))
        elseif tone == "gold" then
            btn_bg = theme.gold_bg
            btn_border = theme.gold
            btn_bsize = opts.bordersize or sc(2)
        elseif is_primary or tone == "primary" then
            btn_bg = theme.primary_bg
            btn_border = theme.primary
            btn_bsize = opts.bordersize or sc(2)
        elseif tone == "chip" then
            btn_bg = theme.chip_bg
            btn_border = opts.border_color or theme.border
            btn_bsize = opts.bordersize or sc(1)
        else
            btn_bg = opts.background
            btn_border = opts.border_color or theme.border
            btn_bsize = opts.bordersize or sc(1)
        end
    elseif is_primary then
        -- Fill the rounded frame directly: preselect inverts a rectangle.
        btn_bg = bb.COLOR_LIGHT_GRAY
        btn_bsize = opts.bordersize or sc(2)
    end

    local btn = deps.Button:new {
        text = opts.text or "",
        text_font_size = chosen_size,
        text_font_bold = bold,
        bordersize = btn_bsize,
        border_color = btn_border,
        background = btn_bg,
        radius = opts.radius or sc(8),
        padding = opts.padding or (opts.width and 0 or nil),
        padding_h = opts.width and 0 or pad_h,
        padding_v = pad_v,
        width = opts.width,
        height = opts.height,
        preselect = false,
        allow_flash = false,
        enabled = (opts.enabled ~= false),
        show_parent = opts.show_parent,
        callback = opts.callback,
    }
    -- KOReader Button:init() overrides frame.color with background when background is set
    if btn and btn.frame and btn_border then
        btn.frame.color = btn_border
    end
    return btn
end

function UIKit.createCardFrame(deps, width, child, opts)
    opts = opts or {}
    local sc = deps.sc
    local theme = UIKit.getTheme(deps)
    return deps.FrameContainer:new {
        width = width,
        padding_left = opts.padding_left or opts.padding_h or opts.padding or sc(12),
        padding_right = opts.padding_right or opts.padding_h or opts.padding or sc(12),
        padding_top = opts.padding_top or opts.padding_v or opts.padding or sc(10),
        padding_bottom = opts.padding_bottom or opts.padding_v or opts.padding or sc(10),
        bordersize = opts.bordersize or sc(1),
        color = opts.color or theme.border,
        background = opts.background or deps.Blitbuffer.COLOR_WHITE,
        radius = opts.radius or sc(10),
        child,
    }
end

-- 建立可整張點擊的卡片（自動避開右側動作按鈕，避免雙重觸發）
function UIKit.createTappableCard(deps, opts)
    opts = opts or {}
    local TappableCard = deps.InputContainer:extend {
        card = nil,
        action_btn = nil,
        on_tap = nil,
    }

    function TappableCard:init()
        self[1] = self.card
        self.dimen = self.card:getSize()
        self.ges_events = {
            TapCard = {
                deps.GestureRange:new {
                    ges = "tap",
                    range = function()
                        return self.dimen
                    end,
                },
            },
        }
    end

    function TappableCard:onTapCard(__, ges)
        if
            self.action_btn
            and self.action_btn.dimen
            and ges
            and ges.pos
            and type(self.action_btn.dimen.contains) == "function"
            and self.action_btn.dimen:contains(ges.pos)
        then
            return false
        end
        if type(self.on_tap) == "function" then
            self.on_tap()
        end
        return true
    end

    local card = UIKit.createCardFrame(deps, opts.width, opts.child, opts.frame_opts)
    return TappableCard:new {
        card = card,
        action_btn = opts.action_btn,
        on_tap = opts.on_tap,
    }
end

-- 統一頂部標題列：左側返回按鈕（選填）、主標題＋副標題（選填）、右側按鈕組（選填）＋底部 1px 分隔線
function UIKit.createHeader(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local content_w = opts.content_w
    local gap = sc(8)
    local left_w = 0
    local left_widget = nil

    if opts.left_button then
        local lb = opts.left_button
        left_w = lb.width or sc(96)
        left_widget = UIKit.createButton(deps, {
            text = lb.text,
            width = left_w,
            height = sc(40),
            text_font_size = 18,
            min_font_size = 15,
            padding_h = sc(4),
            primary = lb.primary,
            show_parent = opts.show_parent,
            callback = lb.callback,
        })
    end

    local right_w = 0
    local right_group = nil
    local right_buttons = opts.right_buttons or {}
    if #right_buttons > 0 then
        local btn_gap = sc(6)
        local row_items = { align = "center" }
        for i, rb in ipairs(right_buttons) do
            local bw = rb.width or sc(72)
            local btn
            if rb.icon then
                if deps.IconWidget then
                    btn = deps.Button:new {
                        icon = rb.icon,
                        icon_width = rb.icon_size or sc(28),
                        icon_height = rb.icon_size or sc(28),
                        width = bw,
                        height = rb.height or sc(44),
                        bordersize = rb.bordersize or 0,
                        padding = 0,
                        allow_flash = false,
                        show_parent = opts.show_parent,
                        callback = rb.callback,
                    }
                else
                    btn = deps.Button:new {
                        icon = rb.icon,
                        text = rb.fallback_text or "☰",
                        text_font_size = 20,
                        text_font_bold = true,
                        width = bw,
                        height = rb.height or sc(44),
                        bordersize = rb.bordersize or 0,
                        padding = 0,
                        allow_flash = false,
                        show_parent = opts.show_parent,
                        callback = rb.callback,
                    }
                end
            else
                btn = UIKit.createButton(deps, {
                    text = rb.text,
                    width = bw,
                    height = sc(40),
                    text_font_size = 18,
                    min_font_size = 15,
                    padding_h = sc(4),
                    primary = rb.primary,
                    tone = rb.tone,
                    show_parent = opts.show_parent,
                    callback = rb.callback,
                })
            end
            table.insert(row_items, btn)
            if i < #right_buttons then
                table.insert(row_items, deps.HorizontalSpan:new { width = btn_gap })
            end
        end
        right_group = deps.HorizontalGroup:new(row_items)
        right_w = right_group:getSize().w
    end

    local reserved_w = (left_widget and (left_w + gap) or 0) + (right_group and (right_w + gap) or 0)
    local title_max_w = math.max(sc(100), content_w - reserved_w)

    local title_items = {
        align = opts.center_title and "center" or "left",
        deps.TextWidget:new {
            text = opts.title or "",
            face = deps.getFace(24, true),
            bold = true,
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
            max_width = title_max_w,
        },
    }
    if StringUtil.assertValidString(opts.subtitle) then
        table.insert(title_items, deps.VerticalSpan:new { width = sc(2) })
        table.insert(
            title_items,
            deps.TextWidget:new {
                text = opts.subtitle,
                face = deps.getFace(16, false),
                fgcolor = deps.Blitbuffer.COLOR_BLACK,
                max_width = title_max_w,
            }
        )
    end
    local title_col = deps.VerticalGroup:new(title_items)

    local hdr_h = title_col:getSize().h
    if left_widget then
        hdr_h = math.max(hdr_h, left_widget:getSize().h)
    end
    if right_group then
        hdr_h = math.max(hdr_h, right_group:getSize().h)
    end

    local row_items = { align = "center" }
    if left_widget then
        table.insert(
            row_items,
            deps.LeftContainer:new {
                dimen = deps.Geom:new { w = left_w, h = hdr_h },
                left_widget,
            }
        )
        table.insert(row_items, deps.HorizontalSpan:new { width = gap })
    end

    if opts.center_title then
        table.insert(
            row_items,
            deps.CenterContainer:new {
                dimen = deps.Geom:new { w = title_max_w, h = hdr_h },
                title_col,
            }
        )
    else
        table.insert(
            row_items,
            deps.LeftContainer:new {
                dimen = deps.Geom:new { w = title_max_w, h = hdr_h },
                title_col,
            }
        )
    end

    if right_group then
        table.insert(row_items, deps.HorizontalSpan:new { width = gap })
        table.insert(
            row_items,
            deps.RightContainer:new {
                dimen = deps.Geom:new { w = right_w, h = hdr_h },
                right_group,
            }
        )
    end

    local header_theme = UIKit.getTheme(deps)
    local header_rule
    local rule_color = opts.accent_color or header_theme.brand
    if header_theme.is_color and rule_color then
        header_rule = UIKit.createColorBar(deps, content_w, sc(3), rule_color, sc(1))
    else
        header_rule = deps.LineWidget:new {
            dimen = deps.Geom:new { w = content_w, h = sc(1) },
            background = header_theme.divider,
        }
    end

    return deps.VerticalGroup:new {
        align = "center",
        deps.VerticalSpan:new { width = sc(6) },
        deps.HorizontalGroup:new(row_items),
        deps.VerticalSpan:new { width = sc(6) },
        header_rule,
    }
end

-- 快速跳頁對話框（首頁、末頁、±5 頁與手動輸入頁碼）
function UIKit.showPageJumpDialog(deps, current_page, total_pages, on_jump)
    if type(on_jump) ~= "function" or (tonumber(total_pages) or 1) <= 1 then
        return nil
    end
    local cur = math.max(1, math.min(total_pages, tonumber(current_page) or 1))
    local dialog
    local buttons = {}

    local row1 = {}
    if cur > 1 then
        table.insert(row1, {
            text = "第 1 頁（首頁）",
            callback = function()
                deps.UIManager:close(dialog)
                on_jump(1)
            end,
        })
    end
    if cur < total_pages then
        table.insert(row1, {
            text = string.format("第 %d 頁（末頁）", total_pages),
            callback = function()
                deps.UIManager:close(dialog)
                on_jump(total_pages)
            end,
        })
    end
    if #row1 > 0 then
        table.insert(buttons, row1)
    end

    local row2 = {}
    if cur > 1 then
        local back5 = math.max(1, cur - 5)
        table.insert(row2, {
            text = string.format("往前 5 頁（第 %d 頁）", back5),
            callback = function()
                deps.UIManager:close(dialog)
                on_jump(back5)
            end,
        })
    end
    if cur < total_pages then
        local fwd5 = math.min(total_pages, cur + 5)
        table.insert(row2, {
            text = string.format("往後 5 頁（第 %d 頁）", fwd5),
            callback = function()
                deps.UIManager:close(dialog)
                on_jump(fwd5)
            end,
        })
    end
    if #row2 > 0 then
        table.insert(buttons, row2)
    end

    table.insert(buttons, {
        {
            text = "輸入指定頁碼…",
            callback = function()
                deps.UIManager:close(dialog)
                local input_dlg
                input_dlg = deps.InputDialog:new {
                    title = string.format("跳至頁碼（1 – %d）", total_pages),
                    input = tostring(cur),
                    input_type = "number",
                    buttons = {
                        {
                            {
                                text = "取消",
                                callback = function()
                                    deps.UIManager:close(input_dlg)
                                end,
                            },
                            {
                                text = "前往",
                                is_enter_default = true,
                                callback = function()
                                    local raw = input_dlg:getInputText() or ""
                                    local n = tonumber(StringUtil.trim(raw))
                                    if n and n >= 1 and n <= total_pages then
                                        deps.UIManager:close(input_dlg)
                                        on_jump(math.floor(n))
                                    else
                                        deps.UIManager:show(deps.InfoMessage:new {
                                            text = string.format("請輸入 1 到 %d 之間的頁碼。", total_pages),
                                            timeout = 2,
                                        })
                                    end
                                end,
                            },
                        },
                    },
                }
                deps.UIManager:show(input_dlg)
                if type(input_dlg.onShowKeyboard) == "function" then
                    input_dlg:onShowKeyboard()
                end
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
        title = string.format("快速跳頁（目前第 %d / %d 頁）", cur, total_pages),
        title_align = "left",
        buttons = buttons,
    }
    deps.UIManager:show(dialog)
    return dialog
end

-- 統一底部分頁列：上一頁 | 第 X / Y 頁 | 下一頁（支援客製右側按鈕文字、primary 樣式與點選跳頁）
function UIKit.createFooterPagination(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local content_w = opts.content_w
    local nav_w = opts.nav_w or sc(118)
    local info_w = math.max(sc(80), content_w - (nav_w * 2))
    local page = opts.page or 1
    local total_pages = opts.total_pages or 1
    local right_text = opts.right_text or "下一頁"
    local right_enabled = opts.right_enabled
    if right_enabled == nil then
        right_enabled = (page < total_pages)
    end

    local prev_btn = UIKit.createButton(deps, {
        text = opts.left_text or "上一頁",
        width = nav_w,
        height = sc(42),
        text_font_size = 18,
        min_font_size = 15,
        enabled = (page > 1),
        show_parent = opts.show_parent,
        callback = opts.on_prev,
    })
    local next_btn = UIKit.createButton(deps, {
        text = right_text,
        width = nav_w,
        height = sc(42),
        text_font_size = 18,
        min_font_size = 15,
        primary = opts.right_primary == true,
        enabled = right_enabled,
        show_parent = opts.show_parent,
        callback = opts.on_next,
    })
    local page_inner
    if total_pages > 2 and type(opts.on_jump_page) == "function" then
        page_inner = UIKit.createButton(deps, {
            text = string.format("第 %d / %d 頁 ▾", page, total_pages),
            width = math.min(info_w, sc(180)),
            height = sc(42),
            text_font_size = 17,
            min_font_size = 14,
            bold = true,
            bordersize = 0,
            tone = "chip",
            show_parent = opts.show_parent,
            callback = function()
                UIKit.showPageJumpDialog(deps, page, total_pages, opts.on_jump_page)
            end,
        })
    else
        page_inner = deps.TextWidget:new {
            text = string.format("第 %d / %d 頁", page, total_pages),
            face = deps.getFace(18, true),
            bold = true,
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
        }
    end
    local page_label = deps.CenterContainer:new {
        dimen = deps.Geom:new { w = info_w, h = sc(42) },
        page_inner,
    }

    return deps.VerticalGroup:new {
        align = "center",
        deps.LineWidget:new {
            dimen = deps.Geom:new { w = content_w, h = sc(1) },
            background = UIKit.getTheme(deps).divider,
        },
        deps.VerticalSpan:new { width = sc(6) },
        deps.HorizontalGroup:new {
            align = "center",
            prev_btn,
            page_label,
            next_btn,
        },
        deps.VerticalSpan:new { width = sc(6) },
    }
end

-- 量測底部分頁列實際渲染高度，避免因不同 DPI 或邊框誤差造成卡片被裁切
function UIKit.measureFooterHeight(deps, content_w)
    local probe = UIKit.createFooterPagination(deps, {
        content_w = content_w,
        page = 1,
        total_pages = 1,
    })
    local sz = probe and probe.getSize and probe:getSize()
    if sz and tonumber(sz.h) and sz.h > 0 then
        return sz.h
    end
    return deps.sc(58)
end

-- 多行圓角可點擊關鍵字標籤（每行最多 3 個，依實測寬度自動換行）
function UIKit.createTagChips(deps, labels, max_w, on_tap, show_parent)
    local sc = deps.sc
    local gap_x = sc(10)
    local gap_y = sc(10)
    local max_per_row = 3
    local pad_h = sc(14)
    local max_chip_w = math.max(sc(60), max_w)

    local entries = {}
    for __, label in ipairs(labels or {}) do
        local display = UIKit.utf8Truncate(tostring(label), 10)
        local chosen_label = label
        local btn = UIKit.createButton(deps, {
            text = display,
            text_font_size = 18,
            min_font_size = 15,
            bold = false,
            padding_h = pad_h,
            padding_v = sc(8),
            radius = sc(14),
            bordersize = sc(1),
            tone = "chip",
            border_color = UIKit.getTheme(deps).border,
            show_parent = show_parent,
            callback = function()
                if type(on_tap) == "function" then
                    on_tap(chosen_label)
                end
            end,
        })
        local sz = btn.getSize and btn:getSize() or nil
        local cw = (type(sz) == "table" and tonumber(sz.w)) or sc(96)
        local ch = (type(sz) == "table" and tonumber(sz.h)) or sc(40)
        table.insert(entries, {
            widget = btn,
            w = math.min(cw, max_chip_w),
            h = ch,
        })
    end

    local rows = { align = "center" }
    local row_count = 0
    local idx = 1
    while idx <= #entries do
        local row_items = { align = "center" }
        local count_in_row = 0
        local row_w = 0
        local row_h = sc(38)

        while idx <= #entries and count_in_row < max_per_row do
            local entry = entries[idx]
            local needed = (count_in_row > 0) and (gap_x + entry.w) or entry.w
            if count_in_row > 0 and (row_w + needed) > max_w then
                break
            end
            if count_in_row > 0 then
                table.insert(row_items, deps.HorizontalSpan:new { width = gap_x })
            end
            table.insert(row_items, entry.widget)
            row_w = row_w + needed
            if entry.h > row_h then
                row_h = entry.h
            end
            count_in_row = count_in_row + 1
            idx = idx + 1
        end

        if row_count > 0 then
            table.insert(rows, deps.VerticalSpan:new { width = gap_y })
        end
        row_count = row_count + 1
        table.insert(
            rows,
            deps.CenterContainer:new {
                dimen = deps.Geom:new { w = max_w, h = row_h },
                deps.HorizontalGroup:new(row_items),
            }
        )
    end

    return deps.VerticalGroup:new(rows)
end

-- 全螢幕白底框架，固定底部工具列／分頁列
function UIKit.createFullScreenScaffold(deps, sw, sh, side_pad, main_col, bottom_widget)
    local top_frame = deps.FrameContainer:new {
        width = sw,
        height = sh,
        padding_left = side_pad,
        padding_right = side_pad,
        padding_top = 0,
        padding_bottom = 0,
        bordersize = 0,
        background = deps.Blitbuffer.COLOR_WHITE,
        main_col,
    }

    if not bottom_widget then
        return top_frame
    end

    local bottom_container = deps.BottomContainer:new {
        dimen = deps.Geom:new { w = sw, h = sh },
        deps.FrameContainer:new {
            width = sw,
            padding_left = side_pad,
            padding_right = side_pad,
            padding_top = 0,
            padding_bottom = 0,
            bordersize = 0,
            background = deps.Blitbuffer.COLOR_WHITE,
            bottom_widget,
        },
    }

    return deps.OverlapGroup:new {
        dimen = deps.Geom:new { w = sw, h = sh },
        top_frame,
        bottom_container,
    }
end

-- 全螢幕視圖基礎類別：統一處理 dimensions、返回鍵、翻頁鍵與左右滑動
function UIKit.createScreenClass(deps, opts)
    opts = opts or {}
    local proto = { covers_fullscreen = true }
    for k, v in pairs(opts.defaults or {}) do
        proto[k] = v
    end
    local View = deps.FocusManager:extend(proto)

    function View:init()
        local sw = deps.Device.screen:getWidth()
        local sh = deps.Device.screen:getHeight()
        self.dimen = deps.Geom:new { w = sw, h = sh }
        self.key_events = {
            Close = { { "Back" }, { "Escape" } },
        }
        if opts.paginated then
            self.key_events.NextPage = { { "RPgFwd" }, { "LPgFwd" } }
            self.key_events.PrevPage = { { "RPgBack" }, { "LPgBack" } }
            self.ges_events = {
                SwipeNav = {
                    deps.GestureRange:new {
                        ges = "swipe",
                        range = function()
                            return self.dimen
                        end,
                    },
                },
            }
        end
        if type(self.onInit) == "function" then
            self:onInit()
        end
        self:buildLayout()
        UIKit.registerScreen(self)
    end

    function View:refresh()
        self:buildLayout()
        deps.UIManager:setDirty(self, "ui")
    end

    if opts.paginated then
        function View:onNextPage()
            if (self.page or 1) < (self.total_pages or 1) then
                self.page = (self.page or 1) + 1
                self:refresh()
            end
            return true
        end

        function View:onPrevPage()
            if (self.page or 1) > 1 then
                self.page = self.page - 1
                self:refresh()
            end
            return true
        end

        function View:onSwipeNav(__, ges)
            if not ges or not ges.direction or (self.total_pages or 1) <= 1 then
                return false
            end
            if ges.direction == "west" then
                return self:onNextPage()
            elseif ges.direction == "east" then
                return self:onPrevPage()
            end
            return false
        end
    end

    function View:onClose()
        if type(opts.on_close) == "function" then
            return opts.on_close(self)
        end
        UIKit.unregisterScreen(self)
        deps.UIManager:close(self)
        return true
    end

    function View:onShow()
        deps.UIManager:setDirty(self, "ui")
        return true
    end

    function View:onCloseWidget()
        UIKit.unregisterScreen(self)
        deps.UIManager:setDirty(nil, "ui")
    end

    return View
end

-- 標準雙欄可點擊卡片：左側自訂內容 + 右側動作按鈕（自動避開按鈕點擊區）
function UIKit.createActionCard(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local theme = UIKit.getTheme(deps)
    local pad_h = opts.pad_h or sc(12)
    local pad_v = opts.pad_v or sc(8)
    local gap = opts.gap or sc(10)
    local width = opts.width
    local inner_w = width - (pad_h * 2) - sc(2)
    local btn_w = opts.btn_width
        or math.max(opts.btn_min_width or sc(86), math.floor(inner_w * (opts.btn_ratio or 0.22)))
    local use_ribbon = theme.is_color and (opts.accent_color and true or false)
    local ribbon_w = use_ribbon and sc(6) or 0
    local ribbon_gap = use_ribbon and sc(8) or 0
    local left_w = math.max(sc(140), inner_w - btn_w - gap - ribbon_w - ribbon_gap)

    local left_col = opts.build_left(left_w)
    local action_btn = UIKit.createButton(deps, {
        text = opts.btn_text or "",
        width = btn_w,
        height = opts.btn_height or sc(44),
        text_font_size = opts.btn_font_size or 18,
        min_font_size = opts.btn_min_font_size or 14,
        primary = opts.btn_primary == true,
        tone = opts.btn_tone,
        show_parent = opts.show_parent,
        callback = opts.on_button or opts.on_tap,
    })

    local row_items = { align = "center" }
    if use_ribbon then
        local lsz = left_col and left_col.getSize and left_col:getSize()
        local ribbon_h = math.max((lsz and tonumber(lsz.h)) or sc(44), sc(44))
        table.insert(row_items, UIKit.createColorBar(deps, ribbon_w, ribbon_h, opts.accent_color, sc(2)))
        table.insert(row_items, deps.HorizontalSpan:new { width = ribbon_gap })
    end
    table.insert(
        row_items,
        deps.LeftContainer:new {
            dimen = deps.Geom:new { w = left_w, h = left_col:getSize().h },
            left_col,
        }
    )
    table.insert(row_items, deps.HorizontalSpan:new { width = gap })
    table.insert(
        row_items,
        deps.RightContainer:new {
            dimen = deps.Geom:new { w = btn_w, h = action_btn:getSize().h },
            action_btn,
        }
    )
    local row = deps.HorizontalGroup:new(row_items)

    local frame_opts = opts.frame_opts or {}
    frame_opts.padding_left = frame_opts.padding_left or pad_h
    frame_opts.padding_right = frame_opts.padding_right or pad_h
    frame_opts.padding_top = frame_opts.padding_top or pad_v
    frame_opts.padding_bottom = frame_opts.padding_bottom or pad_v

    return UIKit.createTappableCard(deps, {
        width = width,
        child = row,
        action_btn = action_btn,
        on_tap = opts.on_tap or opts.on_button,
        frame_opts = frame_opts,
    })
end

-- 等寬膠囊分段分頁列（與隨身辭典／繁中字型管理統一：外框膠囊＋選中項加 ✓）
function UIKit.createSegmentedBar(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local bb = deps.Blitbuffer
    local theme = UIKit.getTheme(deps)
    local items = opts.items or {}
    if #items == 0 then
        return nil
    end
    local content_w = opts.content_w
    local outer_border = sc(1)
    local inset = sc(3)
    local gap = opts.gap or sc(4)
    local avail_w = math.max(sc(80), content_w - (outer_border * 2) - (inset * 2))
    local item_w = math.floor((avail_w - (gap * (#items - 1))) / #items)
    local inner_h = math.max(sc(32), (opts.height or sc(42)) - (outer_border * 2) - (inset * 2))
    local row = { align = "center" }
    for i, spec in ipairs(items) do
        local w = (i == #items)
                and (avail_w - (item_w * (#items - 1)) - (gap * (#items - 1)))
            or item_w
        local target_key = spec.key
        local is_active = (opts.active_key == target_key)
        local raw_label = tostring(spec.label or "")
        local display_label = raw_label
        if is_active and not raw_label:find("✓", 1, true) then
            display_label = "✓ " .. raw_label
        end
        local chosen_size = UIKit.fitButtonFontSize(
            deps,
            display_label,
            w,
            opts.font_size or 18,
            opts.min_font_size or 14,
            is_active,
            sc(4)
        )
        local seg_bg = is_active and (theme.is_color and theme.primary_bg or bb.COLOR_LIGHT_GRAY) or bb.COLOR_WHITE
        local seg_border_size = (is_active and not theme.is_color) and sc(1) or 0
        local btn = deps.Button:new {
            text = display_label,
            text_font_size = chosen_size,
            text_font_bold = is_active,
            width = w,
            height = inner_h,
            bordersize = seg_border_size,
            border_color = is_active and bb.COLOR_BLACK or bb.COLOR_WHITE,
            background = seg_bg,
            radius = sc(9),
            padding = 0,
            padding_h = sc(4),
            padding_v = 0,
            preselect = false,
            allow_flash = false,
            show_parent = opts.show_parent,
            callback = function()
                if type(opts.on_select) == "function" then
                    opts.on_select(target_key)
                end
            end,
        }
        if is_active and not theme.is_color and btn and btn.frame then
            btn.frame.color = bb.COLOR_BLACK
        end
        table.insert(row, btn)
        if i < #items then
            table.insert(row, deps.HorizontalSpan:new { width = gap })
        end
    end
    return deps.FrameContainer:new {
        width = content_w,
        radius = sc(12),
        bordersize = outer_border,
        color = theme.border_strong or bb.COLOR_DARK_GRAY,
        background = bb.COLOR_WHITE,
        padding = inset,
        margin = 0,
        deps.HorizontalGroup:new(row),
    }
end

-- 置中空狀態卡片（標題 + 說明 + 可選主按鈕）
function UIKit.createEmptyStateCard(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local content_w = opts.content_w
    local padding = opts.padding or sc(22)
    local body_items = {
        align = "center",
        deps.TextWidget:new {
            text = opts.title or "",
            face = deps.getFace(22, true),
            bold = true,
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
        },
        deps.VerticalSpan:new { width = sc(10) },
        deps.TextBoxWidget:new {
            text = opts.body or "",
            face = deps.getFace(18, false),
            fgcolor = deps.Blitbuffer.COLOR_BLACK,
            width = content_w - (padding * 2) - sc(8),
            alignment = "center",
        },
    }
    if opts.button then
        table.insert(body_items, deps.VerticalSpan:new { width = sc(18) })
        table.insert(
            body_items,
            UIKit.createButton(deps, {
                text = opts.button.text,
                width = opts.button.width or math.min(content_w - sc(48), sc(240)),
                height = opts.button.height or sc(48),
                text_font_size = 18,
                min_font_size = 15,
                primary = true,
                show_parent = opts.show_parent,
                callback = opts.button.callback,
            })
        )
    end
    local col = deps.VerticalGroup:new { align = "center" }
    if (opts.top_span or 0) > 0 then
        table.insert(col, deps.VerticalSpan:new { width = opts.top_span })
    end
    table.insert(col, UIKit.createCardFrame(deps, content_w, deps.VerticalGroup:new(body_items), { padding = padding }))
    return col
end

-- 右上角錨定下拉選單
function UIKit.showAnchoredMenu(deps, opts)
    opts = opts or {}
    local sc = deps.sc
    local sw = deps.Device.screen:getWidth()
    local sh = deps.Device.screen:getHeight()
    local menu_w = opts.width or math.floor(math.min(sw, sh) * 0.54)
    local menu_fs = opts.font_size or 20
    local rows = {}
    local icon_names = {}
    local menu

    for idx, entry in ipairs(opts.items or {}) do
        local item = entry
        local btn_id = item.id or ("menu_item_" .. tostring(idx))
        table.insert(rows, {
            {
                id = btn_id,
                align = "left",
                text = item.text or "",
                text_font_size = menu_fs,
                callback = function()
                    deps.UIManager:close(menu)
                    if type(item.callback) == "function" then
                        item.callback()
                    end
                end,
            },
        })
        if item.icon then
            icon_names[btn_id] = item.icon
        end
    end

    menu = deps.ButtonDialog:new {
        width = menu_w,
        anchor = function()
            return deps.Geom:new {
                x = sw - sc(58),
                y = sc(4),
                w = sc(48),
                h = sc(48),
            },
                true
        end,
        buttons = rows,
    }

    if deps.IconWidget and menu.buttontable and type(menu.buttontable.getButtonById) == "function" then
        local icon_w = sc(22)
        local gap_w = sc(12)
        for btn_id, icon_name in pairs(icon_names) do
            local button = menu.buttontable:getButtonById(btn_id)
            if button and button.label_container and button.label_widget then
                local icon = deps.IconWidget:new {
                    icon = icon_name,
                    width = icon_w,
                    height = icon_w,
                    alpha = true,
                }
                local avail = (button.label_container.dimen and button.label_container.dimen.w)
                        and math.max(1, button.label_container.dimen.w - icon_w - gap_w)
                    or math.max(1, menu_w - sc(40) - icon_w - gap_w)
                local resized = deps.TextWidget:new {
                    text = button.text or "",
                    face = deps.getFace(button.text_font_size or menu_fs, false),
                    fgcolor = deps.Blitbuffer.COLOR_BLACK,
                    max_width = avail,
                }
                if type(button.label_widget.free) == "function" then
                    pcall(button.label_widget.free, button.label_widget, true)
                end
                button.label_widget = resized
                button.label_container[1] = deps.HorizontalGroup:new {
                    align = "center",
                    icon,
                    deps.HorizontalSpan:new { width = gap_w },
                    resized,
                }
            end
        end
    end

    deps.UIManager:show(menu)
    return menu
end

-- 顯示等待提示並在 E-Ink 上強制重繪後執行同步工作，結束時確保關閉提示
function UIKit.runWithWaiting(deps, message, work_fn)
    local waiting = deps.InfoMessage:new { text = message }
    deps.UIManager:show(waiting)
    if type(deps.UIManager.forceRePaint) == "function" then
        pcall(deps.UIManager.forceRePaint, deps.UIManager)
    end
    local function finish(ok, ...)
        deps.UIManager:close(waiting)
        if not ok then
            error((...), 0)
        end
        return ...
    end
    return finish(pcall(work_fn))
end

-- 支援自動連網（NetworkMgr）與可點擊取消子程序（Trapper + Progress）的統一任務執行器
function UIKit.runAsyncTask(deps, opts)
    opts = opts or {}
    local message = opts.message or "處理中…"
    local work = opts.work
    local on_done = opts.on_done or function() end
    local require_online = (opts.require_online ~= false)
    local has_trapper = deps.Trapper
        and type(deps.Trapper.wrap) == "function"
        and type(deps.Trapper.dismissableRunInSubprocess) == "function"
    local has_online = require_online
        and deps.NetworkMgr
        and type(deps.NetworkMgr.runWhenOnline) == "function"

    local function safeWork()
        local function packReturn(ok, ...)
            if not ok then
                return nil, "執行過程發生例外：" .. tostring((...))
            end
            return ...
        end
        return packReturn(pcall(work))
    end

    if has_trapper then
        local function launch()
            deps.Trapper:wrap(function()
                collectgarbage("collect")
                local toast_msg = message
                if not toast_msg:find("取消", 1, true) then
                    toast_msg = toast_msg .. "\n（點擊螢幕可取消）"
                end
                local toast = Progress.createToast(deps, toast_msg)
                deps.UIManager:show(toast)
                local stop_progress = function() end
                if opts.watch then
                    stop_progress = Progress.start(toast, toast_msg, opts.watch, deps.UIManager)
                end

                -- 不可使用 table.remove({ ... }, 1) + unpack(...)：當第 1 個回傳值為 nil 時
                -- （例如 return nil, err），Lua 的 #t 會截斷並吞掉 err，導致畫面只顯示「未知錯誤」
                local function dispatchSubprocess(completed, ...)
                    stop_progress()
                    toast.dismiss_callback = nil
                    toast:close()
                    if not completed then
                        if type(opts.on_cancel_cleanup) == "function" then
                            pcall(opts.on_cancel_cleanup)
                        end
                        on_done(false)
                        return
                    end
                    on_done(true, ...)
                end
                dispatchSubprocess(deps.Trapper:dismissableRunInSubprocess(safeWork, toast))
            end)
        end
        if has_online then
            deps.NetworkMgr:runWhenOnline(launch)
        else
            launch()
        end
        return nil
    end

    local function runSync()
        return on_done(true, UIKit.runWithWaiting(deps, message, safeWork))
    end
    if has_online then
        local ret
        deps.NetworkMgr:runWhenOnline(function()
            ret = runSync()
        end)
        return ret
    end
    return runSync()
end

return UIKit
