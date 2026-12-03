--[[
    m.lua — MiKiLib · iOS 27 Liquid Glass ImGui (Complete Standalone Edition)
    Transparent · Organic · Fluid · Minimal
    Dùng làm ModuleScript hoặc loadstring trực tiếp.
]]

local MiKiLib = {
    Name = "MiKiLib",
    Style = "iOS 27 Liquid Glass · Glass Leaf",
    Version = "2.4.0",

    _theme = "Light",
    _leafColor = Color3.fromRGB(24, 189, 103), -- #18BD67
    _customLeafColor = nil,
    _windows = {},
    _themeBindings = {},
    _leafBindings = {},
    _flags = {},
    _pendingFlags = {},
    _pendingActiveTab = nil,
    _customPrefs = {},
    _savedSlots = {},
    _activeTabName = nil,
    _connections = {},
    _rootGui = nil,
    _notifyContainer = nil,
    _quickDock = nil,
    _saveFile = nil,
    _onChanged = nil,
    _suppressAutoSave = false,
    _loadedFromPersistence = false,
    _motionEnergy = 0.15,
    _simGameMotion = false,
    _themeOrder = { "Light", "Dark", "Emerald", "Ocean", "Sakura", "Sunset", "Cyber", "Ruby" },

    _persistence = {
        OnSave = nil,
        OnLoad = nil,
        OnDelete = nil,
        AttributePrefix = "MiKiLib_Slot_",
        AutoSave = true,
        AutoSaveSlot = "default",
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

local function pulseMotion(amount)
    MiKiLib._motionEnergy = math.min(1, (MiKiLib._motionEnergy or 0) + (amount or 0.35))
end

local function connectActivate(btn, fn)
    if not btn or type(fn) ~= "function" then
        return nil
    end
    pcall(function()
        btn.Active = true
    end)
    if btn.Activated and typeof and typeof(btn.Activated) == "RBXScriptSignal" then
        return btn.Activated:Connect(fn)
    elseif btn.MouseButton1Click then
        return btn.MouseButton1Click:Connect(fn)
    end
    return nil
end

local function findScrollingAncestor(inst)
    local node = inst
    while node do
        local ok, isScroll = pcall(function()
            return node:IsA("ScrollingFrame")
        end)
        if ok and isScroll then
            return node
        end
        node = node.Parent
    end
    return nil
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
-- 3. Theme Palettes (iOS 27 Liquid Glass + Multi-Color & Leaf Accent)
---------------------------------------------------------------------

local THEME_ACCENTS = {
    Light   = Color3.fromRGB(24, 189, 103),
    Dark    = Color3.fromRGB(24, 189, 103),
    Emerald = Color3.fromRGB(46, 224, 132),
    Ocean   = Color3.fromRGB(56, 189, 248),
    Sakura  = Color3.fromRGB(244, 114, 182),
    Sunset  = Color3.fromRGB(251, 146, 60),
    Cyber   = Color3.fromRGB(167, 139, 250),
    Ruby    = Color3.fromRGB(251, 113, 133),
}

local COLOR_THEME_PRESETS = {
    Emerald = {
        WindowBg = Color3.fromRGB(14, 34, 24),
        SidebarBg = Color3.fromRGB(16, 40, 28),
        PanelBg = Color3.fromRGB(20, 48, 34),
        ControlBg = Color3.fromRGB(28, 66, 46),
        ControlHoverBg = Color3.fromRGB(36, 86, 60),
        SpecularEnd = Color3.fromRGB(18, 46, 32),
        OverlayBg = Color3.fromRGB(18, 42, 30),
    },
    Ocean = {
        WindowBg = Color3.fromRGB(14, 26, 42),
        SidebarBg = Color3.fromRGB(16, 32, 50),
        PanelBg = Color3.fromRGB(20, 38, 60),
        ControlBg = Color3.fromRGB(28, 52, 80),
        ControlHoverBg = Color3.fromRGB(38, 68, 102),
        SpecularEnd = Color3.fromRGB(20, 42, 68),
        OverlayBg = Color3.fromRGB(18, 34, 54),
    },
    Sakura = {
        WindowBg = Color3.fromRGB(42, 18, 32),
        SidebarBg = Color3.fromRGB(48, 22, 38),
        PanelBg = Color3.fromRGB(56, 26, 44),
        ControlBg = Color3.fromRGB(72, 34, 56),
        ControlHoverBg = Color3.fromRGB(92, 44, 72),
        SpecularEnd = Color3.fromRGB(64, 28, 48),
        OverlayBg = Color3.fromRGB(48, 22, 36),
    },
    Sunset = {
        WindowBg = Color3.fromRGB(42, 22, 16),
        SidebarBg = Color3.fromRGB(48, 26, 18),
        PanelBg = Color3.fromRGB(58, 32, 22),
        ControlBg = Color3.fromRGB(74, 42, 28),
        ControlHoverBg = Color3.fromRGB(94, 54, 36),
        SpecularEnd = Color3.fromRGB(68, 36, 22),
        OverlayBg = Color3.fromRGB(50, 28, 20),
    },
    Cyber = {
        WindowBg = Color3.fromRGB(22, 16, 44),
        SidebarBg = Color3.fromRGB(26, 20, 52),
        PanelBg = Color3.fromRGB(32, 24, 64),
        ControlBg = Color3.fromRGB(44, 32, 84),
        ControlHoverBg = Color3.fromRGB(58, 42, 108),
        SpecularEnd = Color3.fromRGB(36, 26, 72),
        OverlayBg = Color3.fromRGB(28, 20, 56),
    },
    Ruby = {
        WindowBg = Color3.fromRGB(40, 14, 22),
        SidebarBg = Color3.fromRGB(48, 18, 28),
        PanelBg = Color3.fromRGB(58, 22, 34),
        ControlBg = Color3.fromRGB(74, 30, 44),
        ControlHoverBg = Color3.fromRGB(96, 40, 58),
        SpecularEnd = Color3.fromRGB(66, 24, 38),
        OverlayBg = Color3.fromRGB(50, 18, 28),
    },
}

local function buildPalette(themeName, leafColor)
    local defaultAccent = THEME_ACCENTS[themeName] or Color3.fromRGB(24, 189, 103)
    local leaf = leafColor or defaultAccent
    local leafBright = brightenColor(leaf, 0.16)
    local leafDeep = darkenColor(leaf, 0.22)

    local preset = COLOR_THEME_PRESETS[themeName]
    if preset then
        return {
            Name = themeName,
            WindowBg = preset.WindowBg,
            WindowTransparency = 0.28,
            SidebarBg = preset.SidebarBg,
            SidebarTransparency = 0.36,
            PanelBg = preset.PanelBg,
            PanelTransparency = 0.40,
            ControlBg = preset.ControlBg,
            ControlTransparency = 0.40,
            ControlHoverBg = preset.ControlHoverBg,
            ControlHoverTransparency = 0.22,
            GlassStroke = Color3.fromRGB(245, 250, 255),
            GlassStrokeTransparency = 0.40,
            AccentStroke = leafBright,
            AccentStrokeTransparency = 0.24,
            ShadowColor = Color3.fromRGB(0, 0, 0),
            ShadowTransparency = 0.48,
            SpecularStart = Color3.fromRGB(255, 255, 255),
            SpecularEnd = preset.SpecularEnd,
            CausticColor = leafBright,
            LeafGreen = leaf,
            LeafGreenBright = leafBright,
            LeafDeep = leafDeep,
            LeafSoft = leaf,
            LeafSoftTransparency = 0.72,
            TextPrimary = Color3.fromRGB(246, 250, 255),
            TextSecondary = Color3.fromRGB(205, 218, 232),
            TextMuted = Color3.fromRGB(148, 168, 186),
            TextOnLeaf = Color3.fromRGB(255, 255, 255),
            SwitchTrackOff = preset.ControlBg,
            SwitchTrackOffTransparency = 0.32,
            Droplet = Color3.fromRGB(255, 255, 255),
            Separator = leafBright,
            SeparatorTransparency = 0.60,
            OverlayBg = preset.OverlayBg,
            OverlayTransparency = 0.16,
        }
    end

    if themeName == "Dark" then
        return {
            Name = "Dark",
            WindowBg = Color3.fromRGB(18, 28, 24),
            WindowTransparency = 0.34,
            SidebarBg = Color3.fromRGB(22, 34, 29),
            SidebarTransparency = 0.42,
            PanelBg = Color3.fromRGB(28, 42, 36),
            PanelTransparency = 0.46,
            ControlBg = Color3.fromRGB(38, 56, 48),
            ControlTransparency = 0.48,
            ControlHoverBg = Color3.fromRGB(48, 72, 61),
            ControlHoverTransparency = 0.28,
            GlassStroke = Color3.fromRGB(238, 255, 246),
            GlassStrokeTransparency = 0.48,
            AccentStroke = leafBright,
            AccentStrokeTransparency = 0.32,
            ShadowColor = Color3.fromRGB(0, 0, 0),
            ShadowTransparency = 0.56,
            SpecularStart = Color3.fromRGB(240, 255, 247),
            SpecularEnd = Color3.fromRGB(20, 34, 28),
            CausticColor = leafBright,
            LeafGreen = leaf,
            LeafGreenBright = leafBright,
            LeafDeep = leafDeep,
            LeafSoft = leaf,
            LeafSoftTransparency = 0.76,
            TextPrimary = Color3.fromRGB(244, 252, 248),
            TextSecondary = Color3.fromRGB(189, 216, 202),
            TextMuted = Color3.fromRGB(130, 166, 148),
            TextOnLeaf = Color3.fromRGB(237, 255, 245),
            SwitchTrackOff = Color3.fromRGB(48, 68, 58),
            SwitchTrackOffTransparency = 0.35,
            Droplet = Color3.fromRGB(252, 255, 254),
            Separator = Color3.fromRGB(130, 185, 155),
            SeparatorTransparency = 0.62,
            OverlayBg = Color3.fromRGB(22, 34, 29),
            OverlayTransparency = 0.20,
        }
    end

    return {
        Name = "Light",
        WindowBg = Color3.fromRGB(248, 254, 251),
        WindowTransparency = 0.32,
        SidebarBg = Color3.fromRGB(242, 252, 247),
        SidebarTransparency = 0.40,
        PanelBg = Color3.fromRGB(255, 255, 255),
        PanelTransparency = 0.44,
        ControlBg = Color3.fromRGB(255, 255, 255),
        ControlTransparency = 0.46,
        ControlHoverBg = Color3.fromRGB(235, 253, 243),
        ControlHoverTransparency = 0.24,
        GlassStroke = Color3.fromRGB(255, 255, 255),
        GlassStrokeTransparency = 0.18,
        AccentStroke = leafBright,
        AccentStrokeTransparency = 0.25,
        ShadowColor = Color3.fromRGB(10, 38, 22),
        ShadowTransparency = 0.82,
        SpecularStart = Color3.fromRGB(255, 255, 255),
        SpecularEnd = Color3.fromRGB(205, 248, 224),
        CausticColor = leafBright,
        LeafGreen = leaf,
        LeafGreenBright = leafBright,
        LeafDeep = leafDeep,
        LeafSoft = leaf,
        LeafSoftTransparency = 0.80,
        TextPrimary = Color3.fromRGB(11, 25, 18),
        TextSecondary = Color3.fromRGB(46, 73, 59),
        TextMuted = Color3.fromRGB(86, 115, 100),
        TextOnLeaf = Color3.fromRGB(7, 40, 22),
        SwitchTrackOff = Color3.fromRGB(168, 198, 182),
        SwitchTrackOffTransparency = 0.34,
        Droplet = Color3.fromRGB(255, 255, 255),
        Separator = Color3.fromRGB(118, 168, 142),
        SeparatorTransparency = 0.56,
        OverlayBg = Color3.fromRGB(252, 255, 254),
        OverlayTransparency = 0.18,
    }
end

local function getPalette()
    return buildPalette(MiKiLib._theme, MiKiLib._leafColor)
end

---------------------------------------------------------------------
-- 4. UI Builders, iOS 27 Liquid Glass Surface & Theme Binding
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
        BackgroundTransparency = 0.78,
        BorderSizePixel = 0,
        ZIndex = (baseZ or 2) + 1,
        Parent = frame,
    })
    applyCorner(sheet, radius or 16)

    local grad = create("UIGradient", {
        Rotation = 130,
        Offset = Vector2.new(-0.18, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.22),
            NumberSequenceKeypoint.new(0.28, 0.85),
            NumberSequenceKeypoint.new(0.55, 0.58),
            NumberSequenceKeypoint.new(0.82, 0.88),
            NumberSequenceKeypoint.new(1.00, 0.32),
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
        Position = UDim2.new(0.06, 0, 0, 1),
        Size = UDim2.new(0.88, 0, 0, 2),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.25,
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
            Thickness = opts.StrokeThickness or 1.0,
            Parent = frame,
        })
        bindTheme(stroke, {
            Color = opts.StrokeKey or "GlassStroke",
            Transparency = opts.StrokeTransKey or "GlassStrokeTransparency",
        })

        create("UIGradient", {
            Rotation = 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.12),
                NumberSequenceKeypoint.new(0.5, 0.58),
                NumberSequenceKeypoint.new(1, 0.20),
            }),
            Parent = stroke,
        })
    end

    if opts.Specular ~= false then
        local grad = create("UIGradient", {
            Rotation = opts.SpecularRotation or 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.08),
                NumberSequenceKeypoint.new(0.5, 0.28),
                NumberSequenceKeypoint.new(1, 0.42),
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
        BackgroundTransparency = 0.62,
        BorderSizePixel = 0,
        ZIndex = baseZ or 9,
        Parent = parent,
    })
    applyCorner(lens, radius or UDim.new(1, 0))

    local grad = create("UIGradient", {
        Rotation = 125,
        Offset = Vector2.new(-0.2, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.25),
            NumberSequenceKeypoint.new(0.50, 0.45),
            NumberSequenceKeypoint.new(1.00, 0.30),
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
        BackgroundTransparency = 0.22,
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
        Position = UDim2.new(0.5, 0, 0.5, 2),
        Size = UDim2.new(1, sp, 1, sp),
        BorderSizePixel = 0,
        ZIndex = baseZ,
        Parent = parent,
    })
    applyCorner(nearShadow, r + math.floor(sp * 0.5))
    bindTheme(nearShadow, {
        BackgroundColor3 = "ShadowColor",
        BackgroundTransparency = function(p)
            return clamp((p.ShadowTransparency or 0.82) + 0.04, 0.15, 0.97)
        end,
    })

    return nearShadow
