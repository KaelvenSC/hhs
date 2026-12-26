-- ==========================================
-- [[ INTERNAL STATE ]]
-- ==========================================
Running = true
local Phase = (EnableAutoRent and EnableRentMonitor) and "CHECK_RENT" or (EnableAutoRent and "RENT" or "AIO")
local LastInitialCheckMs = 0

local BuyingMray       = false
local LastBuyMs        = 0
local LastRentWarpSec  = 0
local RentedCount      = 0
local WornOnce         = {}
local LastMonitorMs    = 0
local LastRentStatus   = "Belum dicek"

local LastPaywallMs        = 0
local LastPwX, LastPwY     = ReturnX, ReturnY
local PaywallLastStatus    = "Menunggu dialog Pay Wall..."
local PaywallLastTimeLeft  = "-"
local PaywallLastColor     = 3447003
local PaywallCheckCount    = 0
local PaywallBuyCount      = 0

local ShadowActive         = false
local LastShadowAttemptMs  = 0

local TelX, TelY       = nil, nil
local LastWebhookEdit  = 0
local StartTime        = 0
local Nick             = "Unknown"
local WorldName        = "Unknown"
local VirtualClockMs   = 0
local NeedBuyCheat     = false
local LastBuyCheatSec  = 0
local CheatAppliedOnce = false
local IsJoiningWorld   = false
local LastJoinAttemptMs = 0
local LastPathAttemptMs = 0
local PathActiveForTarget = false
local PendingReturnAfterJoin = false
local WasDisconnected  = false
local SettleUntilMs    = 0

local CheckBuff   = AutoBuff and 1 or 0
local CheckRemote = AutoRemote and 1 or 0
local CheckGems   = NoGemsDrop and 1 or 0
local CheckIgnore = IgnoreOther and 1 or 0

-- ==========================================
-- HELPERS & TIMER
-- ==========================================
local function Log(msg)
    pcall(LogToConsole, "`9[KAEL-" .. ActiveProfile.label .. "]`1 " .. tostring(msg))
end

local function CleanGT(str)
    return tostring(str or ""):gsub("`.", ""):gsub("%s+", " "):match("^%s*(.-)%s*$")
end

local function SafeTime()
    if type(os) == "table" and type(os.time) == "function" then
        local ok, t = pcall(os.time)
        if ok and tonumber(t) then return tonumber(t) end
    end
    if type(Script) == "table" and type(Script.GetTime) == "function" then
        local ok, t = pcall(Script.GetTime)
        if ok and tonumber(t) then return math.floor(tonumber(t) / 1000) end
    end
    return 0
end

local function NowMs()
    if type(Script) == "table" and type(Script.GetTime) == "function" then
        local ok, t = pcall(Script.GetTime)
        if ok and tonumber(t) then return tonumber(t) end
    end
    local t = SafeTime()
    if t > 0 then return t * 1000 end
    return VirtualClockMs
end

local function SafeSleep(ms)
    local d = tonumber(ms) or 0
    VirtualClockMs = VirtualClockMs + d
    pcall(Sleep, d)
end

local function CurrentWorldName()
    local ok, w = pcall(GetWorld)
    if not ok or type(w) ~= "table" or type(w.name) ~= "string" then return "" end
    return w.name
end

local function GetPosTile()
    local ok, loc = pcall(GetLocal)
    if not ok or type(loc) ~= "table" or not loc.pos then return nil, nil end
    local x, y = tonumber(loc.pos.x), tonumber(loc.pos.y)
    if not x or not y then return nil, nil end
    return math.floor(x / 32), math.floor(y / 32)
end

local function IsAtPnbPos()
    local cx, cy = GetPosTile()
    if not cx or not cy then return false end
    return cx == math.floor(ReturnX) and cy == math.floor(ReturnY)
end

local function HasValidLocal()
    local ok, loc = pcall(GetLocal)
    if not ok or type(loc) ~= "table" or not loc.pos then return false end
    local x, y = tonumber(loc.pos.x), tonumber(loc.pos.y)
    return x ~= nil and y ~= nil and (x > 0 or y > 0)
end

local function HasValidTile()
    local ok, tile = pcall(GetTile, 0, 0)
    return ok and tile ~= nil
end

local function IsInWorld()
    return CurrentWorldName() ~= "" and HasValidTile() and HasValidLocal()
end

local function IsInTargetWorld()
    if not IsInWorld() then return false end
    if TargetWorld == "" then return true end
    return CurrentWorldName():upper() == TargetWorld:upper()
end

local function SafeNick()
    local ok, l = pcall(GetLocal)
    if not ok or not l or not l.name then return "Unknown" end
    local n = tostring(l.name):gsub("`%S", "")
    return n:match("%S+") or "Unknown"
end

local function inv(id)
    local ok, list = pcall(GetInventory)
    if not ok or type(list) ~= "table" then return 0 end
    for _, item in pairs(list) do
        if item.id == id then return tonumber(item.amount) or 0 end
    end
    return 0
end

