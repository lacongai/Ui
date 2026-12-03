--[[
    m.lua — MiKiLib · iOS 27 Liquid Glass ImGui (Full Lua Edition + Test Hotkeys + Color Palette)
    Tương thích ModuleScript hoặc loadstring trực tiếp trong Roblox / Executor (Delta, PC & Mobile).
]]

local MiKiLib = {
    Name = "MiKiLib",
    Style = "iOS 27 Liquid Glass · Glass Leaf",
    Version = "2.5.0",

    _theme = "Light Glass",
    _leafColor = Color3.fromRGB(24, 189, 103), -- #18BD67
    _windows = {},
    _themeBindings = {},
    _leafBindings = {},
    _flags = {},
    _customPrefs = {},
    _savedSlots = {},
    _activeTabName = nil,
    _connections = {},
    _rootGui = nil,
    _notifyContainer = nil,
    _motionEnergy = 0.15,
    _simGameMotion = false,
    _externalSaveLib = nil,
    _liquidGlassFile = nil,

    _persistence = {
        OnSave = nil,
        OnLoad = nil,
        OnDelete = nil,
        AttributePrefix = "MiKiLib_Slot_",
        AutoSave = false,
        AutoSaveSlot = "liquid glass.json",
    },
}

---------------------------------------------------------------------
-- 1. Services & Safe Helpers
---------------------------------------------------------------------

local function getService(name)
    if game and game.GetService then
        local ok, svc = pcall(function()
            return game:GetService(name)
        end)
        if ok then
            return svc
        end
    end
    return nil
end

local TweenService = getService("TweenService")
local UserInputService = getService("UserInputService")
local HttpService = getService("HttpService")
local Players = getService("Players")
local RunService = getService("RunService")

local function safeLoadstring(code)
    if type(code) ~= "string" or code == "" then
        return nil, "Empty code"
    end
    local loader = loadstring or load
    if type(loader) ~= "function" then
        return nil, "loadstring not available"
    end
    return loader(code)
end

local function safeHttpGet(url)
    if type(url) ~= "string" or url == "" then
        return nil, "Invalid URL"
    end
    if game and game.HttpGet then
        local ok, res = pcall(function()
            return game:HttpGet(url)
        end)
        if ok and type(res) == "string" and res ~= "" then
            return res, nil
        end
        return nil, tostring(res)
    end
    return nil, "HttpGet unavailable"
end

local function pulseMotion(amount)
    MiKiLib._motionEnergy = math.min(1, (MiKiLib._motionEnergy or 0) + (amount or 0.35))
end

local function spawnTask(fn)
    if task and task.spawn then
        return task.spawn(fn)
    end
    local co = coroutine.create(fn)
    return coroutine.resume(co)
end

local function waitTask(sec)
    if task and task.wait then
        return task.wait(sec)
    end
    return 0
end

local function clamp(n, minVal, maxVal)
    if n < minVal then
        return minVal
    elseif n > maxVal then
        return maxVal
    end
    return n
end

local function roundToStep(value, step)
    if not step or step <= 0 then
        return value
    end
    return math.floor((value / step) + 0.5) * step
end

local function formatNumber(value, step)
    if step and step < 1 then
        local decimals = math.max(0, math.ceil(-math.log10(step)))
        return string.format("%." .. tostring(decimals) .. "f", value)
    end
    if math.floor(value) == value then
        return tostring(math.floor(value))
    end
    return string.format("%.2f", value)
end

local function colorToHex(c)
    local r = math.floor(clamp(c.R, 0, 1) * 255 + 0.5)
    local g = math.floor(clamp(c.G, 0, 1) * 255 + 0.5)
    local b = math.floor(clamp(c.B, 0, 1) * 255 + 0.5)
    return string.format("#%02X%02X%02X", r, g, b)
end

local function hexToColor3(hex)
    if typeof and typeof(hex) == "Color3" then
        return hex
    end
    if type(hex) ~= "string" then
        return Color3.fromRGB(24, 189, 103)
    end
    local clean = string.gsub(hex, "^#", "")
    if #clean ~= 6 then
        return Color3.fromRGB(24, 189, 103)
    end
    local r = tonumber(string.sub(clean, 1, 2), 16)
    local g = tonumber(string.sub(clean, 3, 4), 16)
    local b = tonumber(string.sub(clean, 5, 6), 16)
    if not r or not g or not b then
        return Color3.fromRGB(24, 189, 103)
    end
    return Color3.fromRGB(r, g, b)
end

local function brightenColor(c, delta)
    return Color3.new(
        clamp(c.R + (delta or 0.14), 0, 1),
        clamp(c.G + (delta or 0.14), 0, 1),
        clamp(c.B + (delta or 0.14), 0, 1)
    )
end

local function darkenColor(c, delta)
    return Color3.new(
        clamp(c.R - (delta or 0.18), 0, 1),
        clamp(c.G - (delta or 0.18), 0, 1),
        clamp(c.B - (delta or 0.18), 0, 1)
    )
end

---------------------------------------------------------------------
-- 2. JSON Encode / Decode (HttpService + Pure Lua Fallback)
---------------------------------------------------------------------

local function jsonEscape(str)
    local replacements = {
        ["\\"] = "\\\\",
        ['"'] = '\\"',
        ["\n"] = "\\n",
        ["\r"] = "\\r",
        ["\t"] = "\\t",
    }
    return '"' .. string.gsub(str, '[\\"\n\r\t]', replacements) .. '"'
end

local function encodeJsonValue(val)
    local t = type(val)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return "0"
        end
        return tostring(val)
    elseif t == "string" then
        return jsonEscape(val)
    elseif t == "table" then
        local isArray = true
        local maxIdx = 0
        local count = 0
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
                isArray = false
                break
            end
            if k > maxIdx then
                maxIdx = k
            end
        end
        if isArray and count == maxIdx then
            local items = {}
            for i = 1, maxIdx do
                items[i] = encodeJsonValue(val[i])
            end
            return "[" .. table.concat(items, ",") .. "]"
        else
            local items = {}
            for k, v in pairs(val) do
                table.insert(items, jsonEscape(tostring(k)) .. ":" .. encodeJsonValue(v))
            end
            return "{" .. table.concat(items, ",") .. "}"
        end
    end
    return "null"
end

local function jsonEncode(tbl)
    if HttpService and HttpService.JSONEncode then
        local ok, res = pcall(function()
            return HttpService:JSONEncode(tbl)
        end)
        if ok and type(res) == "string" then
            return res
        end
    end
    return encodeJsonValue(tbl)
end

local function decodeJsonPure(str)
    local pos = 1
    local len = #str

    local function skipWs()
        while pos <= len do
            local c = string.sub(str, pos, pos)
            if c == " " or c == "\t" or c == "\n" or c == "\r" then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        pos = pos + 1
        local buf = {}
        while pos <= len do
            local c = string.sub(str, pos, pos)
            if c == '"' then
                pos = pos + 1
                return table.concat(buf)
            elseif c == "\\" then
                pos = pos + 1
                local esc = string.sub(str, pos, pos)
                if esc == "n" then
                    table.insert(buf, "\n")
                elseif esc == "r" then
                    table.insert(buf, "\r")
                elseif esc == "t" then
                    table.insert(buf, "\t")
                else
                    table.insert(buf, esc)
                end
                pos = pos + 1
            else
                table.insert(buf, c)
                pos = pos + 1
            end
        end
        error("Unterminated JSON string")
    end

    local function parseNumber()
        local startPos = pos
        while pos <= len do
            local c = string.sub(str, pos, pos)
            if string.match(c, "[0-9eE%+%-%.]") then
                pos = pos + 1
            else
                break
            end
        end
        local num = tonumber(string.sub(str, startPos, pos - 1))
        if num == nil then
            error("Invalid JSON number")
        end
        return num
    end

    local function parseArray()
        pos = pos + 1
        local arr = {}
        skipWs()
        if string.sub(str, pos, pos) == "]" then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            table.insert(arr, parseValue())
            skipWs()
            local c = string.sub(str, pos, pos)
            if c == "]" then
                pos = pos + 1
                return arr
            elseif c == "," then
                pos = pos + 1
            else
                error("Expected ',' or ']' in array")
            end
        end
        error("Unterminated JSON array")
    end

    local function parseObject()
        pos = pos + 1
        local obj = {}
        skipWs()
        if string.sub(str, pos, pos) == "}" then
            pos = pos + 1
            return obj
        end
        while pos <= len do
            skipWs()
            if string.sub(str, pos, pos) ~= '"' then
                error("Expected string key in JSON object")
            end
            local key = parseString()
            skipWs()
            if string.sub(str, pos, pos) ~= ":" then
                error("Expected ':' after key")
            end
            pos = pos + 1
            obj[key] = parseValue()
            skipWs()
            local c = string.sub(str, pos, pos)
            if c == "}" then
                pos = pos + 1
                return obj
            elseif c == "," then
                pos = pos + 1
            else
                error("Expected ',' or '}' in object")
            end
        end
        error("Unterminated JSON object")
    end

    parseValue = function()
        skipWs()
        local c = string.sub(str, pos, pos)
        if c == '"' then
            return parseString()
        elseif c == "{" then
            return parseObject()
        elseif c == "[" then
            return parseArray()
        elseif string.sub(str, pos, pos + 3) == "true" then
            pos = pos + 4
            return true
        elseif string.sub(str, pos, pos + 4) == "false" then
            pos = pos + 5
            return false
        elseif string.sub(str, pos, pos + 3) == "null" then
            pos = pos + 4
            return nil
        else
            return parseNumber()
        end
    end

    return parseValue()
end

local function jsonDecode(str)
    if type(str) ~= "string" or str == "" then
        return nil, "Empty JSON string"
    end
    if HttpService and HttpService.JSONDecode then
        local ok, res = pcall(function()
            return HttpService:JSONDecode(str)
        end)
        if ok then
            return res, nil
        end
    end
    local ok, res = pcall(decodeJsonPure, str)
    if ok then
        return res, nil
    end
    return nil, tostring(res)
end

---------------------------------------------------------------------
-- 3. Theme Palettes (8 Liquid Glass Themes + Light/Dark Compatibility)
---------------------------------------------------------------------

local THEME_ALIASES = {
    ["Light"] = "Light Glass",
    ["Dark"] = "Dark Glass",
    ["Blue"] = "Blue Glass",
    ["Purple"] = "Purple Glass",
    ["Cyan"] = "Cyan Glass",
    ["Pink"] = "Pink Glass",
    ["Green"] = "Green Glass",
    ["Red"] = "Red Glass",
}

local VALID_THEMES = {
    ["Blue Glass"] = true,
    ["Purple Glass"] = true,
    ["Cyan Glass"] = true,
    ["Pink Glass"] = true,
    ["Green Glass"] = true,
    ["Red Glass"] = true,
    ["Dark Glass"] = true,
    ["Light Glass"] = true,
}

local function normalizeThemeName(name)
    if type(name) ~= "string" then
        return "Light Glass"
    end
    if VALID_THEMES[name] then
        return name
    end
    if THEME_ALIASES[name] then
        return THEME_ALIASES[name]
    end
    return "Light Glass"
end