end

local function attachGlassDepth(parent, baseZ, insetX)
    local ix = insetX or 6
    local z = baseZ or 7

    local topRim = create("Frame", {
        Name = "TopDepthRim",
        Position = UDim2.new(0, ix, 0, 1),
        Size = UDim2.new(1, -(ix * 2), 0, 1),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.32,
        BorderSizePixel = 0,
        ZIndex = z,
        Parent = parent,
    })
    applyCorner(topRim, UDim.new(1, 0))

    local bottomBevel = create("Frame", {
        Name = "BottomDepthBevel",
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, ix, 1, -1),
        Size = UDim2.new(1, -(ix * 2), 0, 2),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.84,
        BorderSizePixel = 0,
        ZIndex = z,
        Parent = parent,
    })
    applyCorner(bottomBevel, UDim.new(1, 0))

    bindTheme(topRim, nil, function(rim, p)
        rim.BackgroundColor3 = p.SpecularStart
        rim.BackgroundTransparency = p.Name == "Light" and 0.24 or 0.52
    end)
    bindTheme(bottomBevel, nil, function(bev, p)
        bev.BackgroundColor3 = p.ShadowColor
        bev.BackgroundTransparency = p.Name == "Light" and 0.88 or 0.68
    end)

    return topRim, bottomBevel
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
        syncVisual(0.10)
    end)

    btn.MouseButton1Up:Connect(function()
        isPressed = false
        syncVisual(0.18)
    end)

    if onActivate then
        connectActivate(btn, onActivate)
    end

    return syncVisual
end

local function makeDraggable(dragHandle, targetFrame, onMoved)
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
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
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

local function getGuiParent()
    if Players and Players.LocalPlayer then
        local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if playerGui then
            return playerGui
        end
        local ok, waited = pcall(function()
            return Players.LocalPlayer:WaitForChild("PlayerGui", 3)
        end)
        if ok and waited then
            return waited
        end
    end
    return getService("CoreGui")
end

local function ensureRootGui(customParent)
    if MiKiLib._rootGui and MiKiLib._rootGui.Parent then
        return MiKiLib._rootGui
    end
    local parent = customParent or getGuiParent()
    local gui = create("ScreenGui", {
        Name = "MiKiLib_LiquidGlass",
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        Parent = parent,
    })
    MiKiLib._rootGui = gui
    return gui
end

---------------------------------------------------------------------
-- 5. Theme, Leaf Color & SaveSettings System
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

function MiKiLib:GetThemes()
    local list = {}
    for i, name in ipairs(self._themeOrder) do
        list[i] = name
    end
    return list
end

function MiKiLib:GetTheme()
    return self._theme
end

function MiKiLib:SetTheme(themeName, keepCustomLeaf)
    if not THEME_ACCENTS[themeName] then
        return false
    end
    self._theme = themeName
    if not keepCustomLeaf then
        self._customLeafColor = nil
        self._leafColor = THEME_ACCENTS[themeName]
        for _, fn in ipairs(self._leafBindings) do
            pcall(fn, self._leafColor, colorToHex(self._leafColor))
        end
    end
    refreshAllBoundStyles(true)
    return true
end

