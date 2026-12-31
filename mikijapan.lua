--[[
    mikijapan.lua — MiKiLib · Luxury SaaS · Liquid Glass Engine v3.0.0
    Obsidian Titanium & Alabaster Crystal · Optical Refraction · Fluid Morphing Lens
    Full backward compatibility with MiKiLib v2.x API + enhanced multi-layer liquid glass physics.
]]

local MiKiLib = {
    Name             = "MiKiLib",
    Style            = "Luxury SaaS · Liquid Glass Engine",
    Version          = "3.0.0",

    _theme           = "Dark",
    _leafColor       = Color3.fromRGB(24, 189, 103),
    _windows         = {},
    _themeBindings   = {},
    _leafBindings    = {},
    _liquidSheets    = {},
    _flags           = {},
    _pendingFlags    = {},
    _pendingSilent   = false,
    _isImporting     = false,
    _didManualImport = false,
    _customPrefs     = {},
    _savedSlots      = {},
    _activeTabName   = nil,
    _connections     = {},
    _rootGui         = nil,
    _notifyContainer = nil,
    _motionEnergy    = 0.18,
    _simGameMotion   = false,
    _pointerNorm     = Vector2.new(0, 0),

    _persistence = {
        OnSave          = nil,
        OnLoad          = nil,
        OnDelete        = nil,
        AttributePrefix = "MiKiLib_Slot_",
        SaveFolder      = "MiKiLib_Configs",
        UseFileStorage  = true,
        AutoSave        = true,
        AutoLoad        = true,
        AutoSaveSlot    = "default",
    },
}

---------------------------------------------------------------------
-- 1. Services & Safe Helpers
---------------------------------------------------------------------
local function getService(name)
    if game and game.GetService then
        local ok, svc = pcall(function() return game:GetService(name) end)
        if ok then return svc end
    end
    return nil
end

local TweenService     = getService("TweenService")
local UserInputService = getService("UserInputService")
local HttpService      = getService("HttpService")
local Players          = getService("Players")
local RunService       = getService("RunService")

local function pulseMotion(amount)
    MiKiLib._motionEnergy = math.min(1, (MiKiLib._motionEnergy or 0) + (amount or 0.35))
end

local function spawnTask(fn)
    if task and task.spawn then return task.spawn(fn) end
    local co = coroutine.create(fn)
    return coroutine.resume(co)
end

local function waitTask(sec)
    if task and task.wait then return task.wait(sec) end
    return 0
end

local function clamp(n, lo, hi)
    return n < lo and lo or (n > hi and hi or n)
end

local function roundToStep(value, step)
    if not step or step <= 0 then return value end
    return math.floor((value / step) + 0.5) * step
end

local function formatNumber(value, step)
    if step and step < 1 then
        local d = math.max(0, math.ceil(-math.log10(step)))
        return string.format("%." .. d .. "f", value)
    end
    if math.floor(value) == value then return tostring(math.floor(value)) end
    return string.format("%.2f", value)
end

local function colorToHex(c)
    local r = math.floor(clamp(c.R, 0, 1) * 255 + 0.5)
    local g = math.floor(clamp(c.G, 0, 1) * 255 + 0.5)
    local b = math.floor(clamp(c.B, 0, 1) * 255 + 0.5)
    return string.format("#%02X%02X%02X", r, g, b)
end

local function hexToColor3(hex)
    if typeof and typeof(hex) == "Color3" then return hex end
    if type(hex) ~= "string" then return Color3.fromRGB(24, 189, 103) end
    local clean = string.gsub(hex, "^#", "")
    if #clean ~= 6 then return Color3.fromRGB(24, 189, 103) end
    local r = tonumber(string.sub(clean, 1, 2), 16)
    local g = tonumber(string.sub(clean, 3, 4), 16)
    local b = tonumber(string.sub(clean, 5, 6), 16)
    if not r or not g or not b then return Color3.fromRGB(24, 189, 103) end
    return Color3.fromRGB(r, g, b)
end

local function brightenColor(c, delta)
    local d = delta or 0.14
    return Color3.new(clamp(c.R + d, 0, 1), clamp(c.G + d, 0, 1), clamp(c.B + d, 0, 1))
end

local function darkenColor(c, delta)
    local d = delta or 0.18
    return Color3.new(clamp(c.R - d, 0, 1), clamp(c.G - d, 0, 1), clamp(c.B - d, 0, 1))
end

local function mixColor(a, b, t)
    local k = clamp(t or 0.5, 0, 1)
    return Color3.new(
        a.R + (b.R - a.R) * k,
        a.G + (b.G - a.G) * k,
        a.B + (b.B - a.B) * k
    )
end

local function getContrastText(bg)
    local lum = 0.299 * bg.R + 0.587 * bg.G + 0.114 * bg.B
    if lum > 0.62 then
        return Color3.fromRGB(10, 18, 24)
    end
    return Color3.fromRGB(248, 252, 255)
end

---------------------------------------------------------------------
-- 2. JSON Encode / Decode
---------------------------------------------------------------------
local function jsonEscape(str)
    local rep = { ["\\"] = "\\\\", ['"'] = '\\"', ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
    return '"' .. string.gsub(str, '[\\"\n\r\t]', rep) .. '"'
end

local function encodeJsonValue(val)
    local t = type(val)
    if t == "nil" then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then return "0" end
        return tostring(val)
    elseif t == "string" then return jsonEscape(val)
    elseif t == "table" then
        local isArray, maxIdx, count = true, 0, 0
        for k in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then isArray = false; break end
            if k > maxIdx then maxIdx = k end
        end
        if isArray and count == maxIdx then
            local items = {}
            for i = 1, maxIdx do items[i] = encodeJsonValue(val[i]) end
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
        local ok, res = pcall(function() return HttpService:JSONEncode(tbl) end)
        if ok and type(res) == "string" then return res end
    end
    return encodeJsonValue(tbl)
end

local function decodeJsonPure(str)
    local pos, len = 1, #str
    local function skipWs()
        while pos <= len do
            local c = string.sub(str, pos, pos)
            if c == " " or c == "\t" or c == "\n" or c == "\r" then pos = pos + 1 else break end
        end
    end
    local parseValue
    local function parseString()
        pos = pos + 1
        local buf = {}
        while pos <= len do
            local c = string.sub(str, pos, pos)
            if c == '"' then pos = pos + 1; return table.concat(buf)
            elseif c == "\\" then
                pos = pos + 1
                local esc = string.sub(str, pos, pos)
                if esc == "n" then table.insert(buf, "\n")
                elseif esc == "r" then table.insert(buf, "\r")
                elseif esc == "t" then table.insert(buf, "\t")
                else table.insert(buf, esc) end
                pos = pos + 1
            else
                table.insert(buf, c)
                pos = pos + 1
            end
        end
        error("Unterminated JSON string")
    end
    local function parseNumber()
        local s = pos
        while pos <= len and string.match(string.sub(str, pos, pos), "[0-9eE%+%-%.]") do pos = pos + 1 end
        local n = tonumber(string.sub(str, s, pos - 1))
        if n == nil then error("Invalid JSON number") end
        return n
    end
    local function parseArray()
        pos = pos + 1; local arr = {}; skipWs()
        if string.sub(str, pos, pos) == "]" then pos = pos + 1; return arr end
        while pos <= len do
            table.insert(arr, parseValue()); skipWs()
            local c = string.sub(str, pos, pos)
            if c == "]" then pos = pos + 1; return arr
            elseif c == "," then pos = pos + 1
            else error("Expected ',' or ']'") end
        end
        error("Unterminated array")
    end
    local function parseObject()
        pos = pos + 1; local obj = {}; skipWs()
        if string.sub(str, pos, pos) == "}" then pos = pos + 1; return obj end
        while pos <= len do
            skipWs()
            if string.sub(str, pos, pos) ~= '"' then error("Expected key") end
            local key = parseString(); skipWs()
            if string.sub(str, pos, pos) ~= ":" then error("Expected ':'") end
            pos = pos + 1; obj[key] = parseValue(); skipWs()
            local c = string.sub(str, pos, pos)
            if c == "}" then pos = pos + 1; return obj
            elseif c == "," then pos = pos + 1
            else error("Expected ',' or '}'") end
        end
        error("Unterminated object")
    end
    parseValue = function()
        skipWs()
        local c = string.sub(str, pos, pos)
        if c == '"' then return parseString()
        elseif c == "{" then return parseObject()
        elseif c == "[" then return parseArray()
        elseif string.sub(str, pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif string.sub(str, pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif string.sub(str, pos, pos + 3) == "null" then pos = pos + 4; return nil
        else return parseNumber() end
    end
    return parseValue()
end

local function jsonDecode(str)
    if type(str) ~= "string" or str == "" then return nil, "Empty JSON string" end
    if HttpService and HttpService.JSONDecode then
        local ok, res = pcall(function() return HttpService:JSONDecode(str) end)
        if ok then return res, nil end
    end
    local ok, res = pcall(decodeJsonPure, str)
    if ok then return res, nil end
    return nil, tostring(res)
end

---------------------------------------------------------------------
-- 3. Luxury SaaS & Liquid Glass Palettes
---------------------------------------------------------------------
local function buildPalette(themeName, leafColor)
    local leaf       = leafColor or Color3.fromRGB(24, 189, 103)
    local leafBright = brightenColor(leaf, 0.18)
    local leafDeep   = darkenColor(leaf, 0.24)
    local leafMid    = mixColor(leaf, Color3.fromRGB(255, 255, 255), 0.45)

    if themeName == "Dark" then
        return {
            Name                       = "Dark",
            WindowBg                   = Color3.fromRGB(10, 14, 21),
            WindowTransparency         = 0.24,
            SidebarBg                  = Color3.fromRGB(13, 18, 28),
            SidebarTransparency        = 0.30,
            PanelBg                    = Color3.fromRGB(17, 23, 35),
            PanelTransparency          = 0.36,
            ControlBg                  = Color3.fromRGB(23, 31, 46),
            ControlTransparency        = 0.38,
            ControlHoverBg             = Color3.fromRGB(32, 43, 62),
            ControlHoverTransparency   = 0.18,
            GlassStroke                = Color3.fromRGB(220, 234, 255),
            GlassStrokeTransparency    = 0.64,
            InnerRimColor              = Color3.fromRGB(255, 255, 255),
            InnerRimTransparency       = 0.84,
            AccentStroke               = leafBright,
            AccentStrokeTransparency   = 0.32,
            LuxuryGold                 = Color3.fromRGB(222, 192, 128),
            ShadowColor                = Color3.fromRGB(0, 2, 8),
            ShadowTransparency         = 0.48,
            SpecularStart              = Color3.fromRGB(238, 246, 255),
            SpecularEnd                = Color3.fromRGB(14, 20, 32),
            CausticColor               = leafBright,
            LeafGreen                  = leaf,
            LeafGreenBright            = leafBright,
            LeafDeep                   = leafDeep,
            LeafMid                    = leafMid,
            LeafSoft                   = mixColor(Color3.fromRGB(18, 24, 36), leaf, 0.28),
            LeafSoftTransparency       = 0.32,
            TextPrimary                = Color3.fromRGB(244, 247, 254),
            TextSecondary              = Color3.fromRGB(174, 188, 212),
            TextMuted                  = Color3.fromRGB(110, 126, 154),
            TextOnLeaf                 = getContrastText(leaf),
            SwitchTrackOff             = Color3.fromRGB(36, 47, 66),
            SwitchTrackOffTransparency = 0.22,
            Droplet                    = Color3.fromRGB(250, 252, 255),
            Separator                  = Color3.fromRGB(148, 174, 214),
            SeparatorTransparency      = 0.76,
            OverlayBg                  = Color3.fromRGB(12, 17, 26),
            OverlayTransparency        = 0.14,
            DepthHigh                  = Color3.fromRGB(255, 255, 255),
            DepthLow                   = Color3.fromRGB(6, 10, 18),
            BadgeBg                    = Color3.fromRGB(25, 34, 50),
            BadgeBgTransparency        = 0.34,
            ProgressBg                 = Color3.fromRGB(28, 38, 54),
            ProgressBgTransparency     = 0.28,
            MeniscusTransparency       = 0.56,
            CausticBottomTransparency  = 0.72,
        }
    end

    return {
        Name                       = "Light",
        WindowBg                   = Color3.fromRGB(243, 247, 252),
        WindowTransparency         = 0.22,
        SidebarBg                  = Color3.fromRGB(235, 241, 249),
        SidebarTransparency        = 0.28,
        PanelBg                    = Color3.fromRGB(255, 255, 255),
        PanelTransparency          = 0.32,
        ControlBg                  = Color3.fromRGB(255, 255, 255),
        ControlTransparency        = 0.30,
        ControlHoverBg             = Color3.fromRGB(236, 246, 255),
        ControlHoverTransparency   = 0.14,
        GlassStroke                = Color3.fromRGB(255, 255, 255),
        GlassStrokeTransparency    = 0.12,
        InnerRimColor              = Color3.fromRGB(205, 220, 240),
        InnerRimTransparency       = 0.42,
        AccentStroke               = leafBright,
        AccentStrokeTransparency   = 0.24,
        LuxuryGold                 = Color3.fromRGB(184, 146, 76),
        ShadowColor                = Color3.fromRGB(14, 28, 48),
        ShadowTransparency         = 0.82,
        SpecularStart              = Color3.fromRGB(255, 255, 255),
        SpecularEnd                = Color3.fromRGB(218, 232, 248),
        CausticColor               = leafBright,
        LeafGreen                  = leaf,
        LeafGreenBright            = leafBright,
        LeafDeep                   = leafDeep,
        LeafMid                    = leafMid,
        LeafSoft                   = mixColor(Color3.fromRGB(248, 251, 255), leaf, 0.18),
        LeafSoftTransparency       = 0.24,
        TextPrimary                = Color3.fromRGB(14, 22, 36),
        TextSecondary              = Color3.fromRGB(62, 76, 100),
        TextMuted                  = Color3.fromRGB(112, 128, 152),
        TextOnLeaf                 = getContrastText(leaf),
        SwitchTrackOff             = Color3.fromRGB(186, 200, 218),
        SwitchTrackOffTransparency = 0.24,
        Droplet                    = Color3.fromRGB(255, 255, 255),
        Separator                  = Color3.fromRGB(152, 174, 204),
        SeparatorTransparency      = 0.62,
        OverlayBg                  = Color3.fromRGB(250, 252, 255),
        OverlayTransparency        = 0.10,
        DepthHigh                  = Color3.fromRGB(255, 255, 255),
        DepthLow                   = Color3.fromRGB(214, 228, 245),
        BadgeBg                    = Color3.fromRGB(242, 247, 253),
        BadgeBgTransparency        = 0.24,
        ProgressBg                 = Color3.fromRGB(216, 228, 242),
        ProgressBgTransparency     = 0.24,
        MeniscusTransparency       = 0.16,
        CausticBottomTransparency  = 0.62,
    }
end

local function getPalette() return buildPalette(MiKiLib._theme, MiKiLib._leafColor) end

---------------------------------------------------------------------
-- 4. UI Builders & Multi-Layer Liquid Glass Engine
---------------------------------------------------------------------
local function create(className, props, children)
    local inst = Instance.new(className)
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then inst[k] = v end
        end
    end
    if children then
        for _, ch in ipairs(children) do ch.Parent = inst end
    end
    if props and props.Parent then inst.Parent = props.Parent end
    return inst
end

local function tween(obj, duration, props, easingStyle, easingDir)
    if not obj then return nil end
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
    for k, v in pairs(props) do obj[k] = v end
    return nil
end

local function bindTheme(instance, mapping, customApplier)
    local entry = { Instance = instance, Mapping = mapping, Applier = customApplier }
    table.insert(MiKiLib._themeBindings, entry)
    local palette = getPalette()
    if mapping then
        for prop, key in pairs(mapping) do
            local val = type(key) == "function" and key(palette) or palette[key]
            if val ~= nil then instance[prop] = val end
        end
    end
    if customApplier then customApplier(instance, palette, false) end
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
        PaddingTop    = UDim.new(0, top or 8),
        PaddingRight  = UDim.new(0, right or top or 8),
        PaddingBottom = UDim.new(0, bottom or top or 8),
        PaddingLeft   = UDim.new(0, left or right or top or 8),
        Parent        = inst,
    })
end

local function attachLiquidGlassSheet(frame, radius, baseZ)
    local z = baseZ or 2
    local sheet = create("Frame", {
        Name                   = "iOS27_LiquidGlassSheet",
        Size                   = UDim2.new(1, 0, 1, 0),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.78,
        BorderSizePixel        = 0,
        ZIndex                 = z + 1,
        Parent                 = frame,
    })
    applyCorner(sheet, radius or 16)

    local grad = create("UIGradient", {
        Rotation = 132,
        Offset   = Vector2.new(-0.16, -0.06),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.28),
            NumberSequenceKeypoint.new(0.24, 0.86),
            NumberSequenceKeypoint.new(0.52, 0.64),
            NumberSequenceKeypoint.new(0.78, 0.90),
            NumberSequenceKeypoint.new(1.00, 0.36),
        }),
        Parent = sheet,
    })
    bindTheme(grad, nil, function(g, p)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.00, p.SpecularStart),
            ColorSequenceKeypoint.new(0.52, p.CausticColor),
            ColorSequenceKeypoint.new(1.00, p.SpecularEnd),
        })
    end)

    -- Top specular meniscus (liquid edge light catch)
    local topRim = create("Frame", {
        Name                   = "LiquidTopMeniscus",
        Position               = UDim2.new(0.04, 0, 0, 1),
        Size                   = UDim2.new(0.92, 0, 0, 2),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.42,
        BorderSizePixel        = 0,
        ZIndex                 = z + 2,
        Parent                 = sheet,
    })
    applyCorner(topRim, UDim.new(1, 0))
    create("UIGradient", {
        Rotation = 0,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.92),
            NumberSequenceKeypoint.new(0.22, 0.20),
            NumberSequenceKeypoint.new(0.50, 0.00),
            NumberSequenceKeypoint.new(0.78, 0.20),
            NumberSequenceKeypoint.new(1.00, 0.92),
        }),
        Parent = topRim,
    })
    bindTheme(topRim, { BackgroundTransparency = "MeniscusTransparency" })

    -- Bottom caustic bounce rim
    local bottomRim = create("Frame", {
        Name                   = "LiquidBottomCaustic",
        AnchorPoint            = Vector2.new(0.5, 1),
        Position               = UDim2.new(0.5, 0, 1, -1),
        Size                   = UDim2.new(0.80, 0, 0, 2),
        BorderSizePixel        = 0,
        ZIndex                 = z + 2,
        Parent                 = sheet,
    })
    applyCorner(bottomRim, UDim.new(1, 0))
    create("UIGradient", {
        Rotation = 0,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.95),
            NumberSequenceKeypoint.new(0.50, 0.10),
            NumberSequenceKeypoint.new(1.00, 0.95),
        }),
        Parent = bottomRim,
    })
    bindTheme(bottomRim, {
        BackgroundColor3       = "CausticColor",
        BackgroundTransparency = "CausticBottomTransparency",
    })

    table.insert(MiKiLib._liquidSheets, {
        Sheet = sheet,
        Grad  = grad,
        Top   = topRim,
        Bot   = bottomRim,
    })

    return sheet, grad, topRim