local function buildPalette(themeName, leafColor)
    local canonical = normalizeThemeName(themeName)
    local customLeaf = leafColor or Color3.fromRGB(24, 189, 103)

    if canonical == "Dark Glass" then
        local accent = customLeaf
        local accentBright = brightenColor(accent, 0.16)
        return {
            Name = canonical,
            IsDark = true,
            WindowBg = Color3.fromRGB(16, 23, 28),
            WindowTransparency = 0.26,
            SidebarBg = Color3.fromRGB(20, 29, 35),
            SidebarTransparency = 0.34,
            PanelBg = Color3.fromRGB(26, 37, 45),
            PanelTransparency = 0.38,
            ControlBg = Color3.fromRGB(35, 49, 59),
            ControlTransparency = 0.40,
            ControlHoverBg = Color3.fromRGB(46, 65, 78),
            ControlHoverTransparency = 0.22,
            GlassStroke = Color3.fromRGB(220, 242, 255),
            GlassStrokeTransparency = 0.36,
            AccentStroke = accentBright,
            AccentStrokeTransparency = 0.22,
            ShadowColor = Color3.fromRGB(0, 0, 0),
            ShadowTransparency = 0.48,
            SpecularStart = Color3.fromRGB(240, 252, 255),
            SpecularEnd = accent,
            CausticColor = accentBright,
            LeafGreen = accent,
            LeafGreenBright = accentBright,
            LeafDeep = darkenColor(accent, 0.22),
            LeafSoft = accent,
            LeafSoftTransparency = 0.70,
            TextPrimary = Color3.fromRGB(242, 250, 255),
            TextSecondary = Color3.fromRGB(185, 212, 228),
            TextMuted = Color3.fromRGB(128, 160, 180),
            TextOnLeaf = Color3.fromRGB(245, 255, 250),
            SwitchTrackOff = Color3.fromRGB(46, 62, 74),
            SwitchTrackOffTransparency = 0.30,
            Droplet = Color3.fromRGB(252, 255, 255),
            Separator = Color3.fromRGB(130, 175, 200),
            SeparatorTransparency = 0.56,
            OverlayBg = Color3.fromRGB(22, 32, 40),
            OverlayTransparency = 0.16,
        }
    end

    local presetMap = {
        ["Blue Glass"] = {
            accent = Color3.fromRGB(41, 134, 255),
            winBg = Color3.fromRGB(234, 245, 255),
            sideBg = Color3.fromRGB(223, 240, 255),
            panelBg = Color3.fromRGB(245, 251, 255),
            ctrlBg = Color3.fromRGB(240, 249, 255),
            hoverBg = Color3.fromRGB(210, 233, 255),
            shadow = Color3.fromRGB(12, 42, 88),
            specEnd = Color3.fromRGB(175, 218, 255),
            textP = Color3.fromRGB(10, 26, 52),
            textS = Color3.fromRGB(36, 68, 112),
            textM = Color3.fromRGB(78, 112, 156),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Purple Glass"] = {
            accent = Color3.fromRGB(147, 78, 255),
            winBg = Color3.fromRGB(245, 238, 255),
            sideBg = Color3.fromRGB(237, 226, 255),
            panelBg = Color3.fromRGB(250, 246, 255),
            ctrlBg = Color3.fromRGB(247, 241, 255),
            hoverBg = Color3.fromRGB(226, 210, 255),
            shadow = Color3.fromRGB(48, 16, 92),
            specEnd = Color3.fromRGB(214, 188, 255),
            textP = Color3.fromRGB(28, 12, 54),
            textS = Color3.fromRGB(72, 42, 118),
            textM = Color3.fromRGB(112, 82, 154),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Cyan Glass"] = {
            accent = Color3.fromRGB(8, 178, 212),
            winBg = Color3.fromRGB(232, 251, 255),
            sideBg = Color3.fromRGB(220, 247, 253),
            panelBg = Color3.fromRGB(244, 253, 255),
            ctrlBg = Color3.fromRGB(238, 251, 255),
            hoverBg = Color3.fromRGB(204, 242, 252),
            shadow = Color3.fromRGB(8, 56, 72),
            specEnd = Color3.fromRGB(168, 238, 252),
            textP = Color3.fromRGB(8, 36, 46),
            textS = Color3.fromRGB(24, 84, 102),
            textM = Color3.fromRGB(66, 124, 142),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Pink Glass"] = {
            accent = Color3.fromRGB(236, 72, 153),
            winBg = Color3.fromRGB(255, 238, 247),
            sideBg = Color3.fromRGB(255, 226, 241),
            panelBg = Color3.fromRGB(255, 246, 251),
            ctrlBg = Color3.fromRGB(255, 241, 249),
            hoverBg = Color3.fromRGB(255, 212, 234),
            shadow = Color3.fromRGB(88, 16, 52),
            specEnd = Color3.fromRGB(255, 190, 222),
            textP = Color3.fromRGB(54, 10, 32),
            textS = Color3.fromRGB(118, 36, 76),
            textM = Color3.fromRGB(156, 78, 116),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Green Glass"] = {
            accent = Color3.fromRGB(22, 184, 102),
            winBg = Color3.fromRGB(236, 253, 244),
            sideBg = Color3.fromRGB(225, 250, 237),
            panelBg = Color3.fromRGB(246, 255, 250),
            ctrlBg = Color3.fromRGB(240, 253, 246),
            hoverBg = Color3.fromRGB(208, 246, 226),
            shadow = Color3.fromRGB(10, 58, 32),
            specEnd = Color3.fromRGB(176, 242, 208),
            textP = Color3.fromRGB(10, 38, 22),
            textS = Color3.fromRGB(34, 86, 56),
            textM = Color3.fromRGB(74, 126, 96),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Red Glass"] = {
            accent = Color3.fromRGB(232, 62, 62),
            winBg = Color3.fromRGB(255, 239, 239),
            sideBg = Color3.fromRGB(255, 228, 228),
            panelBg = Color3.fromRGB(255, 247, 247),
            ctrlBg = Color3.fromRGB(255, 242, 242),
            hoverBg = Color3.fromRGB(255, 214, 214),
            shadow = Color3.fromRGB(88, 16, 16),
            specEnd = Color3.fromRGB(255, 190, 190),
            textP = Color3.fromRGB(54, 12, 12),
            textS = Color3.fromRGB(118, 38, 38),
            textM = Color3.fromRGB(156, 80, 80),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
        ["Light Glass"] = {
            accent = customLeaf,
            winBg = Color3.fromRGB(248, 254, 251),
            sideBg = Color3.fromRGB(240, 250, 246),
            panelBg = Color3.fromRGB(255, 255, 255),
            ctrlBg = Color3.fromRGB(252, 255, 254),
            hoverBg = Color3.fromRGB(232, 248, 240),
            shadow = Color3.fromRGB(12, 38, 26),
            specEnd = brightenColor(customLeaf, 0.36),
            textP = Color3.fromRGB(12, 26, 20),
            textS = Color3.fromRGB(46, 74, 60),
            textM = Color3.fromRGB(86, 114, 100),
            textLeaf = Color3.fromRGB(255, 255, 255),
        },
    }

    local cfg = presetMap[canonical] or presetMap["Light Glass"]
    local accentBright = brightenColor(cfg.accent, 0.16)

    return {
        Name = canonical,
        IsDark = false,
        WindowBg = cfg.winBg,
        WindowTransparency = 0.24,
        SidebarBg = cfg.sideBg,
        SidebarTransparency = 0.32,
        PanelBg = cfg.panelBg,
        PanelTransparency = 0.34,
        ControlBg = cfg.ctrlBg,
        ControlTransparency = 0.36,
        ControlHoverBg = cfg.hoverBg,
        ControlHoverTransparency = 0.18,
        GlassStroke = Color3.fromRGB(255, 255, 255),
        GlassStrokeTransparency = 0.14,
        AccentStroke = accentBright,
        AccentStrokeTransparency = 0.20,
        ShadowColor = cfg.shadow,
        ShadowTransparency = 0.74,
        SpecularStart = Color3.fromRGB(255, 255, 255),
        SpecularEnd = cfg.specEnd,
        CausticColor = accentBright,
        LeafGreen = cfg.accent,
        LeafGreenBright = accentBright,
        LeafDeep = darkenColor(cfg.accent, 0.22),
        LeafSoft = cfg.accent,
        LeafSoftTransparency = 0.74,
        TextPrimary = cfg.textP,
        TextSecondary = cfg.textS,
        TextMuted = cfg.textM,
        TextOnLeaf = cfg.textLeaf,
        SwitchTrackOff = Color3.fromRGB(172, 194, 186),
        SwitchTrackOffTransparency = 0.30,
        Droplet = Color3.fromRGB(255, 255, 255),
        Separator = cfg.accent,
        SeparatorTransparency = 0.58,
        OverlayBg = cfg.panelBg,
        OverlayTransparency = 0.14,
    }
end

local function getPalette()
    return buildPalette(MiKiLib._theme, MiKiLib._leafColor)
end

---------------------------------------------------------------------
-- 4. UI Builders, iOS 27 Liquid Glass Surface & Elastic Drag Effect
---------------------------------------------------------------------

local function create(className, props, children)
    local inst = Instance.new(className)
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then
                inst[k] = v
            end
        end
    end
    if children then
        for _, child in ipairs(children) do
            child.Parent = inst
        end
    end
    if props and props.Parent then
        inst.Parent = props.Parent
    end
    return inst
end

local function tween(obj, duration, props, easingStyle, easingDir)
    if not obj then
        return nil
    end
    if TweenService and TweenInfo then
        local info = TweenInfo.new(
            duration or 0.24,
            easingStyle or Enum.EasingStyle.Quint,
            easingDir or Enum.EasingDirection.Out
        )
        local t = TweenService:Create(obj, info, props)
        t:Play()
        return t
    end
    for k, v in pairs(props) do
        obj[k] = v
    end
    return nil
end

local function bindTheme(instance, mapping, customApplier)
    local entry = {
        Instance = instance,
        Mapping = mapping,
        Applier = customApplier,
    }
    table.insert(MiKiLib._themeBindings, entry)

    local palette = getPalette()
    if mapping then
        for prop, key in pairs(mapping) do
            if type(key) == "function" then
                instance[prop] = key(palette)
            elseif palette[key] ~= nil then
                instance[prop] = palette[key]
            end
        end
    end
    if customApplier then
        customApplier(instance, palette, false)
    end
    return entry
end

local function applyCorner(inst, radius)
    return create("UICorner", {
        CornerRadius = typeof(radius) == "UDim" and radius or UDim.new(0, radius or 14),
        Parent = inst,
    })
end

local function applyPadding(inst, top, right, bottom, left)
    return create("UIPadding", {
        PaddingTop = UDim.new(0, top or 8),
        PaddingRight = UDim.new(0, right or top or 8),
        PaddingBottom = UDim.new(0, bottom or top or 8),
        PaddingLeft = UDim.new(0, left or right or top or 8),
        Parent = inst,
    })
end

local function attachLiquidGlassSheet(frame, radius, baseZ)
    local sheet = create("Frame", {
        Name = "iOS27_LiquidGlassSheet",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = (baseZ or 2) + 1,
        Parent = frame,
    })
    applyCorner(sheet, radius or 18)

    local grad = create("UIGradient", {
        Rotation = 132,
        Offset = Vector2.new(-0.18, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.16),
            NumberSequenceKeypoint.new(0.28, 0.78),
            NumberSequenceKeypoint.new(0.55, 0.48),
            NumberSequenceKeypoint.new(0.82, 0.82),
            NumberSequenceKeypoint.new(1.00, 0.24),
        }),
        Parent = sheet,
    })
    bindTheme(grad, nil, function(g, palette)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.00, palette.SpecularStart),
            ColorSequenceKeypoint.new(0.55, palette.CausticColor),
            ColorSequenceKeypoint.new(1.00, palette.SpecularEnd),
        })
    end)

    local topRim = create("Frame", {
        Name = "TopRimHighlight",
        Position = UDim2.new(0.05, 0, 0, 1),
        Size = UDim2.new(0.90, 0, 0, 2),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.18,
        BorderSizePixel = 0,
        ZIndex = (baseZ or 2) + 2,
        Parent = sheet,
    })
    applyCorner(topRim, UDim.new(1, 0))

    return sheet, grad, topRim
end

local function applyGlassSurface(frame, opts)
    opts = opts or {}
    local r = opts.Radius or 14
    frame.BorderSizePixel = 0
    applyCorner(frame, r)

    bindTheme(frame, {
        BackgroundColor3 = opts.BgKey or "PanelBg",
        BackgroundTransparency = opts.TransKey or "PanelTransparency",
    })

    local stroke = nil
    if opts.UseStroke ~= false then
        stroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = opts.StrokeThickness or 1.1,
            Parent = frame,
        })
        bindTheme(stroke, {
            Color = opts.StrokeKey or "GlassStroke",
            Transparency = opts.StrokeTransKey or "GlassStrokeTransparency",
        })

        create("UIGradient", {
            Rotation = 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.10),
                NumberSequenceKeypoint.new(0.5, 0.52),
                NumberSequenceKeypoint.new(1, 0.16),
            }),
            Parent = stroke,
        })
    end

    if opts.Specular ~= false then
        local grad = create("UIGradient", {
            Rotation = opts.SpecularRotation or 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.06),
                NumberSequenceKeypoint.new(0.5, 0.24),
                NumberSequenceKeypoint.new(1, 0.36),
            }),
            Parent = frame,
        })
        bindTheme(grad, nil, function(g, palette)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, palette.SpecularStart),
                ColorSequenceKeypoint.new(1, palette.SpecularEnd),
            })
        end)
    end

    if opts.LiquidSheet then
        attachLiquidGlassSheet(frame, r, frame.ZIndex or 2)
    end

    return stroke
end

local function createLiquidLens(parent, radius, baseZ)
    local lens = create("Frame", {
        Name = "LiquidGlassLens",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.58,
        BorderSizePixel = 0,
        ZIndex = baseZ or 9,
        Parent = parent,
    })
    applyCorner(lens, radius or UDim.new(1, 0))

    local grad = create("UIGradient", {
        Rotation = 125,
        Offset = Vector2.new(-0.2, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.20),
            NumberSequenceKeypoint.new(0.50, 0.42),
            NumberSequenceKeypoint.new(1.00, 0.26),
        }),
        Parent = lens,
    })
    bindTheme(grad, nil, function(g, palette)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.00, palette.SpecularStart),
            ColorSequenceKeypoint.new(0.55, palette.LeafGreenBright),
            ColorSequenceKeypoint.new(1.00, palette.SpecularEnd),
        })
    end)

    local meniscus = create("Frame", {
        Position = UDim2.new(0.14, 0, 0.10, 0),
        Size = UDim2.new(0.72, 0, 0.24, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.18,
        BorderSizePixel = 0,
        ZIndex = (baseZ or 9) + 1,
        Parent = lens,
    })
    applyCorner(meniscus, UDim.new(1, 0))

    return lens, grad, meniscus
end

local function applyDropShadow(parent, radius, spread)
    local r = radius or 18
    local sp = spread or 6
    local baseZ = math.max(0, (parent.ZIndex or 1) - 1)

    local nearShadow = create("Frame", {
        Name = "GlassShadowNear",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 3),
        Size = UDim2.new(1, sp, 1, sp),
        BorderSizePixel = 0,
        ZIndex = baseZ,
        Parent = parent,
    })
    applyCorner(nearShadow, r + math.floor(sp * 0.5))
    bindTheme(nearShadow, {
        BackgroundColor3 = "ShadowColor",
        BackgroundTransparency = function(p)
            return clamp((p.ShadowTransparency or 0.74) + 0.04, 0.15, 0.96)
        end,
    })

    return nearShadow
end