function MiKiLib:CycleTheme()
    local idx = 1
    for i, name in ipairs(self._themeOrder) do
        if name == self._theme then
            idx = i
            break
        end
    end
    local nextTheme = self._themeOrder[(idx % #self._themeOrder) + 1]
    self:SetTheme(nextTheme, false)
    if not self._suppressAutoSave and self._persistence.AutoSave then
        self:SaveSettings(self._persistence.AutoSaveSlot or "default")
    end
    return nextTheme
end

function MiKiLib:GetLeafColor()
    return self._leafColor
end

function MiKiLib:SetLeafColor(colorOrHex, isCustom)
    local c = typeof and typeof(colorOrHex) == "Color3" and colorOrHex or hexToColor3(colorOrHex)
    self._leafColor = c
    if isCustom ~= nil then
        self._customLeafColor = isCustom and c or nil
    end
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

function MiKiLib:SetOnChanged(fn)
    self._onChanged = type(fn) == "function" and fn or nil
end

function MiKiLib:SetAutoSave(enabled, slot)
    self._persistence.AutoSave = enabled == true
    if type(slot) == "string" and slot ~= "" then
        self._persistence.AutoSaveSlot = slot
    end
    if self.SaveSettingsModule then
        self.SaveSettingsModule.AutoSave = self._persistence.AutoSave
        self.SaveSettingsModule.CurrentSlot = self._persistence.AutoSaveSlot
    end
end

function MiKiLib:SetSaveFile(saveFile, autoSave)
    self._saveFile = saveFile
    if autoSave ~= nil then
        self:SetAutoSave(autoSave)
    end
    if saveFile then
        self:LoadSettings(self._persistence.AutoSaveSlot or "default", true)
    end
    return saveFile ~= nil
end

function MiKiLib:SetSaveAdapter(saveFile, autoSave)
    return self:SetSaveFile(saveFile, autoSave)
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
        self:SetAutoSave(opts.AutoSave == true)
    end
    if type(opts.AutoSaveSlot) == "string" and opts.AutoSaveSlot ~= "" then
        self._persistence.AutoSaveSlot = opts.AutoSaveSlot
    end
    if opts.SaveFile ~= nil then
        self:SetSaveFile(opts.SaveFile, opts.AutoSave)
    end
end

local function triggerAutoSave()
    if MiKiLib._suppressAutoSave then
        return
    end
    if type(MiKiLib._onChanged) == "function" then
        pcall(MiKiLib._onChanged)
    end
    if MiKiLib._persistence.AutoSave then
        local slot = MiKiLib._persistence.AutoSaveSlot or "default"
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
    if type(self._pendingFlags) == "table" then
        for flag, val in pairs(self._pendingFlags) do
            out[flag] = val
        end
    end
    for flag, item in pairs(self._flags) do
        if item and item.Serialize then
            out[flag] = item:Serialize()
        end
    end
    return out
end

function MiKiLib:ExportSettingsTable()
    return {
        Version = self.Version,
        Theme = self._theme,
        LeafHex = colorToHex(self._leafColor),
        ActiveTab = self._activeTabName,
        Preferences = self._customPrefs,
        Flags = self:GetFlagsTable(),
    }
end

function MiKiLib:ExportSettings()
    return jsonEncode(self:ExportSettingsTable())
end

function MiKiLib:ApplyFlags(flags, silent)
    if type(flags) ~= "table" then
        return false
    end
    local prevSuppress = self._suppressAutoSave
    self._suppressAutoSave = true
    local ok, err = pcall(function()
        for flag, rawValue in pairs(flags) do
            local item = self._flags[flag]
            if item and item.Deserialize then
                item:Deserialize(rawValue, silent)
                self._pendingFlags[flag] = nil
            elseif type(flag) == "string" then
                self._pendingFlags[flag] = rawValue
            end
        end
    end)
    self._suppressAutoSave = prevSuppress
    return ok, err
end

function MiKiLib:ImportSettingsTable(data, silent)
    if type(data) ~= "table" then
        return false, "Invalid settings table"
    end

    local prevSuppress = self._suppressAutoSave
    self._suppressAutoSave = true

    local ok, err = pcall(function()
        local targetTheme = data.Theme
        if type(targetTheme) == "string" and THEME_ACCENTS[targetTheme] then
            self:SetTheme(targetTheme, false)
        end
        if type(data.LeafHex) == "string" and data.LeafHex ~= "" then
            local themeAccentHex = colorToHex(THEME_ACCENTS[self._theme] or Color3.fromRGB(24, 189, 103))
            local isCustom = string.upper(data.LeafHex) ~= string.upper(themeAccentHex)
            self:SetLeafColor(data.LeafHex, isCustom)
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
            end
        end

        local flagsTbl = type(data.Flags) == "table" and data.Flags or nil
        if not flagsTbl then
            flagsTbl = {}
            local reserved = {
                Version = true, Theme = true, LeafHex = true,
                ActiveTab = true, Preferences = true, Flags = true,
            }
            for k, v in pairs(data) do
                if type(k) == "string" and not reserved[k] then
                    flagsTbl[k] = v
                end
            end
        end
        for flag, rawValue in pairs(flagsTbl) do
            local item = self._flags[flag]
            if item and item.Deserialize then
                item:Deserialize(rawValue, silent)
                self._pendingFlags[flag] = nil
            else
                self._pendingFlags[flag] = rawValue
            end
        end

        if type(data.ActiveTab) == "string" and data.ActiveTab ~= "" then
            self._activeTabName = data.ActiveTab
            self._pendingActiveTab = data.ActiveTab
            for _, win in ipairs(self._windows) do
                if win.SelectTab then
                    win:SelectTab(data.ActiveTab, true)
                end
            end
        end
    end)

    self._suppressAutoSave = prevSuppress
    if not ok then
        return false, tostring(err)
    end
    self._loadedFromPersistence = true
    return true, nil
end

function MiKiLib:ImportSettings(jsonStrOrTable, silent)
    if type(jsonStrOrTable) == "table" then
        return self:ImportSettingsTable(jsonStrOrTable, silent)
    end
    local data, err = jsonDecode(jsonStrOrTable)
    if type(data) ~= "table" then
        return false, err or "Invalid settings JSON"
    end
    return self:ImportSettingsTable(data, silent)
end

function MiKiLib:SaveSettings(slotName)
    local slot = tostring(slotName or "default")
    local payloadTbl = self:ExportSettingsTable()
    local jsonStr = jsonEncode(payloadTbl)
    self._savedSlots[slot] = jsonStr

    local sf = self._saveFile
    if sf then
        if type(sf.Write) == "function" then
            local ok, res = pcall(function()
                return sf:Write(payloadTbl)
            end)
            if not ok then
                return false, tostring(res)
            elseif res == false then
                return false, "SaveFile:Write returned false"
            end
        elseif type(sf.Save) == "function" then
            local ok, res = pcall(function()
                return sf:Save(payloadTbl)
            end)
            if not ok then
                return false, tostring(res)
            end
        end
    end

    if type(self._persistence.OnSave) == "function" then
        local ok, err = pcall(self._persistence.OnSave, slot, jsonStr)
        if not ok then
            return false, tostring(err)
        end
    elseif not sf and Players and Players.LocalPlayer and Players.LocalPlayer.SetAttribute then
        pcall(function()
            Players.LocalPlayer:SetAttribute(self._persistence.AttributePrefix .. slot, jsonStr)
        end)
    end

    return true, jsonStr
end

function MiKiLib:LoadSettings(slotName, silent)
    local slot = tostring(slotName or "default")
    local sf = self._saveFile

    if sf then
        local loaded = nil
        if type(sf.Read) == "function" then
            local ok, res = pcall(function()
                return sf:Read()
            end)
            if ok then loaded = res end
        elseif type(sf.Load) == "function" then
            local ok, res = pcall(function()
                return sf:Load(slot)
            end)
            if ok then loaded = res end
        end

        if type(loaded) == "table" and next(loaded) ~= nil then
            return self:ImportSettingsTable(loaded, silent)
        elseif type(loaded) == "string" and loaded ~= "" then
            return self:ImportSettings(loaded, silent)
        end
    end

    local jsonStr = nil
    if type(self._persistence.OnLoad) == "function" then
        local ok, loaded = pcall(self._persistence.OnLoad, slot)
        if ok and type(loaded) == "string" and loaded ~= "" then
            jsonStr = loaded
        elseif ok and type(loaded) == "table" and next(loaded) ~= nil then
            return self:ImportSettingsTable(loaded, silent)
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
        return false, "No saved data in slot '" .. slot .. "'"
    end

    return self:ImportSettings(jsonStr, silent)
end

function MiKiLib:DeleteSlot(slotName)
    local slot = tostring(slotName or "default")
    self._savedSlots[slot] = nil

    if self._saveFile and type(self._saveFile.Delete) == "function" then
        pcall(function()
            self._saveFile:Delete()
        end)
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
    Prefix = "MiKiLib_Slot_",
    CurrentSlot = "default",
    AutoSave = true,
    Save = function(self, slot)
        return MiKiLib:SaveSettings(slot or self.CurrentSlot)
    end,
    Load = function(self, slot, silent)
        return MiKiLib:LoadSettings(slot or self.CurrentSlot, silent)
    end,
    Delete = function(self, slot)
        return MiKiLib:DeleteSlot(slot or self.CurrentSlot)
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
-- 7. Controls (Cố định chiều cao từng hàng để kéo không ảnh hưởng
--    mục bên dưới, nút không tràn viền)
---------------------------------------------------------------------

local function registerFlag(flag, api)
    if type(flag) == "string" and flag ~= "" then
        MiKiLib._flags[flag] = api
        local pending = MiKiLib._pendingFlags and MiKiLib._pendingFlags[flag]
        if pending ~= nil and api.Deserialize then
            local prevSuppress = MiKiLib._suppressAutoSave
            MiKiLib._suppressAutoSave = true
            pcall(function()
                api:Deserialize(pending, true)
            end)
            MiKiLib._suppressAutoSave = prevSuppress
            MiKiLib._pendingFlags[flag] = nil
        end
    end
end

local function createControlRow(container, height, order)
    local h = height or 38
    local row = create("Frame", {
        Name = "ControlRow",
        Size = UDim2.new(1, 0, 0, h),
        LayoutOrder = order or 1,
        ClipsDescendants = false,
        ZIndex = 6,
        Parent = container,
    })
    applyGlassSurface(row, {
        BgKey = "ControlBg",
        TransKey = "ControlTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 0.9,
        Radius = 13,
    })
    attachGlassDepth(row, 7, 8)
    applyPadding(row, 6, 9, 6, 9)
    return row
end

local function attachSectionMethods(target, container, onLayoutUpdate)
    local nextOrder = 0
    local childOrder = {}
    local childHeights = {}
    local function getOrder()
        nextOrder = nextOrder + 1
        return nextOrder
    end

    local function notifyLayout()
        if type(onLayoutUpdate) == "function" then
            local total = 0
            local count = 0
            for inst, h in pairs(childHeights) do
                if inst and inst.Parent == container then
                    total = total + (h or 0)
                    count = count + 1
                else
                    childHeights[inst] = nil
                    childOrder[inst] = nil
                end
            end
            if count > 1 then
                total = total + (count - 1) * 5
            end
            onLayoutUpdate(total)
        end
    end

    local function trackHeight(inst, h)
        if inst then
            childHeights[inst] = h
            notifyLayout()
        end
    end

    local pageScroll = findScrollingAncestor(container)
    local function lockScroll(locked)
        if pageScroll then
            pcall(function()
                pageScroll.ScrollingEnabled = not locked
            end)
        end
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
            StrokeTransKey = isLeaf and function() return 0.18 end or "GlassStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        attachGlassDepth(btn, 7, 7)
        applyPadding(btn, 5, 9, 5, 9)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -20, 0, desc and 14 or 24),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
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
                ZIndex = 8,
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
            ZIndex = 8,
            Parent = btn,
        })
        bindTheme(iconLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "LeafGreen" })

        if isLeaf then
            btn.MouseEnter:Connect(function()
                tween(btn, 0.18, { BackgroundTransparency = 0.08 })
            end)
            btn.MouseLeave:Connect(function()
                tween(btn, 0.22, { BackgroundTransparency = 0.20 })
            end)
            btn.MouseButton1Down:Connect(function()
                tween(btn, 0.08, { BackgroundTransparency = 0.04 })
            end)
            btn.MouseButton1Up:Connect(function()
                tween(btn, 0.16, { BackgroundTransparency = 0.16 })
            end)
            connectActivate(btn, function()
                pulseMotion(0.25)
                if callback then callback() end
            end)
        else
            attachInteractiveGlass(btn, "ControlBg", "ControlTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
                if callback then callback() end
            end)
        end

        trackHeight(btn, height)

        local api = { Instance = btn }
        function api:SetText(newText) titleLbl.Text = tostring(newText) end
        function api:Fire() if callback then callback() end end
        return api
    end

    -- Switch (Cố định vị trí/chiều cao hàng, không đổi kích thước làm xô mục dưới)
    function target:AddSwitch(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Enable Feature"
        local desc = opts.Description
        local state = opts.Default == true
        local callback = opts.Callback
        local flag = opts.Flag

        local height = desc and 46 or 36
        local row = createControlRow(container, height, getOrder())
        trackHeight(row, height)

        local clickZone = create("TextButton", {
            Size = UDim2.new(1, -52, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            ZIndex = 7,
            Parent = row,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, -54, 0, desc and 14 or 24),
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
                Size = UDim2.new(1, -54, 0, 12),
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
                lockScroll(true)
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
                    lockScroll(false)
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

        connectActivate(clickZone, function()
            api:Set(not state, false)
        end)

        registerFlag(flag, api)
        return api
    end

    -- Toggle (Alias đồng bộ với Switch cho các script gọi AddToggle)
    function target:AddToggle(opts)
        return self:AddSwitch(opts)
    end

    -- Slider (Cố định chiều cao hàng, hỗ trợ Segments 2..10, khóa cuộn khi kéo)
    function target:AddSlider(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Glass Slider"
        local minVal = opts.Min or 0
        local maxVal = opts.Max or 100
        local step = opts.Step or opts.Increment or 1
        local suffix = opts.Suffix or ""
        local segments = opts.Segments and clamp(math.floor(tonumber(opts.Segments) or 0), 2, 10) or 0
        if segments > 0 and opts.Step == nil and opts.Increment == nil and maxVal > minVal then
            step = (maxVal - minVal) / (segments - 1)
        end
        local value = clamp(roundToStep(opts.Default or minVal, step), minVal, maxVal)
        local callback = opts.Callback
        local flag = opts.Flag

        local row = createControlRow(container, 48, getOrder())
        trackHeight(row, 48)
        trackHeight(row, 48)

        local topRow = create("Frame", {
            Size = UDim2.new(1, 0, 0, 15),
            BackgroundTransparency = 1,
            ZIndex = 7,
            Parent = row,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.70, 0, 1, 0),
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
            Size = UDim2.new(0.30, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = formatNumber(value, step) .. suffix,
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

        local fill = create("Frame", {
            Size = UDim2.new(0, 0, 1, 0),
            BorderSizePixel = 0,
            ZIndex = 8,
            Parent = track,
        })
        applyCorner(fill, UDim.new(1, 0))
        bindTheme(fill, { BackgroundColor3 = "LeafGreen" })

        if segments >= 2 then
            local dotsHolder = create("Frame", {
                Name = "SegmentDots",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                ZIndex = 8,
                Parent = track,
            })
            for i = 1, segments do
                local ratioPos = (i - 1) / (segments - 1)
                local dot = create("Frame", {
                    Name = "SegmentDot_" .. tostring(i),
                    AnchorPoint = Vector2.new(0.5, 0.5),
                    Position = UDim2.new(ratioPos, 0, 0.5, 0),
                    Size = UDim2.new(0, 4, 0, 4),
                    BackgroundTransparency = 0.25,
                    BorderSizePixel = 0,
                    ZIndex = 9,
                    Parent = dotsHolder,
                })
                applyCorner(dot, UDim.new(1, 0))
                bindTheme(dot, { BackgroundColor3 = "GlassStroke" })
            end
        end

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

        local function setSliderLensActive(active, ratio)
            knobGrad.Offset = Vector2.new((ratio - 0.5) * 0.65, active and -0.1 or 0)
            tween(knob, 0.12, { BackgroundTransparency = active and 0.42 or 0.22 })
            tween(knobMeniscus, 0.12, { BackgroundTransparency = active and 0.12 or 0.22 })
        end

        local function renderSlider(animate, isDragging)
            local ratio = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
            valBadge.Text = formatNumber(value, step) .. suffix
            knobGrad.Offset = Vector2.new((ratio - 0.5) * 0.65, isDragging and -0.1 or 0)
            if animate then
                tween(fill, 0.08, { Size = UDim2.new(ratio, 0, 1, 0) })
                tween(knob, 0.08, { Position = UDim2.new(ratio, 0, 0.5, 0) })
            else
                fill.Size = UDim2.new(ratio, 0, 1, 0)
                knob.Position = UDim2.new(ratio, 0, 0.5, 0)
            end
        end

        renderSlider(false, false)

        local api = { Instance = row, Flag = flag }

        function api:Set(newVal, silent)
            value = clamp(roundToStep(tonumber(newVal) or minVal, step), minVal, maxVal)
            renderSlider(true, false)
            if not silent then
                if callback then callback(value) end
                triggerAutoSave()
            end
        end

        function api:Get() return value end
        function api:Serialize() return value end
        function api:Deserialize(raw, silent)
            if type(raw) == "number" then self:Set(raw, silent) end
        end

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
                lockScroll(true)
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
                    lockScroll(false)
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

    -- Dropdown (Single & Multi, có chiều sâu kính lỏng, cuộn khi dài, fix chạm/click)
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
        local openSeq = 0

        local wrapper = create("Frame", {
            Name = "GlassDropdown_" .. text,
            Size = UDim2.new(1, 0, 0, 35),
            BackgroundTransparency = 1,
            ClipsDescendants = true,
            LayoutOrder = getOrder(),
            ZIndex = 7,
            Parent = container,
        })
        trackHeight(wrapper, 35)

        local headerBtn = create("TextButton", {
            Size = UDim2.new(1, 0, 0, 35),
            Text = "",
            AutoButtonColor = false,
            ClipsDescendants = true,
            Active = true,
            ZIndex = 8,
            Parent = wrapper,
        })
        applyGlassSurface(headerBtn, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        attachGlassDepth(headerBtn, 9, 7)
        applyPadding(headerBtn, 5, 9, 5, 9)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.45, 0, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 10,
            Parent = headerBtn,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valueLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -17, 0.5, 0),
            Size = UDim2.new(0.52, -17, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "",
            TextSize = 10,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 10,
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
            ZIndex = 10,
            Parent = headerBtn,
        })
        bindTheme(chevron, { TextColor3 = "TextSecondary" })

        local listFrame = create("Frame", {
            Position = UDim2.new(0, 0, 0, 39),
            Size = UDim2.new(1, 0, 0, 0),
            ClipsDescendants = true,
            Visible = false,
            ZIndex = 16,
            Parent = wrapper,
        })
        applyGlassSurface(listFrame, {
            BgKey = "OverlayBg",
            TransKey = "OverlayTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        attachGlassDepth(listFrame, 17, 6)
        applyPadding(listFrame, 4, 4, 4, 4)

        local optionsScroll = create("ScrollingFrame", {
            Name = "DropdownScroll",
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ScrollBarThickness = 0,
            BorderSizePixel = 0,
            ZIndex = 17,
            Parent = listFrame,
        })
        create("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 3),
            Parent = optionsScroll,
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
        local setOpen

        local function rebuildOptions()
            for _, b in ipairs(optionButtons) do b:Destroy() end
            optionButtons = {}

            for i, opt in ipairs(options) do
                local isOptHover = false
                local optBtn = create("TextButton", {
                    Size = UDim2.new(1, 0, 0, 26),
                    LayoutOrder = i,
                    Text = "",
                    AutoButtonColor = false,
                    ClipsDescendants = true,
                    Active = true,
                    ZIndex = 18,
                    Parent = optionsScroll,
                })
                applyCorner(optBtn, 9)
                applyPadding(optBtn, 2, 8, 2, 8)

                local optGrad = create("UIGradient", {
                    Rotation = 135,
                    Parent = optBtn,
                })
                local optStroke = create("UIStroke", {
                    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
                    Thickness = 1.0,
                    Parent = optBtn,
                })
                local optRim = create("Frame", {
                    Name = "OptDepthRim",
                    Position = UDim2.new(0, 6, 0, 1),
                    Size = UDim2.new(1, -12, 0, 1),
                    BackgroundColor3 = Color3.fromRGB(255, 255, 255),
                    BackgroundTransparency = 0.45,
                    BorderSizePixel = 0,
                    ZIndex = 19,
                    Parent = optBtn,
                })
                applyCorner(optRim, UDim.new(1, 0))

                local lbl = create("TextLabel", {
                    BackgroundTransparency = 1,
                    Size = UDim2.new(1, -18, 1, 0),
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
                    Text = "✓",
                    TextSize = 10,
                    ZIndex = 19,
                    Parent = optBtn,
                })

                local function syncItem()
                    local active = multi and (selected[opt] == true) or (selected == opt)
                    local p = getPalette()
                    optBtn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
                    optBtn.BackgroundTransparency = active and 0.08 or (isOptHover and 0.28 or 0.55)
                    optGrad.Color = active and ColorSequence.new({
                        ColorSequenceKeypoint.new(0.00, p.LeafGreenBright),
                        ColorSequenceKeypoint.new(0.55, p.LeafGreen),
                        ColorSequenceKeypoint.new(1.00, p.LeafDeep),
                    }) or ColorSequence.new({
                        ColorSequenceKeypoint.new(0.00, p.ControlHoverBg),
                        ColorSequenceKeypoint.new(0.55, p.ControlBg),
                        ColorSequenceKeypoint.new(1.00, p.PanelBg),
                    })
                    optGrad.Transparency = active and NumberSequence.new({
                        NumberSequenceKeypoint.new(0.00, 0.04),
                        NumberSequenceKeypoint.new(1.00, 0.16),
                    }) or NumberSequence.new({
                        NumberSequenceKeypoint.new(0.00, isOptHover and 0.06 or 0.14),
                        NumberSequenceKeypoint.new(0.55, isOptHover and 0.22 or 0.36),
                        NumberSequenceKeypoint.new(1.00, isOptHover and 0.38 or 0.56),
                    })
                    optStroke.Color = active and p.LeafGreenBright or p.GlassStroke
                    optStroke.Transparency = active and 0.10 or (isOptHover and 0.42 or 0.78)
                    optRim.BackgroundColor3 = p.SpecularStart
                    optRim.BackgroundTransparency = active and 0.25 or 0.55
                    lbl.TextColor3 = active and p.TextOnLeaf or (isOptHover and p.TextPrimary or p.TextSecondary)
                    check.TextColor3 = active and p.TextOnLeaf or p.LeafGreen
                    check.Visible = active
                end

                bindTheme(optBtn, nil, syncItem)

                optBtn.MouseEnter:Connect(function()
                    isOptHover = true
                    syncItem()
                end)
                optBtn.MouseLeave:Connect(function()
                    isOptHover = false
                    syncItem()
                end)

                connectActivate(optBtn, function()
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
                        setOpen(false)
                    end
                    triggerAutoSave()
                end)

                optBtn._sync = syncItem
                table.insert(optionButtons, optBtn)
            end

            valueLbl.Text = getDisplayText()
        end

        rebuildOptions()

        setOpen = function(openState)
            isOpen = openState == true
            openSeq = openSeq + 1
            local mySeq = openSeq
            pulseMotion(0.30)

            local count = #options
            local rawContent = count > 0 and ((count * 26) + ((count - 1) * 3)) or 26
            local rawListHeight = rawContent + 10
            local listHeight = math.min(rawListHeight, 154)
            local totalHeight = isOpen and (39 + listHeight) or 35

            optionsScroll.CanvasSize = UDim2.new(0, 0, 0, rawContent + 2)
            optionsScroll.ScrollingEnabled = rawListHeight > 154
            optionsScroll.ScrollBarThickness = rawListHeight > 154 and 2 or 0

            if isOpen then
                listFrame.Visible = true
            end
            trackHeight(wrapper, totalHeight)
            tween(listFrame, 0.22, { Size = UDim2.new(1, 0, 0, isOpen and listHeight or 0) })
            tween(wrapper, 0.22, { Size = UDim2.new(1, 0, 0, totalHeight) })
            tween(chevron, 0.16, { Rotation = isOpen and 180 or 0 })
            if not isOpen then
                spawnTask(function()
                    waitTask(0.23)
                    if mySeq == openSeq and not isOpen and listFrame and listFrame.Parent then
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

        function api:Open() setOpen(true) end
        function api:Close() setOpen(false) end
        function api:Serialize() return self:Get() end
        function api:Deserialize(raw, silent) self:Set(raw, silent) end

        registerFlag(flag, api)
        return api
    end

    -- MultiDropdown (Tiện ích chuyên cho chọn nhiều mục)
    function target:AddMultiDropdown(opts)
        local merged = {}
        if type(opts) == "table" then
            for k, v in pairs(opts) do
                merged[k] = v
            end
        end
        merged.Multi = true
        return self:AddDropdown(merged)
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
        trackHeight(row, 48)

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
        local function estimateLabelH(s)
            local lines = math.max(1, math.ceil(#tostring(s or "") / 34))
            return math.max(16, lines * (textSize + 4) + 2)
        end
        trackHeight(lbl, estimateLabelH(text))

        local api = { Instance = lbl }
        function api:SetText(newText)
            lbl.Text = tostring(newText or "")
            trackHeight(lbl, estimateLabelH(lbl.Text))
        end
        return api
    end

    -- Paragraph (Thẻ nội dung nhiều dòng kính lỏng)
    function target:AddParagraph(opts)
        opts = opts or {}
        local title = opts.Title or opts.Name or "Paragraph"
        local bodyText = opts.Text or opts.Content or opts.Description or ""

        local function estimateParaH(t, b)
            local titleLines = math.max(1, math.ceil(#tostring(t or "") / 30))
            local bodyLines = math.max(1, math.ceil(#tostring(b or "") / 32))
            return 18 + (titleLines * 14) + (bodyLines * 13)
        end

        local card = create("Frame", {
            Name = "GlassParagraph_" .. tostring(title),
            Size = UDim2.new(1, 0, 0, estimateParaH(title, bodyText)),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder = getOrder(),
            ClipsDescendants = false,
            ZIndex = 6,
            Parent = container,
        })
        applyGlassSurface(card, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius = 13,
        })
        attachGlassDepth(card, 7, 8)
        applyPadding(card, 8, 9, 8, 9)
        local pLayout = create("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 3),
            Parent = card,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            AutomaticSize = Enum.AutomaticSize.Y,
            Font = Enum.Font.GothamBold,
            Text = tostring(title),
            TextSize = 11,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 1,
            ZIndex = 8,
            Parent = card,
        })
        bindTheme(titleLbl, { TextColor3 = "LeafGreen" })

        local contentLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 14),
            AutomaticSize = Enum.AutomaticSize.Y,
            Font = Enum.Font.Gotham,
            Text = tostring(bodyText),
            TextSize = 10,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2,
            ZIndex = 8,
            Parent = card,
        })
        bindTheme(contentLbl, { TextColor3 = "TextSecondary" })

        local function refreshPara()
            local est = estimateParaH(titleLbl.Text, contentLbl.Text)
            local absH = pLayout.AbsoluteContentSize and pLayout.AbsoluteContentSize.Y or 0
            local finalH = absH > 0 and (absH + 16) or est
            card.Size = UDim2.new(1, 0, 0, finalH)
            trackHeight(card, finalH)
        end
        if pLayout.GetPropertyChangedSignal then
            pLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(refreshPara)
        end
        trackHeight(card, estimateParaH(title, bodyText))

        local api = { Instance = card }
        function api:SetTitle(newTitle)
            titleLbl.Text = tostring(newTitle or "")
            refreshPara()
        end
        function api:SetText(newText)
            contentLbl.Text = tostring(newText or "")
            refreshPara()
        end
        function api:SetContent(newText)
            self:SetText(newText)
        end
        function api:Set(val)
            if type(val) == "table" then
                if val.Title ~= nil then titleLbl.Text = tostring(val.Title) end
                if val.Text ~= nil or val.Content ~= nil then
                    contentLbl.Text = tostring(val.Text or val.Content or "")
                end
                refreshPara()
            else
                self:SetText(val)
            end
        end
        return api
    end

    -- Badge (Nhãn trạng thái kính lỏng với pill phát sáng)
    function target:AddBadge(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Status"
        local value = tostring(opts.Value or opts.Default or "Ready")

        local row = createControlRow(container, 35, getOrder())
        trackHeight(row, 35)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.55, 0, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
            Parent = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local badgePill = create("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.new(0, 48, 0, 20),
            BorderSizePixel = 0,
            ZIndex = 8,
            Parent = row,
        })
        applyGlassSurface(badgePill, {
            BgKey = "LeafSoft",
            TransKey = "LeafSoftTransparency",
            StrokeKey = "AccentStroke",
            StrokeTransKey = "AccentStrokeTransparency",
            StrokeThickness = 0.9,
            Radius = UDim.new(1, 0),
        })
        applyPadding(badgePill, 0, 9, 0, 9)

        local valLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.new(0, 0, 1, 0),
            Font = Enum.Font.GothamBold,
            Text = value,
            TextSize = 10,
            ZIndex = 9,
            Parent = badgePill,
        })
        bindTheme(valLbl, { TextColor3 = "LeafGreen" })

        local api = { Instance = row }
        function api:SetValue(newVal)
            value = tostring(newVal or "")
            valLbl.Text = value
        end
        function api:SetText(newText)
            titleLbl.Text = tostring(newText or "")
        end
        function api:Get()
            return value
        end
        function api:Set(newVal)
            self:SetValue(newVal)
        end
        return api
    end

    -- ProgressBar (Thanh tiến độ kính lỏng mượt mà)
    function target:AddProgressBar(opts)
        opts = opts or {}
        local text = opts.Text or opts.Name or "Progress"
        local minVal = tonumber(opts.Min) or 0
        local maxVal = tonumber(opts.Max) or 1
        if maxVal <= minVal then maxVal = minVal + 1 end
        local value = clamp(tonumber(opts.Default) or minVal, minVal, maxVal)
        local suffix = opts.Suffix
        local flag = opts.Flag

        local row = createControlRow(container, 44, getOrder())
        trackHeight(row, 44)

        local topRow = create("Frame", {
            Size = UDim2.new(1, 0, 0, 15),
            BackgroundTransparency = 1,
            ZIndex = 8,
            Parent = row,
        })

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(0.72, 0, 1, 0),
            Font = Enum.Font.GothamSemibold,
            Text = text,
            TextSize = 11,
            TextTruncate = Enum.TextTruncate.AtEnd,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 8,
            Parent = topRow,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valLbl = create("TextLabel", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 0, 0.5, 0),
            Size = UDim2.new(0.28, 0, 1, 0),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = "",
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 8,
            Parent = topRow,
        })
        bindTheme(valLbl, { TextColor3 = "LeafGreen" })

        local track = create("Frame", {
            Position = UDim2.new(0, 0, 0, 21),
            Size = UDim2.new(1, 0, 0, 8),
            BorderSizePixel = 0,
            ClipsDescendants = true,
            ZIndex = 8,
            Parent = row,
        })
        applyCorner(track, UDim.new(1, 0))
        bindTheme(track, {
            BackgroundColor3 = "SwitchTrackOff",
            BackgroundTransparency = "SwitchTrackOffTransparency",
        })

        local fill = create("Frame", {
            Size = UDim2.new(0, 0, 1, 0),
            BorderSizePixel = 0,
            ZIndex = 9,
            Parent = track,
        })
        applyCorner(fill, UDim.new(1, 0))
        bindTheme(fill, { BackgroundColor3 = "LeafGreen" })
        local fillGrad = create("UIGradient", {
            Rotation = 90,
            Parent = fill,
        })
        bindTheme(fillGrad, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.LeafGreenBright),
                ColorSequenceKeypoint.new(1, p.LeafGreen),
            })
        end)

        local function renderProgress(animate)
            local ratio = clamp((value - minVal) / (maxVal - minVal), 0, 1)
            if suffix ~= nil then
                valLbl.Text = formatNumber(value, 0.01) .. tostring(suffix)
            elseif minVal == 0 and maxVal == 1 then
                valLbl.Text = tostring(math.floor(ratio * 100 + 0.5)) .. "%"
            else
                valLbl.Text = formatNumber(value, 0.01) .. " / " .. formatNumber(maxVal, 0.01)
            end
            if animate then
                tween(fill, 0.25, { Size = UDim2.new(ratio, 0, 1, 0) })
            else
                fill.Size = UDim2.new(ratio, 0, 1, 0)
            end
        end

        renderProgress(false)

        local api = { Instance = row, Flag = flag }
        function api:Set(newVal, silent)
            value = clamp(tonumber(newVal) or minVal, minVal, maxVal)
            renderProgress(true)
            if not silent then
                pulseMotion(0.20)
                if flag then triggerAutoSave() end
            end
        end
        function api:Get() return value end
        function api:SetText(newText) titleLbl.Text = tostring(newText or "") end
        function api:Serialize() return value end
        function api:Deserialize(raw, silent)
            if type(raw) == "number" then self:Set(raw, silent) end
        end

        registerFlag(flag, api)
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
        trackHeight(wrap, labelText and 16 or 8)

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

    -- Keybind (Nút gọn, không tràn viền)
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
        trackHeight(row, 35)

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
            Active = true,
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
        attachGlassDepth(keyPill, 9, 5)
        bindTheme(keyPill, { TextColor3 = "LeafGreen" })

        connectActivate(keyPill, function()
            listening = true
            keyPill.Text = "..."
        end)

        if UserInputService then
            local conn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
                if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
                local keyName = input.KeyCode.Name
                if listening then
                    listening = false
                    if keyName ~= "Escape" and keyName ~= "Unknown" then
                        currentKey = keyName
                        if changedCallback then changedCallback(input.KeyCode) end
                        triggerAutoSave()
                    end
                    keyPill.Text = tostring(currentKey)
                else
                    local typing = gameProcessed or (UserInputService.GetFocusedTextBox and UserInputService:GetFocusedTextBox() ~= nil)
                    if not typing and string.upper(keyName) == string.upper(tostring(currentKey)) then
                        pulseMotion(0.35)
                        if callback then callback(input.KeyCode) end
                    end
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

    -- ColorPicker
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
        local openSeq = 0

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
        trackHeight(wrapper, 35)

        local headerBtn = create("TextButton", {
            Size = UDim2.new(1, 0, 0, 35),
            Text = "",
            AutoButtonColor = false,
            Active = true,
            ClipsDescendants = true,
            ZIndex = 7,
            Parent = wrapper,
        })
        applyGlassSurface(headerBtn, {
            BgKey = "ControlBg",
            TransKey = "ControlTransparency",
            StrokeKey = "GlassStroke",
            StrokeTransKey = "GlassStrokeTransparency",
            StrokeThickness = 1.0,
            Radius = 12,
        })
        attachGlassDepth(headerBtn, 8, 7)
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
            Size = UDim2.new(1, 0, 0, 116),
            Visible = false,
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

        local wheelDiameter = 84
        local wheel = create("TextButton", {
            Name = "CircularColorWheel",
            Position = UDim2.new(0, 2, 0.5, -wheelDiameter / 2),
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
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -3, 0.5, 0),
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
            Position = UDim2.new(0, wheelDiameter + 9, 0, 8),
            Size = UDim2.new(1, -(wheelDiameter + 30), 0, 30),
            BackgroundColor3 = currentColor,
            BorderSizePixel = 0,
            ZIndex = 13,
            Parent = drawer,
        })
        applyCorner(mixPreview, 9)

        local presetsRow = create("Frame", {
            Position = UDim2.new(0, wheelDiameter + 9, 0, 46),
            Size = UDim2.new(1, -(wheelDiameter + 30), 0, 22),
            BackgroundTransparency = 1,
            ZIndex = 13,
            Parent = drawer,
        })
        create("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            Padding = UDim.new(0, 5),
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent = presetsRow,
        })

        local presets = {
            Color3.fromRGB(24, 189, 103),
            Color3.fromRGB(42, 169, 224),
            Color3.fromRGB(139, 92, 246),
            Color3.fromRGB(244, 63, 94),
            Color3.fromRGB(249, 115, 22),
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

            if syncLeaf and not silent then
                MiKiLib:SetLeafColor(currentColor, true)
            end
            if not silent and callback then
                callback(currentColor)
            end
        end

        for _, pCol in ipairs(presets) do
            local dot = create("TextButton", {
                Size = UDim2.new(0, 15, 0, 15),
                BackgroundColor3 = pCol,
                Text = "",
                AutoButtonColor = false,
                BorderSizePixel = 0,
                Active = true,
                ZIndex = 14,
                Parent = presetsRow,
            })
            applyCorner(dot, UDim.new(1, 0))
            connectActivate(dot, function()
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
                lockScroll(true)
                updateWheel(input)
            end
        end)
        valBar.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingVal = true
                lockScroll(true)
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
                    if draggingWheel or draggingVal then
                        lockScroll(false)
                        triggerAutoSave()
                    end
                    draggingWheel = false
                    draggingVal = false
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end

        attachInteractiveGlass(headerBtn, "ControlBg", "ControlTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
            isOpen = not isOpen
            openSeq = openSeq + 1
            local mySeq = openSeq
            local targetH = isOpen and 159 or 35
            if isOpen then
                drawer.Visible = true
            end
            trackHeight(wrapper, targetH)
            tween(wrapper, 0.22, { Size = UDim2.new(1, 0, 0, targetH) })
            if not isOpen then
                spawnTask(function()
                    waitTask(0.23)
                    if mySeq == openSeq and not isOpen and drawer and drawer.Parent then
                        drawer.Visible = false
                    end
                end)
            end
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

    return target
end

---------------------------------------------------------------------
-- 8. Loading Screen + Window (Multi-Tab Fix, Width & Length)
---------------------------------------------------------------------

local function shortKeyLabel(keyName)
    local map = {
        RightControl = "RC",
        LeftControl = "LC",
        RightShift = "RS",
        LeftShift = "LS",
        RightAlt = "RA",
        LeftAlt = "LA",
    }
    return map[keyName] or tostring(keyName or "RC")
end

function MiKiLib:ShowLoading(duration, loadOpts)
    loadOpts = loadOpts or {}
    local total = tonumber(duration) or 1.3
    local steps = math.max(1, math.floor(tonumber(loadOpts.Steps) or 20))
    local rootGui = loadOpts.Parent or ensureRootGui()

    local scrim = create("Frame", {
        Name = "MiKiLib_LoadingScrim",
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        ZIndex = 79,
        Parent = rootGui,
    })
    bindTheme(scrim, { BackgroundColor3 = "ShadowColor" })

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
        StrokeThickness = 1.2,
        Radius = 18,
        LiquidSheet = true,
    })
    attachGlassDepth(loaderFrame, 81, 10)
    applyDropShadow(loaderFrame, 18, 6)
    applyPadding(loaderFrame, 12, 14, 12, 14)

    local loadTitle = create("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -48, 0, 18),
        Font = Enum.Font.GothamBold,
        Text = loadOpts.Title or "Loading Liquid Glass...",
        TextSize = 12,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 83,
        Parent = loaderFrame,
    })
    bindTheme(loadTitle, { TextColor3 = "TextPrimary" })

    local loadStatus = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 21),
        Size = UDim2.new(1, 0, 0, 14),
        Font = Enum.Font.Gotham,
        Text = loadOpts.InitText or "Initializing iOS 27 Glass & SaveFile...",
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 83,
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
        ZIndex = 83,
        Parent = loaderFrame,
    })
    bindTheme(pctLbl, { TextColor3 = "LeafGreen" })

    local barBg = create("Frame", {
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, -4),
        Size = UDim2.new(1, 0, 0, 8),
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 83,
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
        ZIndex = 84,
        Parent = barBg,
    })
    applyCorner(barFill, UDim.new(1, 0))
    bindTheme(barFill, { BackgroundColor3 = "LeafGreen" })

    local cancelled = false
    local function cleanup()
        if loaderFrame and loaderFrame.Parent then loaderFrame:Destroy() end
        if scrim and scrim.Parent then scrim:Destroy() end
    end

    spawnTask(function()
        local stepWait = total / steps
        for i = 1, steps do
            if cancelled then break end
            local ratio = i / steps
            local pct = math.floor(ratio * 100 + 0.5)
            if pctLbl and pctLbl.Parent then
                pctLbl.Text = tostring(pct) .. "%"
            end
            if barFill and barFill.Parent then
                barFill.Size = UDim2.new(ratio, 0, 1, 0)
            end
            if loadStatus and loadStatus.Parent then
                if pct < 40 then
                    loadStatus.Text = "Building Liquid Glass surfaces..."
                elseif pct < 80 then
                    loadStatus.Text = "Syncing tabs, switches & SaveFile..."
                else
                    loadStatus.Text = "Ready!"
                end
            end
            waitTask(stepWait)
        end
        waitTask(0.10)
        cleanup()
        if not cancelled and type(loadOpts.OnDone) == "function" then
            pcall(loadOpts.OnDone)
        end
    end)

    return {
        Cancel = function()
            cancelled = true
            cleanup()
        end,
    }