end

local function applyGlassSurface(frame, opts)
    opts = opts or {}
    local r = opts.Radius or 14
    frame.BorderSizePixel = 0
    applyCorner(frame, r)

    bindTheme(frame, {
        BackgroundColor3       = opts.BgKey or "PanelBg",
        BackgroundTransparency = opts.TransKey or "PanelTransparency",
    })

    local stroke = nil
    if opts.UseStroke ~= false then
        stroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness       = opts.StrokeThickness or 1.0,
            Parent          = frame,
        })
        bindTheme(stroke, {
            Color        = opts.StrokeKey or "GlassStroke",
            Transparency = opts.StrokeTransKey or "GlassStrokeTransparency",
        })
        create("UIGradient", {
            Rotation = 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 0.08),
                NumberSequenceKeypoint.new(0.45, 0.54),
                NumberSequenceKeypoint.new(0.75, 0.62),
                NumberSequenceKeypoint.new(1.00, 0.18),
            }),
            Parent = stroke,
        })
    end

    if opts.Specular ~= false then
        local grad = create("UIGradient", {
            Rotation = opts.SpecularRotation or 135,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 0.04),
                NumberSequenceKeypoint.new(0.50, 0.22),
                NumberSequenceKeypoint.new(1.00, 0.36),
            }),
            Parent = frame,
        })
        bindTheme(grad, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.SpecularStart),
                ColorSequenceKeypoint.new(1, p.SpecularEnd),
            })
        end)
    end

    if opts.InnerBevel then
        local bevel = create("Frame", {
            Name                   = "GlassInnerBevel",
            AnchorPoint            = Vector2.new(0.5, 0.5),
            Position               = UDim2.new(0.5, 0, 0.5, 0),
            Size                   = UDim2.new(1, -2, 1, -2),
            BackgroundTransparency = 1,
            BorderSizePixel        = 0,
            ZIndex                 = (frame.ZIndex or 2),
            Parent                 = frame,
        })
        applyCorner(bevel, typeof(r) == "UDim" and r or math.max(2, (tonumber(r) or 14) - 1))
        local innerStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness       = 0.8,
            Parent          = bevel,
        })
        bindTheme(innerStroke, {
            Color        = "InnerRimColor",
            Transparency = "InnerRimTransparency",
        })
        create("UIGradient", {
            Rotation = 90,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0.00, 0.15),
                NumberSequenceKeypoint.new(0.35, 0.82),
                NumberSequenceKeypoint.new(0.80, 0.88),
                NumberSequenceKeypoint.new(1.00, 0.45),
            }),
            Parent = innerStroke,
        })
    end

    if opts.LiquidSheet then
        attachLiquidGlassSheet(frame, r, frame.ZIndex or 2)
    end

    if opts.DepthLayer ~= false then
        local depth = create("Frame", {
            Name                   = "GlassDepthLayer",
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            BorderSizePixel        = 0,
            ZIndex                 = (frame.ZIndex or 2),
            Parent                 = frame,
        })
        applyCorner(depth, r)
        local dg = create("UIGradient", {
            Rotation = 90,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0.0, 0.82),
                NumberSequenceKeypoint.new(0.5, 0.96),
                NumberSequenceKeypoint.new(1.0, 0.74),
            }),
            Parent = depth,
        })
        bindTheme(dg, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.DepthHigh or Color3.fromRGB(255, 255, 255)),
                ColorSequenceKeypoint.new(1, p.DepthLow or Color3.fromRGB(16, 22, 34)),
            })
        end)
    end

    return stroke
end

local function createLiquidLens(parent, radius, baseZ)
    local r = radius or UDim.new(1, 0)
    local z = baseZ or 11

    local halo = create("Frame", {
        Name                   = "LiquidGlassHalo",
        AnchorPoint            = Vector2.new(0.5, 0.5),
        Position               = UDim2.new(0.5, 0, 0.5, 1),
        Size                   = UDim2.new(1, 4, 1, 4),
        BackgroundColor3       = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.90,
        BorderSizePixel        = 0,
        ZIndex                 = math.max(1, z - 3),
        Parent                 = parent,
    })
    applyCorner(halo, r)

    local lens = create("Frame", {
        Name                   = "LiquidGlassLens",
        Size                   = UDim2.new(1, 0, 1, 0),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.68,
        BorderSizePixel        = 0,
        ZIndex                 = z,
        Parent                 = parent,
    })
    applyCorner(lens, r)

    local grad = create("UIGradient", {
        Rotation = 128,
        Offset   = Vector2.new(-0.18, 0),
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 255, 255)),
            ColorSequenceKeypoint.new(0.50, Color3.fromRGB(235, 245, 255)),
            ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 255, 255)),
        }),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.18),
            NumberSequenceKeypoint.new(0.32, 0.86),
            NumberSequenceKeypoint.new(0.68, 0.88),
            NumberSequenceKeypoint.new(1.00, 0.28),
        }),
        Parent = lens,
    })

    local innerRim = create("Frame", {
        Name                   = "LiquidInnerRim",
        AnchorPoint            = Vector2.new(0.5, 0.5),
        Position               = UDim2.new(0.5, 0, 0.5, 0),
        Size                   = UDim2.new(1, -2, 1, -2),
        BackgroundTransparency = 1,
        BorderSizePixel        = 0,
        ZIndex                 = z + 1,
        Parent                 = lens,
    })
    applyCorner(innerRim, r)
    local innerStroke = create("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Color           = Color3.fromRGB(255, 255, 255),
        Thickness       = 1.0,
        Transparency    = 0.35,
        Parent          = innerRim,
    })

    local meniscus = create("Frame", {
        Name                   = "LiquidTopMeniscus",
        Position               = UDim2.new(0.12, 0, 0.10, 0),
        Size                   = UDim2.new(0.76, 0, 0.26, 0),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.14,
        BorderSizePixel        = 0,
        ZIndex                 = z + 2,
        Parent                 = lens,
    })
    applyCorner(meniscus, UDim.new(1, 0))
    create("UIGradient", {
        Rotation = 0,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.82),
            NumberSequenceKeypoint.new(0.50, 0.00),
            NumberSequenceKeypoint.new(1.00, 0.82),
        }),
        Parent = meniscus,
    })

    local bottomCaustic = create("Frame", {
        Name                   = "LiquidBottomCaustic",
        Position               = UDim2.new(0.18, 0, 0.72, 0),
        Size                   = UDim2.new(0.64, 0, 0.14, 0),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.76,
        BorderSizePixel        = 0,
        ZIndex                 = z + 2,
        Parent                 = lens,
    })
    applyCorner(bottomCaustic, UDim.new(1, 0))
    create("UIGradient", {
        Rotation = 0,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0.00, 0.85),
            NumberSequenceKeypoint.new(0.50, 0.00),
            NumberSequenceKeypoint.new(1.00, 0.85),
        }),
        Parent = bottomCaustic,
    })

    local controller = {
        Halo          = halo,
        Lens          = lens,
        Grad          = grad,
        InnerStroke   = innerStroke,
        Meniscus      = meniscus,
        BottomCaustic = bottomCaustic,
    }

    function controller.SetActive(isActive, ratio)
        local rNorm = clamp(ratio or 0.5, 0, 1)
        grad.Offset   = Vector2.new((rNorm - 0.5) * 0.75, isActive and -0.14 or 0)
        grad.Rotation = 128 + (rNorm - 0.5) * 26
        if isActive then
            tween(halo,          0.14, { Size = UDim2.new(1, 8, 1, 8), BackgroundTransparency = 0.80 })
            tween(lens,          0.14, { BackgroundTransparency = 0.84 })
            tween(innerStroke,   0.14, { Thickness = 1.35, Transparency = 0.10 })
            tween(meniscus,      0.14, { BackgroundTransparency = 0.04 })
            tween(bottomCaustic, 0.14, { BackgroundTransparency = 0.42 })
        else
            tween(halo,          0.20, { Size = UDim2.new(1, 4, 1, 4), BackgroundTransparency = 0.90 })
            tween(lens,          0.20, { BackgroundTransparency = 0.68 })
            tween(innerStroke,   0.20, { Thickness = 1.0, Transparency = 0.35 })
            tween(meniscus,      0.20, { BackgroundTransparency = 0.14 })
            tween(bottomCaustic, 0.20, { BackgroundTransparency = 0.76 })
        end
    end

    return controller
end

local function applyDropShadow(parent, radius, spread)
    local r, sp = radius or 18, spread or 8
    local baseZ = math.max(0, (parent.ZIndex or 1) - 1)

    local ambient = create("Frame", {
        Name            = "GlassShadowAmbient",
        AnchorPoint     = Vector2.new(0.5, 0.5),
        Position        = UDim2.new(0.5, 0, 0.5, 4),
        Size            = UDim2.new(1, sp + 8, 1, sp + 8),
        BorderSizePixel = 0,
        ZIndex          = math.max(0, baseZ - 1),
        Parent          = parent,
    })
    applyCorner(ambient, r + math.floor((sp + 8) * 0.5))
    bindTheme(ambient, {
        BackgroundColor3       = "ShadowColor",
        BackgroundTransparency = function(p)
            return clamp((p.ShadowTransparency or 0.70) + 0.16, 0.25, 0.96)
        end,
    })

    local nearShadow = create("Frame", {
        Name            = "GlassShadowNear",
        AnchorPoint     = Vector2.new(0.5, 0.5),
        Position        = UDim2.new(0.5, 0, 0.5, 2),
        Size            = UDim2.new(1, sp, 1, sp),
        BorderSizePixel = 0,
        ZIndex          = baseZ,
        Parent          = parent,
    })
    applyCorner(nearShadow, r + math.floor(sp * 0.5))
    bindTheme(nearShadow, {
        BackgroundColor3       = "ShadowColor",
        BackgroundTransparency = function(p)
            return clamp((p.ShadowTransparency or 0.70) + 0.04, 0.15, 0.96)
        end,
    })

    return nearShadow
end

local function attachInteractiveGlass(btn, normalBgKey, normalTransKey, hoverBgKey, hoverTransKey, onActivate, strokeObj)
    local isHovered, isPressed = false, false
    local function sync(dur)
        local p  = getPalette()
        local bg = isHovered and p[hoverBgKey] or p[normalBgKey]
        local tr = isHovered and p[hoverTransKey] or p[normalTransKey]
        if isPressed then tr = clamp((tr or 0.35) - 0.10, 0.08, 0.95) end
        tween(btn, dur or 0.18, { BackgroundColor3 = bg, BackgroundTransparency = tr })
        if strokeObj then
            tween(strokeObj, dur or 0.18, {
                Color        = isHovered and p.AccentStroke or p.GlassStroke,
                Transparency = isHovered and clamp((p.AccentStrokeTransparency or 0.32) - 0.06, 0.08, 0.9) or p.GlassStrokeTransparency,
            })
        end
    end
    btn.MouseEnter:Connect(function() isHovered = true; sync(0.16) end)
    btn.MouseLeave:Connect(function() isHovered = false; isPressed = false; sync(0.22) end)
    btn.MouseButton1Down:Connect(function() isPressed = true; pulseMotion(0.22); sync(0.10) end)
    btn.MouseButton1Up:Connect(function() isPressed = false; sync(0.18) end)
    if onActivate then btn.MouseButton1Click:Connect(onActivate) end
    return sync
end

local function makeDraggable(dragHandle, targetFrame, onMoved)
    if not UserInputService then return end
    local dragging, dragStart, startPos = false, nil, nil
    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; dragStart = input.Position; startPos = targetFrame.Position
            if MiKiLib._closeDropdowns then MiKiLib._closeDropdowns() end
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if onMoved then onMoved(targetFrame.Position) end
                end
            end)
        end
    end)
    local conn = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            targetFrame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
            pulseMotion(0.16)
        end
    end)
    table.insert(MiKiLib._connections, conn)
end

local function getGuiParent()
    if Players and Players.LocalPlayer then
        local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if pg then return pg end
        local ok, waited = pcall(function() return Players.LocalPlayer:WaitForChild("PlayerGui", 3) end)
        if ok and waited then return waited end
    end
    return getService("CoreGui")
end

local function ensureRootGui(customParent)
    if MiKiLib._rootGui and MiKiLib._rootGui.Parent then return MiKiLib._rootGui end
    local parent = customParent or getGuiParent()
    local gui = create("ScreenGui", {
        Name           = "MiKiLib_LiquidGlass",
        ResetOnSpawn   = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        Parent         = parent,
    })
    MiKiLib._rootGui = gui
    return gui
end

---------------------------------------------------------------------
-- 5. Floating Dropdown Overlay (SaaS Command Palette Glass)
---------------------------------------------------------------------
local _openDropdownClose = nil

local function closeAllDropdowns()
    if _openDropdownClose then
        local fn = _openDropdownClose
        _openDropdownClose = nil
        pcall(fn)
    end
end
MiKiLib._closeDropdowns = closeAllDropdowns

local function createDropdownOverlay(headerBtn, options, listHeight, buildFn, onClose)
    closeAllDropdowns()
    local root = MiKiLib._rootGui
    if not root then return nil, function() end end

    local abs = headerBtn.AbsolutePosition
    local sz  = headerBtn.AbsoluteSize

    local screenH = 768
    local cam = workspace and workspace.CurrentCamera
    if cam then
        local ok, vp = pcall(function() return cam.ViewportSize end)
        if ok and vp then screenH = vp.Y end
    end
    local visibleH   = math.min(listHeight, math.max(64, math.min(210, screenH - 16)))
    local spaceBelow = screenH - (abs.Y + sz.Y + 4)
    local listY
    if spaceBelow >= visibleH or spaceBelow >= abs.Y - 4 then
        listY = clamp(abs.Y + sz.Y + 4, 4, math.max(4, screenH - visibleH - 4))
    else
        listY = clamp(abs.Y - visibleH - 4, 4, math.max(4, screenH - visibleH - 4))
    end

    local overlay = create("Frame", {
        Name             = "_MiKiDropdownOverlay",
        Position         = UDim2.new(0, abs.X, 0, listY),
        Size             = UDim2.new(0, math.max(130, sz.X), 0, 12),
        ClipsDescendants = true,
        ZIndex           = 100,
        Parent           = root,
    })
    applyGlassSurface(overlay, {
        BgKey          = "OverlayBg",
        TransKey       = "OverlayTransparency",
        StrokeKey      = "AccentStroke",
        StrokeTransKey = "AccentStrokeTransparency",
        StrokeThickness= 1.1,
        Radius         = 13,
        InnerBevel     = true,
        LiquidSheet    = true,
        DepthLayer     = false,
    })
    tween(overlay, 0.18, { Size = UDim2.new(0, math.max(130, sz.X), 0, visibleH) })

    local listScroll = create("ScrollingFrame", {
        Name                = "_MiKiDropdownScroll",
        Size                = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        CanvasSize          = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness  = 2,
        BorderSizePixel     = 0,
        ZIndex              = 102,
        Parent              = overlay,
    })
    applyPadding(listScroll, 5, 5, 5, 5)
    create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3), Parent = listScroll })

    local closed = false
    local closeConn = nil
    local function doClose()
        if closed then return end
        closed = true
        if _openDropdownClose == doClose then _openDropdownClose = nil end
        if closeConn then
            pcall(function() closeConn:Disconnect() end)
            closeConn = nil
        end
        if overlay and overlay.Parent then overlay:Destroy() end
        if onClose then pcall(onClose) end
    end
    _openDropdownClose = doClose

    local okBuild, buildErr = pcall(buildFn, listScroll, overlay)
    if not okBuild then
        warn("[MiKiLib] Dropdown build error:", buildErr)
    end

    if UserInputService then
        closeConn = UserInputService.InputBegan:Connect(function(input)
            if input.UserInputType ~= Enum.UserInputType.MouseButton1
               and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            spawnTask(function()
                waitTask(0)
                if closed then
                    if closeConn then pcall(function() closeConn:Disconnect() end); closeConn = nil end
                    return
                end
                if not overlay or not overlay.Parent then
                    doClose()
                    return
                end
                local mx, my = input.Position.X, input.Position.Y
                local ox, oy = overlay.AbsolutePosition.X, overlay.AbsolutePosition.Y
                local ow, oh = overlay.AbsoluteSize.X, overlay.AbsoluteSize.Y
                local hx, hy = headerBtn.AbsolutePosition.X, headerBtn.AbsolutePosition.Y
                local hw, hh = headerBtn.AbsoluteSize.X, headerBtn.AbsoluteSize.Y
                local inOvl = mx >= ox and mx <= ox + ow and my >= oy and my <= oy + oh
                local inHdr = mx >= hx and mx <= hx + hw and my >= hy and my <= hy + hh
                if not inOvl and not inHdr then
                    doClose()
                end
            end)
        end)
        table.insert(MiKiLib._connections, closeConn)
    end

    return overlay, doClose
end