local function GetGems()
    local ok, g = pcall(function()
        local fn = GetPlayerInfo or GetPlayerItems
        local p = fn and fn()
        return p and p.gems or 0
    end)
    return ok and tonumber(g) or 0
end

local function FNum(num)
    num = tonumber(num) or 0
    if num >= 1.0E9 then return string.format("%.2fB", num / 1.0E9)
    elseif num >= 1000000.0 then return string.format("%.1fM", num / 1000000.0)
    elseif num >= 1000.0 then return string.format("%.0fK", num / 1000.0)
    else return tostring(num) end
end

local function FTime(sec)
    sec = tonumber(sec) or 0
    if sec < 0 then sec = 0 end
    local days = math.floor(sec / 86400)
    local hours = math.floor(sec % 86400 / 3600)
    local minutes = math.floor(sec % 3600 / 60)
    local seconds = math.floor(sec % 60)
    if days > 0 then return string.format("%sd %sh %sm %ss", days, hours, minutes, seconds)
    elseif hours > 0 then return string.format("%sh %sm %ss", hours, minutes, seconds)
    elseif minutes > 0 then return string.format("%sm %ss", minutes, seconds)
    else return string.format("%ss", seconds) end
end

local function esc(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", ""):gsub("\t", "\\t")
    return s
end

local function SendJoinRequest(worldName)
    pcall(SendPacket, 3, "action|join_request\nname|" .. tostring(worldName):upper() .. "\ninvitedWorld|0\n")
end

local function RawHttpRequest(method, targetUrl, headers, body)
    if type(MakeRequest) == "function" then
        local ok, res = pcall(MakeRequest, targetUrl, method, headers, body)
        if ok then return true, res end
        return false, res
    end
    if type(Http) == "table" and type(Http.Request) == "function" then
        local ok, res = pcall(Http.Request, { Url = targetUrl, Method = method, Headers = headers, Body = body })
        if ok then return true, res end
        return false, res
    end
    if type(request) == "function" then
        local ok, res = pcall(request, { Url = targetUrl, Method = method, Headers = headers, Body = body })
        if ok then return true, res end
        return false, res
    end
    return false, "no http api"
end

local function BuildExactDialogReturn(dlg, dlgName)
    local lines = {
        "action|dialog_return",
        "dialog_name|" .. dlgName
    }
    for key, val in dlg:gmatch("embed_data|([^|\n\r]+)|([^|\n\r]*)") do
        lines[#lines + 1] = key .. "|" .. val
    end
    return table.concat(lines, "\n") .. "\n"
end

-- ==========================================
-- SWITCH PHASE
-- ==========================================
local function SwitchToAIO(reason)
    if Phase == "AIO" then return end
    Phase = "AIO"
    BuyingMray = false
    IsJoiningWorld = false
    WasDisconnected = false
    PathActiveForTarget = false
    PendingReturnAfterJoin = true
    CheatAppliedOnce = false
    ShadowActive = false
    LastMonitorMs = NowMs()
    LastPaywallMs = NowMs()
    LastShadowAttemptMs = 0
    Log("`2PINDAH KE AIO (`1" .. tostring(reason) .. "`2) -> Warp ke `0" .. TargetWorld)
end

local function SwitchToRENT(reason)
    if Phase == "RENT" then return end
    Phase = "RENT"
    BuyingMray = false
    WornOnce = {}
    LastRentWarpSec = 0
    ShadowActive = false
    Log("`6PINDAH KE RENT (`1" .. tostring(reason) .. "`6) -> Warp ke `2" .. RentWorld)
end

-- ==========================================
-- FUNGSI AUTO DEPLOY SHADOW (EXACT PACKET + GUARD POSISI)
-- ==========================================
local function TryDeployShadow()
    if not EnableAutoShadow or ShadowActive or not IsInTargetWorld() then return end
    if not IsAtPnbPos() then return end

    local nowMs = NowMs()
    if (nowMs - LastShadowAttemptMs) < ShadowDeployDelayMs then return end
    LastShadowAttemptMs = nowMs

    local okL, loc = pcall(GetLocal)
    if okL and type(loc) == "table" and loc.netid then
        Log("`6[SHADOW]`1 Wrench diri sendiri -> buka menu shadowfarm...")
        pcall(SendPacket, 2, "action|wrench\n|netid|" .. tostring(loc.netid) .. "\n")
    end
end

local function HandleShadowDialog(dlg)
    if not EnableAutoShadow or type(dlg) ~= "string" then return false end
    if not IsAtPnbPos() then return false end

    if dlg:find("end_dialog|shadowinfo", 1, true) or dlg:lower():find("shadow deployed!", 1, true) then
        ShadowActive = true
        Log("`2[SHADOW]`1 Shadow Deployed! (Aktif)")
        return true
    end

    if dlg:find("add_button|shadowfarm|", 1, true) then
        pcall(SendPacket, 2, "action|dialog_return\ndialog_name|popup\nbuttonClicked|shadowfarm\n")
        return true
    end

    if dlg:find("end_dialog|shadowfarm", 1, true) then
        if dlg:find("add_button|recall|", 1, true) or dlg:lower():find("currently active in world", 1, true) then
            ShadowActive = true
            Log("`2[SHADOW]`1 Shadow sudah aktif!")
            return true
        end

        if dlg:find("add_button|deploy|", 1, true) then
            Log("`6[SHADOW]`1 Kirim exact packet deploy...")
            pcall(SendPacket, 2, "action|dialog_return\ndialog_name|shadowfarm\nbuttonClicked|deploy\n")
            return true
        end
    end

    return false
end

-- ==========================================
-- WEBHOOK PAY WALL (LIVE EDIT)
-- ==========================================
local function EditPaywallWebhook()
    if not PaywallWebhookEnabled or not PaywallWebhookUrl or PaywallWebhookUrl == "" or tostring(PaywallWebhookMessageId or "") == "" then
        return false
    end

    local editUrl = PaywallWebhookUrl .. "/messages/" .. tostring(PaywallWebhookMessageId)
    local payload = string.format(
        '{"embeds":[{"title":"PAY WALL CHECK & AUTO RENT (%s)","color":%d,"fields":[{"name":"Account","value":"%s","inline":true},{"name":"World","value":"%s","inline":true},{"name":"Tile","value":"(%d, %d)","inline":true},{"name":"Status","value":"%s","inline":false},{"name":"Time Left","value":"%s","inline":false},{"name":"Loop Check","value":"%dx","inline":true},{"name":"Auto Rent","value":"%dx","inline":true}],"footer":{"text":"KAEL PAYWALL MONITOR"}}]}',
        esc(ActiveProfile.label),
        PaywallLastColor,
        esc(SafeNick()),
        esc(CurrentWorldName() ~= "" and CurrentWorldName() or "Unknown"),
        tonumber(LastPwX) or 0,
        tonumber(LastPwY) or 0,
        esc(PaywallLastStatus),
        esc(PaywallLastTimeLeft),
        PaywallCheckCount,
        PaywallBuyCount
    )
    return RawHttpRequest("PATCH", editUrl, { ["Content-Type"] = "application/json" }, payload)
end

-- ==========================================
-- FUNGSI PAY WALL (CHECK & AUTO RENT - FIXED)
-- ==========================================
local function SendWrenchPaywall(tx, ty)
    local ok, loc = pcall(GetLocal)
    local lx = (ok and loc and loc.pos and loc.pos.x) or (tx * 32)
    local ly = (ok and loc and loc.pos and loc.pos.y) or (ty * 32)

    pcall(SendPacketRaw, false, {
        type = 3,
        state = 0,
        value = 32,
        px = tx,
        py = ty,
        x = lx,
        y = ly
    })
end

local function BuildPaywallBuyPacket(dlg)
    local cx, cy = GetPosTile()
    local ex = dlg:match("embed_data|x|(%d+)") or tostring(cx or ReturnX)
    local ey = dlg:match("embed_data|y|(%d+)") or tostring(cy or ReturnY)
    LastPwX, LastPwY = tonumber(ex) or LastPwX, tonumber(ey) or LastPwY
    return "action|dialog_return\ndialog_name|paywall\nx|" .. ex .. "\ny|" .. ey .. "\n", ex, ey
end

local function HandlePaywallDialog(dlg)
    if type(dlg) ~= "string" then return false end
    if not dlg:find("end_dialog|paywall", 1, true) then return false end

    local lower = dlg:lower()

    if lower:find("access granted", 1, true) then
        local rawTime = dlg:match("Time left:%s*([^|\n\r]+)") or ""
        local cleanTime = CleanGT(rawTime)
        if cleanTime == "" then cleanTime = "Tidak terbaca" end

        PaywallLastStatus   = "Access Granted"
        PaywallLastTimeLeft = cleanTime
        PaywallLastColor    = 3066993
        Log("`2[PAYWALL]`1 Access Granted | Sisa: `$" .. cleanTime)
        EditPaywallWebhook()
        return true
    end

    if AutoBuyPaywall and lower:find("purchase!", 1, true) then
        local pkt, ex, ey = BuildPaywallBuyPacket(dlg)
        PaywallBuyCount     = PaywallBuyCount + 1
        PaywallLastStatus   = "Auto Rent Sent (" .. ex .. ", " .. ey .. ")"
        PaywallLastTimeLeft = "Memproses pembelian..."
        PaywallLastColor    = 15105570

        Log(string.format("`6[PAYWALL]`1 Access habis! Auto Rent (%s, %s)...", ex, ey))
        local okSend, errSend = pcall(SendPacket, 2, pkt)
        if not okSend then
            Log("`4[PAYWALL-ERR]`1 Gagal kirim packet: " .. tostring(errSend))
        end
        EditPaywallWebhook()
        return true
    end

    PaywallLastStatus   = "Expired / Belum Punya Access"
    PaywallLastTimeLeft = "-"
    PaywallLastColor    = 15158332
    Log("`4[PAYWALL]`1 Belum punya access / expired")
    EditPaywallWebhook()
    return true
end

local function CheckPaywallTick()
    if not EnablePaywallCheck or Phase ~= "AIO" or not IsInTargetWorld() then return end
    local nowMs = NowMs()
    if (nowMs - LastPaywallMs) < PaywallIntervalMs then return end
    LastPaywallMs = nowMs

    local tx, ty
    if FollowPosPaywall then
        tx, ty = GetPosTile()
    else
        tx, ty = ReturnX, ReturnY
    end
    if not tx or not ty then return end

    LastPwX, LastPwY = tx, ty
    PaywallCheckCount = PaywallCheckCount + 1
    SendWrenchPaywall(tx, ty)
    pcall(EditPaywallWebhook)
end

-- ==========================================
-- FUNGSI MONITOR RENT (MRAY, LRAY, LSS)
-- ==========================================
local function ParseRentDuration(rawText)
    local clean = CleanGT(rawText)
    local d = tonumber(clean:match("(%d+)%s*d")) or 0
    local h = tonumber(clean:match("(%d+)%s*h")) or 0
    local m = tonumber(clean:match("(%d+)%s*m")) or 0
    local s = tonumber(clean:match("(%d+)%s*s")) or 0
    local totalSec = (d * 86400) + (h * 3600) + (m * 60) + s
    return totalSec, clean
end

local function MatchLabel(btnId, iconId)
    for _, item in ipairs(TargetItems) do
        if (item.btn and item.btn == btnId) or (item.icon and item.icon == iconId) then
            return item.label
        end
    end
    return nil
end

local function ScanClothLease(dlg)
    local found = {}

    for btnId, rawDur, iconId in dlg:gmatch("add_button_with_icon|(cloth_[^|]+)|([^|]+)|[^|]*|(%d+)|") do
        local totalSec, cleanDur = ParseRentDuration(rawDur)
        local label = MatchLabel(btnId, iconId)
        if label then
            found[label] = { btn = btnId, icon = iconId, dur = cleanDur, sec = totalSec }
        end
    end

    local consoleParts = {}
    local webhookParts = {}
    local missingTarget = nil

    for _, item in ipairs(TargetItems) do
        local info = found[item.label]
        if info then
            consoleParts[#consoleParts + 1] = item.label .. ": `2" .. info.dur .. "`1"
            webhookParts[#webhookParts + 1] = item.label .. ": " .. info.dur
            if Phase == "RENT" and AutoWearOnDialog and item.btn and not WornOnce[item.btn] then
                WornOnce[item.btn] = true
                Log("`2AUTO-WEAR:`1 Pakai " .. item.label .. " (" .. item.btn .. ")")
                pcall(SendPacket, 2, "action|dialog_return\ndialog_name|clothlease\nbuttonClicked|" .. item.btn .. "\n")
            end
        else
            consoleParts[#consoleParts + 1] = item.label .. ": `4HILANG`1"
            webhookParts[#webhookParts + 1] = item.label .. ": -"
            if item.autoReRent and item.btn then
                missingTarget = item.label
            end
        end
    end

    LastRentStatus = table.concat(webhookParts, " | ")
    Log(table.concat(consoleParts, " | "))

    if (Phase == "AIO" or Phase == "CHECK_RENT") and missingTarget and EnableAutoRent then
        SwitchToRENT(missingTarget .. " hilang dari Rented Clothing")
    elseif (Phase == "RENT" or Phase == "CHECK_RENT") and not missingTarget then
        SwitchToAIO("MRAY masih aktif! Skip warp ke " .. RentWorld)
    end
end

local function HandleWrenchSelfDialog(dlg)
    local btnName = dlg:match("add_button|([^|]+)|[^|]*[Rr]ented [Cc]lothing")
        or dlg:match("add_button_with_icon|([^|]+)|[^|]*[Rr]ented [Cc]lothing")
        or dlg:match("add_button|([^|]+)|[^|]*[Cc]loth")
    if not btnName then return false end

    local netid = dlg:match("embed_data|netID|(%d+)") or dlg:match("embed_data|netid|(%d+)") or ""
    local dlgName = dlg:match("end_dialog|([^|\n\r]+)") or "popup"
    local pkt = "action|dialog_return\ndialog_name|" .. dlgName .. "\n"
    if netid ~= "" then
        pkt = pkt .. "netID|" .. netid .. "\n"
    end
    pkt = pkt .. "buttonClicked|" .. btnName .. "\n"
    pcall(SendPacket, 2, pkt)
    return true
end

local function CheckRentMonitorTick()
    if not EnableRentMonitor or Phase ~= "AIO" or not IsInWorld() then return end
    local nowMs = NowMs()
    if (nowMs - LastMonitorMs) < MonitorIntervalMs then return end
    LastMonitorMs = nowMs

    local okL, loc = pcall(GetLocal)
    if okL and type(loc) == "table" and loc.netid then
        pcall(SendPacket, 2, "action|wrench\n|netid|" .. tostring(loc.netid) .. "\n")
    end
end

local function IsAlreadyRentMsg(text)
    local s = tostring(text or ""):lower()
    return s:find("already rent this item", 1, true) ~= nil
        or s:find("20-item rental limit", 1, true) ~= nil
        or s:find("reached the 20-item", 1, true) ~= nil
end

-- ==========================================
-- FUNGSI FASE ALL-IN-ONE (JOIN, RETURN, CHEAT, CV)
-- ==========================================
local function ExecuteMoveToTile(tx, ty)
    local mode = tostring(MoveMode or "fly"):lower()
    if mode == "setpos" and type(SetLocalPos) == "function" then
        return pcall(SetLocalPos, math.floor(tx * 32), math.floor(ty * 32))
    elseif mode == "walk" and type(WalkTo) == "function" then
        return pcall(WalkTo, tx * 32, ty * 32, 150)
    elseif mode == "findpath" and type(FindPath) == "function" then
        return pcall(FindPath, tx, ty)
    else
        if type(FlyPath) == "function" then
            return pcall(FlyPath, tx, ty, FlySpeed)
        elseif type(FindPath) == "function" then
            return pcall(FindPath, tx, ty)
        end
    end
    return false
end

local function StepJoinWorld()
    if IsInTargetWorld() then
        if IsJoiningWorld or WasDisconnected then
            IsJoiningWorld = false
            WasDisconnected = false
            PathActiveForTarget = false
            LastPathAttemptMs = 0
            PendingReturnAfterJoin = true
            CheatAppliedOnce = false
            ShadowActive = false
            SettleUntilMs = NowMs() + (SettleAfterJoinSec * 1000)
            Log("Joined `2" .. CurrentWorldName() .. "`1, settling...")
        end
        return true
    end

    PathActiveForTarget = false
    if not IsJoiningWorld then
        IsJoiningWorld = true
        WasDisconnected = true
        Log("Outside target world / DC. Auto joining...")
    end

    local now = NowMs()
    if (now - LastJoinAttemptMs) >= (JoinCooldownSec * 1000) then
        LastJoinAttemptMs = now
        Log("Joining world: `0" .. TargetWorld)
        SendJoinRequest(TargetWorld)
    end
    return false
end

local function StepReturnPos()
    if not IsInTargetWorld() then return false end
    if NowMs() < SettleUntilMs then return false end

    local tx, ty = math.floor(ReturnX), math.floor(ReturnY)
    if tx == 0 and ty == 0 then return true end

    local cx, cy = GetPosTile()
    if not cx or not cy then return false end

    if cx == tx and cy == ty then
        PathActiveForTarget = false
        if PendingReturnAfterJoin then
            PendingReturnAfterJoin = false
            Log(string.format("Arrived at (`2%d`1, `2%d`1).", tx, ty))
        end
        return true
    end

    local nowMs = NowMs()
    if (not PathActiveForTarget) or ((nowMs - LastPathAttemptMs) >= RouteCooldownMs) then
        PathActiveForTarget = true
        LastPathAttemptMs = nowMs
        Log(string.format("Moving (%s) to (%d, %d)...", tostring(MoveMode), tx, ty))
        local ok, err = ExecuteMoveToTile(tx, ty)
        if not ok then
            PathActiveForTarget = false
            Log("`4Move error: " .. tostring(err))
        end
    end
    return false
end

local function ApplyCheatMenu()
    if not IsInTargetWorld() then return end
    pcall(SendPacket, 2, [[
action|dialog_return
dialog_name|cheats
check_autofarm|1
check_bfg|1
check_autobuff|]] .. CheckBuff .. [[

check_autoremote|]] .. CheckRemote .. [[

check_gems|]] .. CheckGems .. [[

check_lonely|]] .. CheckIgnore .. [[

check_ignoreo|]] .. CheckIgnore .. [[

check_ignoref|]] .. CheckIgnore)
    Log("Auto Buff & Cheats synced.")
end

local function BuyAndActivateCheat()
    if not IsInTargetWorld() then return end
    Log("Buying/activating cheat...")
    pcall(SendPacket, 2, "action|dialog_return\ndialog_name|buycheat\ndialog_name|cheats\nbuttonClicked|1\n")
    NeedBuyCheat = false
    LastBuyCheatSec = SafeTime()
    SafeSleep(1200)
    if IsInTargetWorld() then
        ApplyCheatMenu()
        CheatAppliedOnce = true
    end
end

local function IsTelephoneTile(t)
    if not t then return false end
    local fg = tonumber(t.fg) or 0
    if fg == 3898 then return true end
    if type(GetItemInfo) == "function" and fg > 0 then
        local ok, info = pcall(GetItemInfo, fg)
        if ok and info and info.name and tostring(info.name):lower():find("telephone", 1, true) then
            return true
        end
    end
    return false
end

local function DetectTelephone(force)
    if not IsInWorld() then return nil, nil end
    if not force and TelX and TelY then
        local ok, cur = pcall(GetTile, TelX, TelY)
        if ok and IsTelephoneTile(cur) then return TelX, TelY end
    end

    local mx, my = GetPosTile()
    if not mx or not my then return nil, nil end

    local okW, w = pcall(GetWorld)
    local wx = (okW and w and tonumber(w.width)) or 200
    local wy = (okW and w and tonumber(w.height)) or 200

    local bestX, bestY, bestDist = nil, nil, 1e9
    for y = math.max(0, my - TelRadius), math.min(wy - 1, my + TelRadius) do
        for x = math.max(0, mx - TelRadius), math.min(wx - 1, mx + TelRadius) do
            local okT, t = pcall(GetTile, x, y)
            if okT and IsTelephoneTile(t) then
                local d = math.abs(x - mx) + math.abs(y - my)
                if d < bestDist then
                    bestDist, bestX, bestY = d, x, y
                end
            end
        end
    end
    if bestX and bestY then
        TelX, TelY = bestX, bestY
        return TelX, TelY
    end
    return nil, nil
end

local function ConvertWLtoDL()
    if not IsInTargetWorld() then return false end
    Log("Convert 100 WL -> DL...")
    pcall(SendPacketRaw, false, { type = 10, value = 242 })
    SafeSleep(DelayAfterConvert)
    return true
end

local function ConvertDLtoBGL()
    if not IsInTargetWorld() then return false end
    local tx, ty = DetectTelephone(false)
    if not tx or not ty then
        Log("`4Telephone tidak ketemu di radius " .. tostring(TelRadius))
        return false
    end
    Log(("Convert 100 DL -> BGL di (%d, %d)..."):format(tx, ty))
    pcall(SendPacketRaw, false, {
        type = 3, state = 32, value = 32,
        px = tx, py = ty, x = tx * 32, y = ty * 32
    })
    SafeSleep(450)
    if not IsInTargetWorld() then return false end
    pcall(SendPacket, 2, "action|dialog_return\ndialog_name|telephone\nnum|" .. tostring(TelNum) .. "|\nx|" .. tostring(tx) .. "|\ny|" .. tostring(ty) .. "|\nbuttonClicked|" .. tostring(TelButton))
    SafeSleep(DelayAfterConvert)
    return true
end

-- ==========================================
-- WEBHOOK UTAMA (AIO)
-- ==========================================
local function SendWebhookEdit(statusText, boughtCount)
    if not WebhookEnabled or not WebhookUrl or WebhookUrl == "" or tostring(WebhookMessageId or "") == "" then return false end
    Nick = SafeNick()
    WorldName = CurrentWorldName() ~= "" and CurrentWorldName() or "Unknown"
    local now = SafeTime()
    local uptime = (now > 0 and StartTime > 0) and (now - StartTime) or 0

    local fields = {
        {name = "Phase", value = Phase, inline = true},
        {name = "Status", value = statusText or "Running", inline = true},
        {name = "Shadow", value = ShadowActive and "Aktif" or "Belum Aktif", inline = true},
        {name = "Bought", value = tostring(tonumber(boughtCount) or 0), inline = true},
        {name = "<:time:1375787792285564988> Rent Left", value = LastRentStatus, inline = false},
        {name = "Pay Wall", value = string.format("%s (%s)", PaywallLastStatus, PaywallLastTimeLeft), inline = false},
        {name = "<:yes:977348158692671528> Account", value = Nick .. " (UID: " .. tostring(ActiveUID) .. ")", inline = false},
        {name = "<:jammed:1412036430783582208> World", value = WorldName, inline = false},
        {name = "<:Worldlock:977344300004294666> Locks", value = string.format("%d <:ireng:1344481043864092672> %d <:bgl:1344293284201369620> %d <:dl:1370773297930702989>", inv(11550), inv(7188), inv(1796)), inline = false},
        {name = "<:gems:1378917469082751067> Gems", value = FNum(GetGems()), inline = false},
        {name = "<:time:1375787792285564988> Uptime", value = FTime(uptime), inline = false}
    }

    local parts = {}
    for _, f in ipairs(fields) do
        parts[#parts + 1] = string.format('{"name":"%s","value":"%s","inline":%s}', esc(f.name), esc(f.value), f.inline and "true" or "false")
    end

    local payload = '{"embeds":[{"title":"KAEL ALL-IN-ONE + SNIPER MRAY + PAYWALL + SHADOW (' .. esc(ActiveProfile.label) .. ')","color":3066993,"fields":[' .. table.concat(parts, ",") .. '],"footer":{"text":"KAEL ALL-IN-ONE"}}]}'
    local editUrl = WebhookUrl .. "/messages/" .. tostring(WebhookMessageId)
    return RawHttpRequest("PATCH", editUrl, {["Content-Type"] = "application/json"}, payload)
end

local function CheckWebhook(statusText, boughtCount, force)
    if not WebhookEnabled then return end
    local now = SafeTime()
    if now == 0 and not force then return end
    if force or (now - (LastWebhookEdit or 0)) >= math.max(5, tonumber(DelayWebhookSec) or 5) then
        LastWebhookEdit = now
        pcall(SendWebhookEdit, statusText, boughtCount)
    end
end

-- ==========================================
-- HOOK GABUNGAN (AUTO UID)
-- ==========================================
pcall(AddHook, "OnVariant", "kael_aio_multi_uid_hook", function(var)
    local ok, ret = pcall(function()
        if type(var) ~= "table" then return false end
        local ev, v1, v2 = var[0], var[1], var[2]

        if Phase == "RENT" and StopOnAlreadyRent and (ev == "OnTextOverlay" or ev == "OnConsoleMessage" or ev == "OnTalkBubble") then
            local msg = (ev == "OnTalkBubble") and v2 or v1
            if IsAlreadyRentMsg(msg) then
                SwitchToAIO("Sudah ada MRAY / limit 20 item")
                return false
            end
        end

        if ev == "OnDialogRequest" then
            local dlg = tostring(v1 or "")
            local dlgName = dlg:match("end_dialog|([^|\n\r]+)") or ""

            if Phase == "RENT" and StopOnAlreadyRent and IsAlreadyRentMsg(dlg) then
                SwitchToAIO("Sudah ada MRAY / limit 20 item")
                return BlockAllUI
            end

            -- Prioritas 1: Shadow info / Deploy Shadow
            if Phase == "AIO" and EnableAutoShadow and not ShadowActive and IsAtPnbPos() and HandleShadowDialog(dlg) then
                return BlockAllUI
            end

            -- Prioritas 2: Paywall
            if dlg:find("end_dialog|paywall", 1, true) then
                HandlePaywallDialog(dlg)
                return BlockAllUI
            elseif dlgName == "clothlease" then
                ScanClothLease(dlg)
                return BlockAllUI
            elseif (Phase == "AIO" or Phase == "CHECK_RENT") and EnableRentMonitor and HandleWrenchSelfDialog(dlg) then
                return BlockAllUI

            -- Prioritas 3: SUPER FAST MRAY SNIPER (54, 53)
            elseif Phase == "RENT" and dlgName == "rent_buy" then
                local low = dlg:lower()
                if low:find("all copies are currently rented out", 1, true)
                    or low:find("contains a total of 0 ", 1, true) then
                    BuyingMray = false
                    return BlockAllUI
                end

                BuyingMray = true
                LastBuyMs = NowMs()
                Log("`2[STOK ADA!]`1 Kirim rent_buy...")
                pcall(SendPacket, 2, BuildExactDialogReturn(dlg, "rent_buy"))
                return BlockAllUI

            elseif Phase == "RENT" and dlgName == "rent_buyconfirm" then
                RentedCount = RentedCount + 1
                WornOnce = {}
                BuyingMray = false
                Log("`2[SUKSES!]`1 MRAY berhasil di-rent (Total: " .. tostring(RentedCount) .. "x)")
                pcall(SendPacket, 2, BuildExactDialogReturn(dlg, "rent_buyconfirm"))
                if MaxRent > 0 and RentedCount >= MaxRent then
                    SwitchToAIO("MaxRent tercapai")
                else
                    local okL, loc = pcall(GetLocal)
                    if okL and type(loc) == "table" and loc.netid then
                        pcall(SendPacket, 2, "action|wrench\n|netid|" .. tostring(loc.netid) .. "\n")
                    end
                end
                return BlockAllUI
            end

            if BlockAllUI then
                return true
            end
        end

        if ev == "OnConsoleMessage" and type(v1) == "string" then
            local msg = v1:lower()
            if msg:find("can't afford this", 1, true) then
                local cleanMsg = CleanGT(v1)
                PaywallLastStatus   = "Gagal Rent (WL Kurang)"
                PaywallLastTimeLeft = cleanMsg
                PaywallLastColor    = 15158332
                Log("`4[PAYWALL]`1 " .. cleanMsg)
                pcall(EditPaywallWebhook)
            elseif msg:find("boringness", 1, true) or msg:find("cheat expired", 1, true) then
                NeedBuyCheat = true
            elseif msg:find("cheater!", 1, true) then
                NeedBuyCheat = false
            elseif msg:find("disconnected", 1, true) or msg:find("lost connection", 1, true) then
                WasDisconnected = true
                IsJoiningWorld = false
                PathActiveForTarget = false
                ShadowActive = false
            elseif Phase == "AIO" and v1:find("World Locked") and TargetWorld ~= "" and not v1:find(TargetWorld, 1, true) then
                WasDisconnected = true
                IsJoiningWorld = false
                PathActiveForTarget = false
                ShadowActive = false
            end
        elseif ev == "OnReconnect" then
            WasDisconnected = true
            IsJoiningWorld = false
            PathActiveForTarget = false
            ShadowActive = false
        end

        return false
    end)
    if ok then return ret end
    return false
end)

-- ==========================================
-- MAIN LOOP
-- ==========================================
local wlID, dlID, bglID = 242, 1796, 7188
local bought, stuck = 0, 0
local lastWL, lastDL, lastBGL, lastGems = inv(wlID), inv(dlID), inv(bglID), GetGems()
local statusText = "Starting"

StartTime = SafeTime()
if TargetWorld == "" then
    local cw = CurrentWorldName()
    if cw ~= "" then TargetWorld = cw end
end

Log(string.format("Aktif! UID=`2%d`1 | Profil=`2%s`1 | Pos=(%d,%d) | Phase=`2%s", ActiveUID, ActiveProfile.label, ReturnX, ReturnY, Phase))
CheckWebhook(statusText, bought, true)
pcall(EditPaywallWebhook)

while Running do
    local ok, err = pcall(function()
        if Phase == "CHECK_RENT" then
            statusText = "Checking Rent First..."
            CheckWebhook(statusText, bought, false)
            local nowMs = NowMs()
            if (nowMs - LastInitialCheckMs) >= 3000 then
                LastInitialCheckMs = nowMs
                local okL, loc = pcall(GetLocal)
                if okL and type(loc) == "table" and loc.netid then
                    Log("`6[CHECK]`1 Cek sisa rent dulu sebelum warp ke `2" .. RentWorld .. "`1...")
                    pcall(SendPacket, 2, "action|wrench\n|netid|" .. tostring(loc.netid) .. "\n")
                end
            end
            SafeSleep(500)
            return
        end

        if Phase == "RENT" then
            local now = SafeTime()
            local curWorld = CurrentWorldName():upper()

            if RentWorld ~= "" and curWorld ~= RentWorld:upper() then
                BuyingMray = false
                if (now - LastRentWarpSec) >= RentWarpCooldown then
                    LastRentWarpSec = now
                    Log("Auto warp ke world rent `2" .. RentWorld .. "`1...")
                    SendJoinRequest(RentWorld)
                end
                SafeSleep(400)
                return
            end

            local mx, my = GetPosTile()
            if mx and my and (mx ~= MrayTargetX or my ~= MrayTargetY) then
                Log(string.format("TP ke station MRAY (%d, %d)...", MrayTargetX, MrayTargetY))
                pcall(FindPath, MrayTargetX, MrayTargetY)
                SafeSleep(200)
                return
            end

            if not BuyingMray then
                local loc = GetLocal()
                local lx = (loc and loc.pos and loc.pos.x) or (MrayTargetX * 32)
                local ly = (loc and loc.pos and loc.pos.y) or (MrayTargetY * 32)
                pcall(SendPacketRaw, false, {
                    type  = 3,
                    state = 32,
                    value = 32,
                    px    = MrayTargetX,
                    py    = MrayTargetY,
                    x     = lx,
                    y     = ly
                })
            elseif (NowMs() - LastBuyMs) > 600 then
                BuyingMray = false
            end

            SafeSleep(WrenchDelayMs)
        else
            CheckRentMonitorTick()
            CheckPaywallTick()

            if not StepJoinWorld() then
                statusText = "Joining " .. TargetWorld
                CheckWebhook(statusText, bought, false)
                SafeSleep(500)
            else
                local atPos = StepReturnPos()
                if atPos then
                    local nowSec = SafeTime()
                    if not CheatAppliedOnce then
                        if AutoBuyCheats then BuyAndActivateCheat() else ApplyCheatMenu(); CheatAppliedOnce = true end
                    elseif AutoBuyCheats and NeedBuyCheat and (nowSec - LastBuyCheatSec) >= DelayBuyCheat then
                        BuyAndActivateCheat()
                    end

                    if EnableAutoShadow and not ShadowActive then
                        TryDeployShadow()
                    end

                    local didConvert = false
                    if AutoConvertBGL and inv(dlID) >= 100 then
                        statusText = "Converting 100 DL -> BGL"
                        CheckWebhook(statusText, bought, false)
                        didConvert = ConvertDLtoBGL()
                    elseif AutoConvertDL and inv(wlID) >= 100 then
                        statusText = "Converting 100 WL -> DL"
                        CheckWebhook(statusText, bought, false)
                        didConvert = ConvertWLtoDL()
                    end

                    if not didConvert and AutoBuyPack and IsInTargetWorld() then
                        statusText = "Buying WL Pack"
                        pcall(SendPacket, 2, "action|buy\nitem|" .. tostring(PackItem))
                        bought = bought + 1
                        SafeSleep(DelayBuy)
                    else
                        SafeSleep(300)
                    end

                    CheckWebhook(statusText, bought, false)

                    if IsInTargetWorld() and AutoBuyPack then
                        local newWL, newDL, newBGL, newGems = inv(wlID), inv(dlID), inv(bglID), GetGems()
                        if newWL ~= lastWL or newDL ~= lastDL or newBGL ~= lastBGL or newGems ~= lastGems then
                            stuck = 0
                        else
                            stuck = stuck + 1
                            if StopIfNoChange > 0 and stuck >= StopIfNoChange then
                                statusText = "Stopped (No Change / Gems Empty)"
                                CheckWebhook(statusText, bought, true)
                                Running = false
                            end
                        end
                        lastWL, lastDL, lastBGL, lastGems = newWL, newDL, newBGL, newGems
                    end
                else
                    statusText = "Returning to (" .. ReturnX .. "," .. ReturnY .. ")"
                    CheckWebhook(statusText, bought, false)
                    SafeSleep(300)
                end
            end
        end
    end)

    if not ok then
        Log("`4Error: " .. tostring(err))
        SafeSleep(500)
    end
end