end

function MiKiLib:CreateWindow(opts)
    opts = opts or {}
    local title = opts.Title or "MiKiLib · Liquid Glass Tester"
    local subtitle = opts.Subtitle or "iOS 27 Glass · Motion-Reactive Tab · SaveSettings"

    if not self._loadedFromPersistence then
        if type(opts.Theme) == "string" and THEME_ACCENTS[opts.Theme] then
            self._theme = opts.Theme
            self._leafColor = THEME_ACCENTS[opts.Theme]
        end
        if opts.LeafColor then
            self._leafColor = typeof and typeof(opts.LeafColor) == "Color3" and opts.LeafColor or hexToColor3(opts.LeafColor)
        end
    end
    if opts.AutoSave ~= nil then
        self:SetAutoSave(opts.AutoSave == true)
    end
    if opts.SaveFile ~= nil then
        self:SetSaveFile(opts.SaveFile, opts.AutoSave)
    end

    local width = tonumber(opts.Width) or 360
    local length = tonumber(opts.Length) or 340
    local size = opts.Size or UDim2.new(0, width, 0, length)
    if opts.Size then
        size = UDim2.new(
            opts.Size.X.Scale,
            tonumber(opts.Width) or opts.Size.X.Offset,
            opts.Size.Y.Scale,
            tonumber(opts.Length) or opts.Size.Y.Offset
        )
    end
    local position = opts.Position or UDim2.new(0.5, -math.floor(size.X.Offset / 2), 0.5, -math.floor(size.Y.Offset / 2))
    local savedPos = self._customPrefs and self._customPrefs.WindowPos
    if not opts.Position and type(savedPos) == "table" and savedPos.XScale and savedPos.XOffset and savedPos.YScale and savedPos.YOffset then
        position = UDim2.new(savedPos.XScale, savedPos.XOffset, savedPos.YScale, savedPos.YOffset)
    end

    local toggleKey = opts.ToggleKey or "RightControl"
    if typeof and typeof(toggleKey) == "EnumItem" then
        toggleKey = toggleKey.Name
    end

    local useLoading = opts.Loading ~= false
    local loadingDuration = tonumber(opts.LoadingTime) or 1.3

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
        StrokeThickness = 1.1,
        Radius = 18,
        LiquidSheet = true,
    })
    applyDropShadow(mainFrame, 18, 6)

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
        TransKey = function() return 0.22 end,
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
        Size = UDim2.new(1, -118, 0, 16),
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
        Size = UDim2.new(1, -118, 0, 14),
        Font = Enum.Font.Gotham,
        Text = subtitle,
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
        Parent = header,
    })
    bindTheme(subLbl, { TextColor3 = "TextMuted" })

    local themeBtn = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -24, 0.5, 0),
        Size = UDim2.new(0, 56, 0, 20),
        Font = Enum.Font.GothamBold,
        Text = tostring(self._theme),
        TextSize = 9,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
        ClipsDescendants = true,
        Active = true,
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
    attachGlassDepth(themeBtn, 7, 6)
    bindTheme(themeBtn, { TextColor3 = "TextOnLeaf" })
    connectActivate(themeBtn, function()
        self:CycleTheme()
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
        Active = true,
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
    attachGlassDepth(minBtn, 7, 4)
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

    local sidebarWidth = clamp(math.floor(size.X.Offset * 0.32), 94, 156)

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
        AutomaticCanvasSize = Enum.AutomaticSize.None,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollingEnabled = true,
        ScrollBarThickness = 2,
        BorderSizePixel = 0,
        ZIndex = 7,
        Parent = sidebarShell,
    })
    applyPadding(tabSidebar, 5, 5, 5, 5)
    local tabListLayout = create("UIListLayout", {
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
    end)

    local minimized = false
    connectActivate(minBtn, function()
        minimized = not minimized
        body.Visible = not minimized
        minBtn.Text = minimized and "+" or "–"
        tween(mainFrame, 0.26, {
            Size = minimized and UDim2.new(size.X.Scale, size.X.Offset, 0, headerHeight) or size,
        })
    end)

    -- Thanh Quick Dock góc dưới trái màn hình: Ui [RC] và Col [C]
    if self._quickDock and self._quickDock.Parent then
        self._quickDock:Destroy()
    end
    local quickDock = create("Frame", {
        Name = "MiKiLib_QuickDock",
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 14, 1, -14),
        Size = UDim2.new(0, 166, 0, 28),
        BackgroundTransparency = 1,
        Visible = (opts.QuickMenu ~= false) and (not useLoading),
        ZIndex = 70,
        Parent = rootGui,
    })
    create("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Parent = quickDock,
    })

    local uiQuickBtn = create("TextButton", {
        Name = "QuickUiButton",
        Size = UDim2.new(0, 74, 0, 26),
        LayoutOrder = 1,
        Text = "",
        AutoButtonColor = false,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 71,
        Parent = quickDock,
    })
    applyGlassSurface(uiQuickBtn, {
        BgKey = "OverlayBg",
        TransKey = "OverlayTransparency",
        StrokeKey = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        StrokeThickness = 1.0,
        Radius = UDim.new(1, 0),
    })
    attachGlassDepth(uiQuickBtn, 72, 6)

    local uiQuickDot = create("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 8, 0.5, 0),
        Size = UDim2.new(0, 7, 0, 7),
        BorderSizePixel = 0,
        ZIndex = 73,
        Parent = uiQuickBtn,
    })
    applyCorner(uiQuickDot, UDim.new(1, 0))

    local uiQuickLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 18, 0, 0),
        Size = UDim2.new(1, -22, 1, 0),
        Font = Enum.Font.GothamBold,
        Text = "Ui [" .. shortKeyLabel(toggleKey) .. "]",
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 73,
        Parent = uiQuickBtn,
    })

    local colQuickBtn = create("TextButton", {
        Name = "QuickColButton",
        Size = UDim2.new(0, 76, 0, 26),
        LayoutOrder = 2,
        Text = "",
        AutoButtonColor = false,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 71,
        Parent = quickDock,
    })
    applyGlassSurface(colQuickBtn, {
        BgKey = "OverlayBg",
        TransKey = "OverlayTransparency",
        StrokeKey = "AccentStroke",
        StrokeTransKey = "AccentStrokeTransparency",
        StrokeThickness = 1.0,
        Radius = UDim.new(1, 0),
    })
    attachGlassDepth(colQuickBtn, 72, 6)

    local colQuickDot = create("Frame", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 8, 0.5, 0),
        Size = UDim2.new(0, 8, 0, 8),
        BorderSizePixel = 0,
        ZIndex = 73,
        Parent = colQuickBtn,
    })
    applyCorner(colQuickDot, UDim.new(1, 0))

    local colQuickLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 19, 0, 0),
        Size = UDim2.new(1, -23, 1, 0),
        Font = Enum.Font.GothamBold,
        Text = "Col [C]",
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 73,
        Parent = colQuickBtn,
    })

    local function syncQuickDock()
        local p = getPalette()
        local visibleState = mainFrame.Visible == true
        uiQuickDot.BackgroundColor3 = visibleState and p.LeafGreen or p.TextMuted
        uiQuickLbl.Text = "Ui [" .. shortKeyLabel(toggleKey) .. "]"
        uiQuickLbl.TextColor3 = visibleState and p.TextPrimary or p.TextMuted
        colQuickDot.BackgroundColor3 = p.LeafGreen
        colQuickLbl.TextColor3 = p.LeafGreen
    end
    bindTheme(quickDock, nil, syncQuickDock)
    self._quickDock = quickDock

    local windowObj = {
        MainFrame = mainFrame,
        QuickDock = quickDock,
        Tabs = {},
        ActiveTab = nil,
        IsReady = not useLoading,
        _onStyleChanged = function(newTheme)
            themeBtn.Text = tostring(newTheme or "Light")
            syncQuickDock()
        end,
    }

    attachInteractiveGlass(uiQuickBtn, "OverlayBg", "OverlayTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
        if windowObj.IsReady then
            windowObj:Toggle()
        end
    end)
    attachInteractiveGlass(colQuickBtn, "OverlayBg", "OverlayTransparency", "ControlHoverBg", "ControlHoverTransparency", function()
        if windowObj.IsReady then
            MiKiLib:CycleTheme()
        end
    end)

    local function refreshTabSidebarCanvas()
        local absY = tabListLayout.AbsoluteContentSize and tabListLayout.AbsoluteContentSize.Y or 0
        local estY = #windowObj.Tabs * 33
        tabSidebar.CanvasSize = UDim2.new(0, 0, 0, math.max(absY, estY) + 10)
    end
    if tabListLayout.GetPropertyChangedSignal then
        tabListLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(refreshTabSidebarCanvas)
    end

    function windowObj:_refreshAllLayouts()
        refreshTabSidebarCanvas()
        for _, t in ipairs(self.Tabs) do
            if t._refreshLayout then
                t._refreshLayout()
            end
        end
    end

    function windowObj:SetDimensions(newWidth, newLength)
        local w = tonumber(newWidth) or size.X.Offset
        local l = tonumber(newLength) or size.Y.Offset
        size = UDim2.new(0, w, 0, l)
        sidebarWidth = clamp(math.floor(w * 0.32), 94, 156)
        sidebarShell.Size = UDim2.new(0, sidebarWidth, 1, 0)
        pagesContainer.Position = UDim2.new(0, sidebarWidth + 6, 0, 0)
        pagesContainer.Size = UDim2.new(1, -(sidebarWidth + 6), 1, 0)
        if not minimized then
            tween(mainFrame, 0.22, { Size = size })
        end
        self:_refreshAllLayouts()
    end

    function windowObj:GetDimensions()
        return size.X.Offset, size.Y.Offset
    end

    function windowObj:SetToggleKey(newKey)
        if typeof and typeof(newKey) == "EnumItem" then
            newKey = newKey.Name
        end
        if type(newKey) == "string" and newKey ~= "" then
            toggleKey = newKey
            syncQuickDock()
        end
    end

    function windowObj:SelectTab(tabName, silent)
        local targetTab = nil
        for _, t in ipairs(self.Tabs) do
            if t.Name == tabName then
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
                if t._refreshLayout then
                    t._refreshLayout()
                end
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
        local tabName = tabOpts.Name or ("Tab " .. tostring(#self.Tabs + 1))

        local tabBtn = create("TextButton", {
            Name = "TabBtn_" .. tabName,
            Size = UDim2.new(1, 0, 0, 29),
            LayoutOrder = #self.Tabs + 1,
            Text = "",
            AutoButtonColor = false,
            ClipsDescendants = true,
            Active = true,
            ZIndex = 7,
            Parent = tabSidebar,
        })
        applyCorner(tabBtn, 10)
        applyPadding(tabBtn, 4, 6, 4, 6)

        local tabGrad = create("UIGradient", {
            Rotation = 135,
            Parent = tabBtn,
        })
        local tabRim, tabBevel = attachGlassDepth(tabBtn, 8, 6)

        local pillIndicator = create("Frame", {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 0, 0.5, 0),
            Size = UDim2.new(0, 5, 0, 5),
            BorderSizePixel = 0,
            ZIndex = 9,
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
            ZIndex = 9,
            Parent = tabBtn,
        })

        local tabStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness = 1.0,
            Transparency = 1,
            Parent = tabBtn,
        })

        local page = create("ScrollingFrame", {
            Name = "TabPage_" .. tabName,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.None,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ScrollingEnabled = true,
            ScrollBarThickness = 2,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 6,
            Parent = pagesContainer,
        })
        applyPadding(page, 2, 4, 8, 2)
        local pageLayout = create("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 6),
            Parent = page,
        })

        local sectionTrackedHeights = {}
        local directTrackedHeight = 0

        local function refreshPageCanvas()
            local sum = directTrackedHeight
            local secCount = 0
            for secFrame, h in pairs(sectionTrackedHeights) do
                if secFrame and secFrame.Parent == page then
                    sum = sum + (h or 0)
                    secCount = secCount + 1
                else
                    sectionTrackedHeights[secFrame] = nil
                end
            end
            if secCount > 1 then
                sum = sum + (secCount - 1) * 6
            end
            local absY = pageLayout.AbsoluteContentSize and pageLayout.AbsoluteContentSize.Y or 0
            page.CanvasSize = UDim2.new(0, 0, 0, math.max(absY, sum) + 16)
        end

        if pageLayout.GetPropertyChangedSignal then
            pageLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(refreshPageCanvas)
        end

        local tabObj = {
            Name = tabName,
            Button = tabBtn,
            Page = page,
            Sections = {},
        }
        function tabObj._refreshLayout()
            for _, s in ipairs(tabObj.Sections) do
                if s._refresh then s._refresh() end
            end
            refreshPageCanvas()
        end

        function tabObj._syncVisual(isActive)
            local p = getPalette()
            pillIndicator.Size = isActive and UDim2.new(0, 5, 0, 14) or UDim2.new(0, 5, 0, 5)
            pillIndicator.BackgroundColor3 = isActive and p.TextOnLeaf or p.LeafGreen
            tabBtn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
            tabBtn.BackgroundTransparency = isActive and 0.10 or 0.56
            tabLbl.TextColor3 = isActive and p.TextOnLeaf or p.TextSecondary
            tabStroke.Color = isActive and p.LeafGreenBright or p.GlassStroke
            tabStroke.Transparency = isActive and 0.12 or 0.78
            tabRim.BackgroundTransparency = isActive and 0.20 or 0.48
            tabBevel.BackgroundTransparency = isActive and 0.65 or 0.85
            tabGrad.Color = isActive and ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, p.LeafGreenBright),
                ColorSequenceKeypoint.new(0.55, p.LeafGreen),
                ColorSequenceKeypoint.new(1.00, p.LeafDeep),
            }) or ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, p.ControlHoverBg),
                ColorSequenceKeypoint.new(0.55, p.ControlBg),
                ColorSequenceKeypoint.new(1.00, p.PanelBg),
            })
            tabGrad.Transparency = isActive and NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 0.02),
                NumberSequenceKeypoint.new(1.00, 0.14),
            }) or NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 0.10),
                NumberSequenceKeypoint.new(0.55, 0.45),
                NumberSequenceKeypoint.new(1.00, 0.68),
            })
        end

        bindTheme(tabBtn, nil, function()
            tabObj._syncVisual(windowObj.ActiveTab == tabObj)
        end)

        connectActivate(tabBtn, function()
            windowObj:SelectTab(tabName)
        end)

        function tabObj:CreateSection(secOpts)
            if type(secOpts) == "string" then secOpts = { Name = secOpts } end
            secOpts = secOpts or {}
            local secTitle = secOpts.Name or secOpts.Title or "Section"
            local secDesc = secOpts.Description
            local headerBoxH = secDesc and 26 or 15

            local secCard = create("Frame", {
                Name = "Section_" .. secTitle,
                Size = UDim2.new(1, -2, 0, headerBoxH + 18),
                AutomaticSize = Enum.AutomaticSize.Y,
                ClipsDescendants = false,
                LayoutOrder = #self.Sections + 1,
                ZIndex = 6,
                Parent = page,
            })
            applyGlassSurface(secCard, {
                BgKey = "PanelBg",
                TransKey = "PanelTransparency",
                StrokeKey = "GlassStroke",
                StrokeTransKey = "GlassStrokeTransparency",
                StrokeThickness = 1.0,
                Radius = 13,
            })
            attachGlassDepth(secCard, 7, 10)
            applyPadding(secCard, 7, 7, 7, 7)
            local secLayout = create("UIListLayout", {
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 5),
                Parent = secCard,
            })

            local trackedChildSum = 0
            local function updateSectionSize(newChildSum)
                if newChildSum ~= nil then
                    trackedChildSum = newChildSum
                end
                local absY = secLayout.AbsoluteContentSize and secLayout.AbsoluteContentSize.Y or 0
                local estimated = headerBoxH + (trackedChildSum > 0 and (5 + trackedChildSum) or 0)
                local finalH = math.max(absY, estimated) + 15
                secCard.Size = UDim2.new(1, -2, 0, finalH)
                sectionTrackedHeights[secCard] = finalH
                refreshPageCanvas()
            end

            if secLayout.GetPropertyChangedSignal then
                secLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                    updateSectionSize(nil)
                end)
            end

            local headerBox = create("Frame", {
                Size = UDim2.new(1, 0, 0, headerBoxH),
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
                ZIndex = 8,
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
                    ZIndex = 8,
                    Parent = headerBox,
                })
                bindTheme(secDescLbl, { TextColor3 = "TextMuted" })
            end

            local sectionObj = {
                Name = secTitle,
                Instance = secCard,
                _refresh = function()
                    updateSectionSize(nil)
                end,
            }
            attachSectionMethods(sectionObj, secCard, updateSectionSize)
            updateSectionSize(0)
            table.insert(self.Sections, sectionObj)
            return sectionObj
        end

        function tabObj:AddSection(secOpts)
            return self:CreateSection(secOpts)
        end

        attachSectionMethods(tabObj, page, function(total)
            directTrackedHeight = total or 0
            refreshPageCanvas()
        end)

        table.insert(self.Tabs, tabObj)
        refreshTabSidebarCanvas()
        if #self.Tabs == 1 or MiKiLib._pendingActiveTab == tabName then
            self:SelectTab(tabName, true)
            if MiKiLib._pendingActiveTab == tabName then
                MiKiLib._pendingActiveTab = nil
            end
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
        syncQuickDock()
    end
    function windowObj:Destroy()
        if mainFrame and mainFrame.Parent then
            mainFrame:Destroy()
        end
        if quickDock and quickDock.Parent then
            quickDock:Destroy()
        end
    end

    -- Màn hình Loading kính lỏng iOS 27 -> Xong mới hiện toàn bộ ImGui + Ui [RC] / Col [C]
    if useLoading then
        self:ShowLoading(loadingDuration, {
            Parent = rootGui,
            OnDone = function()
                if mainFrame and mainFrame.Parent then
                    mainFrame.Visible = true
                end
                if quickDock and quickDock.Parent and opts.QuickMenu ~= false then
                    quickDock.Visible = true
                end
                windowObj.IsReady = true
                syncQuickDock()
                windowObj:_refreshAllLayouts()
                if opts.OnLoaded then
                    pcall(opts.OnLoaded, windowObj)
                end
            end,
        })
    else
        windowObj:_refreshAllLayouts()
        if opts.OnLoaded then
            pcall(opts.OnLoaded, windowObj)
        end
    end

    if UserInputService then
        local conn = UserInputService.InputBegan:Connect(function(input, gp)
            if input.UserInputType ~= Enum.UserInputType.Keyboard then
                return
            end
            local typing = gp or (UserInputService.GetFocusedTextBox and UserInputService:GetFocusedTextBox() ~= nil)
            if typing or not windowObj.IsReady then
                return
            end
            local keyName = input.KeyCode.Name
            if keyName == toggleKey then
                windowObj:Toggle()
            elseif keyName == "C" and opts.ColorKey ~= false then
                MiKiLib:CycleTheme()
            end
        end)
        table.insert(MiKiLib._connections, conn)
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
    self._quickDock = nil
    self._windows = {}
    self._themeBindings = {}
    self._leafBindings = {}
    self._flags = {}
    self._pendingFlags = {}
    self._pendingActiveTab = nil
    self._loadedFromPersistence = false
end

return MiKiLib
