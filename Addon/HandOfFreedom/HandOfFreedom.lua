-- Hand of Freedom marker.
--
-- Draws three small squares at the top centre of the game: magenta, a state colour, yellow. The
-- Hand of Freedom app reads them to learn what is under the mouse, so a two-finger swipe can scroll a
-- window instead of turning. They are anchored to the world (WorldFrame), which the game draws to the
-- top edge, so on a MacBook with the game filling the screen they sit hidden behind the notch; the
-- interface (UIParent) stops below it.
--
--   green  the 3D world
--   blue   a window that takes the mouse wheel (chat, lists, the minimap)
--   red    any other window
--
-- The app matches these exact colours and this order, so change both sides together.

local CELL = 4                 -- physical pixels per square

local COLORS = {
    world = { 0, 1, 0 },
    scroll = { 0, 0, 1 },
    window = { 1, 0, 0 },
}

local marker = CreateFrame("Frame", "HandOfFreedomMarker", UIParent)
marker:SetFrameStrata("TOOLTIP")
marker:SetFrameLevel(100)
marker:EnableMouse(false)

local cells = {}
for i = 1, 3 do
    cells[i] = marker:CreateTexture(nil, "OVERLAY")
end
cells[1]:SetColorTexture(1, 0, 1)
cells[3]:SetColorTexture(1, 1, 0)

-- One physical pixel in the marker's own units.
local function physicalPixel()
    local height = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    if not height or height <= 0 then return 1 end
    return 768 / height / marker:GetEffectiveScale()
end

local function layout()
    local size = CELL * physicalPixel()
    local top = (WorldFrame and WorldFrame:GetTop()) and WorldFrame or UIParent
    marker:SetSize(size * 3, size)
    marker:ClearAllPoints()
    marker:SetPoint("TOP", top, "TOP", 0, 0)
    for i, t in ipairs(cells) do
        t:ClearAllPoints()
        t:SetSize(size, size)
        t:SetPoint("TOPLEFT", marker, "TOPLEFT", (i - 1) * size, 0)
    end
end

local function foci()
    if GetMouseFoci then return GetMouseFoci() end
    if GetMouseFocus then return { GetMouseFocus() } end
    return nil
end

-- Two shapes show up. A list puts the wheel on a parent of the row under the cursor, so the walk goes
-- up. The quest window is the other way: QuestFrame takes the mouse, and the scroll frame is a child
-- of that panel. It still receives the wheel, but it is never the focus and never an ancestor of it.
-- A forbidden frame used to abort the walk, so a scroll frame under a protected button was painted as
-- a plain window. Skip those and keep going.
local MAX_WALK = 32
local MAX_DESCENDANTS = 400

local function forbidden(frame)
    if not frame.IsForbidden then return false end
    local ok, result = pcall(frame.IsForbidden, frame)
    return ok and result or false
end

local function wheelEnabled(frame)
    if not frame or frame == WorldFrame or frame == UIParent or forbidden(frame) then return false end
    if not frame.IsMouseWheelEnabled then return false end
    local ok, enabled = pcall(frame.IsMouseWheelEnabled, frame)
    return ok and enabled or false
end

local function parentOf(frame)
    if not frame.GetParent then return nil end
    local ok, parent = pcall(frame.GetParent, frame)
    if ok then return parent end
    return nil
end

-- Geometry, not mouse-enabled: the quest scroll frame is not mouse-enabled, but the cursor is over it.
local function underCursor(frame)
    if not frame or forbidden(frame) or not frame.IsVisible or not frame.IsMouseOver then return false end
    local ok, visible = pcall(frame.IsVisible, frame)
    if not ok or not visible then return false end
    local okOver, over = pcall(frame.IsMouseOver, frame)
    return okOver and over or false
end

local function descendantUnderCursor(frame, budget)
    if budget.n <= 0 or not frame.GetChildren or forbidden(frame) then return false end
    local ok, children = pcall(function() return { frame:GetChildren() } end)
    if not ok or not children then return false end
    for i = 1, #children do
        local child = children[i]
        budget.n = budget.n - 1
        if budget.n <= 0 then return false end
        -- Several children can overlap the cursor, and the scroll frame may be the last of them, so
        -- check each one the cursor is over. Skip every subtree it misses.
        if underCursor(child) and (wheelEnabled(child) or descendantUnderCursor(child, budget)) then
            return true
        end
    end
    return false
end

local function takesWheel(frame)
    local top = nil
    local steps = 0
    while frame and frame ~= UIParent and frame ~= WorldFrame and steps < MAX_WALK do
        steps = steps + 1
        if wheelEnabled(frame) then return true end
        top = frame
        frame = parentOf(frame)
    end
    -- The scroll frame can be a child of the window under the cursor, never its focus and never an
    -- ancestor of it, so look down too. UIParent is the whole interface, so stop before it. The cursor
    -- is already over the focus, so only descend when it is also over this window.
    if top and underCursor(top) then return descendantUnderCursor(top, { n = MAX_DESCENDANTS }) end
    return false
end

local state

-- The app only needs a fresh reading a few times a second: it ignores one older than 2 s. Walking the
-- frame tree on every rendered frame is what trips the game's addon-performance warning once the
-- interface is busy, so the walk runs when the cursor moves and at most a few times a second otherwise.
local REFRESH = 0.2
local lastX, lastY
local nextCheck = 0

marker:SetScript("OnUpdate", function(_, elapsed)
    nextCheck = nextCheck - elapsed
    local x, y = GetCursorPosition()
    if x == lastX and y == lastY and nextCheck > 0 then return end
    lastX, lastY = x, y
    nextCheck = REFRESH

    local list = foci()
    local now = "world"
    if list then
        for _, frame in ipairs(list) do
            if frame and frame ~= WorldFrame then
                now = "window"
                if takesWheel(frame) then
                    now = "scroll"
                    break
                end
            end
        end
    end
    if now ~= state then
        state = now
        cells[2]:SetColorTexture(unpack(COLORS[now]))
    end
end)

marker:RegisterEvent("PLAYER_LOGIN")
marker:RegisterEvent("UI_SCALE_CHANGED")
marker:RegisterEvent("DISPLAY_SIZE_CHANGED")
marker:SetScript("OnEvent", layout)
layout()
