describe("Traditional Chinese reader defaults", function()
    local ReaderTypography
    local TWDefaults

    setup(function()
        require("commonrequire")
        TWDefaults = require("apps/reader/modules/twdefaults")
        ReaderTypography = require("apps/reader/modules/readertypography")
    end)

    local function settings(initial)
        local values = initial or {}
        return {
            readSetting = function(_, key)
                return values[key]
            end,
            saveSetting = function(_, key, value)
                values[key] = value
            end,
            values = values,
        }
    end

    it("sets Noto Sans CJK TC for Traditional Chinese locales without a user font", function()
        for _, language in ipairs({ "zh_TW", "zh-TW", "zh_Hant", "zh-HK", "zh_MO" }) do
            local store = settings()
            assert.is_true(TWDefaults.ensureFont(store, language))
            assert.are.equal("Noto Sans CJK TC", store.values.cre_font)
        end
    end)

    it("does not overwrite a user font or apply to other UI locales", function()
        local existing = settings({ cre_font = "Source Han Serif" })
        assert.is_false(TWDefaults.ensureFont(existing, "zh_TW"))
        assert.are.equal("Source Han Serif", existing.values.cre_font)

        local english = settings()
        assert.is_false(TWDefaults.ensureFont(english, "en_US"))
        assert.is_nil(english.values.cre_font)
    end)

    it("maps generic zh metadata to Traditional Chinese typography rules", function()
        assert.are.equal("zh-TW", ReaderTypography.LANG_ALIAS_TO_LANG_TAG.zh)
        assert.are.equal("zh-TW", ReaderTypography.LANG_ALIAS_TO_LANG_TAG["zh-Hant"])
        assert.are.equal("zh-CN", ReaderTypography.LANG_ALIAS_TO_LANG_TAG["zh-Hans"])
    end)
end)
