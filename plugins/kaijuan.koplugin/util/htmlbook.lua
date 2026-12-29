-- 共用離線潔淨 HTML 電子書產生器與 HTML 跳脫／實體解碼工具（純 CSS 直橫排通用書封）
local StringUtil = require("kaijuan.util.stringutil")

local HtmlBook = {}

HtmlBook.HTML_STYLE = table.concat({
    "body{font-family:serif;line-height:1.75;margin:1em 0.9em;background:#fff;color:#000;}",
    ".cover-page{border:3px double #222;background:#fff;color:#000;"
        .. "padding:2em 1.5em;margin:1em;text-align:center;"
        .. "page-break-after:always;break-after:page;}",
    ".cover-category{font-size:0.95em;color:#222;border-bottom:1px solid #222;"
        .. "padding-bottom:0.6em;margin-bottom:2em;}",
    ".cover-title{font-size:1.7em;font-weight:bold;line-height:1.5;color:#000;margin:1.5em 0 2em;}",
    ".cover-meta{font-size:0.85em;line-height:1.65;color:#222;border-top:1px solid #222;"
        .. "padding-top:0.8em;margin-top:2em;}",
    ".cover-meta div{margin:0.2em 0;}",
    "h1{margin:0.3em 0 0.4em;border-bottom:2px solid #333;padding-bottom:0.25em;}",
    "h2{margin:1.3em 0 0.4em;border-bottom:1px solid #888;padding-bottom:0.2em;}",
    ".meta{color:#444;margin:0.2em 0 0.9em;line-height:1.5;}",
    "p{margin:0.75em 0;text-align:justify;}",
    "p.verse{margin:0.2em 0;text-align:left;}",
    ".toc{margin:0.8em 0 1.2em;padding:0.6em 1em;border:1px solid #999;}",
    ".toc ol{margin:0.3em 0;padding-left:1.5em;}",
    ".toc li{margin:0.25em 0;}",
    "footer{margin-top:2em;padding-top:0.8em;border-top:1px solid #999;color:#444;line-height:1.5;}",
}, "\n")

function HtmlBook.escapeHtml(text)
    if text == nil then
        return ""
    end
    return (
        tostring(text)
            :gsub("&", "&amp;")
            :gsub("<", "&lt;")
            :gsub(">", "&gt;")
            :gsub('"', "&quot;")
    )
end

-- 純 Lua 5.1 / LuaJIT UTF-8 編碼（支援完整 Unicode 碼位 1..0x10FFFF，排除代理項）
function HtmlBook.utf8Encode(cp)
    cp = tonumber(cp)
    if not cp or cp < 1 or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) then
        return ""
    end
    cp = math.floor(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + (cp % 0x40))
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    else
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + (math.floor(cp / 0x1000) % 0x40),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    end
end

function HtmlBook.decodeHtmlEntities(s)
    if type(s) ~= "string" or s == "" then
        return ""
    end
    s = s:gsub("&#x([0-9a-fA-F]+);", function(hex)
        return HtmlBook.utf8Encode(tonumber(hex, 16))
    end)
    s = s:gsub("&#(%d+);", function(dec)
        return HtmlBook.utf8Encode(tonumber(dec))
    end)
    s = s:gsub("&quot;", '"')
        :gsub("&apos;", "'")
        :gsub("&nbsp;", " ")
        :gsub("&mdash;", "—")
        :gsub("&ndash;", "–")
        :gsub("&hellip;", "…")
        :gsub("&lt;", "<")
        :gsub("&gt;", ">")
        :gsub("&amp;", "&")
    return s
end

function HtmlBook.stripDangerousTags(html)
    if type(html) ~= "string" then
        return ""
    end
    local out = html
    out = out:gsub("<!%-%-.-%-%->", "")
    out = out:gsub("<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]>", "")
    out = out:gsub("<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]>", "")
    out = out:gsub("<[nN][oO][sS][cC][rR][iI][pP][tT][^>]*>.-</[nN][oO][sS][cC][rR][iI][pP][tT]>", "")
    out = out:gsub("<[iI][fF][rR][aA][mM][eE][^>]*>.-</[iI][fF][rR][aA][mM][eE]>", "")
    out = out:gsub("<[iI][fF][rR][aA][mM][eE][^>]*/>", "")
    return out
end

local function appendMetaAndBody(out, meta_list, paragraphs, ref_url)
    local escapeHtml = HtmlBook.escapeHtml
    if type(meta_list) == "table" and #meta_list > 0 then
        local escaped_meta = {}
        for __, line in ipairs(meta_list) do
            table.insert(escaped_meta, escapeHtml(line))
        end
        table.insert(out, '<div class="meta">' .. table.concat(escaped_meta, "<br/>") .. "</div>")
    end
    for __, p in ipairs(paragraphs or {}) do
        table.insert(out, "<p>" .. escapeHtml(p) .. "</p>")
    end
    if StringUtil.assertValidString(ref_url) and StringUtil.isSafeUrl(ref_url) then
        local safe = escapeHtml(ref_url)
        table.insert(out, '<p class="meta">原始參考連結：<a href="' .. safe .. '">' .. safe .. "</a></p>")
    end
end

