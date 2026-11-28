-- RanchAutomation v0.1 — Native Ranch Simulator Style HUD (see shared/ranch_ui_style.md)

local config = require("config")

local M = {}

local COL = {
    TRANSPARENT  = { R = 0.0,    G = 0.0,    B = 0.0,    A = 0.0  },
    WHITE        = { R = 1.0,    G = 1.0,    B = 1.0,    A = 1.0  },
    HUD_BG       = { R = 0.0110, G = 0.0165, B = 0.0245, A = 0.84 }, -- #1C252E
    BORDER_PANEL = { R = 0.0409, G = 0.0561, B = 0.0823, A = 0.90 }, -- #394351
    BAR_BG       = { R = 0.0065, G = 0.0102, B = 0.0158, A = 0.92 },
    GOLD         = { R = 0.6939, G = 0.6308, B = 0.3185, A = 1.0  }, -- #D9D099
    TEXT_BRIGHT  = { R = 0.88,   G = 0.91,   B = 0.95,   A = 1.0  },
    TEXT_MAIN    = { R = 0.61,   G = 0.66,   B = 0.74,   A = 1.0  },
    TEXT_DANGER  = { R = 0.81,   G = 0.48,   B = 0.49,   A = 1.0  },
}

local function slateColor(c)
    return { SpecifiedColor = c, ColorUseRule = 0 }
end

local function makeMargin(l, t, r, b)
    return { Left = l or 0, Top = t or 0, Right = r or 0, bottom = b or 0 }
end

local function loadClassBlocking(classPath)
    local cls = StaticFindObject(classPath)
    if cls and cls:IsValid() then return cls end
    local ok, loaded = pcall(function()
        local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not ksl or not ksl:IsValid() then return nil end
        local sp = ksl:MakeSoftClassPath(classPath)
        local sr = ksl:Conv_SoftClassPathToSoftClassRef(sp)
        return ksl:LoadClassAsset_Blocking(sr)
    end)
    if ok and loaded and loaded:IsValid() then return loaded end
    return nil
end

local C = nil
local function ensureClasses()
    if C then return C end
    C = {
        CanvasPanel    = StaticFindObject("/Script/UMG.CanvasPanel"),
        VerticalBox    = StaticFindObject("/Script/UMG.VerticalBox"),
        Border         = StaticFindObject("/Script/UMG.Border"),
        BackgroundBlur = StaticFindObject("/Script/UMG.BackgroundBlur"),
        TextBlock      = StaticFindObject("/Script/UMG.TextBlock"),
        ProgressBar    = StaticFindObject("/Script/UMG.ProgressBar"),
        SizeBox        = StaticFindObject("/Script/UMG.SizeBox"),
        UserWidget     = StaticFindObject("/Script/UMG.UserWidget"),
        WBL            = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"),
    }
    return C
end

local hudWidget = nil
local ownedWorldAddr = nil
local toastContainer = nil
local toastTxt = nil
local promptContainer = nil
local promptTitleTxt = nil
local promptSubTxt = nil
local promptBar = nil
local promptBarBox = nil

local toastTextVal = ""
local toastUntil = 0.0

local function makeWidget(cls, tree)
    return StaticConstructObject(cls, tree)
end

local function makeText(tree, str, fontSize, color)
    local cls = ensureClasses()
    local txt = makeWidget(cls.TextBlock, tree)
    txt:SetText(FText(str or ""))
    pcall(function()
        local f = txt.Font
        f.Size = fontSize or 13
        txt:SetFont(f)
    end)
    pcall(function() txt:SetColorAndOpacity(slateColor(color or COL.TEXT_MAIN)) end)
    pcall(function() txt:SetJustification(1) end)
    return txt
end

local function applyRoundedBorder(border, fillCol, borderCol, radius, bw, padL, padT, padR, padB)
    pcall(function()
        local br = border.Background
        br.DrawAs = 4 -- RoundedBox
        pcall(function() br.ResourceObject = nil end)
        br.TintColor = slateColor(fillCol)
        br.OutlineSettings.CornerRadii = { X = radius, Y = radius, Z = radius, W = radius }
        br.OutlineSettings.RoundingType = 0
        br.OutlineSettings.Width = bw or 1.2
        br.OutlineSettings.Color = slateColor(borderCol)
        br.OutlineSettings.bUseBrushTransparency = false
        border:SetBrush(br)
        border:SetBrushColor(COL.WHITE)
        border:SetPadding(makeMargin(padL, padT, padR, padB))
    end)