---------------------------------------------------------------------
-- 6. Theme, LeafColor & SaveSettings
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
                    if val ~= nil then props[prop] = val end
                end
                if animate then
                    tween(inst, 0.25, props, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
                else
                    for k, v in pairs(props) do inst[k] = v end
                end
            end
            if entry.Applier then entry.Applier(inst, palette, animate) end
        end
    end
    MiKiLib._themeBindings = alive

    local aliveSheets = {}
    for _, s in ipairs(MiKiLib._liquidSheets) do
        if s.Sheet and s.Sheet.Parent then
            table.insert(aliveSheets, s)
        end
    end
    MiKiLib._liquidSheets = aliveSheets

    for _, w in ipairs(MiKiLib._windows) do
        if w._onStyleChanged then w._onStyleChanged(MiKiLib._theme, MiKiLib._leafColor, palette) end
    end
end

function MiKiLib:GetTheme() return self._theme end
function MiKiLib:SetTheme(name)
    if name ~= "Light" and name ~= "Dark" then return false end
    self._theme = name
    refreshAllBoundStyles(true)
    return true
end
function MiKiLib:GetLeafColor() return self._leafColor end
function MiKiLib:SetLeafColor(colorOrHex)
    local c = typeof and typeof(colorOrHex) == "Color3" and colorOrHex or hexToColor3(colorOrHex)
    self._leafColor = c
    refreshAllBoundStyles(true)
    for _, fn in ipairs(self._leafBindings) do pcall(fn, c, colorToHex(c)) end
    return c
end
function MiKiLib:OnLeafColorChanged(fn)
    if type(fn) == "function" then table.insert(self._leafBindings, fn) end
end
function MiKiLib:SetSimGameMotion(enabled)
    self._simGameMotion = enabled == true
    if self._simGameMotion then pulseMotion(0.6) end
end
function MiKiLib:GetSimGameMotion() return self._simGameMotion end

local function getExecutorEnv()
    if type(getgenv) == "function" then
        local ok, env = pcall(getgenv)
        if ok and type(env) == "table" then return env end
    end
    return _G
end

local function getFileApi()
    local env = getExecutorEnv()
    local function resolve(name)
        local fn = (env and rawget(env, name)) or rawget(_G, name)
        return type(fn) == "function" and fn or nil
    end
    local wf  = resolve("writefile")
    local rf  = resolve("readfile")
    local isf = resolve("isfile")
    if wf and rf and isf then
        return {
            writefile  = wf,
            readfile   = rf,
            isfile     = isf,
            delfile    = resolve("delfile"),
            makefolder = resolve("makefolder"),
            isfolder   = resolve("isfolder"),
        }
    end
    return nil
end

local function sanitizeSlotName(slot)
    local clean = string.gsub(tostring(slot or "default"), "[^%w_%-]", "_")
    return clean ~= "" and clean or "default"
end

local function getSlotFilePath(slotName, fs)
    local folder   = MiKiLib._persistence.SaveFolder or "MiKiLib_Configs"
    local fileName = (MiKiLib._persistence.AttributePrefix or "MiKiLib_Slot_") .. sanitizeSlotName(slotName) .. ".json"
    if fs and fs.makefolder then
        local exists = false
        if fs.isfolder then
            local ok, res = pcall(fs.isfolder, folder)
            exists = ok and res == true
        end
        if not exists then pcall(fs.makefolder, folder) end
        if not fs.isfolder or (select(2, pcall(fs.isfolder, folder)) == true) then
            return folder .. "/" .. fileName
        end
    end
    return fileName
end

function MiKiLib:ConfigurePersistence(opts)
    if type(opts) ~= "table" then return end
    if opts.OnSave ~= nil   then self._persistence.OnSave   = opts.OnSave end
    if opts.OnLoad ~= nil   then self._persistence.OnLoad   = opts.OnLoad end
    if opts.OnDelete ~= nil then self._persistence.OnDelete = opts.OnDelete end
    if type(opts.AttributePrefix) == "string" and opts.AttributePrefix ~= "" then
        self._persistence.AttributePrefix = opts.AttributePrefix
    end
    if type(opts.SaveFolder) == "string" and opts.SaveFolder ~= "" then
        self._persistence.SaveFolder = opts.SaveFolder
    end
    if opts.UseFileStorage ~= nil then self._persistence.UseFileStorage = opts.UseFileStorage == true end
    if opts.AutoSave ~= nil then
        self._persistence.AutoSave        = opts.AutoSave == true
        self.SaveSettingsModule.AutoSave  = self._persistence.AutoSave
    end
    if opts.AutoLoad ~= nil then self._persistence.AutoLoad = opts.AutoLoad == true end
    if type(opts.AutoSaveSlot) == "string" and opts.AutoSaveSlot ~= "" then
        self._persistence.AutoSaveSlot       = opts.AutoSaveSlot
        self.SaveSettingsModule.CurrentSlot  = opts.AutoSaveSlot
    end
end

local function triggerAutoSave()
    if MiKiLib._isImporting then return end
    if MiKiLib._persistence.AutoSave then
        MiKiLib:SaveSettings(MiKiLib._persistence.AutoSaveSlot or "default")
    end
end

function MiKiLib:SetCustomPreference(k, v) self._customPrefs[k] = v end
function MiKiLib:GetCustomPreference(k) return self._customPrefs[k] end

function MiKiLib:GetFlagsTable()
    local out = {}
    for flag, item in pairs(self._flags) do
        if item and item.Serialize then out[flag] = item:Serialize() end
    end
    return out
end

function MiKiLib:ExportSettings()
    return jsonEncode({
        Version     = self.Version,
        Theme       = self._theme,
        LeafHex     = colorToHex(self._leafColor),
        ActiveTab   = self._activeTabName,
        Preferences = self._customPrefs,
        Flags       = self:GetFlagsTable(),
    })
end

function MiKiLib:ImportSettings(jsonStr, silent)
    local data, err = jsonDecode(jsonStr)
    if type(data) ~= "table" then return false, err or "Invalid JSON" end
    self._didManualImport = true
    self._isImporting     = true
    local ok, importErr = pcall(function()
        if data.LeafHex then self:SetLeafColor(data.LeafHex) end
        if data.Theme == "Light" or data.Theme == "Dark" then self:SetTheme(data.Theme) end
        if type(data.Preferences) == "table" then
            for k, v in pairs(data.Preferences) do self._customPrefs[k] = v end
            for _, w in ipairs(self._windows) do
                if data.Preferences.WindowPos and w.MainFrame then
                    local p = data.Preferences.WindowPos
                    if type(p) == "table" and p.XScale ~= nil and p.XOffset ~= nil and p.YScale ~= nil and p.YOffset ~= nil then
                        w.MainFrame.Position = UDim2.new(p.XScale, p.XOffset, p.YScale, p.YOffset)
                    end
                end
            end
        end
        if type(data.Flags) == "table" then
            self._pendingSilent = silent == true
            for flag, raw in pairs(data.Flags) do
                local item = self._flags[flag]
                if item and item.Deserialize then
                    item:Deserialize(raw, silent)
                else
                    self._pendingFlags[flag] = raw
                end
            end
        end
        if type(data.ActiveTab) == "string" and data.ActiveTab ~= "" then
            self._activeTabName = data.ActiveTab
            for _, w in ipairs(self._windows) do
                if w.SelectTab then w:SelectTab(data.ActiveTab, true) end
            end
        end
    end)
    self._isImporting = false
    if not ok then return false, tostring(importErr) end
    return true, nil
end

function MiKiLib:SaveSettings(slotName)
    local slot    = tostring(slotName or self._persistence.AutoSaveSlot or "default")
    local jsonStr = self:ExportSettings()
    self._savedSlots[slot] = jsonStr

    local hasOnSave = type(self._persistence.OnSave) == "function"
    if hasOnSave then
        local ok, err = pcall(self._persistence.OnSave, slot, jsonStr)
        if not ok then return false, tostring(err) end
    end

    if self._persistence.UseFileStorage ~= false and (not hasOnSave or type(self._persistence.OnLoad) ~= "function") then
        local fs = getFileApi()
        if fs then
            local path = getSlotFilePath(slot, fs)
            pcall(fs.writefile, path, jsonStr)
        end
    end

    if Players and Players.LocalPlayer and Players.LocalPlayer.SetAttribute then
        pcall(function() Players.LocalPlayer:SetAttribute(self._persistence.AttributePrefix .. slot, jsonStr) end)
    end
    return true, jsonStr
end

function MiKiLib:LoadSettings(slotName, silent)
    local slot = tostring(slotName or self._persistence.AutoSaveSlot or "default")
    local jsonStr
    if type(self._persistence.OnLoad) == "function" then
        local ok, loaded = pcall(self._persistence.OnLoad, slot)
        if ok and type(loaded) == "string" and loaded ~= "" then jsonStr = loaded end
    end
    if not jsonStr and self._persistence.UseFileStorage ~= false then
        local fs = getFileApi()
        if fs then
            local path = getSlotFilePath(slot, fs)
            local okExists, exists = pcall(fs.isfile, path)
            if okExists and exists then
                local okRead, content = pcall(fs.readfile, path)
                if okRead and type(content) == "string" and content ~= "" then
                    jsonStr = content
                end
            end
        end
    end
    if not jsonStr and Players and Players.LocalPlayer and Players.LocalPlayer.GetAttribute then
        local ok, attr = pcall(function() return Players.LocalPlayer:GetAttribute(self._persistence.AttributePrefix .. slot) end)
        if ok and type(attr) == "string" and attr ~= "" then jsonStr = attr end
    end
    if not jsonStr then jsonStr = self._savedSlots[slot] end
    if not jsonStr then return false, "No saved data in slot '" .. slot .. "'" end
    return self:ImportSettings(jsonStr, silent)
end

function MiKiLib:DeleteSlot(slotName)
    local slot = tostring(slotName or self._persistence.AutoSaveSlot or "default")
    self._savedSlots[slot] = nil
    if type(self._persistence.OnDelete) == "function" then pcall(self._persistence.OnDelete, slot) end
    if self._persistence.UseFileStorage ~= false then
        local fs = getFileApi()
        if fs and fs.delfile then
            local path = getSlotFilePath(slot, fs)
            local okExists, exists = pcall(fs.isfile, path)
            if okExists and exists then pcall(fs.delfile, path) end
        end
    end
    if Players and Players.LocalPlayer and Players.LocalPlayer.SetAttribute then
        pcall(function() Players.LocalPlayer:SetAttribute(self._persistence.AttributePrefix .. slot, nil) end)
    end
    return true
end

MiKiLib.SaveSettingsModule = {
    Prefix      = "MiKiLib_Slot_",
    CurrentSlot = "default",
    AutoSave    = true,
    Save        = function(self, slot) return MiKiLib:SaveSettings(slot or self.CurrentSlot) end,
    Load        = function(self, slot, silent) return MiKiLib:LoadSettings(slot or self.CurrentSlot, silent) end,
    Delete      = function(self, slot) return MiKiLib:DeleteSlot(slot or self.CurrentSlot) end,
    Import      = function(_, jsonStr, s) return MiKiLib:ImportSettings(jsonStr, s) end,
    Export      = function() return MiKiLib:ExportSettings() end,
    SetAutoSave = function(self, enabled, slot)
        self.AutoSave = enabled == true
        if slot then self.CurrentSlot = slot end
        MiKiLib:ConfigurePersistence({ AutoSave = self.AutoSave, AutoSaveSlot = self.CurrentSlot })
    end,
}

---------------------------------------------------------------------
-- 7. Luxury SaaS Notification Toast System
---------------------------------------------------------------------
local function ensureNotifyContainer(customParent)
    if MiKiLib._notifyContainer and MiKiLib._notifyContainer.Parent then return MiKiLib._notifyContainer end
    local root = ensureRootGui(customParent)
    local c = create("Frame", {
        Name                   = "MiKiLib_Notifications",
        AnchorPoint            = Vector2.new(1, 1),
        Position               = UDim2.new(1, -16, 1, -16),
        Size                   = UDim2.new(0, 306, 1, -32),
        BackgroundTransparency = 1,
        ZIndex                 = 60,
        Parent                 = root,
    })
    create("UIListLayout", {
        SortOrder           = Enum.SortOrder.LayoutOrder,
        VerticalAlignment   = Enum.VerticalAlignment.Bottom,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding             = UDim.new(0, 9),
        Parent              = c,
    })
    MiKiLib._notifyContainer = c
    return c
end

function MiKiLib:Notify(opts)
    opts = opts or {}
    local title    = opts.Title or "MiKiLib"
    local badge    = opts.Badge or "SaaS"
    local heading  = opts.Heading or opts.Subtitle or "Notification"
    local message  = opts.Message or opts.Description or ""
    local footer   = opts.Footer or "MiKiLib · Liquid Glass"
    local duration = opts.Duration
    if duration == nil then duration = 3.2 end

    local container = ensureNotifyContainer(opts.Parent)
    local wrapper = create("Frame", {
        Name                   = "NotificationItem",
        Size                   = UDim2.new(1, 0, 0, 100),
        BackgroundTransparency = 1,
        ClipsDescendants       = false,
        ZIndex                 = 61,
        Parent                 = container,
    })
    local card = create("Frame", {
        Name     = "GlassToast",
        Position = UDim2.new(0, 36, 0, 0),
        Size     = UDim2.new(1, 0, 1, 0),
        ZIndex   = 62,
        Parent   = wrapper,
    })
    applyGlassSurface(card, {
        BgKey          = "OverlayBg",
        TransKey       = "OverlayTransparency",
        StrokeKey      = "AccentStroke",
        StrokeTransKey = "AccentStrokeTransparency",
        StrokeThickness= 1.1,
        Radius         = 16,
        InnerBevel     = true,
        LiquidSheet    = true,
        DepthLayer     = false,
    })
    applyDropShadow(card, 16, 6)
    applyPadding(card, 9, 12, 9, 12)

    local orbHalo = create("Frame", {
        Name             = "LeafOrbHalo",
        Position         = UDim2.new(0, -2, 0, 2),
        Size             = UDim2.new(0, 14, 0, 14),
        BorderSizePixel  = 0,
        ZIndex           = 64,
        Parent           = card,
    })
    applyCorner(orbHalo, UDim.new(1, 0))
    bindTheme(orbHalo, { BackgroundColor3 = "LeafGreen", BackgroundTransparency = function() return 0.72 end })

    local orb = create("Frame", {
        Name            = "LeafOrb",
        AnchorPoint     = Vector2.new(0.5, 0.5),
        Position        = UDim2.new(0.5, 0, 0.5, 0),
        Size            = UDim2.new(0, 7, 0, 7),
        BorderSizePixel = 0,
        ZIndex          = 65,
        Parent          = orbHalo,
    })
    applyCorner(orb, UDim.new(1, 0))
    bindTheme(orb, { BackgroundColor3 = "LeafGreenBright" })

    local titleLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 18, 0, 1),
        Size                   = UDim2.new(1, -112, 0, 16),
        Font                   = Enum.Font.GothamBold,
        Text                   = title,
        TextSize               = 11,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 65,
        Parent                 = card,
    })
    bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

    local badgePill = create("Frame", {
        AnchorPoint     = Vector2.new(1, 0),
        Position        = UDim2.new(1, -22, 0, 0),
        Size            = UDim2.new(0, 74, 0, 17),
        BorderSizePixel = 0,
        ZIndex          = 65,
        Parent          = card,
    })
    applyCorner(badgePill, UDim.new(1, 0))
    bindTheme(badgePill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })
    local bpStroke = create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 0.8, Parent = badgePill })
    bindTheme(bpStroke, { Color = "AccentStroke", Transparency = function() return 0.45 end })

    local badgeTxt = create("TextLabel", {
        BackgroundTransparency = 1,
        Size                   = UDim2.new(1, 0, 1, 0),
        Font                   = Enum.Font.GothamBold,
        Text                   = string.upper(tostring(badge)),
        TextSize               = 8,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        ZIndex                 = 66,
        Parent                 = badgePill,
    })
    bindTheme(badgeTxt, { TextColor3 = "LeafGreenBright" })

    local closeBtn = create("TextButton", {
        AnchorPoint            = Vector2.new(1, 0),
        Position               = UDim2.new(1, 0, 0, -1),
        Size                   = UDim2.new(0, 18, 0, 18),
        BackgroundTransparency = 1,
        Font                   = Enum.Font.GothamBold,
        Text                   = "×",
        TextSize               = 14,
        AutoButtonColor        = false,
        ZIndex                 = 66,
        Parent                 = card,
    })
    bindTheme(closeBtn, { TextColor3 = "TextMuted" })

    local headingLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 0, 0, 20),
        Size                   = UDim2.new(1, 0, 0, 15),
        Font                   = Enum.Font.GothamSemibold,
        Text                   = heading,
        TextSize               = 11,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 65,
        Parent                 = card,
    })
    bindTheme(headingLbl, { TextColor3 = "LeafGreenBright" })

    local msgLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 0, 0, 36),
        Size                   = UDim2.new(1, 0, 0, 27),
        Font                   = Enum.Font.Gotham,
        Text                   = message,
        TextSize               = 10,
        TextWrapped            = true,
        TextXAlignment         = Enum.TextXAlignment.Left,
        TextYAlignment         = Enum.TextYAlignment.Top,
        ZIndex                 = 65,
        Parent                 = card,
    })
    bindTheme(msgLbl, { TextColor3 = "TextSecondary" })

    local footerLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 0, 1, -15),
        Size                   = UDim2.new(1, 0, 0, 12),
        Font                   = Enum.Font.GothamMedium,
        Text                   = footer,
        TextSize               = 9,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 65,
        Parent                 = card,
    })
    bindTheme(footerLbl, { TextColor3 = "TextMuted" })

    local progressTrack = create("Frame", {
        AnchorPoint     = Vector2.new(0, 1),
        Position        = UDim2.new(0, 0, 1, 2),
        Size            = UDim2.new(1, 0, 0, 3),
        BorderSizePixel = 0,
        ZIndex          = 65,
        Parent          = card,
    })
    applyCorner(progressTrack, UDim.new(1, 0))
    bindTheme(progressTrack, { BackgroundColor3 = "SwitchTrackOff", BackgroundTransparency = "SwitchTrackOffTransparency" })

    local progressFill = create("Frame", {
        Size            = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        ZIndex          = 66,
        Parent          = progressTrack,
    })
    applyCorner(progressFill, UDim.new(1, 0))
    bindTheme(progressFill, { BackgroundColor3 = "LeafGreenBright" })

    tween(card, 0.30, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

    local dismissed = false
    local function dismiss()
        if dismissed then return end
        dismissed = true
        tween(card, 0.22, { Position = UDim2.new(0, 48, 0, 0), BackgroundTransparency = 1 })
        tween(wrapper, 0.22, { Size = UDim2.new(1, 0, 0, 0) })
        spawnTask(function()
            waitTask(0.24)
            if wrapper and wrapper.Parent then wrapper:Destroy() end
        end)
    end

    closeBtn.MouseButton1Click:Connect(dismiss)
    if duration > 0 then
        tween(progressFill, duration, { Size = UDim2.new(0, 0, 1, 0) }, Enum.EasingStyle.Linear)
        spawnTask(function() waitTask(duration); dismiss() end)
    else
        progressTrack.Visible = false
    end
    return { Dismiss = dismiss, Instance = card }
end

---------------------------------------------------------------------
-- 8. Controls (Luxury SaaS + Full Liquid Glass)
---------------------------------------------------------------------
local function registerFlag(flag, api)
    if type(flag) == "string" and flag ~= "" then
        MiKiLib._flags[flag] = api
        if MiKiLib._pendingFlags[flag] ~= nil and api and api.Deserialize then
            local raw = MiKiLib._pendingFlags[flag]
            MiKiLib._pendingFlags[flag] = nil
            local prevImporting = MiKiLib._isImporting
            MiKiLib._isImporting = true
            pcall(function() api:Deserialize(raw, MiKiLib._pendingSilent) end)
            MiKiLib._isImporting = prevImporting
        end
    end
end

local function createControlRow(container, height, order)
    local h = height or 40
    local row = create("Frame", {
        Name             = "ControlRow",
        Size             = UDim2.new(1, 0, 0, h),
        LayoutOrder      = order or 1,
        ClipsDescendants = false,
        ZIndex           = 6,
        Parent           = container,
    })
    local stroke = applyGlassSurface(row, {
        BgKey           = "ControlBg",
        TransKey        = "ControlTransparency",
        StrokeKey       = "GlassStroke",
        StrokeTransKey  = "GlassStrokeTransparency",
        StrokeThickness = 0.9,
        Radius          = 13,
        InnerBevel      = true,
        DepthLayer      = true,
    })
    applyPadding(row, 6, 10, 6, 10)
    return row, stroke
end

local function attachSectionMethods(target, container, sectionScope)
    local nextOrder = 0
    local function getOrder() nextOrder = nextOrder + 1; return nextOrder end
    local autoFlagCounts = {}
    local function resolveFlag(opts, label)
        if opts and opts.NoFlag == true then return nil end
        if opts and type(opts.Flag) == "string" and opts.Flag ~= "" then return opts.Flag end
        local base = "__auto_" .. sanitizeSlotName((sectionScope or "root") .. "_" .. tostring(label or "ctrl"))
        autoFlagCounts[base] = (autoFlagCounts[base] or 0) + 1
        local idx = autoFlagCounts[base]
        return idx == 1 and base or (base .. "_" .. tostring(idx))
    end

    -- ── AddButton ───────────────────────────────────────────────────
    function target:AddButton(opts)
        opts = opts or {}
        local text     = opts.Text or opts.Name or "Button"
        local desc     = opts.Description
        local isLeaf   = (opts.Variant or "") == "Leaf"
        local callback = opts.Callback
        local height   = desc and 48 or 37

        local btn = create("TextButton", {
            Name             = "GlassButton_" .. text,
            Size             = UDim2.new(1, 0, 0, height),
            LayoutOrder      = getOrder(),
            Text             = "",
            AutoButtonColor  = false,
            ClipsDescendants = true,
            ZIndex           = 6,
            Parent           = container,
        })
        local btnStroke = applyGlassSurface(btn, {
            BgKey           = isLeaf and "LeafGreen" or "ControlBg",
            TransKey        = isLeaf and function() return 0.16 end or "ControlTransparency",
            StrokeKey       = isLeaf and "LeafGreenBright" or "GlassStroke",
            StrokeTransKey  = isLeaf and function() return 0.18 end or "GlassStrokeTransparency",
            StrokeThickness = isLeaf and 1.1 or 0.9,
            Radius          = 12,
            InnerBevel      = true,
            LiquidSheet     = isLeaf,
            DepthLayer      = not isLeaf,
        })
        applyPadding(btn, 6, 10, 6, 10)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(1, -28, 0, desc and 15 or 25),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 8,
            Parent                 = btn,
        })
        bindTheme(titleLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "TextPrimary" })

        if desc then
            local d = create("TextLabel", {
                BackgroundTransparency = 1,
                Position               = UDim2.new(0, 0, 0, 17),
                Size                   = UDim2.new(1, -28, 0, 13),
                Font                   = Enum.Font.Gotham,
                Text                   = desc,
                TextSize               = 9,
                TextTruncate           = Enum.TextTruncate.AtEnd,
                TextXAlignment         = Enum.TextXAlignment.Left,
                ZIndex                 = 8,
                Parent                 = btn,
            })
            bindTheme(d, { TextColor3 = isLeaf and "TextOnLeaf" or "TextMuted" })
        end

        local iconPill = create("Frame", {
            AnchorPoint     = Vector2.new(1, 0.5),
            Position        = UDim2.new(1, 0, 0.5, 0),
            Size            = UDim2.new(0, 20, 0, 20),
            BorderSizePixel = 0,
            ZIndex          = 8,
            Parent          = btn,
        })
        applyCorner(iconPill, UDim.new(1, 0))
        if isLeaf then
            iconPill.BackgroundColor3       = Color3.fromRGB(255, 255, 255)
            iconPill.BackgroundTransparency = 0.80
        else
            bindTheme(iconPill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })
        end

        local iconLbl = create("TextLabel", {
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.GothamBold,
            Text                   = opts.Icon or (isLeaf and "✦" or "›"),
            TextSize               = 12,
            ZIndex                 = 9,
            Parent                 = iconPill,
        })
        bindTheme(iconLbl, { TextColor3 = isLeaf and "TextOnLeaf" or "LeafGreenBright" })

        if isLeaf then
            btn.MouseEnter:Connect(function() tween(btn, 0.16, { BackgroundTransparency = 0.08 }) end)
            btn.MouseLeave:Connect(function() tween(btn, 0.22, { BackgroundTransparency = 0.16 }) end)
            btn.MouseButton1Down:Connect(function() pulseMotion(0.28); tween(btn, 0.10, { BackgroundTransparency = 0.02 }) end)
            btn.MouseButton1Up:Connect(function() tween(btn, 0.16, { BackgroundTransparency = 0.08 }) end)
            btn.MouseButton1Click:Connect(function() pulseMotion(0.30); if callback then callback() end end)
        else
            attachInteractiveGlass(
                btn,
                "ControlBg", "ControlTransparency",
                "ControlHoverBg", "ControlHoverTransparency",
                function() if callback then callback() end end,
                btnStroke
            )
        end

        local api = { Instance = btn }
        function api:SetText(t) titleLbl.Text = tostring(t) end
        function api:Fire() if callback then callback() end end
        return api
    end

    -- ── AddSwitch ───────────────────────────────────────────────────
    function target:AddSwitch(opts)
        opts = opts or {}
        local text     = opts.Text or opts.Name or "Enable Feature"
        local desc     = opts.Description
        local state    = opts.Default == true
        local callback = opts.Callback
        local flag     = resolveFlag(opts, text)
        local height   = desc and 52 or 44

        local row, rowStroke = createControlRow(container, height, getOrder())

        local clickZone = create("TextButton", {
            Size                   = UDim2.new(1, -70, 1, 0),
            BackgroundTransparency = 1,
            Text                   = "",
            AutoButtonColor        = false,
            ZIndex                 = 7,
            Parent                 = row,
        })
        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Position               = UDim2.new(0, 0, 0, desc and 2 or 0),
            Size                   = UDim2.new(1, -72, 0, desc and 16 or 32),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })
        if desc then
            local d = create("TextLabel", {
                BackgroundTransparency = 1,
                Position               = UDim2.new(0, 0, 0, 20),
                Size                   = UDim2.new(1, -72, 0, 13),
                Font                   = Enum.Font.Gotham,
                Text                   = desc,
                TextSize               = 9,
                TextTruncate           = Enum.TextTruncate.AtEnd,
                TextXAlignment         = Enum.TextXAlignment.Left,
                ZIndex                 = 7,
                Parent                 = row,
            })
            bindTheme(d, { TextColor3 = "TextMuted" })
        end

        local track = create("TextButton", {
            Name                   = "LiquidSwitchTrack",
            AnchorPoint            = Vector2.new(1, 0.5),
            Position               = UDim2.new(1, 0, 0.5, 0),
            Size                   = UDim2.new(0, 60, 0, 28),
            Text                   = "",
            AutoButtonColor        = false,
            BackgroundTransparency = 0,
            BorderSizePixel        = 0,
            ClipsDescendants       = false,
            ZIndex                 = 8,
            Parent                 = row,
        })
        applyCorner(track, UDim.new(1, 0))
        local trackStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness       = 0.9,
            Parent          = track,
        })

        local droplet = create("Frame", {
            Name                   = "LiquidGlassPill",
            AnchorPoint            = Vector2.new(0.5, 0.5),
            Position               = UDim2.new(0, state and 40 or 20, 0.5, 0),
            Size                   = UDim2.new(0, 34, 0, 22),
            BackgroundColor3       = Color3.new(1, 1, 1),
            BackgroundTransparency = 0.04,
            BorderSizePixel        = 0,
            ZIndex                 = 11,
            Parent                 = track,
        })
        applyCorner(droplet, UDim.new(1, 0))
        local dropletStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Color           = Color3.new(1, 1, 1),
            Thickness       = 1.2,
            Transparency    = 0.25,
            Parent          = droplet,
        })
        local dropletLens = createLiquidLens(droplet, UDim.new(1, 0), 12)

        local function setLiquidActive(isActive, ratio)
            dropletLens.SetActive(isActive, ratio)
            if isActive then
                tween(droplet, 0.14, { Size = UDim2.new(0, 44, 0, 30), BackgroundTransparency = 0.58 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                tween(dropletStroke, 0.14, { Thickness = 1.6, Transparency = 0.08 })
            else
                tween(droplet, 0.20, { Size = UDim2.new(0, 34, 0, 22), BackgroundTransparency = 0.04 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                tween(dropletStroke, 0.20, { Thickness = 1.2, Transparency = 0.25 })
            end
        end

        local animToken = 0
        local draggingSwitch, dragMoved, dragStartX, currentRatio = false, false, 0, state and 1 or 0
        local lastDragOn = state

        local function renderSwitch(animate)
            local p      = getPalette()
            local tColor = state and p.LeafGreen or p.SwitchTrackOff
            local tTrans = state and 0.06 or (p.SwitchTrackOffTransparency or 0.22)
            local sColor = state and p.LeafGreenBright or p.GlassStroke
            local sTrans = state and 0.28 or p.GlassStrokeTransparency
            local tPos   = UDim2.new(0, state and 40 or 20, 0.5, 0)
            currentRatio = state and 1 or 0
            if animate then
                animToken = animToken + 1
                local myToken = animToken
                pulseMotion(0.35)
                setLiquidActive(true, currentRatio)
                tween(track, 0.24, { BackgroundColor3 = tColor, BackgroundTransparency = tTrans }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                tween(trackStroke, 0.24, { Color = sColor, Transparency = sTrans })
                tween(droplet, 0.32, { Position = tPos }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
                if rowStroke then
                    tween(rowStroke, 0.24, {
                        Color        = state and p.AccentStroke or p.GlassStroke,
                        Transparency = state and clamp((p.AccentStrokeTransparency or 0.32) + 0.14, 0.15, 0.90) or p.GlassStrokeTransparency,
                    })
                end
                spawnTask(function()
                    waitTask(0.22)
                    if droplet and droplet.Parent and animToken == myToken and not draggingSwitch then
                        setLiquidActive(false, currentRatio)
                    end
                end)
            else
                track.BackgroundColor3         = tColor
                track.BackgroundTransparency   = tTrans
                trackStroke.Color              = sColor
                trackStroke.Transparency       = sTrans
                droplet.Position               = tPos
                droplet.Size                   = UDim2.new(0, 34, 0, 22)
                droplet.BackgroundTransparency = 0.04
                dropletLens.SetActive(false, currentRatio)
                if rowStroke then
                    rowStroke.Color        = state and p.AccentStroke or p.GlassStroke
                    rowStroke.Transparency = state and clamp((p.AccentStrokeTransparency or 0.32) + 0.14, 0.15, 0.90) or p.GlassStrokeTransparency
                end
            end
        end

        bindTheme(track, nil, function(_, _, isUpdate) renderSwitch(isUpdate) end)

        local api = { Instance = row, Flag = flag }
        function api:Set(val, silent)
            local ns = val == true
            if ns == state and not silent then renderSwitch(true); return end
            state = ns
            renderSwitch(true)
            if not silent then if callback then callback(state) end; triggerAutoSave() end
        end
        function api:Get() return state end
        function api:Serialize() return state end
        function api:Deserialize(raw, silent) if type(raw) == "boolean" then self:Set(raw, silent) end end

        local function applyDragRatio(r)
            currentRatio = clamp(r, 0, 1)
            local p = getPalette()
            droplet.Position = UDim2.new(0, 20 + currentRatio * 20, 0.5, 0)
            dropletLens.SetActive(true, currentRatio)
            local nowOn = currentRatio >= 0.5
            if nowOn ~= lastDragOn then
                lastDragOn = nowOn
                tween(track, 0.18, {
                    BackgroundColor3       = nowOn and p.LeafGreen or p.SwitchTrackOff,
                    BackgroundTransparency = nowOn and 0.06 or (p.SwitchTrackOffTransparency or 0.22),
                }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end
            pulseMotion(0.20)
        end

        local pressingRow = false
        clickZone.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                pressingRow = true
                animToken = animToken + 1
                setLiquidActive(true, currentRatio)
            end
        end)
        clickZone.MouseLeave:Connect(function()
            if pressingRow and not draggingSwitch then
                pressingRow = false
                setLiquidActive(false, currentRatio)
            end
        end)

        track.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingSwitch = true; dragMoved = false; dragStartX = input.Position.X
                currentRatio   = state and 1 or 0
                lastDragOn     = state
                animToken      = animToken + 1
                setLiquidActive(true, currentRatio)
            end
        end)
        if UserInputService then
            local c1 = UserInputService.InputChanged:Connect(function(input)
                if not draggingSwitch then return end
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    if not dragMoved and math.abs(input.Position.X - dragStartX) > 3 then dragMoved = true end
                    if dragMoved then
                        local ax, sx = track.AbsolutePosition.X, track.AbsoluteSize.X
                        if sx > 0 then applyDragRatio((input.Position.X - ax - 20) / math.max(1, sx - 40)) end
                    end
                end
            end)
            local c2 = UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
                if pressingRow then
                    pressingRow = false
                    local releaseToken = animToken
                    spawnTask(function()
                        waitTask(0.05)
                        if droplet and droplet.Parent and animToken == releaseToken and not draggingSwitch then
                            setLiquidActive(false, currentRatio)
                        end
                    end)
                end
                if not draggingSwitch then return end
                draggingSwitch = false
                if dragMoved then
                    local prevState = state
                    state = currentRatio >= 0.5
                    renderSwitch(true)
                    if state ~= prevState then
                        if callback then callback(state) end
                        triggerAutoSave()
                    end
                else
                    api:Set(not state, false)
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end
        clickZone.MouseButton1Click:Connect(function()
            pressingRow = false
            api:Set(not state, false)
        end)
        registerFlag(flag, api)
        return api
    end

    function target:AddToggle(opts)
        return self:AddSwitch(opts)
    end

    -- ── AddSlider ───────────────────────────────────────────────────
    function target:AddSlider(opts)
        opts = opts or {}
        local text     = opts.Text or opts.Name or "Slider"
        local minVal   = opts.Min or 0
        local maxVal   = opts.Max or 100
        local step     = opts.Step or opts.Increment or 1
        local suffix   = opts.Suffix or ""
        local value    = clamp(roundToStep(opts.Default or minVal, step), minVal, maxVal)
        local callback = opts.Callback
        local flag     = resolveFlag(opts, text)

        local row = createControlRow(container, 56, getOrder())

        local topRow = create("Frame", { Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, ZIndex = 7, Parent = row })
        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(0.68, 0, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = topRow,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valPill = create("Frame", {
            AnchorPoint     = Vector2.new(1, 0.5),
            Position        = UDim2.new(1, 0, 0.5, 0),
            AutomaticSize   = Enum.AutomaticSize.X,
            Size            = UDim2.new(0, 32, 0, 17),
            BorderSizePixel = 0,
            ZIndex          = 7,
            Parent          = topRow,
        })
        applyCorner(valPill, UDim.new(1, 0))
        applyPadding(valPill, 0, 7, 0, 7)
        bindTheme(valPill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })

        local valBadge = create("TextLabel", {
            Size                   = UDim2.new(0, 0, 1, 0),
            AutomaticSize          = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Code,
            Text                   = formatNumber(value, step) .. suffix,
            TextSize               = 10,
            ZIndex                 = 8,
            Parent                 = valPill,
        })
        bindTheme(valBadge, { TextColor3 = "LeafGreenBright" })

        local trackHit = create("TextButton", {
            Position               = UDim2.new(0, 0, 0, 22),
            Size                   = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            Text                   = "",
            AutoButtonColor        = false,
            ZIndex                 = 8,
            Parent                 = row,
        })
        local track = create("Frame", {
            AnchorPoint     = Vector2.new(0, 0.5),
            Position        = UDim2.new(0, 12, 0.5, 0),
            Size            = UDim2.new(1, -24, 0, 6),
            BorderSizePixel = 0,
            ZIndex          = 7,
            Parent          = trackHit,
        })
        applyCorner(track, UDim.new(1, 0))
        bindTheme(track, { BackgroundColor3 = "SwitchTrackOff", BackgroundTransparency = "SwitchTrackOffTransparency" })

        local fill = create("Frame", { Size = UDim2.new(0, 0, 1, 0), BorderSizePixel = 0, ZIndex = 8, Parent = track })
        applyCorner(fill, UDim.new(1, 0))
        bindTheme(fill, { BackgroundColor3 = "LeafGreen" })
        local fillGrad = create("UIGradient", { Rotation = 0, Parent = fill })
        bindTheme(fillGrad, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.LeafDeep),
                ColorSequenceKeypoint.new(1, p.LeafGreenBright),
            })
        end)

        local knob = create("Frame", {
            Name                   = "LiquidSliderLens",
            AnchorPoint            = Vector2.new(0.5, 0.5),
            Position               = UDim2.new(0, 0, 0.5, 0),
            Size                   = UDim2.new(0, 24, 0, 16),
            BackgroundColor3       = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.10,
            BorderSizePixel        = 0,
            ZIndex                 = 11,
            Parent                 = track,
        })
        applyCorner(knob, UDim.new(1, 0))
        local kStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Color           = Color3.fromRGB(255, 255, 255),
            Thickness       = 1.1,
            Transparency    = 0.16,
            Parent          = knob,
        })
        local knobLens = createLiquidLens(knob, UDim.new(1, 0), 12)

        local function setSliderLensActive(active, ratio)
            knobLens.SetActive(active, ratio)
            if active then
                tween(knob,    0.14, { Size = UDim2.new(0, 38, 0, 24), BackgroundTransparency = 0.64 })
                tween(kStroke, 0.14, { Thickness = 1.6, Transparency = 0.06 })
            else
                tween(knob,    0.20, { Size = UDim2.new(0, 24, 0, 16), BackgroundTransparency = 0.10 })
                tween(kStroke, 0.20, { Thickness = 1.1, Transparency = 0.16 })
            end
        end

        local function renderSlider(animate, isDragging)
            local ratio = maxVal > minVal and clamp((value - minVal) / (maxVal - minVal), 0, 1) or 0
            valBadge.Text          = formatNumber(value, step) .. suffix
            knobLens.Grad.Offset   = Vector2.new((ratio - 0.5) * 0.72, isDragging and -0.14 or 0)
            knobLens.Grad.Rotation = 128 + (ratio - 0.5) * 26
            if animate and not isDragging then
                tween(fill, 0.14, { Size = UDim2.new(ratio, 0, 1, 0) })
                tween(knob, 0.14, { Position = UDim2.new(ratio, 0, 0.5, 0) })
            else
                fill.Size     = UDim2.new(ratio, 0, 1, 0)
                knob.Position = UDim2.new(ratio, 0, 0.5, 0)
            end
        end
        renderSlider(false, false)

        local api = { Instance = row, Flag = flag }
        function api:Set(v, silent)
            value = clamp(roundToStep(tonumber(v) or minVal, step), minVal, maxVal)
            renderSlider(true, false)
            if not silent then if callback then callback(value) end; triggerAutoSave() end
        end
        function api:Get() return value end
        function api:Serialize() return value end
        function api:Deserialize(raw, silent) if type(raw) == "number" then self:Set(raw, silent) end end

        local dragging = false
        local function updateFromInput(input)
            local ap, as = track.AbsolutePosition.X, track.AbsoluteSize.X
            if as <= 0 then return end
            pulseMotion(0.22)
            local ratio = clamp((input.Position.X - ap) / as, 0, 1)
            value = clamp(roundToStep(minVal + (maxVal - minVal) * ratio, step), minVal, maxVal)
            renderSlider(false, true)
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

    -- ── AddDropdown (SaaS floating command overlay) ─────────────────
    function target:AddDropdown(opts)
        opts = opts or {}
        local text           = opts.Text or opts.Name or "Dropdown"
        local options        = opts.Options or { "Option A", "Option B", "Option C" }
        local multi          = opts.Multi == true
        local callback       = opts.Callback
        local flag           = resolveFlag(opts, text)
        local isOpen         = false
        local doCloseOverlay = nil
        local activeSyncFns  = nil

        local selected
        if multi then
            selected = {}
            if type(opts.Default) == "table" then
                for _, v in ipairs(opts.Default) do selected[v] = true end
            end
        else
            selected = opts.Default ~= nil and opts.Default or options[1]
        end

        local headerBtn = create("TextButton", {
            Name            = "GlassDropdown_" .. text,
            Size            = UDim2.new(1, 0, 0, 38),
            LayoutOrder     = getOrder(),
            Text            = "",
            AutoButtonColor = false,
            ZIndex          = 6,
            Parent          = container,
        })
        local hdrStroke = applyGlassSurface(headerBtn, {
            BgKey           = "ControlBg",
            TransKey        = "ControlTransparency",
            StrokeKey       = "GlassStroke",
            StrokeTransKey  = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius          = 12,
            InnerBevel      = true,
            DepthLayer      = true,
        })
        applyPadding(headerBtn, 5, 10, 5, 10)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(0.46, 0, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = headerBtn,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local valPill = create("Frame", {
            AnchorPoint     = Vector2.new(1, 0.5),
            Position        = UDim2.new(1, -18, 0.5, 0),
            Size            = UDim2.new(0.50, -20, 0, 22),
            BorderSizePixel = 0,
            ZIndex          = 7,
            Parent          = headerBtn,
        })
        applyCorner(valPill, 8)
        applyPadding(valPill, 0, 6, 0, 6)
        bindTheme(valPill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })

        local valueLbl = create("TextLabel", {
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.GothamBold,
            Text                   = "",
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Right,
            ZIndex                 = 8,
            Parent                 = valPill,
        })
        bindTheme(valueLbl, { TextColor3 = "LeafGreenBright" })

        local chevron = create("TextLabel", {
            AnchorPoint            = Vector2.new(1, 0.5),
            Position               = UDim2.new(1, 0, 0.5, 0),
            Size                   = UDim2.new(0, 14, 0, 14),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.GothamBold,
            Text                   = "▾",
            TextSize               = 11,
            ZIndex                 = 7,
            Parent                 = headerBtn,
        })
        bindTheme(chevron, { TextColor3 = "TextSecondary" })

        local function getDisplayText()
            if multi then
                local chosen = {}
                for _, opt in ipairs(options) do
                    if selected[opt] then table.insert(chosen, tostring(opt)) end
                end
                return #chosen > 0 and table.concat(chosen, ", ") or "None"
            end
            return tostring(selected ~= nil and selected or "Select…")
        end

        valueLbl.Text = getDisplayText()

        local function closeDropdown()
            isOpen = false
            tween(chevron, 0.16, { Rotation = 0 })
            if doCloseOverlay then
                local fn = doCloseOverlay
                doCloseOverlay = nil
                activeSyncFns  = nil
                fn()
            end
        end

        local function buildOptionInOverlay(listContainer)
            local syncFns = {}
            activeSyncFns = syncFns
            for i, opt in ipairs(options) do
                local optBtn = create("TextButton", {
                    Size            = UDim2.new(1, 0, 0, 28),
                    LayoutOrder     = i,
                    Text            = "",
                    AutoButtonColor = false,
                    ZIndex          = 103,
                    Parent          = listContainer,
                })
                applyCorner(optBtn, 9)
                applyPadding(optBtn, 3, 9, 3, 9)

                local dot = create("Frame", {
                    AnchorPoint     = Vector2.new(0, 0.5),
                    Position        = UDim2.new(0, 0, 0.5, 0),
                    Size            = UDim2.new(0, 4, 0, 12),
                    BorderSizePixel = 0,
                    ZIndex          = 104,
                    Parent          = optBtn,
                })
                applyCorner(dot, UDim.new(1, 0))

                local lbl = create("TextLabel", {
                    BackgroundTransparency = 1,
                    Position               = UDim2.new(0, 10, 0, 0),
                    Size                   = UDim2.new(1, -28, 1, 0),
                    Font                   = Enum.Font.GothamSemibold,
                    Text                   = tostring(opt),
                    TextSize               = 10,
                    TextTruncate           = Enum.TextTruncate.AtEnd,
                    TextXAlignment         = Enum.TextXAlignment.Left,
                    ZIndex                 = 104,
                    Parent                 = optBtn,
                })
                local check = create("TextLabel", {
                    AnchorPoint            = Vector2.new(1, 0.5),
                    Position               = UDim2.new(1, 0, 0.5, 0),
                    Size                   = UDim2.new(0, 14, 0, 14),
                    BackgroundTransparency = 1,
                    Font                   = Enum.Font.GothamBold,
                    Text                   = "✓",
                    TextSize               = 10,
                    ZIndex                 = 104,
                    Parent                 = optBtn,
                })

                local function syncItem()
                    local active     = multi and (selected[opt] == true) or (selected == opt)
                    local p          = getPalette()
                    local activeText = (p.Name == "Light") and p.LeafDeep or p.LeafGreenBright
                    optBtn.BackgroundColor3       = active and p.LeafGreen or p.ControlBg
                    optBtn.BackgroundTransparency = active and (p.Name == "Light" and 0.72 or 0.60) or 0.66
                    dot.BackgroundColor3          = p.LeafGreenBright
                    dot.Visible                   = active
                    lbl.TextColor3                = active and activeText or p.TextPrimary
                    check.TextColor3              = activeText
                    check.Visible                 = active
                end
                bindTheme(optBtn, nil, syncItem)
                table.insert(syncFns, syncItem)

                optBtn.MouseEnter:Connect(function()
                    local p      = getPalette()
                    local active = multi and (selected[opt] == true) or (selected == opt)
                    tween(optBtn, 0.14, { BackgroundColor3 = p.ControlHoverBg, BackgroundTransparency = active and 0.50 or 0.28 })
                end)
                optBtn.MouseLeave:Connect(function() syncItem() end)

                optBtn.MouseButton1Click:Connect(function()
                    pulseMotion(0.25)
                    if multi then
                        selected[opt] = not selected[opt]
                        valueLbl.Text = getDisplayText()
                        for _, fn in ipairs(syncFns) do fn() end
                    else
                        selected      = opt
                        valueLbl.Text = getDisplayText()
                        closeDropdown()
                    end
                    if callback then
                        if multi then
                            local list = {}
                            for _, o in ipairs(options) do if selected[o] then table.insert(list, o) end end
                            callback(list)
                        else
                            callback(selected)
                        end
                    end
                    triggerAutoSave()
                end)
            end
        end

        local function openDropdown()
            isOpen = true
            tween(chevron, 0.16, { Rotation = 180 })
            local listH = (#options * 31) + 10
            local _, closeFn = createDropdownOverlay(headerBtn, options, listH, buildOptionInOverlay, function()
                isOpen         = false
                doCloseOverlay = nil
                activeSyncFns  = nil
                tween(chevron, 0.16, { Rotation = 0 })
            end)
            doCloseOverlay = closeFn
        end

        attachInteractiveGlass(
            headerBtn,
            "ControlBg", "ControlTransparency",
            "ControlHoverBg", "ControlHoverTransparency",
            function()
                if isOpen then closeDropdown() else openDropdown() end
            end,
            hdrStroke
        )

        local api = { Instance = headerBtn, Flag = flag }
        function api:Set(val, silent)
            if multi and type(val) == "table" then
                selected = {}
                if #val > 0 then
                    for _, v in ipairs(val) do selected[v] = true end
                else
                    for k, v in pairs(val) do if v == true then selected[k] = true end end
                end
            else
                selected = val
            end
            valueLbl.Text = getDisplayText()
            if activeSyncFns then
                for _, fn in ipairs(activeSyncFns) do pcall(fn) end
            end
            if not silent then if callback then callback(self:Get()) end; triggerAutoSave() end
        end
        function api:Get()
            if multi then
                local res = {}
                for _, o in ipairs(options) do if selected[o] then table.insert(res, o) end end
                return res
            end
            return selected
        end
        function api:SetOptions(newOptions)
            options = newOptions or {}
            valueLbl.Text = getDisplayText()
            if isOpen then closeDropdown(); openDropdown() end
        end
        function api:Serialize() return self:Get() end
        function api:Deserialize(raw, silent) self:Set(raw, silent) end
        registerFlag(flag, api)
        return api
    end

    function target:AddMultiDropdown(opts)
        opts = opts or {}
        opts.Multi = true
        return self:AddDropdown(opts)
    end

    -- ── AddTextBox ──────────────────────────────────────────────────
    function target:AddTextBox(opts)
        opts = opts or {}
        local text         = opts.Text or opts.Name or "Input"
        local placeholder  = opts.Placeholder or "Type here..."
        local defaultText  = opts.Default or ""
        local clearOnFocus = opts.ClearOnFocus == true
        local callback     = opts.Callback
        local flag         = resolveFlag(opts, text)

        local row = createControlRow(container, 50, getOrder())

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(1, 0, 0, 14),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextSecondary" })

        local inputWrap = create("Frame", {
            Position         = UDim2.new(0, 0, 0, 17),
            Size             = UDim2.new(1, 0, 0, 22),
            ClipsDescendants = true,
            ZIndex           = 7,
            Parent           = row,
        })
        local inputStroke = applyGlassSurface(inputWrap, {
            BgKey           = "SidebarBg",
            TransKey        = "SidebarTransparency",
            StrokeKey       = "GlassStroke",
            StrokeTransKey  = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius          = 9,
            DepthLayer      = false,
        })

        local box = create("TextBox", {
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Gotham,
            PlaceholderText        = placeholder,
            Text                   = defaultText,
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            ClearTextOnFocus       = clearOnFocus,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 8,
            Parent                 = inputWrap,
        })
        applyPadding(box, 0, 8, 0, 8)
        bindTheme(box, { TextColor3 = "TextPrimary", PlaceholderColor3 = "TextMuted" })

        box.Focused:Connect(function()
            local p = getPalette()
            tween(inputStroke, 0.16, { Color = p.LeafGreenBright, Transparency = 0.12 })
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
            if not silent then if callback then callback(box.Text, false) end; triggerAutoSave() end
        end
        function api:Get() return box.Text end
        function api:Serialize() return box.Text end
        function api:Deserialize(raw, silent) if type(raw) == "string" then self:Set(raw, silent) end end
        registerFlag(flag, api)
        return api
    end

    -- ── AddKeybind ──────────────────────────────────────────────────
    function target:AddKeybind(opts)
        opts = opts or {}
        local text            = opts.Text or opts.Name or "Keybind"
        local currentKey      = opts.Default or "F"
        local callback        = opts.Callback
        local changedCallback = opts.ChangedCallback
        local flag            = resolveFlag(opts, text)
        local listening       = false

        if typeof and typeof(currentKey) == "EnumItem" then currentKey = currentKey.Name end

        local row = createControlRow(container, 37, getOrder())

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(1, -74, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local keyPill = create("TextButton", {
            AnchorPoint      = Vector2.new(1, 0.5),
            Position         = UDim2.new(1, 0, 0.5, 0),
            Size             = UDim2.new(0, 68, 0, 22),
            Font             = Enum.Font.Code,
            Text             = tostring(currentKey),
            TextSize         = 10,
            TextTruncate     = Enum.TextTruncate.AtEnd,
            AutoButtonColor  = false,
            ClipsDescendants = true,
            ZIndex           = 8,
            Parent           = row,
        })
        applyGlassSurface(keyPill, {
            BgKey           = "LeafSoft",
            TransKey        = "LeafSoftTransparency",
            StrokeKey       = "AccentStroke",
            StrokeTransKey  = "AccentStrokeTransparency",
            StrokeThickness = 0.9,
            Radius          = 9,
            DepthLayer      = false,
        })
        bindTheme(keyPill, { TextColor3 = "LeafGreenBright" })

        keyPill.MouseButton1Click:Connect(function()
            listening = true
            keyPill.Text = "..."
        end)

        if UserInputService then
            local conn = UserInputService.InputBegan:Connect(function(input, gp)
                if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
                local kn = input.KeyCode.Name
                if listening then
                    listening = false
                    if kn ~= "Escape" then
                        currentKey = kn
                        if changedCallback then changedCallback(input.KeyCode) end
                        triggerAutoSave()
                    end
                    keyPill.Text = tostring(currentKey)
                elseif not gp and string.upper(kn) == string.upper(tostring(currentKey)) then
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
            if not silent then if changedCallback then changedCallback(currentKey) end; triggerAutoSave() end
        end
        function api:Get() return currentKey end
        function api:Serialize() return currentKey end
        function api:Deserialize(raw, silent) if type(raw) == "string" then self:Set(raw, silent) end end
        registerFlag(flag, api)
        return api
    end

    -- ── AddColorPicker ──────────────────────────────────────────────
    function target:AddColorPicker(opts)
        opts = opts or {}
        local text     = opts.Text or opts.Name or "Color"
        local curColor = opts.Default or MiKiLib._leafColor
        if type(curColor) == "string" then curColor = hexToColor3(curColor) end
        local syncLeaf = opts.SyncLeaf == true
        local callback = opts.Callback
        local flag     = resolveFlag(opts, text)
        local isOpen   = false
        local h, s, v  = curColor:ToHSV()

        local wrapper = create("Frame", {
            Name                   = "GlassColorPicker_" .. text,
            Size                   = UDim2.new(1, 0, 0, 38),
            BackgroundTransparency = 1,
            ClipsDescendants       = true,
            LayoutOrder            = getOrder(),
            ZIndex                 = 7,
            Parent                 = container,
        })

        local headerBtn = create("TextButton", {
            Size            = UDim2.new(1, 0, 0, 38),
            Text            = "",
            AutoButtonColor = false,
            ZIndex          = 7,
            Parent          = wrapper,
        })
        local hdrStroke = applyGlassSurface(headerBtn, {
            BgKey           = "ControlBg",
            TransKey        = "ControlTransparency",
            StrokeKey       = "GlassStroke",
            StrokeTransKey  = "GlassStrokeTransparency",
            StrokeThickness = 0.9,
            Radius          = 12,
            InnerBevel      = true,
            DepthLayer      = true,
        })
        applyPadding(headerBtn, 5, 10, 5, 10)

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(1, -92, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 8,
            Parent                 = headerBtn,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local hexLbl = create("TextLabel", {
            AnchorPoint            = Vector2.new(1, 0.5),
            Position               = UDim2.new(1, -26, 0.5, 0),
            Size                   = UDim2.new(0, 58, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Code,
            Text                   = colorToHex(curColor),
            TextSize               = 9,
            TextXAlignment         = Enum.TextXAlignment.Right,
            ZIndex                 = 8,
            Parent                 = headerBtn,
        })
        bindTheme(hexLbl, { TextColor3 = "TextSecondary" })

        local swatch = create("Frame", {
            AnchorPoint      = Vector2.new(1, 0.5),
            Position         = UDim2.new(1, 0, 0.5, 0),
            Size             = UDim2.new(0, 18, 0, 18),
            BackgroundColor3 = curColor,
            BorderSizePixel  = 0,
            ZIndex           = 8,
            Parent           = headerBtn,
        })
        applyCorner(swatch, UDim.new(1, 0))
        create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1.1, Color = Color3.fromRGB(255, 255, 255), Transparency = 0.25, Parent = swatch })

        local drawer = create("Frame", {
            Position = UDim2.new(0, 0, 0, 42),
            Size     = UDim2.new(1, 0, 0, 122),
            ZIndex   = 12,
            Parent   = wrapper,
        })
        applyGlassSurface(drawer, {
            BgKey           = "OverlayBg",
            TransKey        = "OverlayTransparency",
            StrokeKey       = "AccentStroke",
            StrokeTransKey  = "AccentStrokeTransparency",
            StrokeThickness = 1.0,
            Radius          = 13,
            InnerBevel      = true,
            DepthLayer      = false,
        })
        applyPadding(drawer, 8, 8, 8, 8)

        local wheelD = 86
        local wheel = create("TextButton", {
            Position         = UDim2.new(0, 2, 0.5, -wheelD / 2),
            Size             = UDim2.new(0, wheelD, 0, wheelD),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            Text             = "",
            AutoButtonColor  = false,
            BorderSizePixel  = 0,
            ZIndex           = 13,
            Parent           = drawer,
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
            AnchorPoint            = Vector2.new(0.5, 0.5),
            Position               = UDim2.new(0.5, 0, 0.5, 0),
            Size                   = UDim2.new(0.58, 0, 0.58, 0),
            BackgroundColor3       = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.25,
            BorderSizePixel        = 0,
            ZIndex                 = 14,
            Parent                 = wheel,
        })
        applyCorner(centerCore, UDim.new(1, 0))

        local wheelLoupe = create("Frame", {
            AnchorPoint      = Vector2.new(0.5, 0.5),
            Position         = UDim2.new(0.5, 0, 0.5, 0),
            Size             = UDim2.new(0, 12, 0, 12),
            BackgroundColor3 = curColor,
            BorderSizePixel  = 0,
            ZIndex           = 16,
            Parent           = wheel,
        })
        applyCorner(wheelLoupe, UDim.new(1, 0))
        create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1.6, Color = Color3.fromRGB(255, 255, 255), Parent = wheelLoupe })

        local valBar = create("TextButton", {
            AnchorPoint      = Vector2.new(1, 0.5),
            Position         = UDim2.new(1, -3, 0.5, 0),
            Size             = UDim2.new(0, 14, 0, wheelD),
            BackgroundColor3 = Color3.fromHSV(h, s, 1),
            Text             = "",
            AutoButtonColor  = false,
            BorderSizePixel  = 0,
            ZIndex           = 13,
            Parent           = drawer,
        })
        applyCorner(valBar, UDim.new(1, 0))
        create("UIGradient", {
            Rotation = 90,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(12, 16, 24)),
            }),
            Parent = valBar,
        })

        local valKnob = create("Frame", {
            AnchorPoint      = Vector2.new(0.5, 0.5),
            Position         = UDim2.new(0.5, 0, 1 - v, 0),
            Size             = UDim2.new(1, 4, 0, 7),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel  = 0,
            ZIndex           = 15,
            Parent           = valBar,
        })
        applyCorner(valKnob, UDim.new(1, 0))

        local mixPreview = create("Frame", {
            Position         = UDim2.new(0, wheelD + 12, 0, 10),
            Size             = UDim2.new(1, -(wheelD + 34), 0, 34),
            BackgroundColor3 = curColor,
            BorderSizePixel  = 0,
            ZIndex           = 13,
            Parent           = drawer,
        })
        applyCorner(mixPreview, 10)
        create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 0.9, Color = Color3.fromRGB(255, 255, 255), Transparency = 0.35, Parent = mixPreview })

        local presetsRow = create("Frame", {
            Position               = UDim2.new(0, wheelD + 12, 0, 52),
            Size                   = UDim2.new(1, -(wheelD + 34), 0, 24),
            BackgroundTransparency = 1,
            ZIndex                 = 13,
            Parent                 = drawer,
        })
        create("UIListLayout", {
            FillDirection     = Enum.FillDirection.Horizontal,
            Padding           = UDim.new(0, 6),
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Parent            = presetsRow,
        })

        local presets = {
            Color3.fromRGB(24, 189, 103),  -- Emerald Leaf
            Color3.fromRGB(56, 189, 248),  -- Cyber Cyan
            Color3.fromRGB(139, 92, 246),  -- Royal Violet
            Color3.fromRGB(218, 178, 96),  -- Champagne Gold
            Color3.fromRGB(244, 63, 94),   -- Crimson Rose
        }

        local function syncColor(silent)
            curColor = Color3.fromHSV(h, s, v)
            swatch.BackgroundColor3     = curColor
            mixPreview.BackgroundColor3 = curColor
            wheelLoupe.BackgroundColor3 = curColor
            valBar.BackgroundColor3     = Color3.fromHSV(h, s, 1)
            hexLbl.Text                 = colorToHex(curColor)
            local angle = h * math.pi * 2
            local rad   = s * 0.44
            wheelLoupe.Position = UDim2.new(0.5 + math.cos(angle) * rad, 0, 0.5 + math.sin(angle) * rad, 0)
            valKnob.Position    = UDim2.new(0.5, 0, 1 - v, 0)
            if syncLeaf then MiKiLib:SetLeafColor(curColor) end
            if not silent and callback then callback(curColor) end
        end

        for _, pCol in ipairs(presets) do
            local dot = create("TextButton", {
                Size             = UDim2.new(0, 15, 0, 15),
                BackgroundColor3 = pCol,
                Text             = "",
                AutoButtonColor  = false,
                BorderSizePixel  = 0,
                ZIndex           = 14,
                Parent           = presetsRow,
            })
            applyCorner(dot, UDim.new(1, 0))
            create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 0.8, Color = Color3.fromRGB(255, 255, 255), Transparency = 0.4, Parent = dot })
            dot.MouseButton1Click:Connect(function()
                h, s, v = pCol:ToHSV()
                syncColor(false)
                triggerAutoSave()
            end)
        end

        syncColor(true)

        local draggingWheel, draggingVal = false, false
        local function updateWheel(input)
            local ax, ay, sx, sy = wheel.AbsolutePosition.X, wheel.AbsolutePosition.Y, wheel.AbsoluteSize.X, wheel.AbsoluteSize.Y
            if sx <= 0 or sy <= 0 then return end
            local dx, dy = input.Position.X - (ax + sx * 0.5), input.Position.Y - (ay + sy * 0.5)
            local angle  = math.atan2(dy, dx)
            if angle < 0 then angle = angle + math.pi * 2 end
            h = angle / (math.pi * 2)
            s = clamp(math.sqrt(dx * dx + dy * dy) / math.max(1, sx * 0.5), 0, 1)
            syncColor(false)
        end
        local function updateVal(input)
            local ay, sy = valBar.AbsolutePosition.Y, valBar.AbsoluteSize.Y
            if sy <= 0 then return end
            v = 1 - clamp((input.Position.Y - ay) / sy, 0, 1)
            syncColor(false)
        end
        wheel.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingWheel = true; updateWheel(input)
            end
        end)
        valBar.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                draggingVal = true; updateVal(input)
            end
        end)
        if UserInputService then
            local c1 = UserInputService.InputChanged:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                    if draggingWheel then updateWheel(input) elseif draggingVal then updateVal(input) end
                end
            end)
            local c2 = UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    if draggingWheel or draggingVal then triggerAutoSave() end
                    draggingWheel = false; draggingVal = false
                end
            end)
            table.insert(MiKiLib._connections, c1)
            table.insert(MiKiLib._connections, c2)
        end

        attachInteractiveGlass(
            headerBtn,
            "ControlBg", "ControlTransparency",
            "ControlHoverBg", "ControlHoverTransparency",
            function()
                isOpen = not isOpen
                tween(wrapper, 0.22, { Size = UDim2.new(1, 0, 0, isOpen and 168 or 38) })
            end,
            hdrStroke
        )

        local api = { Instance = wrapper, Flag = flag }
        function api:Set(color, silent)
            if type(color) == "string" then color = hexToColor3(color) end
            if typeof and typeof(color) == "Color3" then
                h, s, v = color:ToHSV()
                syncColor(silent)
                if not silent then triggerAutoSave() end
            end
        end
        function api:Get() return curColor end
        function api:Serialize() return colorToHex(curColor) end
        function api:Deserialize(raw, silent)
            if type(raw) == "string" then self:Set(hexToColor3(raw), silent)
            elseif type(raw) == "table" and raw.R then self:Set(Color3.fromRGB(raw.R, raw.G, raw.B), silent) end
        end
        registerFlag(flag, api)
        return api
    end

    -- ── AddLabel ────────────────────────────────────────────────────
    function target:AddLabel(opts)
        if type(opts) == "string" then opts = { Text = opts } end
        opts = opts or {}
        local text  = opts.Text or "Label"
        local style = opts.Style or "Normal"
        local colorKey, font, textSize = "TextSecondary", Enum.Font.Gotham, 10
        if style == "Title" then colorKey, font, textSize = "TextPrimary", Enum.Font.GothamBold, 11
        elseif style == "Muted" then colorKey, textSize = "TextMuted", 9
        elseif style == "Leaf" then colorKey, font, textSize = "LeafGreenBright", Enum.Font.GothamBold, 10 end

        local lbl = create("TextLabel", {
            Name                   = "GlassLabel",
            Size                   = UDim2.new(1, 0, 0, 15),
            AutomaticSize          = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Font                   = font,
            Text                   = text,
            TextSize               = textSize,
            TextWrapped            = true,
            TextXAlignment         = Enum.TextXAlignment.Left,
            LayoutOrder            = getOrder(),
            ZIndex                 = 7,
            Parent                 = container,
        })
        applyPadding(lbl, 1, 2, 1, 2)
        bindTheme(lbl, { TextColor3 = colorKey })
        local api = { Instance = lbl }
        function api:SetText(t) lbl.Text = tostring(t or "") end
        return api
    end

    -- ── AddParagraph (Elevated Luxury Telemetry Card) ───────────────
    function target:AddParagraph(opts)
        if type(opts) == "string" then opts = { Text = opts } end
        opts = opts or {}
        local titleText = opts.Title or ""
        local bodyText  = opts.Text or opts.Body or ""

        local wrap = create("Frame", {
            Name          = "GlassParagraph",
            Size          = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            LayoutOrder   = getOrder(),
            ZIndex        = 6,
            Parent        = container,
        })
        applyGlassSurface(wrap, {
            BgKey           = "BadgeBg",
            TransKey        = "BadgeBgTransparency",
            StrokeKey       = "GlassStroke",
            StrokeTransKey  = function(p) return clamp((p.GlassStrokeTransparency or 0.6) + 0.14, 0.20, 0.92) end,
            StrokeThickness = 0.8,
            Radius          = 11,
            DepthLayer      = false,
        })
        applyPadding(wrap, 6, 10, 6, 12)
        create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2), Parent = wrap })

        local titleLbl
        if titleText ~= "" then
            titleLbl = create("TextLabel", {
                Size                   = UDim2.new(1, 0, 0, 0),
                AutomaticSize          = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Font                   = Enum.Font.GothamBold,
                Text                   = titleText,
                TextSize               = 11,
                TextWrapped            = true,
                TextXAlignment         = Enum.TextXAlignment.Left,
                LayoutOrder            = 1,
                ZIndex                 = 7,
                Parent                 = wrap,
            })
            bindTheme(titleLbl, { TextColor3 = "TextPrimary" })
        end
        local bodyLbl = create("TextLabel", {
            Size                   = UDim2.new(1, 0, 0, 0),
            AutomaticSize          = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Gotham,
            Text                   = bodyText,
            TextSize               = 10,
            TextWrapped            = true,
            TextXAlignment         = Enum.TextXAlignment.Left,
            LayoutOrder            = 2,
            ZIndex                 = 7,
            Visible                = bodyText ~= "",
            Parent                 = wrap,
        })
        bindTheme(bodyLbl, { TextColor3 = "TextSecondary" })

        local api = { Instance = wrap }
        function api:SetText(t)
            local str = tostring(t or "")
            bodyLbl.Text    = str
            bodyLbl.Visible = str ~= ""
        end
        function api:SetTitle(t)
            if titleLbl then titleLbl.Text = tostring(t or "") end
        end
        return api
    end

    -- ── AddBadge ────────────────────────────────────────────────────
    function target:AddBadge(opts)
        opts = opts or {}
        local text  = opts.Text or "Badge"
        local value = opts.Value or opts.Default or ""

        local row = createControlRow(container, 34, getOrder())

        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(1, -108, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = row,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

        local pill = create("Frame", {
            AnchorPoint     = Vector2.new(1, 0.5),
            Position        = UDim2.new(1, 0, 0.5, 0),
            Size            = UDim2.new(0, 100, 0, 20),
            BorderSizePixel = 0,
            ZIndex          = 7,
            Parent          = row,
        })
        applyCorner(pill, UDim.new(1, 0))
        bindTheme(pill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })
        local pStroke = create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 0.8, Parent = pill })
        bindTheme(pStroke, { Color = "AccentStroke", Transparency = function() return 0.48 end })

        local valLbl = create("TextLabel", {
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.GothamBold,
            Text                   = tostring(value),
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            ZIndex                 = 8,
            Parent                 = pill,
        })
        applyPadding(valLbl, 0, 6, 0, 6)
        bindTheme(valLbl, { TextColor3 = "LeafGreenBright" })

        local api = { Instance = row }
        function api:SetValue(v) valLbl.Text = tostring(v or "") end
        function api:GetValue() return valLbl.Text end
        return api
    end

    -- ── AddProgressBar ──────────────────────────────────────────────
    function target:AddProgressBar(opts)
        opts = opts or {}
        local text     = opts.Text or "Progress"
        local progress = clamp(tonumber(opts.Default) or 0, 0, 1)

        local row = createControlRow(container, 46, getOrder())

        local topRow = create("Frame", { Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, ZIndex = 7, Parent = row })
        local titleLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Size                   = UDim2.new(0.7, 0, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = text,
            TextSize               = 11,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 7,
            Parent                 = topRow,
        })
        bindTheme(titleLbl, { TextColor3 = "TextPrimary" })
        local pctLbl = create("TextLabel", {
            AnchorPoint            = Vector2.new(1, 0.5),
            Position               = UDim2.new(1, 0, 0.5, 0),
            Size                   = UDim2.new(0.3, 0, 1, 0),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Code,
            Text                   = math.floor(progress * 100) .. "%",
            TextSize               = 10,
            TextXAlignment         = Enum.TextXAlignment.Right,
            ZIndex                 = 7,
            Parent                 = topRow,
        })
        bindTheme(pctLbl, { TextColor3 = "LeafGreenBright" })

        local track = create("Frame", { Position = UDim2.new(0, 0, 0, 22), Size = UDim2.new(1, 0, 0, 8), BorderSizePixel = 0, ZIndex = 7, Parent = row })
        applyCorner(track, UDim.new(1, 0))
        bindTheme(track, { BackgroundColor3 = "ProgressBg", BackgroundTransparency = "ProgressBgTransparency" })

        local fill = create("Frame", { Size = UDim2.new(progress, 0, 1, 0), BorderSizePixel = 0, ZIndex = 8, Parent = track })
        applyCorner(fill, UDim.new(1, 0))
        bindTheme(fill, { BackgroundColor3 = "LeafGreen" })
        local fg = create("UIGradient", { Rotation = 0, Parent = fill })
        bindTheme(fg, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.LeafDeep),
                ColorSequenceKeypoint.new(1, p.LeafGreenBright),
            })
        end)

        local api = { Instance = row }
        function api:Set(val)
            progress = clamp(tonumber(val) or 0, 0, 1)
            tween(fill, 0.30, { Size = UDim2.new(progress, 0, 1, 0) })
            pctLbl.Text = math.floor(progress * 100) .. "%"
        end
        function api:Get() return progress end
        return api
    end

    -- ── AddSeparator ────────────────────────────────────────────────
    function target:AddSeparator(opts)
        if type(opts) == "string" then opts = { Text = opts } end
        opts = opts or {}
        local labelText = opts.Text
        local wrap = create("Frame", {
            Name                   = "GlassSeparator",
            Size                   = UDim2.new(1, 0, 0, labelText and 18 or 8),
            BackgroundTransparency = 1,
            LayoutOrder            = getOrder(),
            ZIndex                 = 7,
            Parent                 = container,
        })
        local line = create("Frame", {
            AnchorPoint     = Vector2.new(0.5, 0.5),
            Position        = UDim2.new(0.5, 0, 0.5, 0),
            Size            = UDim2.new(1, 0, 0, 1),
            BorderSizePixel = 0,
            ZIndex          = 7,
            Parent          = wrap,
        })
        bindTheme(line, { BackgroundColor3 = "Separator", BackgroundTransparency = "SeparatorTransparency" })
        if labelText and labelText ~= "" then
            local badge = create("TextLabel", {
                AnchorPoint   = Vector2.new(0.5, 0.5),
                Position      = UDim2.new(0.5, 0, 0.5, 0),
                AutomaticSize = Enum.AutomaticSize.X,
                Size          = UDim2.new(0, 0, 0, 15),
                Font          = Enum.Font.GothamBold,
                Text          = "  " .. string.upper(labelText) .. "  ",
                TextSize      = 8,
                ZIndex        = 8,
                Parent        = wrap,
            })
            applyCorner(badge, UDim.new(1, 0))
            bindTheme(badge, {
                BackgroundColor3       = "PanelBg",
                BackgroundTransparency = "PanelTransparency",
                TextColor3             = "TextMuted",
            })
        end
        return { Instance = wrap }
    end

    return target
