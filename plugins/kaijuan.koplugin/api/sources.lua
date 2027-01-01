-- 書源註冊表：內建合法中文書源 + 動態註冊的自訂 OPDS 書庫
local EpubTw = require("kaijuan.api.epubtw")
local Wikisource = require("kaijuan.api.wikisource")
local Gutenberg = require("kaijuan.api.gutenberg")
local Archive = require("kaijuan.api.archive")
local DataGov = require("kaijuan.api.datagov")
local MojLaw = require("kaijuan.api.moj_law")
local Moex = require("kaijuan.api.moex")
local Cbeta = require("kaijuan.api.cbeta")
local Scriptures = require("kaijuan.api.scriptures")
local OpenMuseum = require("kaijuan.api.openmuseum")
local Tcmb = require("kaijuan.api.tcmb")

local BUILTIN_ORDER = {
    "datagov",
    "openmuseum",
    "tcmb",
    "wikisource",
    "epubtw",
    "gutenberg",
    "archive",
    "moj_law",
    "moex",
    "scriptures",
}

local Sources = {
    builtin = {
        epubtw = EpubTw,
        wikisource = Wikisource,
        gutenberg = Gutenberg,
        archive = Archive,
        datagov = DataGov,
        moj_law = MojLaw,
        moex = Moex,
        openmuseum = OpenMuseum,
        tcmb = Tcmb,
        cbeta = Cbeta,
        scriptures = Scriptures,
    },
    dynamic = {},
    dynamic_order = {},
}

function Sources.get(id)
    return Sources.dynamic[id] or Sources.builtin[id]
end

function Sources.allIds()
    local ids = {}
    for __, id in ipairs(BUILTIN_ORDER) do
        table.insert(ids, id)
    end
    for __, id in ipairs(Sources.dynamic_order) do
        table.insert(ids, id)
    end
    return ids
end

function Sources.registerDynamic(id, source)
    if not Sources.dynamic[id] then
        table.insert(Sources.dynamic_order, id)
    end
    Sources.dynamic[id] = source
end

function Sources.unregisterDynamic(id)
    Sources.dynamic[id] = nil
    for i, existing in ipairs(Sources.dynamic_order) do
        if existing == id then
            table.remove(Sources.dynamic_order, i)
            break
        end
    end
end

function Sources.clearDynamic()
    Sources.dynamic = {}
    Sources.dynamic_order = {}
end

return Sources