-- Hiệu ứng kính lỏng đàn hồi khi kéo cửa sổ (phóng to nhẹ, tràn viền nhẹ rồi hồi phục mượt)
local function attachDragGlassMagnifier(targetFrame, baseRadius, onDragStateChanged)
    local r = baseRadius or 18
    local baseZ = math.max(1, (targetFrame.ZIndex or 2) - 1)

    local auraFrame = create("Frame", {
        Name = "LiquidGlassDragAura",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = baseZ,
        Parent = targetFrame,
    })
    local auraCorner = applyCorner(auraFrame, r)

    local auraFill = create("Frame", {
        Name = "AuraLensFill",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = baseZ,
        Parent = auraFrame,
    })
    local auraFillCorner = applyCorner(auraFill, r)
    bindTheme(auraFill, {
        BackgroundColor3 = "CausticColor",
    })

    local auraGrad = create("UIGradient", {
        Rotation = 135,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.0, 0.15),
            NumberSequenceKeypoint.new(0.5, 0.65),
            NumberSequenceKeypoint.new(1.0, 0.20),
        }),
        Parent = auraFill,
    })
    bindTheme(auraGrad, nil, function(g, palette)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.0, palette.SpecularStart),
            ColorSequenceKeypoint.new(0.55, palette.LeafGreenBright),
            ColorSequenceKeypoint.new(1.0, palette.SpecularEnd),
        })
    end)

    local auraStroke = create("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Thickness = 2.0,
        Transparency = 1,
        Parent = auraFrame,
    })
    bindTheme(auraStroke, {
        Color = "AccentStroke",
    })

    local auraShadow = create("Frame", {
        Name = "AuraDepthShadow",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 6),
        Size = UDim2.new(1, 6, 1, 6),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = math.max(0, baseZ - 1),
        Parent = auraFrame,
    })
    local auraShadowCorner = applyCorner(auraShadow, r + 4)
    bindTheme(auraShadow, {
        BackgroundColor3 = "ShadowColor",
    })

    local function setDraggingVisual(active)
        if onDragStateChanged then
            onDragStateChanged(active)
        end
        if active then
            auraCorner.CornerRadius = UDim.new(0, r + 5)
            auraFillCorner.CornerRadius = UDim.new(0, r + 5)
            auraShadowCorner.CornerRadius = UDim.new(0, r + 8)
            tween(auraFrame, 0.18, { Size = UDim2.new(1, 14, 1, 14) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
            tween(auraFill, 0.18, { BackgroundTransparency = 0.74 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(auraStroke, 0.18, { Transparency = 0.16, Thickness = 2.2 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(auraShadow, 0.18, { Size = UDim2.new(1, 18, 1, 18), BackgroundTransparency = 0.62 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
        else
            tween(auraFrame, 0.34, { Size = UDim2.new(1, 0, 1, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(auraFill, 0.34, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(auraStroke, 0.34, { Transparency = 1, Thickness = 1.6 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(auraShadow, 0.34, { Size = UDim2.new(1, 6, 1, 6), BackgroundTransparency = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            spawnTask(function()
                waitTask(0.35)
                if auraCorner and auraCorner.Parent then
                    auraCorner.CornerRadius = UDim.new(0, r)
                    auraFillCorner.CornerRadius = UDim.new(0, r)
                    auraShadowCorner.CornerRadius = UDim.new(0, r + 4)
                end
            end)
        end
    end

    return setDraggingVisual
end

local function attachInteractiveGlass(btn, normalBgKey, normalTransKey, hoverBgKey, hoverTransKey, onActivate)
    local isHovered = false
    local isPressed = false

    local function syncVisual(duration)
        local p = getPalette()
        local bgColor = isHovered and p[hoverBgKey] or p[normalBgKey]
        local bgTrans = isHovered and p[hoverTransKey] or p[normalTransKey]
        if isPressed then
            bgTrans = clamp((bgTrans or 0.35) - 0.12, 0.08, 0.95)
        end
        tween(btn, duration or 0.18, {
            BackgroundColor3 = bgColor,
            BackgroundTransparency = bgTrans,
        })
    end

    btn.MouseEnter:Connect(function()
        isHovered = true
        syncVisual(0.18)
    end)

    btn.MouseLeave:Connect(function()
        isHovered = false
        isPressed = false
        syncVisual(0.22)
    end)

    btn.MouseButton1Down:Connect(function()
        isPressed = true
        pulseMotion(0.22)
        syncVisual(0.09)
    end)

    btn.MouseButton1Up:Connect(function()
        isPressed = false
        syncVisual(0.18)
    end)

    if onActivate then
        btn.MouseButton1Click:Connect(onActivate)
    end

    return syncVisual
end

local function makeDraggable(dragHandle, targetFrame, onMoved, onDragVisual)
    if not UserInputService then
        return
    end
    local dragging = false
    local dragStart
    local startPos

    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = targetFrame.Position
            if onDragVisual then
                onDragVisual(true)
            end
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if onDragVisual then
                        onDragVisual(false)
                    end
                    if onMoved then
                        onMoved(targetFrame.Position)
                    end
                end
            end)
        end
    end)

    local conn = UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
            pulseMotion(0.14)
        end
    end)
    table.insert(MiKiLib._connections, conn)
end

-- Chọn parent GUI an toàn cho cả Roblox Studio và Executor (Delta / gethui / CoreGui / PlayerGui)
local function getGuiParent()
    if type(gethui) == "function" then
        local ok, hui = pcall(gethui)
        if ok and hui then
            return hui
        end
    end
    local coreGui = getService("CoreGui")
    if coreGui then
        local ok = pcall(function()
            local testFolder = Instance.new("Folder")
            testFolder.Parent = coreGui
            testFolder:Destroy()
        end)
        if ok then
            return coreGui
        end
    end
    if Players and Players.LocalPlayer then
        local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if playerGui then
            return playerGui
        end
        local ok, waited = pcall(function()
            return Players.LocalPlayer:WaitForChild("PlayerGui", 5)
        end)
        if ok and waited then
            return waited
        end
    end
    return coreGui
end

local function ensureRootGui(customParent)
    if MiKiLib._rootGui and MiKiLib._rootGui.Parent then
        return MiKiLib._rootGui
    end
    local parent = customParent or getGuiParent()
    local gui = create("ScreenGui", {
        Name = "MiKiLib_LiquidGlass",
        ResetOnSpawn = false,
        DisplayOrder = 999999,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        Parent = parent,
    })
    MiKiLib._rootGui = gui
    return gui
end

---------------------------------------------------------------------
-- 5. Theme, Leaf Color & Standalone SaveSettings ("liquid glass.json")
---------------------------------------------------------------------

local function refreshAllBoundStyles(animate)
    local palette = getPalette()
    local alive = {}

    for _, entry in ipairs(MiKiLib._themeBindings) do
        local inst = entry.Instance
        if inst and inst.Parent then
            table.insert(alive, entry)
            if entry.Mapping then
                local props = {}
                for prop, key in pairs(entry.Mapping) do
                    local val = type(key) == "function" and key(palette) or palette[key]
                    if val ~= nil then
                        props[prop] = val
                    end
                end
                if animate then
                    tween(inst, 0.25, props, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
                else
                    for k, v in pairs(props) do
                        inst[k] = v
                    end
                end
            end
            if entry.Applier then
                entry.Applier(inst, palette, animate)
            end
        end
    end
    MiKiLib._themeBindings = alive

    for _, win in ipairs(MiKiLib._windows) do
        if win._onStyleChanged then
            win._onStyleChanged(MiKiLib._theme, MiKiLib._leafColor, palette)
        end
    end
end

function MiKiLib:GetTheme()
    return self._theme
end

function MiKiLib:GetThemes()
    return {
        "Blue Glass",
        "Purple Glass",
        "Cyan Glass",
        "Pink Glass",
        "Green Glass",
        "Red Glass",
        "Dark Glass",
        "Light Glass",
    }
end

function MiKiLib:SetTheme(themeName)
    local canonical = normalizeThemeName(themeName)
    self._theme = canonical
    refreshAllBoundStyles(true)
    return true
end

function MiKiLib:GetLeafColor()
    return self._leafColor
end

function MiKiLib:SetLeafColor(colorOrHex)
    local c = typeof and typeof(colorOrHex) == "Color3" and colorOrHex or hexToColor3(colorOrHex)
    self._leafColor = c
    refreshAllBoundStyles(true)
    for _, fn in ipairs(self._leafBindings) do
        pcall(fn, c, colorToHex(c))
    end
    return c
end

function MiKiLib:OnLeafColorChanged(fn)
    if type(fn) == "function" then
        table.insert(self._leafBindings, fn)
    end
end

function MiKiLib:SetSimGameMotion(enabled)
    self._simGameMotion = enabled == true
    if self._simGameMotion then
        pulseMotion(0.6)
    end
end

function MiKiLib:GetSimGameMotion()
    return self._simGameMotion
end

-- Khởi tạo an toàn thư viện SaveSettings từ save.lua (không bao giờ gây lỗi nil nếu HttpGet thất bại)
local function getSaveSettingsInstance(fileName)
    local targetFile = tostring(fileName or "liquid glass.json")
    if MiKiLib._liquidGlassFile and MiKiLib._liquidGlassFile._fileName == targetFile then
        return MiKiLib._liquidGlassFile
    end

    if not MiKiLib._externalSaveLib then
        local src = safeHttpGet("https://raw.githubusercontent.com/lacongai/Ui/refs/heads/main/save.lua")
        if type(src) == "string" and src ~= "" then
            local fn = safeLoadstring(src)
            if type(fn) == "function" then
                local ok, lib = pcall(fn)
                if ok and type(lib) == "table" and type(lib.new) == "function" then
                    MiKiLib._externalSaveLib = lib
                end
            end
        end
    end

    if MiKiLib._externalSaveLib and type(MiKiLib._externalSaveLib.new) == "function" then
        local ok, inst = pcall(function()
            return MiKiLib._externalSaveLib.new(targetFile)
        end)
        if ok and type(inst) == "table" then
            inst._fileName = targetFile
            MiKiLib._liquidGlassFile = inst
            return inst
        end
    end

    return nil
end

function MiKiLib:ConfigurePersistence(opts)
    if type(opts) ~= "table" then
        return
    end
    if opts.OnSave ~= nil then self._persistence.OnSave = opts.OnSave end
    if opts.OnLoad ~= nil then self._persistence.OnLoad = opts.OnLoad end
    if opts.OnDelete ~= nil then self._persistence.OnDelete = opts.OnDelete end
    if type(opts.AttributePrefix) == "string" and opts.AttributePrefix ~= "" then
        self._persistence.AttributePrefix = opts.AttributePrefix
    end
    if opts.AutoSave ~= nil then
        self._persistence.AutoSave = opts.AutoSave == true
    end
    if type(opts.AutoSaveSlot) == "string" and opts.AutoSaveSlot ~= "" then
        self._persistence.AutoSaveSlot = opts.AutoSaveSlot
    end
end

local function triggerAutoSave()
    if MiKiLib._persistence.AutoSave then
        local slot = MiKiLib._persistence.AutoSaveSlot or "liquid glass.json"
        MiKiLib:SaveSettings(slot)
    end
end

function MiKiLib:SetCustomPreference(key, value)
    self._customPrefs[key] = value
end

function MiKiLib:GetCustomPreference(key)
    return self._customPrefs[key]
end

function MiKiLib:GetFlagsTable()
    local out = {}
    for flag, item in pairs(self._flags) do
        if item and item.Serialize then
            out[flag] = item:Serialize()
        end
    end
    return out
end

function MiKiLib:ExportSettings()
    local payload = {
        Version = self.Version,
        Theme = self._theme,
        LeafHex = colorToHex(self._leafColor),
        ActiveTab = self._activeTabName,
        Preferences = self._customPrefs,
        Flags = self:GetFlagsTable(),
    }
    return jsonEncode(payload)
end

function MiKiLib:ImportSettings(jsonStr, silent)
    if type(jsonStr) == "table" then
        jsonStr = jsonEncode(jsonStr)
    end
    local data, err = jsonDecode(jsonStr)
    if type(data) ~= "table" then
        return false, err or "Invalid settings JSON"
    end

    if data.LeafHex then
        self:SetLeafColor(data.LeafHex)
    end
    if data.Theme then
        self:SetTheme(data.Theme)
    end

    if type(data.Preferences) == "table" then
        for k, v in pairs(data.Preferences) do
            self._customPrefs[k] = v
        end
        for _, win in ipairs(self._windows) do
            if data.Preferences.WindowPos and win.MainFrame then
                local p = data.Preferences.WindowPos
                if type(p) == "table" and p.XScale and p.XOffset and p.YScale and p.YOffset then
                    win.MainFrame.Position = UDim2.new(p.XScale, p.XOffset, p.YScale, p.YOffset)
                end
            end
            if type(data.Preferences.WindowSize) == "table" and win.SetDimensions then
                local ws = data.Preferences.WindowSize
                if ws.Width and ws.Length then
                    win:SetDimensions(ws.Width, ws.Length)
                end
            end
        end
    end

    if type(data.Flags) == "table" then
        for flag, rawValue in pairs(data.Flags) do
            local item = self._flags[flag]
            if item and item.Deserialize then
                item:Deserialize(rawValue, silent)
            end
        end
    end

    if type(data.ActiveTab) == "string" and data.ActiveTab ~= "" then
        self._activeTabName = data.ActiveTab
        for _, win in ipairs(self._windows) do
            if win.SelectTab then
                win:SelectTab(data.ActiveTab, true)
            end
        end
    end

    return true, nil
end

function MiKiLib:SaveSettings(slotName)
    local slot = tostring(slotName or "liquid glass.json")
    local jsonStr = self:ExportSettings()
    self._savedSlots[slot] = jsonStr

    local extSave = getSaveSettingsInstance(slot)
    if extSave then
        for _, methodName in ipairs({ "Save", "SaveData", "Set", "Write" }) do
            if type(extSave[methodName]) == "function" then
                pcall(function()
                    if methodName == "Set" then
                        extSave[methodName](extSave, "liquid_glass_config", jsonStr)
                    else
                        extSave[methodName](extSave, jsonStr)
                    end
                end)
                break
            end
        end
    end

    if type(self._persistence.OnSave) == "function" then
        local ok, err = pcall(self._persistence.OnSave, slot, jsonStr)
        if not ok then
            return false, tostring(err)
        end
    elseif Players and Players.LocalPlayer and Players.LocalPlayer.SetAttribute then
        pcall(function()
            Players.LocalPlayer:SetAttribute(self._persistence.AttributePrefix .. slot, jsonStr)
        end)
    end

    return true, jsonStr
end

function MiKiLib:LoadSettings(slotName, silent)
    local slot = tostring(slotName or "liquid glass.json")
    local jsonStr = nil

    local extSave = getSaveSettingsInstance(slot)
    if extSave then
        for _, methodName in ipairs({ "Load", "LoadData", "Get", "Read" }) do
            if type(extSave[methodName]) == "function" then
                local ok, loaded = pcall(function()
                    if methodName == "Get" then
                        return extSave[methodName](extSave, "liquid_glass_config")
                    end
                    return extSave[methodName](extSave)
                end)
                if ok and type(loaded) == "string" and loaded ~= "" then
                    jsonStr = loaded
                    break
                elseif ok and type(loaded) == "table" then
                    if type(loaded.payload) == "string" and loaded.payload ~= "" then
                        jsonStr = loaded.payload
                        break
                    elseif loaded.Flags or loaded.Theme then
                        jsonStr = jsonEncode(loaded)
                        break
                    end
                end
            end
        end
    end

    if not jsonStr and type(self._persistence.OnLoad) == "function" then
        local ok, loaded = pcall(self._persistence.OnLoad, slot)
        if ok and type(loaded) == "string" and loaded ~= "" then
            jsonStr = loaded
        elseif ok and type(loaded) == "table" then
            jsonStr = jsonEncode(loaded)
        end
    end

    if not jsonStr and Players and Players.LocalPlayer and Players.LocalPlayer.GetAttribute then
        local ok, attr = pcall(function()
            return Players.LocalPlayer:GetAttribute(self._persistence.AttributePrefix .. slot)
        end)
        if ok and type(attr) == "string" and attr ~= "" then
            jsonStr = attr
        end
    end

    if not jsonStr then
        jsonStr = self._savedSlots[slot]
    end

    if not jsonStr then
        return false, "No saved data in '" .. slot .. "'"
    end

    return self:ImportSettings(jsonStr, silent)
end

function MiKiLib:DeleteSlot(slotName)
    local slot = tostring(slotName or "liquid glass.json")
    self._savedSlots[slot] = nil

    local extSave = getSaveSettingsInstance(slot)
    if extSave then
        for _, methodName in ipairs({ "Delete", "Clear", "Reset" }) do
            if type(extSave[methodName]) == "function" then
                pcall(function()
                    extSave[methodName](extSave)
                end)
                break
            end
        end
    end

    if type(self._persistence.OnDelete) == "function" then
        pcall(self._persistence.OnDelete, slot)
    elseif Players and Players.LocalPlayer and Players.LocalPlayer.SetAttribute then
        pcall(function()
            Players.LocalPlayer:SetAttribute(self._persistence.AttributePrefix .. slot, nil)
        end)
    end
    return true
end

MiKiLib.SaveSettingsModule = {
    FileName = "liquid glass.json",
    Prefix = "MiKiLib_Slot_",
    CurrentSlot = "liquid glass.json",
    AutoSave = false,
    Save = function(self, slot)
        return MiKiLib:SaveSettings(slot or self.CurrentSlot or self.FileName)
    end,
    Load = function(self, slot, silent)
        return MiKiLib:LoadSettings(slot or self.CurrentSlot or self.FileName, silent)
    end,
    Delete = function(self, slot)
        return MiKiLib:DeleteSlot(slot or self.CurrentSlot or self.FileName)
    end,
    Import = function(_, jsonStr, silent)
        return MiKiLib:ImportSettings(jsonStr, silent)
    end,
    Export = function()
        return MiKiLib:ExportSettings()
    end,
    SetAutoSave = function(self, enabled, slot)
        self.AutoSave = enabled == true
        if slot then
            self.CurrentSlot = slot
            self.FileName = slot
        end
        MiKiLib:ConfigurePersistence({
            AutoSave = self.AutoSave,
            AutoSaveSlot = self.CurrentSlot,
        })
    end,
}

---------------------------------------------------------------------
-- 6. Liquid Glass Notification System
---------------------------------------------------------------------

local function ensureNotifyContainer(customParent)
    if MiKiLib._notifyContainer and MiKiLib._notifyContainer.Parent then
        return MiKiLib._notifyContainer
    end
    local root = ensureRootGui(customParent)
    local container = create("Frame", {
        Name = "MiKiLib_Notifications",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -14, 1, -14),
        Size = UDim2.new(0, 290, 1, -28),
        BackgroundTransparency = 1,
        ZIndex = 60,
        Parent = root,
    })
    create("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Bottom,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 8),
        Parent = container,
    })
    MiKiLib._notifyContainer = container
    return container
end

function MiKiLib:Notify(opts)
    opts = opts or {}
    local title = opts.Title or "MiKiLib"
    local badge = opts.Badge or "Liquid Glass"
    local heading = opts.Heading or opts.Subtitle or "Welcome to MiKiLib"
    local message = opts.Message or opts.Description or "Liquid Glass interface initialized successfully."
    local footer = opts.Footer or "Glass Leaf · iOS 27 Liquid Glass"
    local duration = opts.Duration
    if duration == nil then
        duration = 3.2
    end

    local container = ensureNotifyContainer(opts.Parent)
    local wrapper = create("Frame", {
        Name = "NotificationItem",
        Size = UDim2.new(1, 0, 0, 96),
        BackgroundTransparency = 1,
        ClipsDescendants = false,
        ZIndex = 61,
        Parent = container,
    })

    local card = create("Frame", {
        Name = "GlassToast",
        Position = UDim2.new(0, 28, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        ZIndex = 62,
        Parent = wrapper,
    })
    applyGlassSurface(card, {
        BgKey = "OverlayBg",
        TransKey = "OverlayTransparency",
        StrokeKey = "AccentStroke",
        StrokeTransKey = "AccentStrokeTransparency",
        Radius = 15,
        LiquidSheet = true,
    })
    applyDropShadow(card, 15, 4)
    applyPadding(card, 8, 10, 8, 10)

    local orb = create("Frame", {
        Name = "LeafOrb",
        Size = UDim2.new(0, 8, 0, 8),
        Position = UDim2.new(0, 0, 0, 5),
        BorderSizePixel = 0,
        ZIndex = 64,
        Parent = card,
    })
    applyCorner(orb, UDim.new(1, 0))
    bindTheme(orb, { BackgroundColor3 = "LeafGreen" })

    local titleLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 14, 0, 0),
        Size = UDim2.new(1, -102, 0, 16),
        Font = Enum.Font.GothamBold,
        Text = title,
        TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 64,
        Parent = card,
    })
    bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

    local badgePill = create("Frame", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -20, 0, 0),
        Size = UDim2.new(0, 70, 0, 16),
        BorderSizePixel = 0,
        ZIndex = 64,
        Parent = card,
    })
    applyCorner(badgePill, UDim.new(1, 0))
    bindTheme(badgePill, {
        BackgroundColor3 = "LeafSoft",
        BackgroundTransparency = "LeafSoftTransparency",
    })

    local badgeTxt = create("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0),
        Font = Enum.Font.GothamMedium,
        Text = badge,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 65,
        Parent = badgePill,
    })
    bindTheme(badgeTxt, { TextColor3 = "LeafGreen" })

    local closeBtn = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, -1),
        Size = UDim2.new(0, 16, 0, 16),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "×",
        TextSize = 13,
        AutoButtonColor = false,
        ZIndex = 65,
        Parent = card,
    })
    bindTheme(closeBtn, { TextColor3 = "TextMuted" })

    local headingLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 18),
        Size = UDim2.new(1, 0, 0, 15),
        Font = Enum.Font.GothamSemibold,
        Text = heading,
        TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 64,
        Parent = card,
    })
    bindTheme(headingLbl, { TextColor3 = "LeafGreen" })

    local msgLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 34),
        Size = UDim2.new(1, 0, 0, 26),
        Font = Enum.Font.Gotham,
        Text = message,
        TextSize = 10,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        ZIndex = 64,
        Parent = card,
    })
    bindTheme(msgLbl, { TextColor3 = "TextSecondary" })

    local footerLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 1, -15),
        Size = UDim2.new(1, 0, 0, 12),
        Font = Enum.Font.Gotham,
        Text = footer,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 64,
        Parent = card,
    })
    bindTheme(footerLbl, { TextColor3 = "TextMuted" })

    local progressTrack = create("Frame", {
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 1),
        Size = UDim2.new(1, 0, 0, 2),
        BorderSizePixel = 0,
        ZIndex = 64,
        Parent = card,
    })
    applyCorner(progressTrack, UDim.new(1, 0))
    bindTheme(progressTrack, {
        BackgroundColor3 = "SwitchTrackOff",
        BackgroundTransparency = "SwitchTrackOffTransparency",
    })

    local progressFill = create("Frame", {
        Size = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        ZIndex = 65,
        Parent = progressTrack,
    })
    applyCorner(progressFill, UDim.new(1, 0))
    bindTheme(progressFill, { BackgroundColor3 = "LeafGreen" })

    tween(card, 0.28, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

    local dismissed = false
    local function dismiss()
        if dismissed then
            return
        end
        dismissed = true
        tween(card, 0.20, { Position = UDim2.new(0, 40, 0, 0), BackgroundTransparency = 1 })
        tween(wrapper, 0.20, { Size = UDim2.new(1, 0, 0, 0) })
        spawnTask(function()
            waitTask(0.22)
            if wrapper and wrapper.Parent then
                wrapper:Destroy()
            end
        end)
    end

    closeBtn.MouseButton1Click:Connect(dismiss)

    if duration > 0 then
        tween(progressFill, duration, { Size = UDim2.new(0, 0, 1, 0) }, Enum.EasingStyle.Linear)
        spawnTask(function()
            waitTask(duration)
            dismiss()
        end)
    else
        progressTrack.Visible = false
    end

    return {
        Dismiss = dismiss,
        Instance = card,
    }
end

---------------------------------------------------------------------
-- 7. Controls (Isolated Switch, Segmented Slider <= 10 parts,
--    Upgraded Dropdown, Full Color Palette, Button, Keybind...)
---------------------------------------------------------------------

local function registerFlag(flag, api)
    if type(flag) == "string" and flag ~= "" then
        MiKiLib._flags[flag] = api
    end
end

local function createControlRow(container, height, order)
    local h = height or 38
    local row = create("Frame", {
        Name = "ControlRow",
        Size = UDim2.new(1, 0, 0, h),
        LayoutOrder = order or 1,
        ClipsDescendants = true,
        ZIndex = 6,
        Parent = container,
    })
    applyGlassSurface(row, {
        BgKey = "ControlBg",
        TransKey = "ControlTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.95,
        Radius = 13,
    })
    applyPadding(row, 6, 9, 6, 9)
    return row
end

local function attachSectionMethods(target, container)
    local nextOrder = 0
    local function getOrder()
        nextOrder = nextOrder + 1
        return nextOrder
    end

    -- Button
    function target:AddButton(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Button"
        local desc = opts.Description
        local variant = opts.Variant or "Glass"
        local callback = opts.Callback
        local isLeaf = variant == "Leaf"

        local height = desc and 46 or 35
        local btn = create("TextButton", {
            Name = "GlassButton_" .. text,
            Size = UDim2.new(1, 0, 0, height),
            LayoutOrder = getOrder(),
            Text = "",
            AutoButtonColor = false,
            ClipsDescendants = true,
            ZIndex = 6,
            Parent = container,
        })

        applyGlassSurface(btn, {
            BgKey = isLeaf and "LeafGreen" or "ControlBg",
            TransKey = isLeaf and function() return 0.20 end or "ControlTransparency",
            StrokeKey = isLeaf and "LeafGreenBright" or "GlassStroke",
            StrokeTransKey = isLeaf and function() return 0.20 end or "GlassStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        applyDropShadow(btn, 12, 3)
        applyPadding(btn, 5, 9, 5, 9)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -20, 0, desc and 14 or 24),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = btn,
        })
        bindTheme(titleLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "TextPrimary" })

        if desc then
            local descLbl = create("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.new(0, 0, 0, 16),
                Size = UDim2.new(1, -20, 0, 12),
                Font = Enum.Font.Gotham,
                Text = desc,
                TextSize = 9,
                TextTruncate = Enum.TextTruncate.AtEnd,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 7,
                Parent = btn,
            })
            bindTheme(descLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "TextMuted" })
        end

        local iconLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0, 14, 0, 14),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = opts.Icon or (isLeaf and "✦" or "›"),
            TextSize = 12,
            ZIndex = 7,
            Parent = btn,
        })
        bindTheme(iconLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "LeafGreen" })

        if isLeaf then
            btn.MouseEnter:Connect(function()
                tween(btn, 0.16, { BackgroundTransparency = 0.10 })
            end)
            btn.MouseLeave:Connect(function()
                tween(btn, 0.20, { BackgroundTransparency = 0.20 })
            end)
            btn.MouseButton1Down:Connect(function()
                tween(btn, 0.08, { BackgroundTransparency = 0.05 })
            end)
            btn.MouseButton1Up:Connect(function()
                tween(btn, 0.16, { BackgroundTransparency = 0.20 })
            end)
            btn.MouseButton1Click:Connect(function()
                pulseMotion(0.25)
                if callback then callback() end
            end)
        else
            attachInteractiveGlass(btn, "ControlBg", "ControlTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
                if callback then callback() end
            end)
        end

        local api = { Instance = btn }
        function api:SetText(newText) titleLbl.Text = tostring(newText) end
        function api:Fire() if callback then callback() end end
        return api
    end

    -- Switch (Vùng tương tác độc lập, kích thước cố định, không làm dịch chuyển các mục bên dưới)
    function target:AddSwitch(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Enable Feature"
        local desc = opts.Description
        local state = opts.Default == true
        local callback = opts.Callback
        local flag = opts.Flag

        local height = desc and 46 or 36
        local row = createControlRow(container, height, getOrder())

        local clickZone = create("TextButton", {
            Size = UDim2.new(1, -50, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
            Parent = row,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -52, 0, desc and 14 or 24),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        if desc then
            local descLbl = create("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.new(0, 0, 0, 16),
                Size = UDim2.new(1, -52, 0, 12),
                Font = Enum.Font.Gotham,
                Text = desc,
                TextSize = 9,
                TextTruncate = Enum.TextTruncate.AtEnd,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 7,
                Parent = row,
            })
            bindTheme(descLbl, { TextColor3 = "TextMuted" })
        end

        local track = create("TextButton", {
            Name = "LiquidSwitchTrack",
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0, 44, 0, 20),
            Text = "",
            AutoButtonColor = false,
            BorderSizePixel = 0,
            ClipsDescendants = true,
            ZIndex = 8,
            Parent = row,
        })
        applyCorner(track, UDim.new(1, 0))
        local trackStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 0.9,
            Parent = track,
        })
        bindTheme(trackStroke, { Color = "GlassStroke", Transparency = 0.35 })

        local droplet = create("Frame", {
            Name = "LiquidGlassPill",
            AnchorPoint = Vector2.new(0, 0.5),
            Position = state and UDim2.new(0, 25, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
            Size = UDim2.new(0, 17, 0, 16),
            BackgroundTransparency = 0.22,
            BorderSizePixel = 0,
            ZIndex = 9,
            Parent = track,
        })
        applyCorner(droplet, UDim.new(1, 0))
        bindTheme(droplet, { BackgroundColor3 = "Droplet" })
        local dropletStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 1.0,
            Parent = droplet,
        })
        bindTheme(dropletStroke, { Color = "GlassStroke", Transparency = 0.20 })

        local _, pillGrad, pillMeniscus = createLiquidLens(droplet, UDim.new(1, 0), 10)

        local function setLiquidActive(isDragging, ratio)
            local r = ratio or (state and 1 or 0)
            pillGrad.Offset = Vector2.new((r - 0.5) * 0.65, isDragging and -0.1 or 0)
            if isDragging then
                tween(droplet, 0.10, { BackgroundTransparency = 0.42 })
                tween(pillMeniscus, 0.10, { BackgroundTransparency = 0.12 })
            else
                tween(droplet, 0.18, { BackgroundTransparency = 0.22 })
                tween(pillMeniscus, 0.18, { BackgroundTransparency = 0.22 })
            end
        end

        local function renderSwitch(animate)
            local p = getPalette()
            local targetColor = state and p.LeafGreen or p.SwitchTrackOff
            local targetTrans = state and 0.14 or p.SwitchTrackOffTransparency
            local targetPos = state and UDim2.new(0, 25, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)

            if animate then
                pulseMotion(0.35)
                setLiquidActive(true, state and 1 or 0)
                tween(track, 0.22, { BackgroundColor3 = targetColor, BackgroundTransparency = targetTrans })
                tween(droplet, 0.22, { Position = targetPos }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
                spawnTask(function()
                    waitTask(0.15)
                    if droplet and droplet.Parent then
                        setLiquidActive(false, state and 1 or 0)
                    end
                end)
            else
                track.BackgroundColor3 = targetColor
                track.BackgroundTransparency = targetTrans
                droplet.Position = targetPos
                pillGrad.Offset = Vector2.new(state and 0.30 or -0.30, 0)
            end
        end

        bindTheme(track, nil, function(_, _, isUpdate)
            renderSwitch(isUpdate)
        end)

        local api = { Instance = row, Flag = flag }

        function api:Set(val, silent)
            local newState = val == true
            if newState == state and not silent then
                renderSwitch(true)
                return
            end
            state = newState
            renderSwitch(true)
            if not silent then
                if callback then callback(state) end
                triggerAutoSave()
            end
        end

        function api:Get() return state end
        function api:Serialize() return state end
        function api:Deserialize(raw, silent)
            if type(raw) == "boolean" then self:Set(raw, silent) end
        end

        local draggingSwitch, dragMoved, dragStartX = false, false, 0
        local currentRatio = state and 1 or 0

        local function applyDragRatio(r)
            currentRatio = clamp(r, 0, 1)
            local p = getPalette()
            droplet.Position = UDim2.new(0, 2 + currentRatio * 23, 0.5, 0)
            pillGrad.Offset = Vector2.new((currentRatio - 0.5) * 0.75, 0)
            track.BackgroundColor3 = currentRatio >= 0.5 and p.LeafGreen or p.SwitchTrackOff
            track.BackgroundTransparency = currentRatio >= 0.5 and 0.14 or p.SwitchTrackOffTransparency
            pulseMotion(0.20)
        end

        track.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingSwitch = true
                dragMoved = false
                dragStartX = input.Position.X
                currentRatio = state and 1 or 0
                setLiquidActive(true, currentRatio)
            end
        end)

        if UserInputService then
            local c1 = UserInputService.InputChanged:Connect(function(input)
                if not draggingSwitch then return end
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    if math.abs(input.Position.X - dragStartX) > 2 then
                        dragMoved = true
                    end
                    local ax = track.AbsolutePosition.X
                    local sx = track.AbsoluteSize.X
                    if sx > 0 then
                        applyDragRatio((input.Position.X - ax - 9) / math.max(1, sx - 18))
                    end
                end
            end)
            local c2 = UserInputService.InputEnded:Connect(function(input)
                if not draggingSwitch then return end
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    draggingSwitch = false
                    if dragMoved then
                        state = currentRatio >= 0.5
                        renderSwitch(true)
                        if callback then callback(state) end
                        triggerAutoSave()
                    else
                        setLiquidActive(false, state and 1 or 0)
                        api:Set(not state, false)
                    end
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end

        clickZone.MouseButton1Click:Connect(function()
            api:Set(not state, false)
        end)

        registerFlag(flag, api)
        return api
    end

    -- Slider (Hỗ trợ tối đa 10 mức/phần rõ ràng, Min/Max/Step, độc lập từng slider)
    function target:AddSlider(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Slider"
        local minVal = tonumber(opts.Min) or 0
        local maxVal = tonumber(opts.Max) or 100
        if maxVal <= minVal then
            maxVal = minVal + 100
        end

        local partsCount = tonumber(opts.Parts or opts.Segments or opts.Levels)
        if partsCount then
            partsCount = clamp(math.floor(partsCount), 1, 10)
        end

        local step = tonumber(opts.Step or opts.Increment)
        if not step or step <= 0 then
            if partsCount then
                step = (maxVal - minVal) / partsCount
            else
                step = 1
            end
        end

        local totalSegments = partsCount or clamp(math.floor(((maxVal - minVal) / step) + 0.5), 1, 10)
        if totalSegments < 1 then totalSegments = 1 end

        local suffix = opts.Suffix or ""
        local value = clamp(roundToStep(tonumber(opts.Default) or minVal, step), minVal, maxVal)
        local callback = opts.Callback
        local flag = opts.Flag

        local hasPartLabels = opts.ShowParts ~= false and totalSegments <= 10
        local row = createControlRow(container, hasPartLabels and 58 or 48, getOrder())

        local topRow = create("Frame", {
            Size = UDim2.new(1, 0, 0, 15),
            BackgroundTransparency = 1,
            ZIndex = 7,
            Parent = row,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.60, 0, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = topRow,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valBadge = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0.40, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "",
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 7,
            Parent = topRow,
        })
        bindTheme(valBadge, { TextColor3 = "LeafGreen" })

        local trackHit = create("TextButton", {
            Position = UDim2.new(0, 0, 0, 19),
            Size = UDim2.new(1, 0, 0, 18),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 8,
            Parent = row,
        })

        local track = create("Frame", {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.new(1, 0, 0, 7),
            BorderSizePixel = 0,
            ZIndex = 7,
            Parent = trackHit,
        })
        applyCorner(track, UDim.new(1, 0))
        bindTheme(track, {
            BackgroundColor3 = "SwitchTrackOff",
            BackgroundTransparency = "SwitchTrackOffTransparency",
        })

        if hasPartLabels then
            for idx = 0, totalSegments do
                local markerRatio = idx / totalSegments
                local tick = create("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5),
                    Position = UDim2.new(markerRatio, 0, 0.5, 0),
                    Size = UDim2.new(0, 2, 0, 11),
                    BorderSizePixel = 0,
                    ZIndex = 8,
                    Parent = trackHit,
                })
                applyCorner(tick, UDim.new(1, 0))
                bindTheme(tick, {
                    BackgroundColor3 = "GlassStroke",
                    BackgroundTransparency = 0.35,
                })
            end
        end

        local fill = create("Frame", {
            Size = UDim2.new(0, 0, 1, 0),
            BorderSizePixel = 0,
            ZIndex = 8,
            Parent = track,
        })
        applyCorner(fill, UDim.new(1, 0))
        bindTheme(fill, { BackgroundColor3 = "LeafGreen" })

        local knob = create("Frame", {
            Name = "LiquidSliderLens",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.new(0, 18, 0, 14),
            BackgroundTransparency = 0.22,
            BorderSizePixel = 0,
            ZIndex = 9,
            Parent = track,
        })
        applyCorner(knob, UDim.new(1, 0))
        bindTheme(knob, { BackgroundColor3 = "Droplet" })
        local knobStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 1.0,
            Parent = knob,
        })
        bindTheme(knobStroke, { Color = "GlassStroke", Transparency = 0.20 })

        local _, knobGrad, knobMeniscus = createLiquidLens(knob, UDim.new(1, 0), 10)

        local partBtns = {}
        local function getCurrentPartIndex()
            local r = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
            local pIdx = math.floor(r * totalSegments + 0.5)
            return clamp(pIdx, 0, totalSegments)
        end

        local function setSliderLensActive(active, ratio)
            knobGrad.Offset = Vector2.new((ratio - 0.5) * 0.65, active and -0.1 or 0)
            tween(knob, 0.12, { BackgroundTransparency = active and 0.42 or 0.22 })
            tween(knobMeniscus, 0.12, { BackgroundTransparency = active and 0.12 or 0.22 })
        end

        local function syncPartButtons(activeIdx)
            local pal = getPalette()
            for i, pBtn in ipairs(partBtns) do
                local isSelected = (i == activeIdx)
                pBtn.BackgroundColor3 = isSelected and pal.LeafGreen or pal.ControlBg
                pBtn.BackgroundTransparency = isSelected and 0.20 or 0.55
                pBtn.TextColor3 = isSelected and pal.TextOnLeaf or pal.TextSecondary
            end
        end

        local function renderSlider(animate, isDragging)
            local ratio = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
            local partNum = getCurrentPartIndex()
            local displayVal = formatNumber(value, step) .. suffix
            if hasPartLabels then
                valBadge.Text = "P" .. tostring(partNum) .. "/" .. tostring(totalSegments) .. " · " .. displayVal
            else
                valBadge.Text = displayVal
            end
            knobGrad.Offset = Vector2.new((ratio - 0.5) * 0.65, isDragging and -0.1 or 0)
            if animate then
                tween(fill, 0.08, { Size = UDim2.new(ratio, 0, 1, 0) })
                tween(knob, 0.08, { Position = UDim2.new(ratio, 0, 0.5, 0) })
            else
                fill.Size = UDim2.new(ratio, 0, 1, 0)
                knob.Position = UDim2.new(ratio, 0, 0.5, 0)
            end
            syncPartButtons(partNum)
        end

        local api = { Instance = row, Flag = flag }

        function api:Set(newVal, silent)
            value = clamp(roundToStep(tonumber(newVal) or minVal, step), minVal, maxVal)
            renderSlider(true, false)
            if not silent then
                if callback then callback(value) end
                triggerAutoSave()
            end
        end

        function api:SetPart(partIndex, silent)
            local pIdx = clamp(math.floor(tonumber(partIndex) or 0), 0, totalSegments)
            local ratio = pIdx / totalSegments
            self:Set(minVal + (maxVal - minVal) * ratio, silent)
        end

        function api:Get() return value end
        function api:GetPart() return getCurrentPartIndex() end
        function api:Serialize() return value end
        function api:Deserialize(raw, silent)
            if type(raw) == "number" then self:Set(raw, silent) end
        end

        if hasPartLabels then
            local partsBar = create("Frame", {
                Position = UDim2.new(0, 0, 0, 36),
                Size = UDim2.new(1, 0, 0, 13),
                BackgroundTransparency = 1,
                ZIndex = 8,
                Parent = row,
            })
            create("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Padding = UDim.new(0, 2),
                Parent = partsBar,
            })

            for i = 1, totalSegments do
                local pBtn = create("TextButton", {
                    Size = UDim2.new(1 / totalSegments, -2, 1, 0),
                    Font = Enum.Font.GothamBold,
                    Text = tostring(i),
                    TextSize = 8,
                    AutoButtonColor = false,
                    BorderSizePixel = 0,
                    ZIndex = 9,
                    Parent = partsBar,
                })
                applyCorner(pBtn, 4)
                pBtn.MouseButton1Click:Connect(function()
                    pulseMotion(0.20)
                    api:SetPart(i, false)
                end)
                table.insert(partBtns, pBtn)
            end

            bindTheme(partsBar, nil, function()
                syncPartButtons(getCurrentPartIndex())
            end)
        end

        renderSlider(false, false)

        local dragging = false
        local function updateFromInput(input)
            local absPos = track.AbsolutePosition.X
            local absSize = track.AbsoluteSize.X
            if absSize <= 0 then return end
            pulseMotion(0.22)
            local ratio = clamp((input.Position.X - absPos) / absSize, 0, 1)
            value = clamp(roundToStep(minVal + (maxVal - minVal) * ratio, step), minVal, maxVal)
            renderSlider(true, true)
            if callback then callback(value) end
        end

        trackHit.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
                local ratio = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
                setSliderLensActive(true, ratio)
                updateFromInput(input)
            end
        end)

        if UserInputService then
            local c1 = UserInputService.InputChanged:Connect(function(input)
                if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                    updateFromInput(input)
                end
            end)
            local c2 = UserInputService.InputEnded:Connect(function(input)
                if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
                    dragging = false
                    local ratio = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
                    setSliderLensActive(false, ratio)
                    triggerAutoSave()
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end

        registerFlag(flag, api)
        return api
    end

    -- Dropdown
    function target:AddDropdown(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Dropdown"
        local options = opts.Options or { "Option A", "Option B", "Option C" }
        local multi = opts.Multi == true
        local selected = multi and {} or (opts.Default or options[1])
        if multi and type(opts.Default) == "table" then
            for _, v in ipairs(opts.Default) do selected[v] = true end
        end
        local callback = opts.Callback
        local flag = opts.Flag
        local isOpen = false

        local wrapper = create("Frame", {
            Name = "GlassDropdown_" .. text,
            Size = UDim2.new(1, 0, 0, 35),
            BackgroundTransparency = 1,
            ClipsDescendants = true,
            LayoutOrder = getOrder(),
            ZIndex = 7,
            Parent = container,
        })

        local headerBtn = create("TextButton", {
            Size = UDim2.new(1, 0, 0, 35),
            Text = "",
            AutoButtonColor = false,
            ZIndex = 8,
            Parent = wrapper,
        })
        applyGlassSurface(headerBtn, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 0.95,
            Radius = 12,
        })
        applyDropShadow(headerBtn, 12, 3)
        applyPadding(headerBtn, 5, 9, 5, 9)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.42, 0, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 9,
            Parent = headerBtn,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valueLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -18, 0.5, 0),
            Size = UDim2.new(0.55, -18, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "",
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 9,
            Parent = headerBtn,
        })
        bindTheme(valueLbl, { TextColor3 = "LeafGreen" })

        local chevron = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0, 14, 0, 14),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "▾",
            TextSize = 11,
            ZIndex = 9,
            Parent = headerBtn,
        })
        bindTheme(chevron, { TextColor3 = "TextSecondary" })

        local listFrame = create("Frame", {
            Position = UDim2.new(0, 0, 0, 39),
            Size = UDim2.new(1, 0, 0, 0),
            Visible = false,
            ClipsDescendants = true,
            ZIndex = 16,
            Parent = wrapper,
        })
        applyGlassSurface(listFrame, {
            BgKey = "OverlayBg",
            TransKey = "OverlayTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 1.1,
            Radius = 12,
            LiquidSheet = true,
        })
        applyDropShadow(listFrame, 12, 4)
        applyPadding(listFrame, 4, 4, 4, 4)
        create("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 3),
            Parent = listFrame,
        })

        local function getDisplayText()
            if multi then
                local chosen = {}
                for _, opt in ipairs(options) do
                    if selected[opt] then table.insert(chosen, tostring(opt)) end
                end
                return #chosen > 0 and table.concat(chosen, ", ") or "None"
            end
            return tostring(selected or "Select...")
        end

        local optionButtons = {}
        local function rebuildOptions()
            for _, b in ipairs(optionButtons) do b:Destroy() end
            optionButtons = {}

            for i, opt in ipairs(options) do
                local optBtn = create("TextButton", {
                    Size = UDim2.new(1, 0, 0, 25),
                    LayoutOrder = i,
                    Text = "",
                    AutoButtonColor = false,
                    BorderSizePixel = 0,
                    ZIndex = 18,
                    Parent = listFrame,
                })
                applyCorner(optBtn, 9)
                applyPadding(optBtn, 2, 7, 2, 7)

                local optStroke = create("UIStroke", {
                    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                    Thickness = 0.8,
                    Parent = optBtn,
                })

                local lbl = create("TextLabel", {
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, -16, 1, 0),
                    Font = Enum.Font.GothamSemibold,
                    Text = tostring(opt),
                    TextSize = 10,
                    TextTruncate = Enum.TextTruncate.AtEnd,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = 19,
                    Parent = optBtn,
                })

                local check = create("TextLabel", {
                    AnchorPoint = Vector2.new(1, 0.5),
                    Position = UDim2.new(1, 0, 0.5, 0),
                    Size = UDim2.new(0, 13, 0, 13),
                    BackgroundTransparency = 1,
                    Font = Enum.Font.GothamBold,
                    Text = "✦",
                    TextSize = 10,
                    ZIndex = 19,
                    Parent = optBtn,
                })

                local function syncItem()
                    local active = multi and (selected[opt] == true) or (selected == opt)
                    local p = getPalette()
                    optBtn.BackgroundColor3 = active and p.LeafGreen or p.ControlBg
                    optBtn.BackgroundTransparency = active and 0.22 or 0.62
                    optStroke.Color = active and p.LeafGreenBright or p.GlassStroke
                    optStroke.Transparency = active and 0.25 or 0.72
                    lbl.TextColor3 = active and p.TextOnLeaf or p.TextSecondary
                    check.TextColor3 = active and p.TextOnLeaf or p.LeafGreen
                    check.Visible = active
                end

                bindTheme(optBtn, nil, syncItem)

                optBtn.MouseButton1Click:Connect(function()
                    pulseMotion(0.25)
                    if multi then
                        selected[opt] = not selected[opt]
                        valueLbl.Text = getDisplayText()
                        for _, child in ipairs(optionButtons) do
                            if child._sync then child._sync() end
                        end
                        if callback then
                            local list = {}
                            for _, o in ipairs(options) do
                                if selected[o] then table.insert(list, o) end
                            end
                            callback(list)
                        end
                    else
                        selected = opt
                        valueLbl.Text = getDisplayText()
                        for _, child in ipairs(optionButtons) do
                            if child._sync then child._sync() end
                        end
                        if callback then callback(selected) end
                    end
                    triggerAutoSave()
                end)

                optBtn._sync = syncItem
                table.insert(optionButtons, optBtn)
            end

            valueLbl.Text = getDisplayText()
        end

        rebuildOptions()

        local function setOpen(openState)
            isOpen = openState
            pulseMotion(0.30)
            local listHeight = (#options * 28) + 8
            local totalHeight = isOpen and (39 + listHeight) or 35
            if isOpen then
                listFrame.Visible = true
            end
            tween(listFrame, 0.24, { Size = UDim2.new(1, 0, 0, isOpen and listHeight or 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(wrapper, 0.24, { Size = UDim2.new(1, 0, 0, totalHeight) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            tween(chevron, 0.18, { Rotation = isOpen and 180 or 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
            if not isOpen then
                spawnTask(function()
                    waitTask(0.24)
                    if not isOpen and listFrame and listFrame.Parent then
                        listFrame.Visible = false
                    end
                end)
            end
        end

        attachInteractiveGlass(headerBtn, "ControlBg", "ControlTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
            setOpen(not isOpen)
        end)

        local api = { Instance = wrapper, Flag = flag }

        function api:Set(val, silent)
            if multi and type(val) == "table" then
                selected = {}
                for _, v in ipairs(val) do selected[v] = true end
            else
                selected = val
            end
            valueLbl.Text = getDisplayText()
            for _, child in ipairs(optionButtons) do
                if child._sync then child._sync() end
            end
            if not silent then
                if callback then callback(self:Get()) end
                triggerAutoSave()
            end
        end

        function api:Get()
            if multi then
                local res = {}
                for _, o in ipairs(options) do
                    if selected[o] then table.insert(res, o) end
                end
                return res
            end
            return selected
        end

        function api:SetOptions(newOptions)
            options = newOptions or {}
            rebuildOptions()
            if isOpen then setOpen(true) end
        end

        function api:Serialize() return self:Get() end
        function api:Deserialize(raw, silent) self:Set(raw, silent) end

        registerFlag(flag, api)
        return api
    end

    -- TextBox
    function target:AddTextBox(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Input"
        local placeholder = opts.Placeholder or "Type here..."
        local defaultText = opts.Default or ""
        local clearOnFocus = opts.ClearOnFocus == true
        local callback = opts.Callback
        local flag = opts.Flag

        local row = createControlRow(container, 48, getOrder())

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextSecondary" })

        local inputWrap = create("Frame", {
            Position = UDim2.new(0, 0, 0, 16),
            Size = UDim2.new(1, 0, 0, 21),
            ClipsDescendants = true,
            ZIndex = 7,
            Parent = row,
        })
        local inputStroke = applyGlassSurface(inputWrap, {
            BgKey = "SidebarBg",
            TransKey = "SidebarTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius = 9,
        })

        local box = create("TextBox", {
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            PlaceholderText = placeholder,
            Text = defaultText,
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ClearTextOnFocus = clearOnFocus,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
            Parent = inputWrap,
        })
        applyPadding(box, 0, 7, 0, 7)
        bindTheme(box, {
            TextColor3 = "TextPrimary",
            PlaceholderColor3 = "TextMuted",
        })

        box.Focused:Connect(function()
            local p = getPalette()
            tween(inputStroke, 0.18, { Color = p.LeafGreen, Transparency = 0.15 })
        end)

        box.FocusLost:Connect(function(enterPressed)
            local p = getPalette()
            tween(inputStroke, 0.22, { Color = p.GlassStroke, Transparency = p.GlassStrokeTransparency })
            if callback then callback(box.Text, enterPressed) end
            triggerAutoSave()
        end)

        local api = { Instance = row, Flag = flag }
        function api:Set(val, silent)
            box.Text = tostring(val or "")
            if not silent then
                if callback then callback(box.Text, false) end
                triggerAutoSave()
            end
        end
        function api:Get() return box.Text end
        function api:Serialize() return box.Text end
        function api:Deserialize(raw, silent)
            if type(raw) == "string" then self:Set(raw, silent) end
        end

        registerFlag(flag, api)
        return api
    end

    -- Label
    function target:AddLabel(opts)
        if type(opts) == "string" then opts = { Text = opts } end
        opts = opts or {}
        local text = opts.Text or "Liquid Glass Label"
        local style = opts.Style or "Normal"

        local colorKey = "TextSecondary"
        local font = Enum.Font.Gotham
        local textSize = 10
        if style == "Title" then
            colorKey = "TextPrimary"
            font = Enum.Font.GothamBold
            textSize = 11
        elseif style == "Muted" then
            colorKey = "TextMuted"
            textSize = 9
        elseif style == "Leaf" then
            colorKey = "LeafGreen"
            font = Enum.Font.GothamBold
            textSize = 10
        end

        local lbl = create("TextLabel", {
            Name = "GlassLabel",
            Size = UDim2.new(1, 0, 0, 15),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Font = font,
            Text = text,
            TextSize = textSize,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = getOrder(),
            ZIndex = 7,
            Parent = container,
        })
        applyPadding(lbl, 1, 2, 1, 2)
        bindTheme(lbl, { TextColor3 = colorKey })

        local api = { Instance = lbl }
        function api:SetText(newText) lbl.Text = tostring(newText or "") end
        return api
    end

    -- Separator
    function target:AddSeparator(opts)
        if type(opts) == "string" then opts = { Text = opts } end
        opts = opts or {}
        local labelText = opts.Text

        local wrap = create("Frame", {
            Name = "GlassSeparator",
            Size = UDim2.new(1, 0, 0, labelText and 16 or 8),
            BackgroundTransparency = 1,
            LayoutOrder = getOrder(),
            ZIndex = 7,
            Parent = container,
        })

        local line = create("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(1, 0, 0, 1),
            BorderSizePixel = 0,
            ZIndex = 7,
            Parent = wrap,
        })
        bindTheme(line, {
            BackgroundColor3 = "Separator",
            BackgroundTransparency = "SeparatorTransparency",
        })

        if labelText and labelText ~= "" then
            local badge = create("TextLabel", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                AutomaticSize = Enum.AutomaticSize.X,
                Size = UDim2.new(0, 0, 0, 14),
                Font = Enum.Font.GothamSemibold,
                Text = "  " .. labelText .. "  ",
                TextSize = 9,
                ZIndex = 8,
                Parent = wrap,
            })
            applyCorner(badge, UDim.new(1, 0))
            bindTheme(badge, {
                BackgroundColor3 = "PanelBg",
                BackgroundTransparency = "PanelTransparency",
                TextColor3 = "TextMuted",
            })
        end

        return { Instance = wrap }
    end

    -- Keybind
    function target:AddKeybind(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Keybind"
        local currentKey = opts.Default or "F"
        if typeof and typeof(currentKey) == "EnumItem" then
            currentKey = currentKey.Name
        end
        local callback = opts.Callback
        local changedCallback = opts.ChangedCallback
        local flag = opts.Flag
        local listening = false

        local row = createControlRow(container, 35, getOrder())

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -68, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local keyPill = create("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0, 62, 0, 21),
            Font = Enum.Font.GothamBold,
            Text = tostring(currentKey),
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            AutoButtonColor = false,
            ClipsDescendants = true,
            ZIndex = 8,
            Parent = row,
        })
        applyGlassSurface(keyPill, {
            BgKey = "LeafSoft",
            TransKey = "LeafSoftTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 0.9,
            Radius = UDim.new(1, 0),
        })
        bindTheme(keyPill, { TextColor3 = "LeafGreen" })

        keyPill.MouseButton1Click:Connect(function()
            listening = true
            keyPill.Text = "..."
        end)

        if UserInputService then
            local conn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
                if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
                local keyName = input.KeyCode.Name
                if listening then
                    listening = false
                    if keyName ~= "Escape" then
                        currentKey = keyName
                        if changedCallback then changedCallback(input.KeyCode) end
                        triggerAutoSave()
                    end
                    keyPill.Text = tostring(currentKey)
                elseif not gameProcessed and string.upper(keyName) == string.upper(tostring(currentKey)) then
                    pulseMotion(0.35)
                    if callback then callback(input.KeyCode) end
                end
            end)
            table.insert(MiKiLib._connections, conn)
        end

        local api = { Instance = row, Flag = flag }
        function api:Set(keyName, silent)
            if typeof and typeof(keyName) == "EnumItem" then keyName = keyName.Name end
            currentKey = tostring(keyName or "F")
            keyPill.Text = currentKey
            if not silent then
                if changedCallback then changedCallback(currentKey) end
                triggerAutoSave()
            end
        end
        function api:Get() return currentKey end
        function api:Serialize() return currentKey end
        function api:Deserialize(raw, silent)
            if type(raw) == "string" then self:Set(raw, silent) end
        end

        registerFlag(flag, api)
        return api
    end

    -- ColorPicker + Bảng màu đầy đủ (swatch lưới màu nhanh + vòng màu + thanh độ sáng + HEX)
    function target:AddColorPicker(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Accent Color"
        local currentColor = opts.Default or MiKiLib._leafColor
        if type(currentColor) == "string" then
            currentColor = hexToColor3(currentColor)
        end
        local syncLeaf = opts.SyncLeaf == true
        local callback = opts.Callback
        local flag = opts.Flag
        local isOpen = false

        local h, s, v = currentColor:ToHSV()

        local wrapper = create("Frame", {
            Name = "GlassColorPicker_" .. text,
            Size = UDim2.new(1, 0, 0, 35),
            BackgroundTransparency = 1,
            ClipsDescendants = true,
            LayoutOrder = getOrder(),
            ZIndex = 7,
            Parent = container,
        })

        local headerBtn = create("TextButton", {
            Size = UDim2.new(1, 0, 0, 35),
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
            Parent = wrapper,
        })
        applyGlassSurface(headerBtn, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius = 12,
        })
        applyPadding(headerBtn, 5, 9, 5, 9)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -84, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
            Parent = headerBtn,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local hexLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -24, 0.5, 0),
            Size = UDim2.new(0, 56, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = colorToHex(currentColor),
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 8,
            Parent = headerBtn,
        })
        bindTheme(hexLbl, { TextColor3 = "TextSecondary" })

        local swatch = create("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0, 17, 0, 17),
            BackgroundColor3 = currentColor,
            BorderSizePixel = 0,
            ZIndex = 8,
            Parent = headerBtn,
        })
        applyCorner(swatch, UDim.new(1, 0))
        local swatchStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 1.0,
            Parent = swatch,
        })
        bindTheme(swatchStroke, { Color = "GlassStroke", Transparency = 0.25 })

        local drawer = create("Frame", {
            Position = UDim2.new(0, 0, 0, 39),
            Size = UDim2.new(1, 0, 0, 134),
            ZIndex = 12,
            Parent = wrapper,
        })
        applyGlassSurface(drawer, {
            BgKey = "OverlayBg",
            TransKey = "OverlayTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        applyPadding(drawer, 7, 7, 7, 7)

        local wheelDiameter = 82
        local wheel = create("TextButton", {
            Name = "CircularColorWheel",
            Position = UDim2.new(0, 2, 0, 4),
            Size = UDim2.new(0, wheelDiameter, 0, wheelDiameter),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            Text = "",
            AutoButtonColor = false,
            BorderSizePixel = 0,
            ZIndex = 13,
            Parent = drawer,
        })
        applyCorner(wheel, UDim.new(1, 0))

        create("UIGradient", {
            Rotation = 0,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 70, 90)),
                ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 220, 65)),
                ColorSequenceKeypoint.new(0.33, Color3.fromRGB(64, 224, 130)),
                ColorSequenceKeypoint.new(0.50, Color3.fromRGB(56, 208, 255)),
                ColorSequenceKeypoint.new(0.67, Color3.fromRGB(110, 100, 255)),
                ColorSequenceKeypoint.new(0.83, Color3.fromRGB(240, 82, 220)),
                ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 70, 90)),
            }),
            Parent = wheel,
        })

        local centerCore = create("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(0.60, 0, 0.60, 0),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.25,
            BorderSizePixel = 0,
            ZIndex = 14,
            Parent = wheel,
        })
        applyCorner(centerCore, UDim.new(1, 0))

        local wheelLoupe = create("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(0, 11, 0, 11),
            BackgroundColor3 = currentColor,
            BorderSizePixel = 0,
            ZIndex = 16,
            Parent = wheel,
        })
        applyCorner(wheelLoupe, UDim.new(1, 0))
        create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 1.5,
            Color = Color3.fromRGB(255, 255, 255),
            Parent = wheelLoupe,
        })

        local valBar = create("TextButton", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -3, 0, 4),
            Size = UDim2.new(0, 14, 0, wheelDiameter),
            BackgroundColor3 = Color3.fromHSV(h, s, 1),
            Text = "",
            AutoButtonColor = false,
            BorderSizePixel = 0,
            ZIndex = 13,
            Parent = drawer,
        })
        applyCorner(valBar, UDim.new(1, 0))
        create("UIGradient", {
            Rotation = 90,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 22, 19)),
            }),
            Parent = valBar,
        })

        local valKnob = create("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 1 - v, 0),
            Size = UDim2.new(1, 4, 0, 7),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
            ZIndex = 15,
            Parent = valBar,
        })
        applyCorner(valKnob, UDim.new(1, 0))

        local mixPreview = create("Frame", {
            Position = UDim2.new(0, wheelDiameter + 9, 0, 4),
            Size = UDim2.new(1, -(wheelDiameter + 30), 0, 26),
            BackgroundColor3 = currentColor,
            BorderSizePixel = 0,
            ZIndex = 13,
            Parent = drawer,
        })
        applyCorner(mixPreview, 9)

        -- Bảng màu 12 ô chuẩn
        local paletteGrid = create("Frame", {
            Position = UDim2.new(0, wheelDiameter + 9, 0, 34),
            Size = UDim2.new(1, -(wheelDiameter + 30), 0, 52),
            BackgroundTransparency = 1,
            ZIndex = 13,
            Parent = drawer,
        })
        create("UIGridLayout", {
            CellSize = UDim2.new(0, 16, 0, 15),
            CellPadding = UDim2.new(0, 4, 0, 3),
            FillDirectionMaxCells = 6,
            Parent = paletteGrid,
        })

        local fullPalette = {
            Color3.fromRGB(41, 134, 255),
            Color3.fromRGB(147, 78, 255),
            Color3.fromRGB(8, 178, 212),
            Color3.fromRGB(236, 72, 153),
            Color3.fromRGB(24, 189, 103),
            Color3.fromRGB(232, 62, 62),
            Color3.fromRGB(251, 146, 60),
            Color3.fromRGB(250, 204, 21),
            Color3.fromRGB(52, 211, 153),
            Color3.fromRGB(129, 140, 248),
            Color3.fromRGB(244, 114, 182),
            Color3.fromRGB(226, 232, 240),
        }

        local function syncColor(silent)
            currentColor = Color3.fromHSV(h, s, v)
            swatch.BackgroundColor3 = currentColor
            mixPreview.BackgroundColor3 = currentColor
            wheelLoupe.BackgroundColor3 = currentColor
            valBar.BackgroundColor3 = Color3.fromHSV(h, s, 1)
            hexLbl.Text = colorToHex(currentColor)

            local angle = h * math.pi * 2
            local r = s * 0.44
            wheelLoupe.Position = UDim2.new(0.5 + math.cos(angle) * r, 0, 0.5 + math.sin(angle) * r, 0)
            valKnob.Position = UDim2.new(0.5, 0, 1 - v, 0)

            if syncLeaf then
                MiKiLib:SetLeafColor(currentColor)
            end
            if not silent and callback then
                callback(currentColor)
            end
        end

        for _, pCol in ipairs(fullPalette) do
            local dot = create("TextButton", {
                BackgroundColor3 = pCol,
                Text = "",
                AutoButtonColor = false,
                BorderSizePixel = 0,
                ZIndex = 14,
                Parent = paletteGrid,
            })
            applyCorner(dot, 5)
            dot.MouseButton1Click:Connect(function()
                h, s, v = pCol:ToHSV()
                syncColor(false)
                triggerAutoSave()
            end)
        end

        syncColor(true)

        local draggingWheel, draggingVal = false, false

        local function updateWheel(input)
            local ax, ay = wheel.AbsolutePosition.X, wheel.AbsolutePosition.Y
            local sx, sy = wheel.AbsoluteSize.X, wheel.AbsoluteSize.Y
            if sx <= 0 or sy <= 0 then return end
            local dx = input.Position.X - (ax + sx * 0.5)
            local dy = input.Position.Y - (ay + sy * 0.5)
            local radius = sx * 0.5
            local angle = math.atan2(dy, dx)
            if angle < 0 then angle = angle + math.pi * 2 end
            h = angle / (math.pi * 2)
            s = clamp(math.sqrt(dx * dx + dy * dy) / math.max(1, radius), 0, 1)
            syncColor(false)
        end

        local function updateVal(input)
            local ay = valBar.AbsolutePosition.Y
            local sy = valBar.AbsoluteSize.Y
            if sy <= 0 then return end
            v = 1 - clamp((input.Position.Y - ay) / sy, 0, 1)
            syncColor(false)
        end

        wheel.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingWheel = true
                updateWheel(input)
            end
        end)
        valBar.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingVal = true
                updateVal(input)
            end
        end)

        if UserInputService then
            local c1 = UserInputService.InputChanged:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    if draggingWheel then updateWheel(input)
                    elseif draggingVal then updateVal(input) end
                end
            end)
            local c2 = UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    if draggingWheel or draggingVal then triggerAutoSave() end
                    draggingWheel = false
                    draggingVal = false
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end

        attachInteractiveGlass(headerBtn, "ControlBg", "ControlTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
            isOpen = not isOpen
            tween(wrapper, 0.22, { Size = UDim2.new(1, 0, 0, isOpen and 177 or 35) })
        end)

        local api = { Instance = wrapper, Flag = flag }
        function api:Set(color, silent)
            if type(color) == "string" then
                color = hexToColor3(color)
            end
            if typeof and typeof(color) == "Color3" then
                h, s, v = color:ToHSV()
                syncColor(silent)
                if not silent then triggerAutoSave() end
            end
        end
        function api:Get() return currentColor end
        function api:Serialize() return colorToHex(currentColor) end
        function api:Deserialize(raw, silent)
            if type(raw) == "string" then
                self:Set(hexToColor3(raw), silent)
            elseif type(raw) == "table" and raw.R and raw.G and raw.B then
                self:Set(Color3.fromRGB(raw.R, raw.G, raw.B), silent)
            end
        end

        registerFlag(flag, api)
        return api
    end

    -- Bảng chọn màu sắc đầy đủ cho ImGui (8 Theme kính lỏng + 12 màu chủ đạo + thanh trượt R/G/B)
    function target:AddColorPalette(opts)
        opts = opts or {}
        local title = opts.Text or opts.Name or "Bảng Màu Liquid Glass"
        local flag = opts.Flag

        local holder = create("Frame", {
            Name = "LiquidColorPalette_" .. title,
            Size = UDim2.new(1, 0, 0, 126),
            LayoutOrder = getOrder(),
            ClipsDescendants = true,
            ZIndex = 6,
            Parent = container,
        })
        applyGlassSurface(holder, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 13,
        })
        applyPadding(holder, 6, 8, 6, 8)

        local topLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.62, 0, 0, 15),
            Font = Enum.Font.GothamBold,
            Text = title,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = holder,
        })
        bindTheme(topLbl, { TextColor3 = "TextPrimary" })

        local activeColorBadge = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, 0, 0, 0),
            Size = UDim2.new(0.38, 0, 0, 15),
            BackgroundTransparency = 1,
            Font = Enum.Font.Code,
            Text = "",
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 7,
            Parent = holder,
        })
        bindTheme(activeColorBadge, { TextColor3 = "LeafGreen" })

        -- 8 Theme Liquid Glass chọn nhanh
        local themeRow = create("Frame", {
            Position = UDim2.new(0, 0, 0, 18),
            Size = UDim2.new(1, 0, 0, 42),
            BackgroundTransparency = 1,
            ZIndex = 7,
            Parent = holder,
        })
        create("UIGridLayout", {
            CellSize = UDim2.new(0.25, -3, 0, 19),
            CellPadding = UDim2.new(0, 4, 0, 4),
            FillDirectionMaxCells = 4,
            Parent = themeRow,
        })

        local themeSwatches = {
            { Name = "Blue Glass", Short = "Blue", Col = Color3.fromRGB(41, 134, 255) },
            { Name = "Purple Glass", Short = "Purple", Col = Color3.fromRGB(147, 78, 255) },
            { Name = "Cyan Glass", Short = "Cyan", Col = Color3.fromRGB(8, 178, 212) },
            { Name = "Pink Glass", Short = "Pink", Col = Color3.fromRGB(236, 72, 153) },
            { Name = "Green Glass", Short = "Green", Col = Color3.fromRGB(22, 184, 102) },
            { Name = "Red Glass", Short = "Red", Col = Color3.fromRGB(232, 62, 62) },
            { Name = "Dark Glass", Short = "Dark", Col = Color3.fromRGB(30, 42, 52) },
            { Name = "Light Glass", Short = "Light", Col = Color3.fromRGB(24, 189, 103) },
        }

        local tBtns = {}
        local function refreshPaletteUI()
            local p = getPalette()
            activeColorBadge.Text = p.Name .. " · " .. colorToHex(MiKiLib._leafColor)
            for _, item in ipairs(tBtns) do
                local selected = (p.Name == item.Name)
                item.Btn.BackgroundColor3 = selected and p.LeafGreen or item.Col
                item.Btn.BackgroundTransparency = selected and 0.15 or 0.35
                item.Stroke.Color = selected and p.Droplet or p.GlassStroke
                item.Stroke.Transparency = selected and 0.15 or 0.65
            end
        end

        for _, tInfo in ipairs(themeSwatches) do
            local b = create("TextButton", {
                Text = tInfo.Short,
                Font = Enum.Font.GothamBold,
                TextSize = 9,
                AutoButtonColor = false,
                BorderSizePixel = 0,
                ZIndex = 8,
                Parent = themeRow,
            })
            applyCorner(b, 7)
            local st = create("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                Thickness = 1.0,
                Parent = b,
            })
            bindTheme(b, { TextColor3 = "TextOnLeaf" })

            b.MouseButton1Click:Connect(function()
                pulseMotion(0.30)
                MiKiLib:SetTheme(tInfo.Name)
                if tInfo.Name ~= "Dark Glass" and tInfo.Name ~= "Light Glass" then
                    MiKiLib:SetLeafColor(tInfo.Col)
                end
                refreshPaletteUI()
                if opts.Callback then opts.Callback(tInfo.Name, MiKiLib._leafColor) end
                triggerAutoSave()
            end)

            table.insert(tBtns, { Name = tInfo.Name, Col = tInfo.Col, Btn = b, Stroke = st })
        end

        -- Dải 10 màu Accent nổi bật bên dưới
        local accentRow = create("Frame", {
            Position = UDim2.new(0, 0, 0, 66),
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            ZIndex = 7,
            Parent = holder,
        })
        create("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 4),
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent = accentRow,
        })

        local accentList = {
            Color3.fromRGB(24, 189, 103),
            Color3.fromRGB(41, 134, 255),
            Color3.fromRGB(147, 78, 255),
            Color3.fromRGB(8, 178, 212),
            Color3.fromRGB(236, 72, 153),
            Color3.fromRGB(232, 62, 62),
            Color3.fromRGB(251, 146, 60),
            Color3.fromRGB(250, 204, 21),
            Color3.fromRGB(129, 140, 248),
            Color3.fromRGB(56, 189, 248),
        }

        for _, col in ipairs(accentList) do
            local chip = create("TextButton", {
                Size = UDim2.new(0, 18, 0, 18),
                BackgroundColor3 = col,
                Text = "",
                AutoButtonColor = false,
                BorderSizePixel = 0,
                ZIndex = 8,
                Parent = accentRow,
            })
            applyCorner(chip, UDim.new(1, 0))
            local chipStroke = create("UIStroke", {
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                Thickness = 1.0,
                Color = Color3.fromRGB(255, 255, 255),
                Transparency = 0.35,
                Parent = chip,
            })
            chip.MouseButton1Click:Connect(function()
                pulseMotion(0.28)
                MiKiLib:SetLeafColor(col)
                refreshPaletteUI()
                if opts.Callback then opts.Callback(MiKiLib._theme, col) end
                triggerAutoSave()
            end)
            table.insert(tBtns, { Name = "", Col = col, Btn = chip, Stroke = chipStroke })
        end

        local hintLbl = create("TextLabel", {
            Position = UDim2.new(0, 0, 0, 90),
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            Text = "Chạm ô Theme hoặc màu để đổi toàn bộ giao diện kính lỏng ngay lập tức.",
            TextSize = 9,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 7,
            Parent = holder,
        })
        bindTheme(hintLbl, { TextColor3 = "TextMuted" })

        bindTheme(holder, nil, refreshPaletteUI)
        refreshPaletteUI()

        local api = { Instance = holder, Flag = flag }
        function api:SetTheme(tName)
            MiKiLib:SetTheme(tName)
            refreshPaletteUI()
        end
        function api:SetColor(col)
            MiKiLib:SetLeafColor(col)
            refreshPaletteUI()
        end
        function api:Serialize()
            return { Theme = MiKiLib._theme, LeafHex = colorToHex(MiKiLib._leafColor) }
        end
        function api:Deserialize(raw)
            if type(raw) == "table" then
                if raw.LeafHex then MiKiLib:SetLeafColor(raw.LeafHex) end
                if raw.Theme then MiKiLib:SetTheme(raw.Theme) end
                refreshPaletteUI()
            end
        end
        registerFlag(flag, api)
        return api
    end

    return target