end

local function wrapWithBlur(tree, child, strength, radius)
    local cls = ensureClasses()
    if not cls.BackgroundBlur or not cls.BackgroundBlur:IsValid() then return child end
    local blur = makeWidget(cls.BackgroundBlur, tree)
    if not blur or not blur:IsValid() then return child end
    pcall(function()
        blur:SetBlurStrength(strength or 6.0)
        blur:SetApplyAlphaToBlur(true)
        blur:SetCornerRadius({ X = radius, Y = radius, Z = radius, W = radius })
        blur:SetHorizontalAlignment(0)
        blur:SetVerticalAlignment(0)
        blur:SetPadding(makeMargin(0, 0, 0, 0))
    end)
    local s = blur:AddChild(child)
    if s and s:IsValid() then
        pcall(function()
            s:SetHorizontalAlignment(0)
            s:SetVerticalAlignment(0)
            s:SetPadding(makeMargin(0, 0, 0, 0))
        end)
    end
    return blur
end

local function addV(vbox, child, padBottom)
    local s = vbox:AddChildToVerticalBox(child)
    if s and s:IsValid() then
        pcall(function()
            s:SetPadding(makeMargin(0, 0, 0, padBottom or 4))
            s:SetHorizontalAlignment(0)
            s:SetSize({ Value = 1.0, SizeRule = 0 })
        end)
    end
    return s
end

local function buildTree(widget)
    local cls = ensureClasses()
    local tree = widget.WidgetTree
    if not tree or not tree:IsValid() then return false end

    local root = tree.RootWidget
    local rootCanvas = (root and root:IsValid() and root:IsA(cls.CanvasPanel)) and root or makeWidget(cls.CanvasPanel, tree)
    tree.RootWidget = rootCanvas

    -- 1. Top center Toast Pill
    local toastBorder = makeWidget(cls.Border, tree)
    applyRoundedBorder(toastBorder, COL.HUD_BG, COL.BORDER_PANEL, 6.0, 1.2, 16, 8, 16, 8)
    toastTxt = makeText(tree, "", 13, COL.GOLD)
    toastBorder:AddChild(toastTxt)
    toastContainer = wrapWithBlur(tree, toastBorder, 6.0, 6.0)
    local tSlot = rootCanvas:AddChildToCanvas(toastContainer)
    if tSlot and tSlot:IsValid() then
        pcall(function()
            tSlot:SetAnchors({ Minimum = { X = 0.5, Y = 0.0 }, Maximum = { X = 0.5, Y = 0.0 } })
            tSlot:SetAlignment({ X = 0.5, Y = 0.0 })
            tSlot:SetAutoSize(true)
            tSlot:SetPosition({ X = 0, Y = 48 })
        end)
    end
    toastContainer:SetVisibility(1)

    -- 2. Lower-center contextual Target Prompt (Vein / Chunk / Crate / Mine Portal)
    local pBorder = makeWidget(cls.Border, tree)
    applyRoundedBorder(pBorder, COL.HUD_BG, COL.BORDER_PANEL, 6.0, 1.2, 18, 10, 18, 10)
    local pCol = makeWidget(cls.VerticalBox, tree)
    pBorder:AddChild(pCol)

    promptTitleTxt = makeText(tree, "", 14, COL.TEXT_BRIGHT)
    addV(pCol, promptTitleTxt, 4)

    promptSubTxt = makeText(tree, "", 12, COL.GOLD)
    addV(pCol, promptSubTxt, 6)

    if cls.ProgressBar and cls.ProgressBar:IsValid() then
        promptBar = makeWidget(cls.ProgressBar, tree)
        pcall(function()
            promptBar:SetFillColorAndOpacity(COL.GOLD)
            promptBar:SetPercent(0.0)
        end)
        if cls.SizeBox and cls.SizeBox:IsValid() then
            promptBarBox = makeWidget(cls.SizeBox, tree)
            pcall(function()
                promptBarBox:SetWidthOverride(260.0)
                promptBarBox:SetHeightOverride(7.0)
            end)
            promptBarBox:AddChild(promptBar)
            addV(pCol, promptBarBox, 0)
        else
            promptBarBox = promptBar
            addV(pCol, promptBar, 0)
        end
        promptBarBox:SetVisibility(1)
    end

    promptContainer = wrapWithBlur(tree, pBorder, 6.0, 6.0)
    local pSlot = rootCanvas:AddChildToCanvas(promptContainer)
    if pSlot and pSlot:IsValid() then
        pcall(function()
            pSlot:SetAnchors({ Minimum = { X = 0.5, Y = 1.0 }, Maximum = { X = 0.5, Y = 1.0 } })
            pSlot:SetAlignment({ X = 0.5, Y = 1.0 })
            pSlot:SetAutoSize(true)
            pSlot:SetPosition({ X = 0, Y = -92 })
        end)
    end
    promptContainer:SetVisibility(1)

    return true