end

---------------------------------------------------------------------
-- 9. Quick Menu — Luxury Glass Floating Dock
---------------------------------------------------------------------
local _leafCycle = {
    Color3.fromRGB(24, 189, 103),  -- Emerald Leaf
    Color3.fromRGB(56, 189, 248),  -- Cyber Cyan
    Color3.fromRGB(139, 92, 246),  -- Royal Violet
    Color3.fromRGB(218, 178, 96),  -- Champagne Gold
    Color3.fromRGB(244, 63, 94),   -- Crimson Rose
    Color3.fromRGB(45, 212, 191),  -- Glacial Teal
}
local _leafCycleIdx = 1

function MiKiLib:CreateQuickMenu(windowObj)
    local root = ensureRootGui()

    local panel = create("Frame", {
        Name        = "MiKiLib_QuickMenu",
        AnchorPoint = Vector2.new(0, 1),
        Position    = UDim2.new(0, 70, 1, -12),
        Size        = UDim2.new(0, 140, 0, 34),
        ZIndex      = 90,
        Parent      = root,
    })
    applyGlassSurface(panel, {
        BgKey           = "OverlayBg",
        TransKey        = "OverlayTransparency",
        StrokeKey       = "GlassStroke",
        StrokeTransKey  = "GlassStrokeTransparency",
        StrokeThickness = 1.0,
        Radius          = 17,
        InnerBevel      = true,
        LiquidSheet     = true,
        DepthLayer      = false,
    })
    applyDropShadow(panel, 17, 6)
    applyPadding(panel, 5, 7, 5, 7)
    create("UIListLayout", {
        FillDirection       = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment   = Enum.VerticalAlignment.Center,
        Padding             = UDim.new(0, 5),
        Parent              = panel,
    })

    local uiBtn = create("TextButton", {
        Size            = UDim2.new(0, 54, 1, 0),
        Font            = Enum.Font.GothamBold,
        Text            = "Ui [RC]",
        TextSize        = 9,
        AutoButtonColor = false,
        ZIndex          = 93,
        Parent          = panel,
    })
    applyGlassSurface(uiBtn, {
        BgKey          = "ControlBg",
        TransKey       = "ControlTransparency",
        StrokeKey      = "GlassStroke",
        StrokeTransKey = "GlassStrokeTransparency",
        Radius         = 11,
        DepthLayer     = false,
    })
    bindTheme(uiBtn, { TextColor3 = "TextPrimary" })
    uiBtn.MouseEnter:Connect(function() tween(uiBtn, 0.14, { BackgroundTransparency = 0.18 }) end)
    uiBtn.MouseLeave:Connect(function() local p = getPalette(); tween(uiBtn, 0.18, { BackgroundTransparency = p.ControlTransparency }) end)
    uiBtn.MouseButton1Click:Connect(function()
        if windowObj then windowObj:Toggle() end
    end)

    local colBtn = create("TextButton", {
        Size            = UDim2.new(0, 64, 1, 0),
        Font            = Enum.Font.GothamBold,
        Text            = "● Col [C]",
        TextSize        = 9,
        AutoButtonColor = false,
        ZIndex          = 93,
        Parent          = panel,
    })
    applyGlassSurface(colBtn, {
        BgKey          = "LeafGreen",
        TransKey       = function() return 0.18 end,
        StrokeKey      = "LeafGreenBright",
        StrokeTransKey = function() return 0.25 end,
        Radius         = 11,
        DepthLayer     = false,
    })
    bindTheme(colBtn, { TextColor3 = "TextOnLeaf" })
    colBtn.MouseEnter:Connect(function() tween(colBtn, 0.14, { BackgroundTransparency = 0.08 }) end)
    colBtn.MouseLeave:Connect(function() tween(colBtn, 0.18, { BackgroundTransparency = 0.18 }) end)
    colBtn.MouseButton1Click:Connect(function()
        _leafCycleIdx = (_leafCycleIdx % #_leafCycle) + 1
        self:SetLeafColor(_leafCycle[_leafCycleIdx])
        pulseMotion(0.55)
    end)

    if UserInputService then
        local conn = UserInputService.InputBegan:Connect(function(input, gp)
            if gp then return end
            if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
            if input.KeyCode == Enum.KeyCode.RightControl then
                if windowObj then windowObj:Toggle() end
            elseif input.KeyCode == Enum.KeyCode.C then
                _leafCycleIdx = (_leafCycleIdx % #_leafCycle) + 1
                self:SetLeafColor(_leafCycle[_leafCycleIdx])
                pulseMotion(0.55)
            end
        end)
        table.insert(self._connections, conn)
    end

    return panel
end

---------------------------------------------------------------------
-- 10. Main Window (Luxury SaaS Command Architecture)
---------------------------------------------------------------------
function MiKiLib:CreateWindow(opts)
    opts = opts or {}
    local title    = opts.Title or "MiKiLib · Luxury SaaS"
    local subtitle = opts.Subtitle or "Liquid Glass Engine · v3.0"
    if opts.Theme == "Light" or opts.Theme == "Dark" then self._theme = opts.Theme end
    if opts.LeafColor then
        self._leafColor = typeof and typeof(opts.LeafColor) == "Color3" and opts.LeafColor or hexToColor3(opts.LeafColor)
    end

    local width    = tonumber(opts.Width) or 390
    local length   = tonumber(opts.Length) or 360
    local size     = opts.Size or UDim2.new(0, width, 0, length)
    local position = opts.Position or UDim2.new(0.5, -math.floor(size.X.Offset / 2), 0.5, -math.floor(size.Y.Offset / 2))

    local toggleKey = opts.ToggleKey or "RightControl"
    if typeof and typeof(toggleKey) == "EnumItem" then toggleKey = toggleKey.Name end

    local useLoading      = opts.Loading ~= false
    local loadingDuration = tonumber(opts.LoadingTime) or 1.4

    local rootGui = ensureRootGui(opts.Parent)

    local mainFrame = create("Frame", {
        Name     = "MiKiLib_Window",
        Position = position,
        Size     = size,
        Visible  = false,
        ZIndex   = 2,
        Parent   = rootGui,
    })
    applyGlassSurface(mainFrame, {
        BgKey           = "WindowBg",
        TransKey        = "WindowTransparency",
        StrokeKey       = "GlassStroke",
        StrokeTransKey  = "GlassStrokeTransparency",
        StrokeThickness = 1.2,
        Radius          = 20,
        InnerBevel      = true,
        LiquidSheet     = true,
        DepthLayer      = false,
    })
    applyDropShadow(mainFrame, 20, 10)

    local headerHeight = 50
    local header = create("Frame", {
        Name                   = "Header",
        Size                   = UDim2.new(1, 0, 0, headerHeight),
        BackgroundTransparency = 1,
        ClipsDescendants       = true,
        ZIndex                 = 5,
        Parent                 = mainFrame,
    })
    applyPadding(header, 7, 12, 7, 12)

    -- Brand Emblem Squircle
    local emblem = create("Frame", {
        Size            = UDim2.new(0, 28, 0, 28),
        AnchorPoint     = Vector2.new(0, 0.5),
        Position        = UDim2.new(0, 0, 0.5, 0),
        BorderSizePixel = 0,
        ZIndex          = 6,
        Parent          = header,
    })
    applyGlassSurface(emblem, {
        BgKey           = "LeafGreen",
        TransKey        = function() return 0.14 end,
        StrokeKey       = "LeafGreenBright",
        StrokeTransKey  = function() return 0.22 end,
        StrokeThickness = 1.0,
        Radius          = 9,
        InnerBevel      = true,
        DepthLayer      = false,
    })
    local emblemRing = create("Frame", {
        AnchorPoint            = Vector2.new(0.5, 0.5),
        Position               = UDim2.new(0.5, 0, 0.5, 0),
        Size                   = UDim2.new(0, 16, 0, 16),
        BackgroundTransparency = 1,
        BorderSizePixel        = 0,
        ZIndex                 = 7,
        Parent                 = emblem,
    })
    applyCorner(emblemRing, UDim.new(1, 0))
    create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1.1, Color = Color3.new(1, 1, 1), Transparency = 0.35, Parent = emblemRing })
    local leafDot = create("Frame", {
        AnchorPoint     = Vector2.new(0.5, 0.5),
        Position        = UDim2.new(0.5, 0, 0.5, 0),
        Size            = UDim2.new(0, 6, 0, 6),
        BorderSizePixel = 0,
        ZIndex          = 8,
        Parent          = emblem,
    })
    applyCorner(leafDot, UDim.new(1, 0))
    bindTheme(leafDot, { BackgroundColor3 = "Droplet" })

    local titleLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 36, 0, 1),
        Size                   = UDim2.new(1, -170, 0, 18),
        Font                   = Enum.Font.GothamBold,
        Text                   = title,
        TextSize               = 12,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 6,
        Parent                 = header,
    })
    bindTheme(titleLbl, { TextColor3 = "TextPrimary" })

    local subLbl = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 36, 0, 19),
        Size                   = UDim2.new(1, -170, 0, 13),
        Font                   = Enum.Font.Gotham,
        Text                   = subtitle,
        TextSize               = 9,
        TextTruncate           = Enum.TextTruncate.AtEnd,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 6,
        Parent                 = header,
    })
    bindTheme(subLbl, { TextColor3 = "TextMuted" })

    -- SaaS Live Status Badge
    local livePill = create("Frame", {
        AnchorPoint     = Vector2.new(1, 0.5),
        Position        = UDim2.new(1, -82, 0.5, 0),
        Size            = UDim2.new(0, 46, 0, 20),
        BorderSizePixel = 0,
        ZIndex          = 6,
        Parent          = header,
    })
    applyCorner(livePill, UDim.new(1, 0))
    bindTheme(livePill, { BackgroundColor3 = "LeafSoft", BackgroundTransparency = "LeafSoftTransparency" })
    local liveStroke = create("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 0.8, Parent = livePill })
    bindTheme(liveStroke, { Color = "AccentStroke", Transparency = function() return 0.45 end })

    local liveDot = create("Frame", {
        AnchorPoint     = Vector2.new(0, 0.5),
        Position        = UDim2.new(0, 6, 0.5, 0),
        Size            = UDim2.new(0, 5, 0, 5),
        BorderSizePixel = 0,
        ZIndex          = 7,
        Parent          = livePill,
    })
    applyCorner(liveDot, UDim.new(1, 0))
    bindTheme(liveDot, { BackgroundColor3 = "LeafGreenBright" })

    local liveTxt = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 13, 0, 0),
        Size                   = UDim2.new(1, -15, 1, 0),
        Font                   = Enum.Font.Code,
        Text                   = "PRO",
        TextSize               = 9,
        ZIndex                 = 7,
        Parent                 = livePill,
    })
    bindTheme(liveTxt, { TextColor3 = "LeafGreenBright" })

    local themeBtn = create("TextButton", {
        AnchorPoint      = Vector2.new(1, 0.5),
        Position         = UDim2.new(1, -26, 0.5, 0),
        Size             = UDim2.new(0, 50, 0, 22),
        Font             = Enum.Font.GothamBold,
        Text             = self._theme == "Dark" and "Dark" or "Light",
        TextSize         = 9,
        AutoButtonColor  = false,
        ClipsDescendants = true,
        ZIndex           = 6,
        Parent           = header,
    })
    applyGlassSurface(themeBtn, {
        BgKey           = "LeafGreen",
        TransKey        = function() return 0.16 end,
        StrokeKey       = "LeafGreenBright",
        StrokeTransKey  = function() return 0.25 end,
        StrokeThickness = 0.9,
        Radius          = UDim.new(1, 0),
        DepthLayer      = false,
    })
    bindTheme(themeBtn, { TextColor3 = "TextOnLeaf" })
    themeBtn.MouseButton1Click:Connect(function()
        self:SetTheme(self._theme == "Dark" and "Light" or "Dark")
        triggerAutoSave()
    end)

    local minBtn = create("TextButton", {
        AnchorPoint      = Vector2.new(1, 0.5),
        Position         = UDim2.new(1, 0, 0.5, 0),
        Size             = UDim2.new(0, 22, 0, 22),
        Font             = Enum.Font.GothamBold,
        Text             = "–",
        TextSize         = 12,
        AutoButtonColor  = false,
        ClipsDescendants = true,
        ZIndex           = 6,
        Parent           = header,
    })
    applyGlassSurface(minBtn, {
        BgKey           = "ControlBg",
        TransKey        = "ControlTransparency",
        StrokeKey       = "GlassStroke",
        StrokeTransKey  = "GlassStrokeTransparency",
        StrokeThickness = 0.8,
        Radius          = UDim.new(1, 0),
        DepthLayer      = false,
    })
    bindTheme(minBtn, { TextColor3 = "TextSecondary" })

    local headerDiv = create("Frame", {
        Position        = UDim2.new(0, 12, 0, headerHeight),
        Size            = UDim2.new(1, -24, 0, 1),
        BorderSizePixel = 0,
        ZIndex          = 5,
        Parent          = mainFrame,
    })
    bindTheme(headerDiv, { BackgroundColor3 = "Separator", BackgroundTransparency = "SeparatorTransparency" })

    local body = create("Frame", {
        Name                   = "Body",
        Position               = UDim2.new(0, 0, 0, headerHeight + 1),
        Size                   = UDim2.new(1, 0, 1, -(headerHeight + 1)),
        BackgroundTransparency = 1,
        ClipsDescendants       = true,
        ZIndex                 = 5,
        Parent                 = mainFrame,
    })
    applyPadding(body, 8, 9, 9, 9)

    local sidebarWidth = clamp(math.floor(size.X.Offset * 0.30), 96, 156)

    local sidebarShell = create("Frame", {
        Name             = "TabSidebarShell",
        Size             = UDim2.new(0, sidebarWidth, 1, 0),
        ClipsDescendants = true,
        ZIndex           = 5,
        Parent           = body,
    })
    local sidebarStroke = applyGlassSurface(sidebarShell, {
        BgKey           = "SidebarBg",
        TransKey        = "SidebarTransparency",
        StrokeKey       = "GlassStroke",
        StrokeTransKey  = "GlassStrokeTransparency",
        StrokeThickness = 0.9,
        Radius          = 15,
        InnerBevel      = true,
        DepthLayer      = false,
    })

    local tabShimmer = create("Frame", {
        Name                   = "TabMotionShimmer",
        Size                   = UDim2.new(1, 0, 1, 0),
        BackgroundColor3       = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.88,
        BorderSizePixel        = 0,
        ZIndex                 = 6,
        Parent                 = sidebarShell,
    })
    applyCorner(tabShimmer, 15)
    local shimmerGrad = create("UIGradient", {
        Rotation = 128,
        Offset   = Vector2.new(-0.4, 0),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.96),
            NumberSequenceKeypoint.new(0.5, 0.24),
            NumberSequenceKeypoint.new(1, 0.96),
        }),
        Parent = tabShimmer,
    })
    bindTheme(shimmerGrad, nil, function(g, p)
        g.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, p.SpecularStart),
            ColorSequenceKeypoint.new(0.5, p.LeafGreenBright),
            ColorSequenceKeypoint.new(1, p.SpecularStart),
        })
    end)

    local navLabel = create("TextLabel", {
        BackgroundTransparency = 1,
        Position               = UDim2.new(0, 9, 0, 6),
        Size                   = UDim2.new(1, -18, 0, 13),
        Font                   = Enum.Font.GothamBold,
        Text                   = "WORKSPACE",
        TextSize               = 8,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 7,
        Parent                 = sidebarShell,
    })
    bindTheme(navLabel, { TextColor3 = "TextMuted" })

    local tabSidebar = create("ScrollingFrame", {
        Name                   = "TabSidebar",
        Position               = UDim2.new(0, 0, 0, 20),
        Size                   = UDim2.new(1, 0, 1, -46),
        BackgroundTransparency = 1,
        CanvasSize             = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize    = Enum.AutomaticSize.Y,
        ScrollBarThickness     = 2,
        BorderSizePixel        = 0,
        ZIndex                 = 7,
        Parent                 = sidebarShell,
    })
    applyPadding(tabSidebar, 3, 6, 5, 6)
    create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4), Parent = tabSidebar })

    -- Bottom Liquid Telemetry Bar
    local meterLabel = create("TextLabel", {
        AnchorPoint            = Vector2.new(0, 1),
        Position               = UDim2.new(0, 9, 1, -13),
        Size                   = UDim2.new(1, -18, 0, 10),
        BackgroundTransparency = 1,
        Font                   = Enum.Font.Code,
        Text                   = "LIQUID GLASS",
        TextSize               = 7,
        TextXAlignment         = Enum.TextXAlignment.Left,
        ZIndex                 = 7,
        Parent                 = sidebarShell,
    })
    bindTheme(meterLabel, { TextColor3 = "TextMuted" })

    local meterTrack = create("Frame", {
        AnchorPoint     = Vector2.new(0.5, 1),
        Position        = UDim2.new(0.5, 0, 1, -7),
        Size            = UDim2.new(1, -16, 0, 4),
        BorderSizePixel = 0,
        ZIndex          = 7,
        Parent          = sidebarShell,
    })
    applyCorner(meterTrack, UDim.new(1, 0))
    bindTheme(meterTrack, { BackgroundColor3 = "SwitchTrackOff", BackgroundTransparency = "SwitchTrackOffTransparency" })

    local meterFill = create("Frame", { Size = UDim2.new(0.2, 0, 1, 0), BorderSizePixel = 0, ZIndex = 8, Parent = meterTrack })
    applyCorner(meterFill, UDim.new(1, 0))
    bindTheme(meterFill, { BackgroundColor3 = "LeafGreenBright" })

    -- Pointer-reactive caustic tracking
    if UserInputService then
        local ptrConn = UserInputService.InputChanged:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                if mainFrame and mainFrame.Parent and mainFrame.Visible then
                    local ap, as = mainFrame.AbsolutePosition, mainFrame.AbsoluteSize
                    if as.X > 0 and as.Y > 0 then
                        local nx = clamp(((input.Position.X - ap.X) / as.X) - 0.5, -0.5, 0.5)
                        local ny = clamp(((input.Position.Y - ap.Y) / as.Y) - 0.5, -0.5, 0.5)
                        MiKiLib._pointerNorm = Vector2.new(nx, ny)
                    end
                end
            end
        end)
        table.insert(self._connections, ptrConn)
    end

    if RunService and RunService.Heartbeat then
        local lastLook, lastCamPos, phase = nil, nil, 0
        local conn = RunService.Heartbeat:Connect(function(dt)
            if not sidebarShell or not sidebarShell.Parent then return end
            local gameMotion = 0
            local cam = workspace and workspace.CurrentCamera
            if cam and cam.CFrame then
                local look, pos = cam.CFrame.LookVector, cam.CFrame.Position
                if lastLook then gameMotion = gameMotion + clamp((look - lastLook).Magnitude * 16, 0, 1) end
                if lastCamPos then gameMotion = gameMotion + clamp((pos - lastCamPos).Magnitude * 1.4, 0, 1) end
                lastLook = look; lastCamPos = pos
            end
            if Players and Players.LocalPlayer and Players.LocalPlayer.Character then
                local root = Players.LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if root and root.AssemblyLinearVelocity then
                    gameMotion = gameMotion + clamp(root.AssemblyLinearVelocity.Magnitude / 20, 0, 1)
                end
            end
            MiKiLib._motionEnergy = math.max(0, (MiKiLib._motionEnergy or 0) - dt * 1.15)
            local simWave = MiKiLib._simGameMotion and (0.55 + 0.45 * math.abs(math.sin(phase * 0.7))) or 0
            local energy  = clamp(math.max(gameMotion, simWave, MiKiLib._motionEnergy), 0, 1)
            phase = phase + dt * (1.8 + energy * 8.0)

            local ptr = MiKiLib._pointerNorm or Vector2.new(0, 0)
            shimmerGrad.Offset = Vector2.new(math.sin(phase) * 0.65 + ptr.X * 0.25, math.cos(phase * 0.8) * 0.30 + ptr.Y * 0.20)
            local flicker = 0.5 + 0.5 * math.sin(phase * 3.7) * math.cos(phase * 1.7)
            tabShimmer.BackgroundTransparency = clamp(0.90 - energy * (0.24 + flicker * 0.20), 0.42, 0.94)
            meterFill.Size = UDim2.new(clamp(0.12 + energy * 0.88, 0.12, 1), 0, 1, 0)
            if sidebarStroke then
                local p = getPalette()
                sidebarStroke.Transparency = clamp(p.GlassStrokeTransparency - energy * (0.10 + flicker * 0.12), 0.08, 0.9)
            end
            -- Subtle caustic shift on all live liquid glass sheets
            for _, s in ipairs(MiKiLib._liquidSheets) do
                if s.Grad and s.Grad.Parent then
                    s.Grad.Offset = Vector2.new(
                        -0.14 + ptr.X * 0.22 + math.sin(phase * 0.45) * 0.06,
                        -0.05 + ptr.Y * 0.16
                    )
                end
            end
        end)
        table.insert(self._connections, conn)
    end

    local pagesContainer = create("Frame", {
        Name                   = "PagesContainer",
        Position               = UDim2.new(0, sidebarWidth + 8, 0, 0),
        Size                   = UDim2.new(1, -(sidebarWidth + 8), 1, 0),
        BackgroundTransparency = 1,
        ClipsDescendants       = false,
        ZIndex                 = 5,
        Parent                 = body,
    })

    makeDraggable(header, mainFrame, function(newPos)
        pulseMotion(0.45)
        self:SetCustomPreference("WindowPos", {
            XScale = newPos.X.Scale, XOffset = newPos.X.Offset,
            YScale = newPos.Y.Scale, YOffset = newPos.Y.Offset,
        })
        triggerAutoSave()
    end)

    local minimized = false
    minBtn.MouseButton1Click:Connect(function()
        closeAllDropdowns()
        minimized = not minimized
        body.Visible = not minimized
        minBtn.Text = minimized and "+" or "–"
        tween(mainFrame, 0.26, {
            Size = minimized and UDim2.new(size.X.Scale, size.X.Offset, 0, headerHeight) or size,
        })
    end)

    local windowObj = {
        MainFrame = mainFrame,
        Tabs      = {},
        ActiveTab = nil,
        IsReady   = false,
        _onStyleChanged = function(newTheme)
            themeBtn.Text = newTheme == "Dark" and "Dark" or "Light"
        end,
    }

    function windowObj:SetDimensions(w, l)
        size = UDim2.new(0, tonumber(w) or size.X.Offset, 0, tonumber(l) or size.Y.Offset)
        if not minimized then tween(mainFrame, 0.22, { Size = size }) end
    end

    function windowObj:SelectTab(tabName, silent)
        local targetTab
        for _, t in ipairs(self.Tabs) do
            if t.Name == tabName then targetTab = t; break end
        end
        if not targetTab then return false end
        closeAllDropdowns()
        self.ActiveTab = targetTab
        MiKiLib._activeTabName = targetTab.Name
        if not silent then pulseMotion(0.50); triggerAutoSave() end
        for _, t in ipairs(self.Tabs) do
            local isActive = (t == targetTab)
            t.Page.Visible = isActive
            if isActive then t.Page.CanvasPosition = Vector2.new(0, 0) end
            t._syncVisual(isActive)
        end
        if not silent and opts.OnTabChanged then opts.OnTabChanged(targetTab.Name) end
        return true
    end

    function windowObj:CreateTab(tabOpts)
        if type(tabOpts) == "string" then tabOpts = { Name = tabOpts } end
        tabOpts = tabOpts or {}
        local tabName = tabOpts.Name or ("Tab " .. tostring(#self.Tabs + 1))

        local tabBtn = create("TextButton", {
            Name             = "TabBtn_" .. tabName,
            Size             = UDim2.new(1, 0, 0, 31),
            LayoutOrder      = #self.Tabs + 1,
            Text             = "",
            AutoButtonColor  = false,
            ClipsDescendants = true,
            ZIndex           = 7,
            Parent           = tabSidebar,
        })
        applyCorner(tabBtn, 10)
        applyPadding(tabBtn, 4, 7, 4, 7)

        local tabBtnGrad = create("UIGradient", { Rotation = 135, Parent = tabBtn })
        local function syncTabGrad(isActive, p)
            p = p or getPalette()
            if isActive then
                tabBtnGrad.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, p.LeafGreenBright),
                    ColorSequenceKeypoint.new(1, p.LeafDeep),
                })
                tabBtnGrad.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0, 0.44),
                    NumberSequenceKeypoint.new(1, 0.72),
                })
            else
                tabBtnGrad.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, p.SpecularStart),
                    ColorSequenceKeypoint.new(1, p.SpecularEnd),
                })
                tabBtnGrad.Transparency = NumberSequence.new({
                    NumberSequenceKeypoint.new(0, 0.90),
                    NumberSequenceKeypoint.new(1, 0.96),
                })
            end
        end

        local pillIndicator = create("Frame", {
            AnchorPoint     = Vector2.new(0, 0.5),
            Position        = UDim2.new(0, 0, 0.5, 0),
            Size            = UDim2.new(0, 3, 0, 4),
            BorderSizePixel = 0,
            ZIndex          = 8,
            Parent          = tabBtn,
        })
        applyCorner(pillIndicator, UDim.new(1, 0))
        bindTheme(pillIndicator, { BackgroundColor3 = "LeafGreenBright" })

        local tabLbl = create("TextLabel", {
            BackgroundTransparency = 1,
            Position               = UDim2.new(0, 9, 0, 0),
            Size                   = UDim2.new(1, -9, 1, 0),
            Font                   = Enum.Font.GothamSemibold,
            Text                   = tabName,
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 8,
            Parent                 = tabBtn,
        })

        local tabStroke = create("UIStroke", {
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Thickness       = 0.9,
            Transparency    = 1,
            Parent          = tabBtn,
        })

        local page = create("ScrollingFrame", {
            Name                   = "TabPage_" .. tabName,
            Size                   = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            CanvasSize             = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize    = Enum.AutomaticSize.Y,
            ScrollBarThickness     = 2,
            BorderSizePixel        = 0,
            Visible                = false,
            ZIndex                 = 6,
            Parent                 = pagesContainer,
        })
        applyPadding(page, 1, 4, 8, 1)
        create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 7), Parent = page })

        local tabObj = { Name = tabName, Button = tabBtn, Page = page, Sections = {} }

        function tabObj._syncVisual(isActive)
            local p = getPalette()
            pillIndicator.Size          = isActive and UDim2.new(0, 3, 0, 14) or UDim2.new(0, 3, 0, 4)
            pillIndicator.BackgroundTransparency = isActive and 0 or 0.55
            tabBtn.BackgroundColor3     = isActive and p.LeafGreen or p.ControlBg
            tabBtn.BackgroundTransparency = isActive and 0.62 or 0.84
            tabLbl.TextColor3           = isActive and (p.Name == "Light" and p.LeafDeep or p.TextPrimary) or p.TextSecondary
            tabLbl.Font                 = isActive and Enum.Font.GothamBold or Enum.Font.GothamSemibold
            tabStroke.Color             = isActive and p.AccentStroke or p.GlassStroke
            tabStroke.Transparency      = isActive and 0.34 or 1
            syncTabGrad(isActive, p)
        end

        bindTheme(tabBtn, nil, function(_, _, _)
            tabObj._syncVisual(windowObj.ActiveTab == tabObj)
        end)

        tabBtn.MouseEnter:Connect(function()
            if windowObj.ActiveTab ~= tabObj then
                local p = getPalette()
                tween(tabBtn, 0.14, { BackgroundColor3 = p.ControlHoverBg, BackgroundTransparency = 0.55 })
            end
        end)
        tabBtn.MouseLeave:Connect(function()
            tabObj._syncVisual(windowObj.ActiveTab == tabObj)
        end)
        tabBtn.MouseButton1Click:Connect(function() windowObj:SelectTab(tabName) end)

        function tabObj:CreateSection(secOpts)
            if type(secOpts) == "string" then secOpts = { Name = secOpts } end
            secOpts = secOpts or {}
            local secTitle = secOpts.Name or secOpts.Title or "Section"
            local secDesc  = secOpts.Description

            local secCard = create("Frame", {
                Name          = "Section_" .. secTitle,
                Size          = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                LayoutOrder   = #self.Sections + 1,
                ZIndex        = 6,
                Parent        = page,
            })
            applyGlassSurface(secCard, {
                BgKey           = "PanelBg",
                TransKey        = "PanelTransparency",
                StrokeKey       = "GlassStroke",
                StrokeTransKey  = "GlassStrokeTransparency",
                StrokeThickness = 0.9,
                Radius          = 14,
                InnerBevel      = true,
                DepthLayer      = false,
            })
            applyPadding(secCard, 8, 8, 8, 8)
            create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6), Parent = secCard })

            local headerBox = create("Frame", {
                Size                   = UDim2.new(1, 0, 0, secDesc and 30 or 18),
                BackgroundTransparency = 1,
                LayoutOrder            = 0,
                ZIndex                 = 7,
                Parent                 = secCard,
            })
            local secAccent = create("Frame", {
                AnchorPoint     = Vector2.new(0, 0.5),
                Position        = UDim2.new(0, 0, 0, 9),
                Size            = UDim2.new(0, 3, 0, 11),
                BorderSizePixel = 0,
                ZIndex          = 7,
                Parent          = headerBox,
            })
            applyCorner(secAccent, UDim.new(1, 0))
            bindTheme(secAccent, { BackgroundColor3 = "LeafGreenBright" })

            local secHdr = create("TextLabel", {
                BackgroundTransparency = 1,
                Position               = UDim2.new(0, 8, 0, 0),
                Size                   = UDim2.new(1, -8, 0, 18),
                Font                   = Enum.Font.GothamBold,
                Text                   = secTitle,
                TextSize               = 11,
                TextTruncate           = Enum.TextTruncate.AtEnd,
                TextXAlignment         = Enum.TextXAlignment.Left,
                ZIndex                 = 7,
                Parent                 = headerBox,
            })
            bindTheme(secHdr, { TextColor3 = "LeafGreenBright" })
            if secDesc then
                local sd = create("TextLabel", {
                    BackgroundTransparency = 1,
                    Position               = UDim2.new(0, 8, 0, 17),
                    Size                   = UDim2.new(1, -8, 0, 12),
                    Font                   = Enum.Font.Gotham,
                    Text                   = secDesc,
                    TextSize               = 9,
                    TextTruncate           = Enum.TextTruncate.AtEnd,
                    TextXAlignment         = Enum.TextXAlignment.Left,
                    ZIndex                 = 7,
                    Parent                 = headerBox,
                })
                bindTheme(sd, { TextColor3 = "TextMuted" })
            end

            local sectionObj = { Name = secTitle, Instance = secCard }
            attachSectionMethods(sectionObj, secCard, tabName .. "_" .. secTitle)
            table.insert(self.Sections, sectionObj)
            return sectionObj
        end

        attachSectionMethods(tabObj, page, tabName)
        table.insert(self.Tabs, tabObj)
        if #self.Tabs == 1 then self:SelectTab(tabName, true) end
        return tabObj
    end

    function windowObj:SetTheme(name) return MiKiLib:SetTheme(name) end
    function windowObj:SetLeafColor(col) return MiKiLib:SetLeafColor(col) end
    function windowObj:Toggle(visible)
        local nextVis = (visible == nil) and (not mainFrame.Visible) or (visible == true)
        if not nextVis then closeAllDropdowns() end
        mainFrame.Visible = nextVis
    end
    function windowObj:Destroy()
        closeAllDropdowns()
        if mainFrame and mainFrame.Parent then mainFrame:Destroy() end
    end

    local function finalizeReady()
        windowObj.IsReady = true
        if opts.AutoLoad ~= false and MiKiLib._persistence.AutoLoad ~= false and not MiKiLib._didManualImport then
            local slot = opts.AutoLoadSlot or MiKiLib._persistence.AutoSaveSlot or "default"
            pcall(function() MiKiLib:LoadSettings(slot, opts.AutoLoadSilent == true) end)
        end
        if opts.OnLoaded then pcall(opts.OnLoaded, windowObj) end
    end

    -- Luxury Boot / Loading Gate
    if useLoading then
        local loaderFrame = create("Frame", {
            Name        = "MiKiLib_LiquidLoader",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position    = UDim2.new(0.5, 0, 0.5, 0),
            Size        = UDim2.new(0, 290, 0, 132),
            ZIndex      = 80,
            Parent      = rootGui,
        })
        applyGlassSurface(loaderFrame, {
            BgKey           = "OverlayBg",
            TransKey        = "OverlayTransparency",
            StrokeKey       = "AccentStroke",
            StrokeTransKey  = "AccentStrokeTransparency",
            StrokeThickness = 1.2,
            Radius          = 19,
            InnerBevel      = true,
            LiquidSheet     = true,
            DepthLayer      = false,
        })
        applyDropShadow(loaderFrame, 19, 8)
        applyPadding(loaderFrame, 14, 16, 14, 16)

        local loadOrb = create("Frame", {
            Size            = UDim2.new(0, 22, 0, 22),
            BorderSizePixel = 0,
            ZIndex          = 82,
            Parent          = loaderFrame,
        })
        applyGlassSurface(loadOrb, {
            BgKey          = "LeafGreen",
            TransKey       = function() return 0.14 end,
            StrokeKey      = "LeafGreenBright",
            StrokeTransKey = function() return 0.2 end,
            Radius         = 7,
            DepthLayer     = false,
        })
        local loadDot = create("Frame", {
            AnchorPoint     = Vector2.new(0.5, 0.5),
            Position        = UDim2.new(0.5, 0, 0.5, 0),
            Size            = UDim2.new(0, 6, 0, 6),
            BorderSizePixel = 0,
            ZIndex          = 83,
            Parent          = loadOrb,
        })
        applyCorner(loadDot, UDim.new(1, 0))
        bindTheme(loadDot, { BackgroundColor3 = "Droplet" })

        local loadTitle = create("TextLabel", {
            BackgroundTransparency = 1,
            Position               = UDim2.new(0, 30, 0, 2),
            Size                   = UDim2.new(1, -80, 0, 18),
            Font                   = Enum.Font.GothamBold,
            Text                   = "MiKiLib · Luxury SaaS",
            TextSize               = 12,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 82,
            Parent                 = loaderFrame,
        })
        bindTheme(loadTitle, { TextColor3 = "TextPrimary" })

        local pctLbl = create("TextLabel", {
            AnchorPoint            = Vector2.new(1, 0),
            Position               = UDim2.new(1, 0, 0, 2),
            Size                   = UDim2.new(0, 46, 0, 18),
            BackgroundTransparency = 1,
            Font                   = Enum.Font.Code,
            Text                   = "0%",
            TextSize               = 11,
            TextXAlignment         = Enum.TextXAlignment.Right,
            ZIndex                 = 82,
            Parent                 = loaderFrame,
        })
        bindTheme(pctLbl, { TextColor3 = "LeafGreenBright" })

        local loadStatus = create("TextLabel", {
            BackgroundTransparency = 1,
            Position               = UDim2.new(0, 0, 0, 32),
            Size                   = UDim2.new(1, 0, 0, 16),
            Font                   = Enum.Font.Gotham,
            Text                   = "Khởi tạo hệ thống kính lỏng iOS 27...",
            TextSize               = 10,
            TextTruncate           = Enum.TextTruncate.AtEnd,
            TextXAlignment         = Enum.TextXAlignment.Left,
            ZIndex                 = 82,
            Parent                 = loaderFrame,
        })
        bindTheme(loadStatus, { TextColor3 = "TextSecondary" })

        local barBg = create("Frame", {
            AnchorPoint     = Vector2.new(0, 1),
            Position        = UDim2.new(0, 0, 1, -6),
            Size            = UDim2.new(1, 0, 0, 8),
            BorderSizePixel = 0,
            ZIndex          = 82,
            Parent          = loaderFrame,
        })
        applyCorner(barBg, UDim.new(1, 0))
        bindTheme(barBg, { BackgroundColor3 = "ProgressBg", BackgroundTransparency = "ProgressBgTransparency" })

        local barFill = create("Frame", { Size = UDim2.new(0, 0, 1, 0), BorderSizePixel = 0, ZIndex = 83, Parent = barBg })
        applyCorner(barFill, UDim.new(1, 0))
        bindTheme(barFill, { BackgroundColor3 = "LeafGreen" })
        local lfg = create("UIGradient", { Rotation = 0, Parent = barFill })
        bindTheme(lfg, nil, function(g, p)
            g.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, p.LeafDeep),
                ColorSequenceKeypoint.new(1, p.LeafGreenBright),
            })
        end)

        spawnTask(function()
            local steps    = 24
            local stepWait = loadingDuration / steps
            local statuses = {
                "Khởi tạo bề mặt kính lỏng đa lớp…",
                "Nạp shader khúc xạ & ánh sáng caustic…",
                "Đồng bộ module SaaS & điều khiển fluid…",
                "Cấu hình hệ thống lưu trữ tự động…",
                "Hoàn tất! Sẵn sàng trải nghiệm.",
            }
            for i = 1, steps do
                local ratio = i / steps
                local pct   = math.floor(ratio * 100 + 0.5)
                if pctLbl and pctLbl.Parent then pctLbl.Text = tostring(pct) .. "%" end
                if barFill and barFill.Parent then barFill.Size = UDim2.new(ratio, 0, 1, 0) end
                if loadStatus and loadStatus.Parent then
                    local si = clamp(math.ceil(ratio * #statuses), 1, #statuses)
                    loadStatus.Text = statuses[si]
                end
                waitTask(stepWait)
            end
            waitTask(0.14)
            if loaderFrame and loaderFrame.Parent then loaderFrame:Destroy() end
            if mainFrame and mainFrame.Parent then mainFrame.Visible = true end
            finalizeReady()
        end)
    else
        spawnTask(function()
            waitTask(0)
            if mainFrame and mainFrame.Parent then mainFrame.Visible = true end
            finalizeReady()
        end)
    end

    if UserInputService then
        local conn = UserInputService.InputBegan:Connect(function(input, gp)
            if not gp and input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode.Name == toggleKey then
                if windowObj.IsReady then windowObj:Toggle() end
            end
        end)
        table.insert(self._connections, conn)
    end

    table.insert(self._windows, windowObj)
    return windowObj
end

---------------------------------------------------------------------
-- 11. Destroy
---------------------------------------------------------------------
function MiKiLib:Destroy()
    for _, conn in ipairs(self._connections) do
        if conn and conn.Disconnect then conn:Disconnect() end
    end
    self._connections = {}
    if self._rootGui and self._rootGui.Parent then self._rootGui:Destroy(); self._rootGui = nil end
    self._windows       = {}
    self._themeBindings = {}
    self._leafBindings  = {}
    self._liquidSheets  = {}
    self._flags         = {}
end

return MiKiLib