end

---------------------------------------------------------------------
-- 8. Loading Screen + Window + Full Test Hotkeys & Floating Bar
---------------------------------------------------------------------

function MiKiLib:CreateWindow(opts)
    opts = opts or {}
    local title = opts.Title or "MiKiLib · Liquid Glass Tester"
    local subtitle = opts.Subtitle or "iOS 27 Glass · S1/S2/S3 · Test Hotkeys · SaveSettings"
    if opts.Theme then
        self._theme = normalizeThemeName(opts.Theme)
    end
    if opts.LeafColor then
        self._leafColor = typeof and typeof(opts.LeafColor) == "Color3" and opts.LeafColor or hexToColor3(opts.LeafColor)
    end

    -- Kích thước mặc định Width = 360, Length = 340
    local width = tonumber(opts.Width) or 360
    local length = tonumber(opts.Length) or 340
    local size = opts.Size or UDim2.new(0, width, 0, length)
    local position = opts.Position or UDim2.new(0.5, -math.floor(size.X.Offset / 2), 0.5, -math.floor(size.Y.Offset / 2))

    local toggleKey = opts.ToggleKey or "RightControl"
    if typeof and typeof(toggleKey) == "EnumItem" then
        toggleKey = toggleKey.Name
    end

    local useLoading = opts.Loading == true
    local loadingDuration = tonumber(opts.LoadingTime) or 1.1

    local rootGui = ensureRootGui(opts.Parent)

    local mainFrame = create("Frame", {
        Name = "MiKiLib_Window",
        Position = position,
        Size = size,
        Visible = not useLoading,
        ZIndex = 2,
        Parent = rootGui,
    })
    applyGlassSurface(mainFrame, {
        BgKey = "WindowBg",
        TransKey = "WindowTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 1.15,
        Radius = 18,
        LiquidSheet = true,
    })
    applyDropShadow(mainFrame, 18, 6)

    local setDragVisual = attachDragGlassMagnifier(mainFrame, 18, function(isDragging)
        local p = getPalette()
        if isDragging then
            tween(mainFrame, 0.16, { BackgroundTransparency = clamp((p.WindowTransparency or 0.24) - 0.10, 0.08, 0.85) })
        else
            tween(mainFrame, 0.28, { BackgroundTransparency = p.WindowTransparency or 0.24 })
        end
    end)

    local headerHeight = 42
    local header = create("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, headerHeight),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = mainFrame,
    })
    applyPadding(header, 5, 9, 5, 9)

    local emblem = create("Frame", {
        Size = UDim2.new(0, 24, 0, 24),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        BorderSizePixel = 0,
        ZIndex = 6,
        Parent = header,
    })
    applyGlassSurface(emblem, {
        BgKey = "LeafGreen",
        TransKey = function() return 0.20 end,
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.8,
        Radius = 8,
    })
    local leafDot = create("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.new(0, 8, 0, 8),
        BorderSizePixel = 0,
        ZIndex = 7,
        Parent = emblem,
    })
    applyCorner(leafDot, UDim.new(1, 0))
    bindTheme(leafDot, { BackgroundColor3 = "Droplet" })

    local titleLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 30, 0, 0),
        Size = UDim2.new(1, -116, 0, 16),
        Font = Enum.Font.GothamBold,
        Text = title,
        TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
        Parent = header,
    })
    bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

    local subLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 30, 0, 16),
        Size = UDim2.new(1, -116, 0, 14),
        Font = Enum.Font.Gotham,
        Text = subtitle,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
        Parent = header,
    })
    bindTheme(subLbl, { TextColor3 = "TextMuted" })

    local themeCycleOrder = self:GetThemes()
    local themeBtn = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -24, 0.5, 0),
        Size = UDim2.new(0, 56, 0, 20),
        Font = Enum.Font.GothamBold,
        Text = string.gsub(self._theme, " Glass", ""),
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
        ClipsDescendants = true,
        ZIndex = 6,
        Parent = header,
    })
    applyGlassSurface(themeBtn, {
        BgKey = "LeafGreen",
        TransKey = function() return 0.22 end,
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.8,
        Radius = UDim.new(1, 0),
    })
    bindTheme(themeBtn, { TextColor3 = "TextOnLeaf" })
    themeBtn.MouseButton1Click:Connect(function()
        local idx = 1
        for i, tName in ipairs(themeCycleOrder) do
            if tName == self._theme then
                idx = (i % #themeCycleOrder) + 1
                break
            end
        end
        self:SetTheme(themeCycleOrder[idx])
        triggerAutoSave()
    end)

    local minBtn = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.new(0, 20, 0, 20),
        Font = Enum.Font.GothamBold,
        Text = "–",
        TextSize = 12,
        AutoButtonColor = false,
        ClipsDescendants = true,
        ZIndex = 6,
        Parent = header,
    })
    applyGlassSurface(minBtn, {
        BgKey = "ControlBg",
        TransKey = "ControlTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.8,
        Radius = UDim.new(1, 0),
    })
    bindTheme(minBtn, { TextColor3 = "TextSecondary" })

    local headerDiv = create("Frame", {
        Position = UDim2.new(0, 10, 0, headerHeight),
        Size = UDim2.new(1, -20, 0, 1),
        BorderSizePixel = 0,
        ZIndex = 5,
        Parent = mainFrame,
    })
    bindTheme(headerDiv, {
        BackgroundColor3 = "Separator",
        BackgroundTransparency = "SeparatorTransparency",
    })

    local body = create("Frame", {
        Name = "Body",
        Position = UDim2.new(0, 0, 0, headerHeight + 1),
        Size = UDim2.new(1, 0, 1, -(headerHeight + 1)),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = mainFrame,
    })
    applyPadding(body, 7, 7, 7, 7)

    local sidebarWidth = clamp(math.floor(size.X.Offset * 0.28), 88, 150)

    local sidebarShell = create("Frame", {
        Name = "TabSidebarShell",
        Size = UDim2.new(0, sidebarWidth, 1, 0),
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = body,
    })
    local sidebarStroke = applyGlassSurface(sidebarShell, {
        BgKey = "SidebarBg",
        TransKey = "SidebarTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.9,
        Radius = 14,
    })

    local tabShimmer = create("Frame", {
        Name = "TabMotionShimmer",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.88,
        BorderSizePixel = 0,
        ZIndex = 6,
        Parent = sidebarShell,
    })
    applyCorner(tabShimmer, 14)
    local shimmerGrad = create("UIGradient", {
        Rotation = 125,
        Offset = Vector2.new(-0.4, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.96),
            NumberSequenceKeypoint.new(0.50, 0.25),
            NumberSequenceKeypoint.new(1.00, 0.96),
        }),
        Parent = tabShimmer,
    })
    bindTheme(shimmerGrad, nil, function(g, palette)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.0, palette.SpecularStart),
            ColorSequenceKeypoint.new(0.5, palette.LeafGreenBright),
            ColorSequenceKeypoint.new(1.0, palette.SpecularStart),
        })
    end)

    local tabSidebar = create("ScrollingFrame", {
        Name = "TabSidebar",
        Size = UDim2.new(1, 0, 1, -22),
        BackgroundTransparency = 1,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 2,
        BorderSizePixel = 0,
        ZIndex = 7,
        Parent = sidebarShell,
    })
    applyPadding(tabSidebar, 5, 5, 5, 5)
    local sidebarLayout = create("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
        Parent = tabSidebar,
    })

    local meterTrack = create("Frame", {
        AnchorPoint = Vector2.new(0.5, 1),
        Position = UDim2.new(0.5, 0, 1, -7),
        Size = UDim2.new(1, -12, 0, 4),
        BorderSizePixel = 0,
        ZIndex = 7,
        Parent = sidebarShell,
    })
    applyCorner(meterTrack, UDim.new(1, 0))
    bindTheme(meterTrack, {
        BackgroundColor3 = "SwitchTrackOff",
        BackgroundTransparency = "SwitchTrackOffTransparency",
    })

    local meterFill = create("Frame", {
        Size = UDim2.new(0.2, 0, 1, 0),
        BorderSizePixel = 0,
        ZIndex = 8,
        Parent = meterTrack,
    })
    applyCorner(meterFill, UDim.new(1, 0))
    bindTheme(meterFill, { BackgroundColor3 = "LeafGreen" })

    if RunService and RunService.Heartbeat then
        local lastLook, lastCamPos, phase = nil, nil, 0
        local conn = RunService.Heartbeat:Connect(function(dt)
            if not sidebarShell or not sidebarShell.Parent then return end
            local gameMotion = 0
            local cam = workspace and workspace.CurrentCamera
            if cam and cam.CFrame then
                local look = cam.CFrame.LookVector
                local pos = cam.CFrame.Position
                if lastLook then
                    gameMotion = gameMotion + clamp((look - lastLook).Magnitude * 16, 0, 1)
                end
                if lastCamPos then
                    gameMotion = gameMotion + clamp((pos - lastCamPos).Magnitude * 1.4, 0, 1)
                end
                lastLook = look
                lastCamPos = pos
            end
            if Players and Players.LocalPlayer and Players.LocalPlayer.Character then
                local root = Players.LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if root and root.AssemblyLinearVelocity then
                    gameMotion = gameMotion + clamp(root.AssemblyLinearVelocity.Magnitude / 20, 0, 1)
                end
            end

            MiKiLib._motionEnergy = math.max(0, (MiKiLib._motionEnergy or 0) - dt * 1.15)
            local simWave = MiKiLib._simGameMotion and (0.55 + 0.45 * math.abs(math.sin(phase * 0.7))) or 0
            local energy = clamp(math.max(gameMotion, simWave, MiKiLib._motionEnergy), 0, 1)

            phase = phase + dt * (1.8 + energy * 8.0)
            shimmerGrad.Offset = Vector2.new(math.sin(phase) * 0.75, math.cos(phase * 0.8) * 0.35)
            local flicker = 0.5 + 0.5 * math.sin(phase * 3.7) * math.cos(phase * 1.7)
            tabShimmer.BackgroundTransparency = clamp(0.90 - energy * (0.24 + flicker * 0.20), 0.42, 0.94)
            meterFill.Size = UDim2.new(clamp(0.10 + energy * 0.90, 0.10, 1), 0, 1, 0)

            local p = getPalette()
            sidebarStroke.Transparency = clamp(p.GlassStrokeTransparency - energy * (0.10 + flicker * 0.12), 0.08, 0.9)
        end)
        table.insert(MiKiLib._connections, conn)
    end

    local pagesContainer = create("Frame", {
        Name = "PagesContainer",
        Position = UDim2.new(0, sidebarWidth + 6, 0, 0),
        Size = UDim2.new(1, -(sidebarWidth + 6), 1, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        ZIndex = 5,
        Parent = body,
    })

    makeDraggable(header, mainFrame, function(newPos)
        pulseMotion(0.45)
        MiKiLib:SetCustomPreference("WindowPos", {
            XScale = newPos.X.Scale,
            XOffset = newPos.X.Offset,
            YScale = newPos.Y.Scale,
            YOffset = newPos.Y.Offset,
        })
        triggerAutoSave()
    end, setDragVisual)

    local minimized = false
    minBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        body.Visible = not minimized
        minBtn.Text = minimized and "+" or "–"
        tween(mainFrame, 0.26, {
            Size = minimized and UDim2.new(size.X.Scale, size.X.Offset, 0, headerHeight) or size,
        })
    end)

    local windowObj = {
        MainFrame = mainFrame,
        Tabs = {},
        ActiveTab = nil,
        IsReady = not useLoading,
        _onStyleChanged = function(newTheme)
            themeBtn.Text = string.gsub(newTheme, " Glass", "")
        end,
    }

    -- Hàm chạy màn hình Loading kính lỏng có thể gọi lại bất cứ lúc nào để test
    local loaderBusy = false
    function windowObj:PlayLoading(customSec, onDone)
        if loaderBusy then return end
        loaderBusy = true
        self.IsReady = false
        mainFrame.Visible = false

        local sec = tonumber(customSec) or loadingDuration
        local loaderFrame = create("Frame", {
            Name = "MiKiLib_LiquidLoader",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(0, 260, 0, 114),
            ZIndex = 80,
            Parent = rootGui,
        })
        applyGlassSurface(loaderFrame, {
            BgKey = "OverlayBg",
            TransKey = "OverlayTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 1.15,
            Radius = 18,
            LiquidSheet = true,
        })
        applyDropShadow(loaderFrame, 18, 5)
        applyPadding(loaderFrame, 12, 14, 12, 14)

        local loadTitle = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            Font = Enum.Font.GothamBold,
            Text = "Loading Liquid Glass...",
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 82,
            Parent = loaderFrame,
        })
        bindTheme(loadTitle, { TextColor3 = "TextPrimary" })

        local loadStatus = create("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 0, 0, 20),
            Size = UDim2.new(1, 0, 0, 14),
            Font = Enum.Font.Gotham,
            Text = "Initializing Liquid Glass surfaces...",
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 82,
            Parent = loaderFrame,
        })
        bindTheme(loadStatus, { TextColor3 = "TextMuted" })

        local pctLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, 0, 0, 0),
            Size = UDim2.new(0, 44, 0, 18),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "0%",
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 82,
            Parent = loaderFrame,
        })
        bindTheme(pctLbl, { TextColor3 = "LeafGreen" })

        local barBg = create("Frame", {
            AnchorPoint = Vector2.new(0, 1),
            Position = UDim2.new(0, 0, 1, -4),
            Size = UDim2.new(1, 0, 0, 8),
            BorderSizePixel = 0,
            ZIndex = 82,
            Parent = loaderFrame,
        })
        applyCorner(barBg, UDim.new(1, 0))
        bindTheme(barBg, {
            BackgroundColor3 = "SwitchTrackOff",
            BackgroundTransparency = "SwitchTrackOffTransparency",
        })

        local barFill = create("Frame", {
            Size = UDim2.new(0, 0, 1, 0),
            BorderSizePixel = 0,
            ZIndex = 83,
            Parent = barBg,
        })
        applyCorner(barFill, UDim.new(1, 0))
        bindTheme(barFill, { BackgroundColor3 = "LeafGreen" })

        spawnTask(function()
            local steps = 20
            local stepWait = sec / steps
            for i = 1, steps do
                local ratio = i / steps
                local pct = math.floor(ratio * 100 + 0.5)
                if pctLbl and pctLbl.Parent then pctLbl.Text = tostring(pct) .. "%" end
                if barFill and barFill.Parent then barFill.Size = UDim2.new(ratio, 0, 1, 0) end
                if loadStatus and loadStatus.Parent then
                    if pct < 40 then
                        loadStatus.Text = "Building Liquid Glass layers..."
                    elseif pct < 80 then
                        loadStatus.Text = "Preparing S1, S2, S3 & SaveSettings..."
                    else
                        loadStatus.Text = "Ready!"
                    end
                end
                waitTask(stepWait)
            end
            waitTask(0.10)
            if loaderFrame and loaderFrame.Parent then loaderFrame:Destroy() end
            if mainFrame and mainFrame.Parent then mainFrame.Visible = true end
            windowObj.IsReady = true
            loaderBusy = false
            if onDone then pcall(onDone, windowObj) end
            if opts.OnLoaded then pcall(opts.OnLoaded, windowObj) end
        end)
    end

    function windowObj:SetDimensions(newWidth, newLength)
        local w = tonumber(newWidth) or size.X.Offset
        local l = tonumber(newLength) or size.Y.Offset
        size = UDim2.new(0, w, 0, l)
        sidebarWidth = clamp(math.floor(w * 0.28), 88, 150)
        sidebarShell.Size = UDim2.new(0, sidebarWidth, 1, 0)
        pagesContainer.Position = UDim2.new(0, sidebarWidth + 6, 0, 0)
        pagesContainer.Size = UDim2.new(1, -(sidebarWidth + 6), 1, 0)
        MiKiLib:SetCustomPreference("WindowSize", { Width = w, Length = l })
        if not minimized then
            tween(mainFrame, 0.22, { Size = size })
        end
    end

    function windowObj:SelectTab(tabName, silent)
        local targetTab = nil
        for _, t in ipairs(self.Tabs) do
            if t.Name == tabName or tostring(t.Name) == tostring(tabName) then
                targetTab = t
                break
            end
        end
        if not targetTab then return false end

        self.ActiveTab = targetTab
        MiKiLib._activeTabName = targetTab.Name
        if not silent then
            pulseMotion(0.50)
            triggerAutoSave()
        end

        for _, t in ipairs(self.Tabs) do
            local isActive = (t == targetTab)
            t.Page.Visible = isActive
            if isActive then
                t.Page.CanvasPosition = Vector2.new(0, 0)
            end
            t._syncVisual(isActive)
        end
        if not silent and opts.OnTabChanged then
            opts.OnTabChanged(targetTab.Name)
        end
        return true
    end

    function windowObj:CreateTab(tabOpts)
        if type(tabOpts) == "string" then tabOpts = { Name = tabOpts } end
        tabOpts = tabOpts or {}
        local tabIndex = #self.Tabs + 1
        local tabName = tabOpts.Name or ("S" .. tostring(tabIndex))

        local tabBtn = create("TextButton", {
            Name = "TabBtn_" .. tostring(tabIndex) .. "_" .. tabName,
            Size = UDim2.new(1, 0, 0, 29),
            LayoutOrder = tabIndex,
            Text = "",
            AutoButtonColor = false,
            ClipsDescendants = true,
            ZIndex = 7,
            Parent = tabSidebar,
        })
        applyCorner(tabBtn, 10)
        applyPadding(tabBtn, 4, 6, 4, 6)

        local pillIndicator = create("Frame", {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.new(0, 5, 0, 5),
            BorderSizePixel = 0,
            ZIndex = 8,
            Parent = tabBtn,
        })
        applyCorner(pillIndicator, UDim.new(1, 0))
        bindTheme(pillIndicator, { BackgroundColor3 = "LeafGreen" })

        local tabLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 9, 0, 0),
            Size = UDim2.new(1, -9, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = tabName,
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
            Parent = tabBtn,
        })

        local tabStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 0.9,
            Transparency = 1,
            Parent = tabBtn,
        })

        local page = create("ScrollingFrame", {
            Name = "TabPage_" .. tostring(tabIndex) .. "_" .. tabName,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollBarThickness = 2,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 6,
            Parent = pagesContainer,
        })
        applyPadding(page, 1, 3, 6, 1)
        create("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 6),
            Parent = page,
        })

        local tabObj = {
            Name = tabName,
            Index = tabIndex,
            Button = tabBtn,
            Page = page,
            Sections = {},
        }

        function tabObj._syncVisual(isActive)
            local p = getPalette()
            pillIndicator.Size = isActive and UDim2.new(0, 6, 0, 6) or UDim2.new(0, 5, 0, 5)
            tabBtn.BackgroundColor3 = isActive and p.LeafGreen or p.ControlBg
            tabBtn.BackgroundTransparency = isActive and 0.22 or 0.78
            tabLbl.TextColor3 = isActive and p.TextOnLeaf or p.TextSecondary
            tabStroke.Color = isActive and p.LeafGreenBright or p.GlassStroke
            tabStroke.Transparency = isActive and 0.25 or 1
        end

        bindTheme(tabBtn, nil, function()
            tabObj._syncVisual(windowObj.ActiveTab == tabObj)
        end)

        tabBtn.MouseButton1Click:Connect(function()
            windowObj:SelectTab(tabName)
        end)

        function tabObj:CreateSection(secOpts)
            if type(secOpts) == "string" then secOpts = { Name = secOpts } end
            secOpts = secOpts or {}
            local secTitle = secOpts.Name or secOpts.Title or "Section"
            local secDesc = secOpts.Description

            local secCard = create("Frame", {
                Name = "Section_" .. secTitle,
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                LayoutOrder = #self.Sections + 1,
                ZIndex = 6,
                Parent = page,
            })
            applyGlassSurface(secCard, {
                BgKey = "PanelBg",
                TransKey = "PanelTransparency",
                StrokeKey = "GlassStroke",
                StrokeTransKey = "GlassStrokeTransparency",
                StrokeThickness = 0.9,
                Radius = 13,
            })
            applyPadding(secCard, 7, 7, 7, 7)
            create("UIListLayout", {
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 5),
                Parent = secCard,
            })

            local headerBox = create("Frame", {
                Size = UDim2.new(1, 0, 0, secDesc and 26 or 15),
                BackgroundTransparency = 1,
                LayoutOrder = 0,
                ZIndex = 7,
                Parent = secCard,
            })

            local secHeaderLbl = create("TextLabel", {
                BackgroundTransparency = 1,
                Size = UDim2.new(1, 0, 0, 15),
                Font = Enum.Font.GothamBold,
                Text = secTitle,
                TextSize = 10,
                TextTruncate = Enum.TextTruncate.AtEnd,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 7,
                Parent = headerBox,
            })
            bindTheme(secHeaderLbl, { TextColor3 = "LeafGreen" })

            if secDesc then
                local secDescLbl = create("TextLabel", {
                    BackgroundTransparency = 1,
                    Position = UDim2.new(0, 0, 0, 14),
                    Size = UDim2.new(1, 0, 0, 12),
                    Font = Enum.Font.Gotham,
                    Text = secDesc,
                    TextSize = 9,
                    TextTruncate = Enum.TextTruncate.AtEnd,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex = 7,
                    Parent = headerBox,
                })
                bindTheme(secDescLbl, { TextColor3 = "TextMuted" })
            end

            local sectionObj = {
                Name = secTitle,
                Instance = secCard,
            }
            attachSectionMethods(sectionObj, secCard)
            table.insert(self.Sections, sectionObj)
            return sectionObj
        end

        attachSectionMethods(tabObj, page)
        table.insert(self.Tabs, tabObj)
        tabSidebar.CanvasSize = UDim2.new(0, 0, 0, sidebarLayout.AbsoluteContentSize.Y + 14)

        if #self.Tabs == 1 then
            self:SelectTab(tabName, true)
        else
            tabObj._syncVisual(self.ActiveTab == tabObj)
        end
        return tabObj
    end

    function windowObj:AddTab(tabOpts)
        return self:CreateTab(tabOpts)
    end

    function windowObj:SetTheme(name) return MiKiLib:SetTheme(name) end
    function windowObj:SetLeafColor(col) return MiKiLib:SetLeafColor(col) end
    function windowObj:Toggle(visible)
        if visible == nil then
            mainFrame.Visible = not mainFrame.Visible
        else
            mainFrame.Visible = visible == true
        end
    end
    function windowObj:Destroy()
        if mainFrame and mainFrame.Parent then
            mainFrame:Destroy()
        end
    end

    -- Bộ phím tắt & nút test nhanh (mặc định bật để dễ test trên cả PC & Mobile/Delta)
    if opts.TestHotkeys ~= false then
        local testBar = create("Frame", {
            Name = "MiKiLib_TestHotkeyBar",
            AnchorPoint = Vector2.new(0, 1),
            Position = UDim2.new(0, 10, 1, -10),
            Size = UDim2.new(0, 256, 0, 28),
            ZIndex = 70,
            Parent = rootGui,
        })
        applyGlassSurface(testBar, {
            BgKey = "OverlayBg",
            TransKey = "OverlayTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 10,
        })
        applyPadding(testBar, 3, 4, 3, 4)
        create("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 3),
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent = testBar,
        })

        local function makeQuickBtn(labelText, onPress)
            local qb = create("TextButton", {
                Size = UDim2.new(0, 47, 1, 0),
                Font = Enum.Font.GothamBold,
                Text = labelText,
                TextSize = 8,
                AutoButtonColor = false,
                BorderSizePixel = 0,
                ZIndex = 72,
                Parent = testBar,
            })
            applyCorner(qb, 7)
            bindTheme(qb, {
                BackgroundColor3 = "ControlBg",
                BackgroundTransparency = 0.25,
                TextColor3 = "TextPrimary",
            })
            qb.MouseButton1Click:Connect(function()
                pulseMotion(0.30)
                if onPress then onPress() end
            end)
        end

        makeQuickBtn("UI [RC]", function()
            windowObj:Toggle()
        end)
        makeQuickBtn("Load [L]", function()
            windowObj:PlayLoading(0.8)
        end)
        makeQuickBtn("Col [C]", function()
            local idx = 1
            for i, tName in ipairs(themeCycleOrder) do
                if tName == self._theme then
                    idx = (i % #themeCycleOrder) + 1
                    break
                end
            end
            self:SetTheme(themeCycleOrder[idx])
        end)
        makeQuickBtn("Save [K]", function()
            local ok = self:SaveSettings("liquid glass.json")
            self:Notify({
                Title = "SaveSettings",
                Badge = ok and "Saved" or "Error",
                Heading = "liquid glass.json",
                Message = ok and "Đã lưu cấu hình thành công!" or "Lưu cấu hình thất bại.",
                Duration = 2.0,
            })
        end)
        makeQuickBtn("Load [J]", function()
            local ok, err = self:LoadSettings("liquid glass.json")
            self:Notify({
                Title = "LoadSettings",
                Badge = ok and "Loaded" or "Info",
                Heading = "liquid glass.json",
                Message = ok and "Đã tải lại cấu hình!" or tostring(err),
                Duration = 2.0,
            })
        end)

        if UserInputService then
            local hkConn = UserInputService.InputBegan:Connect(function(input, gp)
                if gp or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
                local kc = input.KeyCode.Name
                if kc == toggleKey then
                    if windowObj.IsReady then windowObj:Toggle() end
                elseif kc == "L" then
                    windowObj:PlayLoading(0.8)
                elseif kc == "C" then
                    local idx = 1
                    for i, tName in ipairs(themeCycleOrder) do
                        if tName == self._theme then
                            idx = (i % #themeCycleOrder) + 1
                            break
                        end
                    end
                    self:SetTheme(themeCycleOrder[idx])
                elseif kc == "K" then
                    self:SaveSettings("liquid glass.json")
                elseif kc == "J" then
                    self:LoadSettings("liquid glass.json")
                elseif kc == "M" then
                    self:SetSimGameMotion(not self:GetSimGameMotion())
                end
            end)
            table.insert(MiKiLib._connections, hkConn)
        end
    end

    if useLoading then
        windowObj:PlayLoading(loadingDuration)
    else
        mainFrame.Visible = true
        windowObj.IsReady = true
    end

    table.insert(self._windows, windowObj)
    return windowObj
end

function MiKiLib:Destroy()
    for _, conn in ipairs(self._connections) do
        if conn and conn.Disconnect then
            conn:Disconnect()
        end
    end
    self._connections = {}
    if self._rootGui and self._rootGui.Parent then
        self._rootGui:Destroy()
        self._rootGui = nil
    end
    self._windows = {}
    self._themeBindings = {}
    self._leafBindings = {}
    self._flags = {}
end

return MiKiLib
