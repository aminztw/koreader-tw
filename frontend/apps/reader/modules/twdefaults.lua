local TWDefaults = {}

local function isTraditionalChineseLocale(lang)
    if type(lang) ~= "string" then
        return false
    end
    local lower = lang:lower()
    return lower:match("^zh[_%-]tw") ~= nil
        or lower:match("^zh[_%-]hk") ~= nil
        or lower:match("^zh[_%-]mo") ~= nil
        or lower:match("^zh[_%-]hant") ~= nil
end

function TWDefaults.ensureFont(settings, language)
    if isTraditionalChineseLocale(language) and not settings:readSetting("cre_font") then
        settings:saveSetting("cre_font", "Noto Sans CJK TC")
        return true
    end
    return false
end

TWDefaults.isTraditionalChineseLocale = isTraditionalChineseLocale

return TWDefaults