end

function M.destroy()
    pcall(function()
        if hudWidget and hudWidget:IsValid() then hudWidget:RemoveFromParent() end
    end)
    hudWidget = nil
    ownedWorldAddr = nil
    toastContainer = nil
    toastTxt = nil
    promptContainer = nil
    promptTitleTxt = nil
    promptSubTxt = nil
    promptBar = nil
    promptBarBox = nil
end

function M.ensure(pc, world)
    if not pc or not pc:IsValid() or not world or not world:IsValid() then return false end
    local wAddr = world:GetAddress()
    if hudWidget and hudWidget:IsValid() and ownedWorldAddr == wAddr then
        return true
    end
    M.destroy()
    local cls = ensureClasses()
    if not cls.WBL or not cls.WBL:IsValid() or not cls.CanvasPanel then return false end
    local hudCls = loadClassBlocking(config.ASSETS.HUD_WIDGET) or cls.UserWidget
    local ok, hw = pcall(function() return cls.WBL:Create(world, hudCls, pc) end)
    if ok and hw and hw:IsValid() then
        if buildTree(hw) then
            hw:AddToViewport(450)
            hw:SetVisibility(3) -- HitTestInvisible
            hudWidget = hw
            ownedWorldAddr = wAddr
            return true
        end
    end
    return false
end

function M.toast(msg, durationSec)
    toastTextVal = msg or ""
    toastUntil = os.clock() + (durationSec or 3.5)
    print("[RanchAutomation] " .. toastTextVal .. "\n")
end

function M.update(title, sub, isError, progressFrac)
    if not hudWidget or not hudWidget:IsValid() then return end
    local now = os.clock()

    if toastContainer and toastContainer:IsValid() then
        if toastTextVal ~= "" and now < toastUntil then
            toastContainer:SetVisibility(3)
            if toastTxt and toastTxt:IsValid() then
                pcall(function() toastTxt:SetText(FText(toastTextVal)) end)
            end
        else
            toastTextVal = ""
            toastContainer:SetVisibility(1)
        end
    end

    if promptContainer and promptContainer:IsValid() then
        if title and title ~= "" then
            promptContainer:SetVisibility(3)
            if promptTitleTxt and promptTitleTxt:IsValid() then
                pcall(function() promptTitleTxt:SetText(FText(title)) end)
            end
            if promptSubTxt and promptSubTxt:IsValid() then
                if sub and sub ~= "" then
                    promptSubTxt:SetVisibility(0)
                    pcall(function()
                        promptSubTxt:SetColorAndOpacity(slateColor(isError and COL.TEXT_DANGER or COL.GOLD))
                        promptSubTxt:SetText(FText(sub))
                    end)
                else
                    promptSubTxt:SetVisibility(1)
                end
            end
            if promptBarBox and promptBarBox:IsValid() and promptBar and promptBar:IsValid() then
                if progressFrac and progressFrac > 0.001 then
                    promptBarBox:SetVisibility(0)
                    pcall(function() promptBar:SetPercent(math.min(1.0, math.max(0.0, progressFrac))) end)
                else
                    promptBarBox:SetVisibility(1)
                end
            end
        else
            promptContainer:SetVisibility(1)
        end
    end
end

return M