-- 將文章／合訂本 Book 轉製為極簡電子紙友善 HTML5 文件（不寫死 px 字級，共用純 CSS 動態書封）
function HtmlBook.renderArticleHtml(book)
    if type(book) ~= "table" then
        return nil, "無效的書籍資料"
    end
    local escapeHtml = HtmlBook.escapeHtml
    local title = book.display_title or book.title or "電子書讀物"
    local agency = StringUtil.assertValidString(book.authors) and book.authors or "政府資料開放平臺機關"
    local dataset_title = StringUtil.assertValidString(book.article_source_title) and book.article_source_title or title
    local cover_label = StringUtil.assertValidString(book.cover_brand) and book.cover_brand
        or ("臺灣政府書庫｜" .. agency)
    local default_lic_name = StringUtil.assertValidString(book.default_license_name) and book.default_license_name
        or "政府資料開放授權條款－第1版"
    local default_lic_url = StringUtil.assertValidString(book.default_license_url) and book.default_license_url
        or "https://data.gov.tw/license"

    local cover_meta = {}
    if type(book.cover_meta_lines) == "table" and #book.cover_meta_lines > 0 then
        for __, line in ipairs(book.cover_meta_lines) do
            if StringUtil.assertValidString(line) then
                table.insert(cover_meta, escapeHtml(line))
            end
        end
    else
        if StringUtil.assertValidString(dataset_title) and dataset_title ~= title then
            table.insert(cover_meta, "資料集：" .. escapeHtml(dataset_title))
        end
        if StringUtil.assertValidString(book.id) then
            table.insert(cover_meta, "編號：" .. escapeHtml(book.id))
        end
        if type(book.article_meta) == "table" then
            for __, line in ipairs(book.article_meta) do
                if type(line) == "string" and (line:find("日期") or line:find("時間") or line:find("發布")) then
                    table.insert(cover_meta, escapeHtml(line))
                    break
                end
            end
        end
        table.insert(cover_meta, "授權：" .. escapeHtml(default_lic_name) .. "（OGDL-TW-1.0）")
    end

    local extra_css = ""
    if StringUtil.assertValidString(book.extra_css) then
        extra_css = "\n" .. book.extra_css:gsub("</[sS][tT][yY][lL][eE]%s*>", "")
    end
    local style = HtmlBook.HTML_STYLE .. extra_css
    local out = {
        "<!DOCTYPE html>",
        '<html lang="zh-Hant">',
        "<head>",
        '<meta charset="utf-8"/>',
        "<title>" .. escapeHtml(title) .. "</title>",
        "<style>" .. style .. "</style>",
        "</head>",
        "<body>",
        '<div class="cover-page">',
        '<div class="cover-category">' .. escapeHtml(cover_label) .. "</div>",
        '<div class="cover-title">' .. escapeHtml(title) .. "</div>",
        '<div class="cover-meta"><div>' .. table.concat(cover_meta, "</div><div>") .. "</div></div>",
        "</div>",
    }

    if StringUtil.assertValidString(book.body_html) then
        table.insert(out, book.body_html)
    else
        table.insert(out, "<h1>" .. escapeHtml(title) .. "</h1>")
        table.insert(out, '<div class="meta">提供機關：' .. escapeHtml(agency) .. "</div>")
        if type(book.anthology_entries) == "table" and #book.anthology_entries > 0 then
            table.insert(out, '<nav class="toc"><strong>目錄</strong><ol>')
            for i, entry in ipairs(book.anthology_entries) do
                table.insert(out, string.format('<li><a href="#ch-%d">%s</a></li>', i, escapeHtml(entry.title or "")))
            end
            table.insert(out, "</ol></nav>")
            for i, entry in ipairs(book.anthology_entries) do
                table.insert(out, string.format('<section id="ch-%d">', i))
                table.insert(out, "<h2>" .. escapeHtml(entry.title or "") .. "</h2>")
                appendMetaAndBody(out, entry.meta, entry.paragraphs, entry.ref_url)
                table.insert(out, "</section>")
            end
        else
            appendMetaAndBody(out, book.article_meta, book.article_paragraphs, book.article_ref_url)
        end
    end

    if StringUtil.assertValidString(book.custom_footer_html) then
        table.insert(out, book.custom_footer_html)
    else
        local source_line = StringUtil.assertValidString(book.source_line) and book.source_line
            or "來源：政府資料開放平臺（data.gov.tw）"
        table.insert(out, "<footer>")
        table.insert(out, "<div>" .. escapeHtml(source_line) .. "</div>")
        table.insert(out, "<div>提供機關：" .. escapeHtml(agency) .. " · 資料集：" .. escapeHtml(dataset_title) .. "</div>")
        if StringUtil.assertValidString(book.footer_note) then
            table.insert(out, "<div>" .. escapeHtml(book.footer_note) .. "</div>")
        end
        if StringUtil.assertValidString(book.license_line) then
            table.insert(out, "<div>" .. escapeHtml(book.license_line) .. "</div>")
        else
            table.insert(
                out,
                string.format(
                    '<div>授權：%s（<a href="%s">%s</a>）</div>',
                    escapeHtml(default_lic_name),
                    escapeHtml(default_lic_url),
                    escapeHtml(default_lic_url)
                )
            )
        end
        table.insert(out, "</footer>")
    end

    table.insert(out, "</body></html>")
    return table.concat(out, "\n"), nil
end

return HtmlBook
