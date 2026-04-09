-- ============================================================
--  SOVIET GCI — PVO / Voyska Protivovozdushnoy Oborony
--  MiG-29 | 1970s–1980s Doctrine | DCS World
--  Version: 0.2 — Full Logic, Weapon Employment, All Fixes
--
--  FIXED in v0.2:
--    [BUG-1]  Scheduler never started: Init() now calls StartScheduler()
--    [BUG-2]  No player registration: world.addEventHandler() added
--    [BUG-3]  CheckContactStatus never called from Scheduler
--    [BUG-4]  Fuel graduated warnings (30/20/15%) were never evaluated
--    [BUG-5]  Feasibility check treated target as stationary; now uses closure rate
--    [BUG-6]  Committed attacker range used interceptor-to-target; now uses target-to-asset
--    [BUG-7]  Defensive trigger fired on all enemies regardless of heading; now checks closure
--    [BUG-8]  FINAL entered at 10km (should be 25km), ATTACK at 5km (should be 8km)
--    [BUG-9]  Ghost track getPoint() called on potentially dead unit; guarded
--    [BUG-10] Range bracket announcements defined but never transmitted
--    [BUG-11] Altitude corrections missing from VECTOR phase
--    [BUG-12] ATTACK phase was a stub — no weapon logic, re-attack, or kill confirmation
--    [BUG-13] New contact mid-intercept reassignment never ran
--    [BUG-14] ProtectedAssets always empty; now auto-populated from coalition airbases
--    [BUG-15] Nearest SAM was a global nil; now dynamically found per-player
--    [BUG-16] No F10 comms menu existed
--    [BUG-17] Altitude display used NATO "angels" (feet); corrected to metres
--    [BUG-18] IRST order before radar clearance was missing
--    [BUG-19] S_EVENT_DEAD not handled; target destruction undetectable
-- ============================================================


-- ============================================================
--  GLOBAL TABLE
-- ============================================================

SovietGCI = {}


-- ============================================================
--  ENUMS
-- ============================================================

SovietGCI.States = {
    IDLE              = "IDLE",
    SCRAMBLE          = "SCRAMBLE",
    CLIMB             = "CLIMB",
    VECTOR            = "VECTOR",
    FINAL             = "FINAL",
    ATTACK            = "ATTACK",
    POTENTIAL_DEFENSE = "POTENTIAL_DEFENSE",
    RTB               = "RTB",
    CONTACT_LOST      = "CONTACT_LOST",
    AUTONOMOUS        = "AUTONOMOUS",
}

SovietGCI.TargetTypes = {
    HIGH_ALTITUDE_BOMBER = "HIGH_ALTITUDE_BOMBER",
    LOW_LEVEL_PENETRATOR = "LOW_LEVEL_PENETRATOR",
    SUPERSONIC           = "SUPERSONIC",
    RECON                = "RECON",
    FIGHTER              = "FIGHTER",
    UNKNOWN              = "UNKNOWN",
}

SovietGCI.EmconStates = {
    EMCON_ON   = "EMCON_ON",
    IRST_ONLY  = "IRST_ONLY",   -- IRST ordered, radar still off
    RADAR_FREE = "RADAR_FREE",  -- Full radar clearance
}


-- ============================================================
--  FUEL CONSTANTS  (§1 — Linear Model, MiG-29 data)
-- ============================================================

SovietGCI.FuelThresholds = {
    WARNING  = 0.30,
    CRITICAL = 0.20,
    EMERGENCY= 0.15,
}

SovietGCI.FuelConstants = {
    MaxInternalFuelKg = 3375,
    BingoFuelKg       = 1012,   -- 30% absolute RTB floor
    MilSpeedKmh       = 900,    -- 15 km/min
    MilBurnRateKgMin  = 68,
    ABSpeedKmh        = 1500,   -- 25 km/min
    ABBurnRateKgMin   = 498,
}


-- ============================================================
--  DYNAMIC STATE TABLES
-- ============================================================

SovietGCI.CommittedAttackers = {}   -- §4 — Target Intent Persistence
SovietGCI.GhostTracks        = {}   -- §6 — Lost Contact Degradation
SovietGCI.Players            = {}
SovietGCI.TransmissionHistory= {}
SovietGCI.SchedulerRunning   = false
SovietGCI.MenuHandles        = {}   -- per-unit menu root handles for cleanup


-- ============================================================
--  EMCON RADAR CLEARANCE RANGES (km) — Section 4
-- ============================================================

SovietGCI.EmconClearanceRanges = {
    HIGH_ALTITUDE_BOMBER = 35,
    LOW_LEVEL_PENETRATOR = 20,
    SUPERSONIC           = 40,
    RECON                = 15,
    FIGHTER              = 25,
    UNKNOWN              = 25,
}

-- How far ahead of radar clearance to order IRST (km added to clearance range)
SovietGCI.IrstLeadDistanceKm = 10


-- ============================================================
--  CONFIGURATION TABLE
-- ============================================================

SovietGCI.Config = {

    GCIRadarUnitName = nil,     -- Set to DCS unit name of your EW radar, or nil to fall back

    Mach1_kmh = 1224,           -- ~sea level, used for Mach 1.5 threshold

    -- Altitude thresholds (metres)
    LowAltitudeCeiling  = 1500,
    HighAltitudeFloor   = 6000,

    -- Speed thresholds (km/h)
    LowLevelSpeedMin    = 600,
    ReconSpeedMax       = 400,
    BomberSpeedMax      = 900,

    -- Formation threshold
    FormationMinUnits   = 4,

    -- Heading proximity to asset (degrees either side)
    AssetHeadingWindow  = 30,

    -- Protected assets — auto-populated from airbases in Init().
    -- Mission designers may add extra entries (SAM sites, command nodes):
    --   { name="My SAM", x=0, z=0 }
    ProtectedAssets = {},

    -- SAM sites: populated from mission friendly ground SAM units in Init(),
    -- or add manually: { name="SA-10 Battery", x=0, z=0 }
    FriendlySAMSites = {},

    -- New contact reassignment threshold: abort current intercept only if
    -- new contact score exceeds current by at least this margin
    ReassignScoreMargin = 20,

    -- Defensive threat check: only trigger if hostile is within this range (km)
    DefenseThreatCheckKm = 30,

    -- Hostile estimated WEZ radius (km) — used by survival race (§7)
    HostileWEZKm         = 35,

    -- TTI base scores  (§5)
    TTIBaseScore = {
        LOW_LEVEL_PENETRATOR = 1000,
        SUPERSONIC           = 700,
        HIGH_ALTITUDE_BOMBER = 600,
        FIGHTER              = 500,
        RECON                = 200,
        UNKNOWN              = 350,
    },

    -- Committed attacker parameters (§4)
    CommittedCPAKm       = 10,
    CommittedTimeSec     = 30,
    CommittedMaxRangeKm  = 50,   -- target must be within this range of the ASSET
    CommittedLostRangeKm = 60,

    -- Ghost track decay (§6)
    GhostDecayIntervalSec = 10,
    GhostDecayRate        = 0.10,

    -- Winchester thresholds (§3)
    WinchesterShortRangeMin = 2,
    WinchesterR27Max        = 1,
    WinchesterGunAmmoMin    = 0.20,

    -- Weapon employment ranges (km) — Soviet doctrine: fire early, even if suboptimal
    R27R_MaxFireRangeKm    = 35,    -- SARH BVR shot
    R27R_MinFireRangeKm    = 8,
    R27R_MaxAspectDeg      = 80,    -- frontal/quarter only (target heading at you)
    R27T_MaxFireRangeKm    = 22,    -- IR BVR, any aspect once in range
    R27T_MinFireRangeKm    = 5,
    ShortRange_MaxKm       = 5,     -- R-60 / R-73 WVR
    GunRange_MaxKm         = 1.2,

    -- Merge warning distance (km) — transition to autonomous/dogfight
    MergeAutonomousKm = 2.5,

    -- Re-attack pass complete trigger: target range was < this, now increasing
    ReattackPassCompleteKm = 3.0,
}


-- ============================================================
--  PLAYER RECORD CONSTRUCTOR
-- ============================================================

function SovietGCI.CreatePlayerRecord(unitName)
    local record = {
        unitName   = unitName,
        callsign   = unitName,
        phase      = SovietGCI.States.IDLE,
        prevPhase  = nil,

        targetUnit     = nil,
        targetType     = SovietGCI.TargetTypes.UNKNOWN,
        targetPriority = 0,
        powerMode      = "MIL",
        targetAlt      = 5000,

        emconState   = SovietGCI.EmconStates.EMCON_ON,
        irstOrdered  = false,   -- IRST has been ordered this intercept

        -- Fuel
        fuelWarningIssued   = false,
        fuelCriticalIssued  = false,
        fuelEmergencyIssued = false,
        currentFuelKg       = SovietGCI.FuelConstants.MaxInternalFuelKg,

        -- Transmission throttle
        lastTransmitTime  = 0,
        lastTransmitMsg   = "",
        lastTransmitPhase = nil,

        -- Contact tracking
        lastContactTime   = 0,
        contactLostTime   = nil,
        lastKnownBearing  = nil,
        lastKnownRange    = nil,
        lastKnownAlt      = nil,

        -- Threat / defensive
        isThreatened     = false,
        threatUnit       = nil,
        prevPhaseBeforeDef = nil,  -- phase to return to after defense resolves

        -- Range bracket tracking (Section 13)
        lastRangeBracket = nil,

        -- Altitude correction throttle
        lastAltCorrectionTime = 0,

        -- Language (EN or RU)
        language = "EN",

        -- Active flag
        isActive = true,

        -- Weapons state (§3)
        shortRangeMissiles = 4,     -- R-60 / R-73
        r27RMissiles       = 2,     -- R-27R (SARH)
        r27TMissiles       = 0,     -- R-27T (IR) — updated by ammo reader
        r27Missiles        = 2,     -- combined total for Winchester check
        gunAmmoPercent     = 1.0,

        -- Attack phase tracking
        attackPassMinRange     = math.huge,  -- closest range seen during this pass
        weaponFiredThisPass    = false,
        lastWeaponFireTime     = 0,
        lastKnownTargetScore   = 0,
    }
    SovietGCI.Players[unitName] = record
    return record
end


-- ============================================================
--  MATH MODULE
--  All geometry helpers. No DCS Unit objects touched directly.
--  DCS coords: pos.x = North, pos.y = Altitude, pos.z = East
-- ============================================================

SovietGCI.Math = {}

local function NormaliseAngle(deg)
    return (deg % 360 + 360) % 360
end

local function ToDeg(rad)
    return rad * (180 / math.pi)
end

local function ToRad(deg)
    return deg * (math.pi / 180)
end


-- 1. DISTANCE (km, flat-earth, X/Z plane)
function SovietGCI.Math.GetDistance(posA, posB)
    local dx = posB.x - posA.x
    local dz = posB.z - posA.z
    return math.sqrt(dx * dx + dz * dz) / 1000
end


-- 2. BEARING (degrees 0–360, true North)
function SovietGCI.Math.GetBearing(posFrom, posTo)
    local dNorth = posTo.x - posFrom.x
    local dEast  = posTo.z - posFrom.z
    return NormaliseAngle(ToDeg(math.atan2(dEast, dNorth)))
end


-- 3. ALTITUDE DIFFERENCE (metres, positive = target higher)
function SovietGCI.Math.GetAltitudeDelta(posRef, posTarget)
    return posTarget.y - posRef.y
end


-- 4. SPEED (km/h, 3D magnitude)
function SovietGCI.Math.GetSpeed(vel)
    return math.sqrt(vel.x*vel.x + vel.y*vel.y + vel.z*vel.z) * 3.6
end


-- 5. COLLISION INTERCEPT COURSE (degrees 0–360)
--    Returns: heading, canIntercept
function SovietGCI.Math.GetInterceptCourse(posInterceptor, posTarget, velTarget, speedInterceptor)
    local bearing = SovietGCI.Math.GetBearing(posInterceptor, posTarget)
    if speedInterceptor < 1 then return NormaliseAngle(bearing), true end

    local speedTarget   = SovietGCI.Math.GetSpeed(velTarget)
    local targetHeading = NormaliseAngle(ToDeg(math.atan2(velTarget.z, velTarget.x)))
    local bearingTargetToUs = NormaliseAngle(bearing + 180)
    local aspect   = NormaliseAngle(bearingTargetToUs - targetHeading)
    local sinLead  = (speedTarget / speedInterceptor) * math.sin(ToRad(aspect))

    local canIntercept = true
    if     sinLead >  1 then sinLead =  1; canIntercept = false
    elseif sinLead < -1 then sinLead = -1; canIntercept = false end

    local interceptHead = NormaliseAngle(bearing - ToDeg(math.asin(sinLead)))
    return interceptHead, canIntercept
end


-- 6. CLOSURE RATE (m/s, positive = closing)
function SovietGCI.Math.GetClosureRate(posA, velA, posB, velB)
    local dx = posB.x - posA.x
    local dz = posB.z - posA.z
    local range = math.sqrt(dx*dx + dz*dz)
    if range < 1 then return 0 end
    local ux = dx / range
    local uz = dz / range
    local dvx = velB.x - velA.x
    local dvz = velB.z - velA.z
    return -(dvx * ux + dvz * uz)   -- negative dot = closing
end


-- 7. ASPECT ANGLE (degrees, 0 = head-on / target nose at you, 180 = tail / target fleeing)
--    Used for weapon employment decisions.
function SovietGCI.Math.GetAspectAngle(targetPos, targetVel, interceptorPos)
    local speed2D = math.sqrt(targetVel.x^2 + targetVel.z^2)
    if speed2D < 10 then return 90 end  -- effectively stationary, assume beam aspect
    local targetHeading     = NormaliseAngle(ToDeg(math.atan2(targetVel.z, targetVel.x)))
    local bearingToUs       = SovietGCI.Math.GetBearing(targetPos, interceptorPos)
    local diff = math.abs(targetHeading - bearingToUs)
    if diff > 180 then diff = 360 - diff end
    return diff  -- 0 = head-on, 90 = beam, 180 = tail
end


-- 8. FULL PICTURE (convenience wrapper)
function SovietGCI.Math.GetFullPicture(unitInterceptor, unitTarget)
    local posI = unitInterceptor:getPoint()
    local posT = unitTarget:getPoint()
    local velI = unitInterceptor:getVelocity()
    local velT = unitTarget:getVelocity()
    return {
        bearing          = SovietGCI.Math.GetBearing(posI, posT),
        range            = SovietGCI.Math.GetDistance(posI, posT),
        altDelta         = SovietGCI.Math.GetAltitudeDelta(posI, posT),
        closureRate      = SovietGCI.Math.GetClosureRate(posI, velI, posT, velT),
        targetSpeed      = SovietGCI.Math.GetSpeed(velT),
        interceptorSpeed = SovietGCI.Math.GetSpeed(velI),
        aspectAngle      = SovietGCI.Math.GetAspectAngle(posT, velT, posI),
    }
end


-- 9. CLOSEST POINT OF APPROACH (km)  — §4
function SovietGCI.Math.GetCPA(targetPos, targetVel, pointPos)
    local speed2D = math.sqrt(targetVel.x^2 + targetVel.z^2)
    if speed2D < 1 then return SovietGCI.Math.GetDistance(targetPos, pointPos) end

    local ux = targetVel.x / speed2D
    local uz = targetVel.z / speed2D
    local wx = pointPos.x - targetPos.x
    local wz = pointPos.z - targetPos.z
    local t  = wx * ux + wz * uz
    if t < 0 then t = 0 end
    local cpax = targetPos.x + t * ux
    local cpaz = targetPos.z + t * uz
    local dx = pointPos.x - cpax
    local dz = pointPos.z - cpaz
    return math.sqrt(dx*dx + dz*dz) / 1000
end


-- 10. MINIMUM CPA TO ANY PROTECTED ASSET (km)
function SovietGCI.Math.GetMinCPAToAssets(targetPos, targetVel)
    local minCPA = math.huge
    for _, asset in ipairs(SovietGCI.Config.ProtectedAssets) do
        local assetPos = { x = asset.x, y = 0, z = asset.z }
        local cpa = SovietGCI.Math.GetCPA(targetPos, targetVel, assetPos)
        if cpa < minCPA then minCPA = cpa end
    end
    return minCPA
end


-- 11. TWO-TIER INTERCEPT FEASIBILITY (§2) — FIXED: uses closure rate, not raw speed
--     distToTargetKm       — interceptor-to-target range (km)
--     distTargetToAssetKm  — target's range to nearest asset (km)
--     targetSpeedKmh       — target's speed (km/h)
--     currentFuelKg        — interceptor current fuel (kg)
--     targetHeadingTowardInterceptor — true if target is flying somewhat toward you
--     Returns: powerMode ("MIL"|"AB"|"UNREACHABLE"), interceptTimeMin
function SovietGCI.Math.GetInterceptFeasibility(
        distToTargetKm, distTargetToAssetKm, targetSpeedKmh, currentFuelKg,
        closureRateMsOpt)

    local fc  = SovietGCI.FuelConstants

    -- Target time to objective (how long until it reaches the asset it's attacking)
    local TTO = (targetSpeedKmh > 0)
                and (distTargetToAssetKm / (targetSpeedKmh / 60))
                or  math.huge

    -- [FIX-5] Use closure rate for effective intercept speed.
    -- closureRateMsOpt is an optional pre-computed closure rate (m/s).
    -- If not provided we assume a head-on geometry (worst case is fine here).
    -- Closure rate for MIL = MilSpeed - component of target speed away from interceptor.
    -- Simplified: if we have real closure, use it. Otherwise use raw MIL/AB speed.
    local function getClosureKmh(baseSpeedKmh)
        if closureRateMsOpt then
            -- Convert m/s to km/h and add interceptor contribution
            return math.max(1, closureRateMsOpt * 3.6 + (baseSpeedKmh - fc.MilSpeedKmh))
        end
        return baseSpeedKmh  -- conservative: assumes stationary target
    end

    -- TIER 1 — MIL
    local milClosureKmh  = math.max(1, fc.MilSpeedKmh - (targetSpeedKmh * 0.5))
                           -- rough: if target is fleeing at speed V, effective closure ≈ MilSpeed - V
                           -- if target heading toward us, closure > MilSpeed (handled by GetClosureRate)
    if closureRateMsOpt then
        milClosureKmh = math.max(1, closureRateMsOpt * 3.6)
    end
    local milKmMin       = milClosureKmh / 60
    local milInterceptMin= distToTargetKm / milKmMin
    local milFuelBurn    = milInterceptMin * fc.MilBurnRateKgMin

    if milInterceptMin < TTO and (currentFuelKg - milFuelBurn) > fc.BingoFuelKg then
        return "MIL", milInterceptMin
    end

    -- TIER 2 — AB
    local abClosureKmh  = math.max(1, fc.ABSpeedKmh - (targetSpeedKmh * 0.5))
    if closureRateMsOpt then
        abClosureKmh = math.max(1, closureRateMsOpt * 3.6 + (fc.ABSpeedKmh - fc.MilSpeedKmh))
    end
    local abKmMin       = abClosureKmh / 60
    local abInterceptMin= distToTargetKm / abKmMin
    local abFuelBurn    = abInterceptMin * fc.ABBurnRateKgMin

    if abInterceptMin < TTO and (currentFuelKg - abFuelBurn) > fc.BingoFuelKg then
        return "AB", abInterceptMin
    end

    return "UNREACHABLE", math.huge
end


-- 12. TIME TO IMPACT (seconds) — §5
function SovietGCI.Math.GetTTI(distKm, speedMs)
    if speedMs <= 0 then return math.huge end
    return (distKm * 1000) / speedMs
end


-- 13. DEFENSIVE SURVIVAL RACE (§7) — Flee or Fight
function SovietGCI.Math.GetDefensiveSurvivalResult(
        interceptorPos, interceptorSpeedKmh,
        threatPos, threatVel, samPos)

    local cfg = SovietGCI.Config

    local timeToSafetyMin = math.huge
    if samPos then
        local distToSAMKm = SovietGCI.Math.GetDistance(interceptorPos, samPos)
        if interceptorSpeedKmh > 0 then
            timeToSafetyMin = (distToSAMKm / interceptorSpeedKmh) * 60
        end
    end

    local distKm      = SovietGCI.Math.GetDistance(interceptorPos, threatPos)
    local gapToWEZKm  = distKm - cfg.HostileWEZKm
    if gapToWEZKm <= 0 then return "FIGHT", timeToSafetyMin, 0 end

    local threatSpeedKmh = SovietGCI.Math.GetSpeed(threatVel)
    local netClosureKmh  = threatSpeedKmh - interceptorSpeedKmh
    local timeToFiringMin
    if netClosureKmh <= 0 then
        timeToFiringMin = math.huge
    else
        timeToFiringMin = (gapToWEZKm / netClosureKmh) * 60
    end

    if timeToSafetyMin < timeToFiringMin then
        return "FLEE", timeToSafetyMin, timeToFiringMin
    else
        return "FIGHT", timeToSafetyMin, timeToFiringMin
    end
end


-- 14. VECTOR FUNNEL TOLERANCE (degrees) — §8
function SovietGCI.Math.GetVectorFunnelTolerance(distKm)
    if distKm <= 0 then return 25 end
    return 5 + (20 / distKm)
end


-- ============================================================
--  SENSOR CONTROLLER HELPER
-- ============================================================

local function GetSensorController(playerUnit)
    if SovietGCI.Config.GCIRadarUnitName then
        local radarUnit = Unit.getByName(SovietGCI.Config.GCIRadarUnitName)
        if radarUnit and radarUnit:isActive() then
            return radarUnit:getController()
        end
        trigger.action.outText("[SovietGCI] WARNING: GCI radar unit '"
            .. SovietGCI.Config.GCIRadarUnitName
            .. "' not found. Falling back to player sensor.", 15)
    end
    if playerUnit and playerUnit:isActive() then
        return playerUnit:getController()
    end
    return nil
end


-- ============================================================
--  NEAREST FRIENDLY SAM FINDER  [NEW]
--  Dynamically finds closest SAM to interceptor at runtime.
--  Checks SovietGCI.Config.FriendlySAMSites first (static
--  from Init), then scans live friendly SAM ground units.
-- ============================================================

function SovietGCI.GetNearestFriendlySAM(interceptorPos, interceptorCoalition)
    local bestPos  = nil
    local bestDist = math.huge

    -- Check registered static SAM positions
    for _, site in ipairs(SovietGCI.Config.FriendlySAMSites) do
        local sPos = { x = site.x, y = 0, z = site.z }
        local d = SovietGCI.Math.GetDistance(interceptorPos, sPos)
        if d < bestDist then
            bestDist = d
            bestPos  = sPos
        end
    end
-- ============================================================
--  RTB HEADING HELPER — returns nearest protected asset heading
-- ============================================================
function SovietGCI.GetRTBHeading(interceptorUnit)
    if not interceptorUnit or not interceptorUnit:isExist() then return 270 end
    local pos = interceptorUnit:getPoint()
    local bestHeading = 270
    local minDist = math.huge

    for _, asset in ipairs(SovietGCI.Config.ProtectedAssets) do
        local aPos = { x = asset.x, y = 0, z = asset.z }
        local d = SovietGCI.Math.GetDistance(pos, aPos)
        if d < minDist then
            minDist = d
            bestHeading = math.floor(SovietGCI.Math.GetBearing(pos, aPos))
        end
    end
    return bestHeading
end

    -- Also scan live friendly SAM groups (catches dynamically spawned SAMs)
    if coalition and coalition.getGroups then
        local samGroups = coalition.getGroups(interceptorCoalition, Group.Category.GROUND)
        if samGroups then
            for _, grp in ipairs(samGroups) do
                if grp and grp:isExist() then
                    -- Rough SAM identification: check if group name contains SAM keywords
                    local grpName = grp:getName() or ""
                    local isSAM = grpName:lower():find("sam") or grpName:lower():find("sa%-")
                               or grpName:lower():find("pvo") or grpName:lower():find("missile")
                    if isSAM then
                        local units = grp:getUnits()
                        if units and units[1] then
                            local uPos = units[1]:getPoint()
                            local d = SovietGCI.Math.GetDistance(interceptorPos, uPos)
                            if d < bestDist then
                                bestDist = d
                                bestPos  = { x = uPos.x, y = 0, z = uPos.z }
                            end
                        end
                    end
                end
            end
        end
    end

    return bestPos  -- nil if none found
end


-- ============================================================
--  WINCHESTER CHECK (§3)
-- ============================================================

function SovietGCI.CheckWinchester(playerRecord)
    local cfg = SovietGCI.Config
    return (playerRecord.shortRangeMissiles < cfg.WinchesterShortRangeMin)
       and (playerRecord.r27Missiles        <= cfg.WinchesterR27Max)
       and (playerRecord.gunAmmoPercent      < cfg.WinchesterGunAmmoMin)
end


-- ============================================================
--  COMMITTED ATTACKER UPDATE (§4) — FIXED: uses target-to-asset range
-- ============================================================

function SovietGCI.UpdateCommittedAttacker(targetUnit, playerPos)
    local cfg      = SovietGCI.Config
    local unitName = targetUnit:getName()
    local pos      = targetUnit:getPoint()
    local vel      = targetUnit:getVelocity()
    local existing = SovietGCI.CommittedAttackers[unitName]

    -- EXIT CHECK: if already committed, only clear when target leaves asset range
    if existing and existing.isCommitted then
        local minAssetDistKm = math.huge
        for _, asset in ipairs(cfg.ProtectedAssets) do
            local aPos = { x = asset.x, y = 0, z = asset.z }
            local d = SovietGCI.Math.GetDistance(pos, aPos)
            if d < minAssetDistKm then minAssetDistKm = d end
        end
        if minAssetDistKm > cfg.CommittedLostRangeKm then
            SovietGCI.CommittedAttackers[unitName] = nil
        end
        return
    end

    -- [FIX-6] ENTRY CHECK: use target-to-asset range (not interceptor-to-target)
    local minCPAKm       = SovietGCI.Math.GetMinCPAToAssets(pos, vel)
    local minAssetDistKm = math.huge
    for _, asset in ipairs(cfg.ProtectedAssets) do
        local aPos = { x = asset.x, y = 0, z = asset.z }
        local d = SovietGCI.Math.GetDistance(pos, aPos)
        if d < minAssetDistKm then minAssetDistKm = d end
    end

    if minCPAKm < cfg.CommittedCPAKm and minAssetDistKm < cfg.CommittedMaxRangeKm then
        if not existing then
            SovietGCI.CommittedAttackers[unitName] = {
                cpaStartTime = timer.getTime(),
                isCommitted  = false,
            }
        else
            local elapsed = timer.getTime() - existing.cpaStartTime
            if elapsed >= cfg.CommittedTimeSec then
                SovietGCI.CommittedAttackers[unitName].isCommitted = true
            end
        end
    else
        if existing then SovietGCI.CommittedAttackers[unitName] = nil end
    end
end


-- ============================================================
--  GHOST TRACK MANAGEMENT (§6)
-- ============================================================

function SovietGCI.RegisterGhostTrack(unitName, lastScore, lastPos)
    SovietGCI.GhostTracks[unitName] = {
        lostTime     = timer.getTime(),
        lastScore    = lastScore,
        decayedScore = lastScore,
        lastPos      = lastPos,
    }
end

function SovietGCI.GetGhostTrackScore(unitName)
    local ghost = SovietGCI.GhostTracks[unitName]
    if not ghost then return 0 end
    local cfg      = SovietGCI.Config
    local elapsed  = timer.getTime() - ghost.lostTime
    local intervals= math.floor(elapsed / cfg.GhostDecayIntervalSec)
    local decayed  = ghost.lastScore * ((1 - cfg.GhostDecayRate) ^ intervals)
    ghost.decayedScore = decayed
    return decayed
end

function SovietGCI.ClearGhostTrack(unitName)
    SovietGCI.GhostTracks[unitName] = nil
end


-- ============================================================
--  TARGET CLASSIFICATION (Section 3)
-- ============================================================

local function IsHeadingTowardAsset(targetPos, targetVel)
    if #SovietGCI.Config.ProtectedAssets == 0 then return false end
    local speed2D = math.sqrt(targetVel.x^2 + targetVel.z^2)
    if speed2D < 10 then return false end

    local tHead  = NormaliseAngle(ToDeg(math.atan2(targetVel.z, targetVel.x)))
    local window = SovietGCI.Config.AssetHeadingWindow

    for _, asset in ipairs(SovietGCI.Config.ProtectedAssets) do
        local bta = NormaliseAngle(ToDeg(math.atan2(
            asset.z - targetPos.z, asset.x - targetPos.x)))
        local diff = math.abs(tHead - bta)
        if diff > 180 then diff = 360 - diff end
        if diff <= window then return true end
    end
    return false
end

local function ClassifyTarget(candidateUnit, candidateGroup)
    local pos   = candidateUnit:getPoint()
    local vel   = candidateUnit:getVelocity()
    local alt   = pos.y
    local speed = SovietGCI.Math.GetSpeed(vel)
    local cfg   = SovietGCI.Config

    if speed > (cfg.Mach1_kmh * 1.5) then
        return SovietGCI.TargetTypes.SUPERSONIC
    end
    if alt < cfg.LowAltitudeCeiling and speed > cfg.LowLevelSpeedMin then
        return SovietGCI.TargetTypes.LOW_LEVEL_PENETRATOR
    end
    if alt > cfg.HighAltitudeFloor and speed < cfg.BomberSpeedMax then
        return SovietGCI.TargetTypes.HIGH_ALTITUDE_BOMBER
    end
    if speed < cfg.ReconSpeedMax and not IsHeadingTowardAsset(pos, vel) then
        return SovietGCI.TargetTypes.RECON
    end
    if speed > cfg.LowLevelSpeedMin then
        return SovietGCI.TargetTypes.FIGHTER
    end
    return SovietGCI.TargetTypes.UNKNOWN
end


-- ============================================================
--  SCORE TARGET (§5 — Dynamic Priority Scoring)
-- ============================================================

local function ScoreTarget(candidateUnit, candidateGroup, playerUnit)
    local pos    = candidateUnit:getPoint()
    local vel    = candidateUnit:getVelocity()
    local range  = SovietGCI.Math.GetDistance(playerUnit:getPoint(), pos)
    local cfg    = SovietGCI.Config

    local targetType = ClassifyTarget(candidateUnit, candidateGroup)
    local baseScore  = cfg.TTIBaseScore[targetType] or cfg.TTIBaseScore.UNKNOWN

    -- Committed attacker bonus
    local unitName  = candidateUnit:getName()
    local committed = SovietGCI.CommittedAttackers[unitName]
    if committed and committed.isCommitted then
        baseScore = baseScore + 100
    end

    -- TTI scoring
    local posP    = playerUnit:getPoint()
    local velP    = playerUnit:getVelocity()
    local speedMs = SovietGCI.Math.GetSpeed(vel) / 3.6

    local tti_asset = math.huge
    if speedMs > 0 and #cfg.ProtectedAssets > 0 then
        local minDist = math.huge
        for _, asset in ipairs(cfg.ProtectedAssets) do
            local aPos = { x = asset.x, y = 0, z = asset.z }
            local d = SovietGCI.Math.GetDistance(pos, aPos)
            if d < minDist then minDist = d end
        end
        tti_asset = SovietGCI.Math.GetTTI(minDist, speedMs)
    end

    local closure    = SovietGCI.Math.GetClosureRate(pos, vel, posP, velP)
    local tti_pilot  = SovietGCI.Math.GetTTI(range, closure)
    local tti_fall   = (speedMs > 0) and ((range * 1000) / speedMs) or math.huge
    local tti_min    = math.min(tti_asset, tti_pilot, tti_fall)
    local tti_clamped= math.max(tti_min, 5)

    return baseScore / tti_clamped, targetType
end


-- ============================================================
--  FIND PRIORITY TARGET
-- ============================================================

function SovietGCI.FindPriorityTarget(playerUnit)
    local unitName_player = playerUnit:getName()
    local playerRecord    = SovietGCI.Players[unitName_player]

    if playerRecord and SovietGCI.CheckWinchester(playerRecord) then
        return nil, -999
    end

    local sensorController = GetSensorController(playerUnit)
    if not sensorController then return nil, 0 end

    local playerCoalition = playerUnit:getCoalition()
    local enemyCoalition
    if     playerCoalition == coalition.side.RED  then enemyCoalition = coalition.side.BLUE
    elseif playerCoalition == coalition.side.BLUE then enemyCoalition = coalition.side.RED
    else return nil, 0 end

    local posP         = playerUnit:getPoint()
    local currentFuelKg= SovietGCI.FuelConstants.MaxInternalFuelKg
    if playerRecord then currentFuelKg = playerRecord.currentFuelKg end

    local bestUnit  = nil
    local bestScore = -1

    local categories = { Group.Category.AIRPLANE, Group.Category.HELICOPTER }
    for _, category in ipairs(categories) do
        local groups = coalition.getGroups(enemyCoalition, category)
        for _, grp in ipairs(groups) do
            if grp and grp:isExist() then
                for _, unit in ipairs(grp:getUnits()) do
                    if unit and unit:isActive() then
                        local detected = sensorController:isTargetDetected(
                            unit,
                            Controller.Detection.RADAR,
                            Controller.Detection.DLINK
                        )
                        if detected then
                            local pos = unit:getPoint()
                            local vel = unit:getVelocity()
                            SovietGCI.UpdateCommittedAttacker(unit, posP)
                            SovietGCI.ClearGhostTrack(unit:getName())

                            local distToTargetKm = SovietGCI.Math.GetDistance(posP, pos)
                            local minAssetDistKm = math.huge
                            for _, asset in ipairs(SovietGCI.Config.ProtectedAssets) do
                                local aPos = { x = asset.x, y = 0, z = asset.z }
                                local d = SovietGCI.Math.GetDistance(pos, aPos)
                                if d < minAssetDistKm then minAssetDistKm = d end
                            end

                            -- Feasibility check only if assets are configured
                            local powerMode = "MIL"
                            if minAssetDistKm < math.huge then
                                local tSpeedKmh = SovietGCI.Math.GetSpeed(vel)
                                local cr = SovietGCI.Math.GetClosureRate(posP, playerUnit:getVelocity(), pos, vel)
                                powerMode = SovietGCI.Math.GetInterceptFeasibility(
                                    distToTargetKm, minAssetDistKm, tSpeedKmh, currentFuelKg, cr)
                            end

                            local score, _ = ScoreTarget(unit, grp, playerUnit)
                            if score > bestScore then
                                bestScore = score
                                bestUnit  = unit
                            elseif score == bestScore and bestUnit then
                                if distToTargetKm < SovietGCI.Math.GetDistance(posP, bestUnit:getPoint()) then
                                    bestUnit = unit
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Ghost track comparison
    if playerRecord
       and playerRecord.targetUnit
       and (playerRecord.phase == SovietGCI.States.AUTONOMOUS
            or playerRecord.phase == SovietGCI.States.CONTACT_LOST)
    then
        local ghostName  = playerRecord.targetUnit:getName()
        local ghostScore = SovietGCI.GetGhostTrackScore(ghostName)
        if ghostScore > 0 and bestScore <= ghostScore then
            return nil, 0
        end
    end

    if bestScore == -1 then return nil, 0 end

    -- Assign to player record
    if playerRecord and bestUnit then
        playerRecord.targetUnit     = bestUnit
        playerRecord.targetPriority = bestScore
        local bGrp = bestUnit:getGroup()
        playerRecord.targetType = ClassifyTarget(bestUnit, bGrp)

        local bPos    = bestUnit:getPoint()
        local bVel    = bestUnit:getVelocity()
        local bSpeed  = SovietGCI.Math.GetSpeed(bVel)
        local distToT = SovietGCI.Math.GetDistance(posP, bPos)
        local cr      = SovietGCI.Math.GetClosureRate(posP, playerUnit:getVelocity(), bPos, bVel)

        local nearestAssetDist = math.huge
        for _, asset in ipairs(SovietGCI.Config.ProtectedAssets) do
            local aPos = { x = asset.x, y = 0, z = asset.z }
            local d = SovietGCI.Math.GetDistance(bPos, aPos)
            if d < nearestAssetDist then nearestAssetDist = d end
        end

        if nearestAssetDist < math.huge then
            playerRecord.powerMode = SovietGCI.Math.GetInterceptFeasibility(
                distToT, nearestAssetDist, bSpeed, currentFuelKg, cr)
        else
            playerRecord.powerMode = "MIL"
        end

        -- Intercept altitude per target type (§3 doctrine)
        local tAlt = bPos.y
        if     playerRecord.targetType == SovietGCI.TargetTypes.HIGH_ALTITUDE_BOMBER then
            playerRecord.targetAlt = tAlt + 1500       -- above bomber for look-down
        elseif playerRecord.targetType == SovietGCI.TargetTypes.LOW_LEVEL_PENETRATOR then
            playerRecord.targetAlt = math.max(3000, math.min(5000, tAlt + 2000))
        elseif playerRecord.targetType == SovietGCI.TargetTypes.SUPERSONIC then
            playerRecord.targetAlt = tAlt + 500        -- match + slight energy advantage
        elseif playerRecord.targetType == SovietGCI.TargetTypes.FIGHTER then
            playerRecord.targetAlt = tAlt + 1500       -- energy advantage over fighter
        else
            playerRecord.targetAlt = math.max(5000, tAlt)
        end

        -- Reset intercept state for fresh assignment
        playerRecord.irstOrdered           = false
        playerRecord.emconState            = SovietGCI.EmconStates.EMCON_ON
        playerRecord.lastRangeBracket      = nil
        playerRecord.attackPassMinRange    = math.huge
        playerRecord.weaponFiredThisPass   = false
        playerRecord.lastKnownTargetScore  = bestScore
    end

    return bestUnit, bestScore
end


-- ============================================================
--  WEAPON EMPLOYMENT MODULE  [NEW]
--
--  Determines the correct weapon and transmit key for a given
--  intercept geometry. Implements Soviet doctrine:
--    • R-27R (SARH) BVR — head-on/quarter, radar required,
--      fire early even if suboptimal (Soviet doctrine).
--    • R-27T (IR) BVR  — any aspect once within range,
--      IRST passive track, fire-and-forget.
--    • R-73 / R-60 WVR — close combat, all-aspect.
--    • GSh-301 gun      — last resort, very close.
--
--  Returns: phraseKey (string key into Dictionary), or nil if
--           not currently in any weapon's envelope.
-- ============================================================

function SovietGCI.DetermineWeaponEmployment(player, pic)
    local cfg       = SovietGCI.Config
    local rangeKm   = pic.range
    local closing   = pic.closureRate > 0
    local aspect    = pic.aspectAngle   -- 0=head-on, 180=tail
    local now       = timer.getTime()

    -- Throttle: don't spam fire commands
    if now - player.lastWeaponFireTime < 15 then return nil end

    -- PRIORITY 1 — R-27R (SARH BVR)
    --   Head-on / quarter-aspect shot. Needs radar active.
    --   Frontal hemisphere (aspect < 80°): target nose is pointing at you,
    --   which means you have a strong radar return and the missile
    --   has high Pk. Soviet doctrine: fire at first opportunity BVR.
    if player.r27RMissiles > 0
       and player.emconState == SovietGCI.EmconStates.RADAR_FREE
       and rangeKm <= cfg.R27R_MaxFireRangeKm
       and rangeKm >= cfg.R27R_MinFireRangeKm
       and aspect  <= cfg.R27R_MaxAspectDeg   -- frontal to quarter
       and closing then
        return "FIRE_R27R"
    end

    -- PRIORITY 2 — R-27T (IR BVR)
    --   Passive IRST shot. Works best tail-on but effective at any aspect
    --   within its range. Does NOT need radar emission. Soviet doctrine
    --   preferred this in EMCON scenarios: let the R-27T do the work
    --   without breaking EMCON until R-27R is needed.
    if player.r27TMissiles > 0
       and (player.emconState == SovietGCI.EmconStates.IRST_ONLY
            or player.emconState == SovietGCI.EmconStates.RADAR_FREE)
       and rangeKm <= cfg.R27T_MaxFireRangeKm
       and rangeKm >= cfg.R27T_MinFireRangeKm
       and closing then
        -- Better Pk at tail aspect — preferred but not required
        if aspect >= 100 then
            return "FIRE_R27T_TAIL"   -- optimal tail shot
        else
            return "FIRE_R27T_ANY"    -- acceptable any-aspect
        end
    end

    -- PRIORITY 3 — R-27R at wider aspect (if still have it and within range)
    --   If we didn't fire BVR and now we're within range but aspect is wider,
    --   still authorize — Soviet doctrine does not abort a valid shot.
    if player.r27RMissiles > 0
       and player.emconState == SovietGCI.EmconStates.RADAR_FREE
       and rangeKm <= cfg.R27R_MaxFireRangeKm
       and rangeKm >= cfg.R27R_MinFireRangeKm
       and closing then
        return "FIRE_R27R_WIDE"    -- wider aspect, still valid
    end

    -- PRIORITY 4 — R-73 / R-60 (WVR)
    --   Visual range. All-aspect. High maneuverability.
    if player.shortRangeMissiles > 0
       and rangeKm <= cfg.ShortRange_MaxKm then
        return "FIRE_SHORT"
    end

    -- PRIORITY 5 — Gun
    if player.gunAmmoPercent > 0.05
       and rangeKm <= cfg.GunRange_MaxKm then
        return "FIRE_GUN"
    end

    return nil  -- not in any weapon's envelope
end


-- ============================================================
--  NEW CONTACT MID-INTERCEPT CHECK  [NEW]  — Section 6 of design doc
--
--  Called each scheduler tick.  Compares the current assigned
--  target's score against the best live contact visible now.
--  Aborts current intercept if a significantly higher-priority
--  threat appears, or unconditionally if a low-level penetrator
--  is detected heading toward an asset.
-- ============================================================

function SovietGCI.CheckForHigherPriorityTarget(unitName)
    local player = SovietGCI.Players[unitName]
    if not player then return end
    if not player.targetUnit then return end
    -- Only evaluate mid-intercept phases
    if player.phase == SovietGCI.States.IDLE
       or player.phase == SovietGCI.States.RTB
       or player.phase == SovietGCI.States.AUTONOMOUS
       or player.phase == SovietGCI.States.ATTACK   -- don't abort when already shooting
    then return end

    local unit = Unit.getByName(unitName)
    if not unit or not unit:isExist() then return end

    -- Scan for all visible contacts and find best score + any low-level override
    local sensorController = GetSensorController(unit)
    if not sensorController then return end

    local playerCoalition = unit:getCoalition()
    local enemyCoalition  = (playerCoalition == coalition.side.RED)
                            and coalition.side.BLUE or coalition.side.RED

    local bestScore       = 0
    local bestUnit        = nil
    local lowLevelOverride= false
    local posP            = unit:getPoint()

    local categories = { Group.Category.AIRPLANE, Group.Category.HELICOPTER }
    for _, cat in ipairs(categories) do
        local groups = coalition.getGroups(enemyCoalition, cat)
        for _, grp in ipairs(groups) do
            if grp and grp:isExist() then
                for _, tunit in ipairs(grp:getUnits()) do
                    if tunit and tunit:isActive() then
                        -- Skip the currently assigned target (we already know its score)
                        if tunit:getName() ~= player.targetUnit:getName() then
                            local detected = sensorController:isTargetDetected(
                                tunit,
                                Controller.Detection.RADAR,
                                Controller.Detection.DLINK)
                            if detected then
                                local tPos = tunit:getPoint()
                                local tVel = tunit:getVelocity()
                                local score, tType = ScoreTarget(tunit, grp, unit)

                                -- Absolute override: low-level penetrator heading toward asset
                                if tType == SovietGCI.TargetTypes.LOW_LEVEL_PENETRATOR
                                   and IsHeadingTowardAsset(tPos, tVel)
                                   and (player.phase == SovietGCI.States.VECTOR
                                        or player.phase == SovietGCI.States.CLIMB
                                        or player.phase == SovietGCI.States.SCRAMBLE)
                                then
                                    lowLevelOverride = true
                                    bestUnit  = tunit
                                    bestScore = score
                                end

                                if score > bestScore and not lowLevelOverride then
                                    bestScore = score
                                    bestUnit  = tunit
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- No better contact found
    if not bestUnit then return end

    local currentScore = player.lastKnownTargetScore or player.targetPriority
    local cfg          = SovietGCI.Config

    if lowLevelOverride then
        -- Unconditional reassignment — low-level threat to asset
        local newBearing = math.floor(SovietGCI.Math.GetBearing(posP, bestUnit:getPoint()))
        local newRange   = math.floor(SovietGCI.Math.GetDistance(posP, bestUnit:getPoint()))
        SovietGCI.Transmit(unitName, "NEW_CONTACT_LOW_LEVEL",
            { bearing = newBearing, range = newRange }, true)
        SovietGCI.FindPriorityTarget(unit)  -- re-assigns to new target
        player.phase = SovietGCI.States.VECTOR
        return
    end

    if bestScore > currentScore + cfg.ReassignScoreMargin then
        -- Higher priority contact: abort and reassign
        local newBearing = math.floor(SovietGCI.Math.GetBearing(posP, bestUnit:getPoint()))
        local newRange   = math.floor(SovietGCI.Math.GetDistance(posP, bestUnit:getPoint()))
        SovietGCI.Transmit(unitName, "NEW_CONTACT_ABORT",
            { bearing = newBearing, range = newRange }, true)
        SovietGCI.FindPriorityTarget(unit)
        player.phase = SovietGCI.States.VECTOR
    else
        -- New contact noted but continue current intercept
        local newBearing = math.floor(SovietGCI.Math.GetBearing(posP, bestUnit:getPoint()))
        local newRange   = math.floor(SovietGCI.Math.GetDistance(posP, bestUnit:getPoint()))
        SovietGCI.Transmit(unitName, "NEW_CONTACT_INFO",
            { bearing = newBearing, range = newRange }, false)
    end
end


-- ============================================================
--  TRANSMISSION MODULE
-- ============================================================

SovietGCI.Dictionary = {
    EN = {
        -- RTB / Fuel
        RTB_BINGO          = "{callsign}, bingo fuel. Return to base immediately. Heading {heading}.",
        RTB_WINCHESTER     = "{callsign}, winchester. No ordnance. Return to base.",
        FUEL_WARNING_30    = "{callsign}, fuel state thirty percent. Limited time on station.",
        FUEL_CRITICAL_20   = "{callsign}, fuel critical. Abort intercept. Return to base.",
        FUEL_EMERGENCY_15  = "{callsign}, emergency fuel state. Immediate RTB.",

        -- Scramble
        SCRAMBLE_MIL       = "{callsign}, scramble. Military power. Heading {heading}. Climb to {altitude} metres.",
        SCRAMBLE_AB        = "{callsign}, scramble. Afterburner. Heading {heading}. Climb to {altitude} metres.",

        -- Climb
        CLIMB_REPORT       = "{callsign}, target bearing {bearing}, range {distance} km. Continue climb to {altitude} metres.",

        -- Vector (range brackets included here)
        VECTOR_TO_TARGET   = "{callsign}, heading {heading}. Target {distance} km.",
        VECTOR_CORRECT     = "{callsign}, adjust heading {heading}.",
        ALTITUDE_CLIMB     = "{callsign}, climb to {altitude} metres. Target is {delta} metres above you.",
        ALTITUDE_DESCEND   = "{callsign}, descend to {altitude} metres. Target is {delta} metres below you.",
        RANGE_50           = "{callsign}, target bearing {bearing}, fifty kilometres. Maintain heading.",
        RANGE_25           = "{callsign}, target bearing {bearing}, twenty-five kilometres. Stand by to go active.",
        RANGE_15           = "{callsign}, target bearing {bearing}, fifteen kilometres.",
        RANGE_10           = "{callsign}, target bearing {bearing}, ten kilometres. Commit.",
        RANGE_5            = "{callsign}, target five kilometres. Visual acquisition. Weapons free.",

        -- EMCON / IRST / Radar
        IRST_ON            = "{callsign}, switch IRST on. Passive track. Keep radar off. Target bearing {bearing}, {distance} km.",
        EMCON_CLEAR_R27R   = "{callsign}, radar free. R-27R shot available. Maintain lock after firing.",
        EMCON_CLEAR_R27T   = "{callsign}, R-27T shot available. Keep radar off. IRST lock is sufficient. Fire when ready.",
        EMCON_CLEAR_GEN    = "{callsign}, radar free. Target bearing {bearing}.",

        -- Final
        FINAL_ENTRY        = "{callsign}, commit. Target {distance} kilometres. Prepare to engage.",

        -- Attack / Weapon Employment
        FIRE_R27R          = "{callsign}, fox one. R-27R authorized. Head-on geometry. Fire now. Maintain radar lock.",
        FIRE_R27R_WIDE     = "{callsign}, fox one. R-27R authorized. Aspect is wide but take the shot.",
        FIRE_R27T_TAIL     = "{callsign}, fox one. R-27T authorized. Tail aspect confirmed. Fire and forget.",
        FIRE_R27T_ANY      = "{callsign}, fox one. R-27T authorized. Fire. IRST guided.",
        FIRE_SHORT         = "{callsign}, fox two. Short-range missile authorized. Visual range. Fire!",
        FIRE_GUN           = "{callsign}, guns. Authorized. Engage.",
        ATTACK_COMMIT      = "{callsign}, contact. Attack authorized. Choose your weapon.",
        NOT_IN_ENVELOPE    = "{callsign}, not in envelope. Close the range. Target {distance} km.",

        -- Post-attack
        TARGET_DESTROYED   = "{callsign}, splash. Target destroyed. Well done. Return to base.",
        REATTACK           = "{callsign}, target still active. Turn {heading}. Re-attack.",
        REATTACK_RTB       = "{callsign}, target still active but fuel is critical. Return to base.",

        -- Autonomous / Contact lost
        CONTACT_LOST       = "{callsign}, contact lost. Last known bearing {bearing}. Search.",
        AUTONOMOUS         = "{callsign}, GCI picture lost. Work independently. Good hunting.",
        CONTACT_REGAINED   = "{callsign}, contact regained. Target bearing {bearing}, {distance} km. Heading {heading}.",

        -- New contact mid-intercept
        NEW_CONTACT_ABORT    = "{callsign}, abort! Higher priority contact. New bearing {bearing}, {range} km. Switching.",
        NEW_CONTACT_LOW_LEVEL= "{callsign}, priority override! Low-level threat. Break off. New bearing {bearing}, {range} km.",
        NEW_CONTACT_INFO     = "{callsign}, new contact bearing {bearing}, {range} km. Continue current task.",

        -- Defense
        DEFENSE_FLEE       = "{callsign}, break! Hostile threat. Turn {heading} for SAM cover. Run!",
        DEFENSE_FIGHT      = "{callsign}, no escape. Turn hot. Defend yourself. Weapons free.",
        DEFENSE_FLEE_NOSAM = "{callsign}, break! Turn {heading}. Increase speed. No SAM cover. Evade.",
        THREAT_CLEARED     = "{callsign}, threat cleared. Resume intercept. Heading {heading}.",
        THREAT_TURNING_HOT = "{callsign}, warning! Bandit turning hot on you. Bearing {bearing}, {range} km.",

        -- Merge / Autonomous
        MERGE_AUTONOMOUS   = "{callsign}, merge. GCI out. Work independently.",

        -- Status / Menu
        STATUS_REPLY       = "{callsign}, target bearing {bearing}, {distance} km, altitude {altitude} metres.",
        INTERCEPT_ASSIGNED = "{callsign}, target assigned. Bearing {bearing}, altitude {altitude} metres, {distance} km.",
        NO_TARGET          = "{callsign}, no contacts on scope. Stand by.",
        ABORT_CONFIRMED    = "{callsign}, abort confirmed. Return to base. Heading {heading}.",

        -- Say Again
        SAY_AGAIN_NONE     = "{callsign}, no previous transmission.",
    },

    RU = {
        -- RTB / Fuel
        RTB_BINGO          = "{callsign}, топливо на минимуме. Немедленный возврат. Курс {heading}.",
        RTB_WINCHESTER     = "{callsign}, боеприпасы исчерпаны. Возврат на базу.",
        FUEL_WARNING_30    = "{callsign}, остаток топлива тридцать процентов. Ограниченное время в зоне.",
        FUEL_CRITICAL_20   = "{callsign}, топливо критическое. Отбой. Возврат на базу.",
        FUEL_EMERGENCY_15  = "{callsign}, аварийный остаток топлива. Немедленный возврат!",

        -- Scramble
        SCRAMBLE_MIL       = "{callsign}, взлёт по тревоге. Без форсажа. Курс {heading}. Набор {altitude} метров.",
        SCRAMBLE_AB        = "{callsign}, взлёт по тревоге. Форсаж. Курс {heading}. Набор {altitude} метров.",

        -- Climb
        CLIMB_REPORT       = "{callsign}, цель курс {bearing}, удаление {distance} км. Продолжайте набор до {altitude} метров.",

        -- Vector
        VECTOR_TO_TARGET   = "{callsign}, курс {heading}. Цель {distance} км.",
        VECTOR_CORRECT     = "{callsign}, поправьте курс {heading}.",
        ALTITUDE_CLIMB     = "{callsign}, набор до {altitude} метров. Цель выше на {delta} метров.",
        ALTITUDE_DESCEND   = "{callsign}, снижение до {altitude} метров. Цель ниже на {delta} метров.",
        RANGE_50           = "{callsign}, цель курс {bearing}, пятьдесят километров. Держите курс.",
        RANGE_25           = "{callsign}, цель курс {bearing}, двадцать пять километров. Приготовьтесь.",
        RANGE_15           = "{callsign}, цель курс {bearing}, пятнадцать километров.",
        RANGE_10           = "{callsign}, цель курс {bearing}, десять километров. Перехват.",
        RANGE_5            = "{callsign}, цель пять километров. Визуальный контакт. Огонь разрешён.",

        -- EMCON / IRST / Radar
        IRST_ON            = "{callsign}, включи теплопеленгатор. Пассивный захват. Локатор держи выключенным. Цель курс {bearing}, {distance} км.",
        EMCON_CLEAR_R27R   = "{callsign}, локатор включить. Р-27Р готов. Удерживай подсветку после пуска.",
        EMCON_CLEAR_R27T   = "{callsign}, Р-27Т готов. Локатор не нужен. Теплопеленгатор захватил. Пуск по готовности.",
        EMCON_CLEAR_GEN    = "{callsign}, локатор включить. Цель курс {bearing}.",

        -- Final
        FINAL_ENTRY        = "{callsign}, перехват. Цель {distance} километров. Приготовиться к атаке.",

        -- Attack / Weapon Employment
        FIRE_R27R          = "{callsign}, пуск разрешён. Р-27Р. Фронтальная геометрия. Пуск! Удерживай подсветку.",
        FIRE_R27R_WIDE     = "{callsign}, пуск разрешён. Р-27Р. Ракурс широкий, но пуск производить.",
        FIRE_R27T_TAIL     = "{callsign}, пуск разрешён. Р-27Т. Хвостовой ракурс. Пуск! Самонаведение.",
        FIRE_R27T_ANY      = "{callsign}, пуск разрешён. Р-27Т. Пуск. Теплопеленгаторное наведение.",
        FIRE_SHORT         = "{callsign}, пуск разрешён. Р-73. Ближний бой. Пуск!",
        FIRE_GUN           = "{callsign}, пушка. Разрешаю. Атакуй.",
        ATTACK_COMMIT      = "{callsign}, контакт. Атака разрешена. Выбор оружия.",
        NOT_IN_ENVELOPE    = "{callsign}, вне зоны поражения. Сближайся. Цель {distance} км.",

        -- Post-attack
        TARGET_DESTROYED   = "{callsign}, цель поражена. Отлично. Возврат на базу.",
        REATTACK           = "{callsign}, цель активна. Курс {heading}. Повторная атака.",
        REATTACK_RTB       = "{callsign}, цель активна, но топливо критическое. Возврат на базу.",

        -- Autonomous / Contact lost
        CONTACT_LOST       = "{callsign}, контакт потерян. Последнее направление {bearing}. Поиск.",
        AUTONOMOUS         = "{callsign}, КП потерял обстановку. Работайте самостоятельно. Удачи.",
        CONTACT_REGAINED   = "{callsign}, контакт восстановлен. Цель курс {bearing}, {distance} км. Курс {heading}.",

        -- New contact mid-intercept
        NEW_CONTACT_ABORT    = "{callsign}, отбой! Более приоритетная цель. Новый курс {bearing}, {range} км. Переключаюсь.",
        NEW_CONTACT_LOW_LEVEL= "{callsign}, приоритет! Прорыв на малой высоте. Отбой. Новый курс {bearing}, {range} км.",
        NEW_CONTACT_INFO     = "{callsign}, новый контакт курс {bearing}, {range} км. Продолжайте текущую задачу.",

        -- Defense
        DEFENSE_FLEE       = "{callsign}, уход! Угроза. Курс {heading} к ПВО. Уходи!",
        DEFENSE_FIGHT      = "{callsign}, уйти невозможно. Атакуй. Оружие свободно.",
        DEFENSE_FLEE_NOSAM = "{callsign}, уход! Курс {heading}. Увеличь скорость. Укрытия нет. Уклоняйся.",
        THREAT_CLEARED     = "{callsign}, угроза устранена. Возобновить перехват. Курс {heading}.",
        THREAT_TURNING_HOT = "{callsign}, внимание! Истребитель противника разворачивается на тебя. Курс {bearing}, {range} км.",

        -- Merge / Autonomous
        MERGE_AUTONOMOUS   = "{callsign}, ближний бой. КП молчит. Работайте самостоятельно.",

        -- Status / Menu
        STATUS_REPLY       = "{callsign}, цель курс {bearing}, удаление {distance} км, высота {altitude} метров.",
        INTERCEPT_ASSIGNED = "{callsign}, цель назначена. Курс {bearing}, высота {altitude} метров, удаление {distance} км.",
        NO_TARGET          = "{callsign}, контактов нет. Ожидание.",
        ABORT_CONFIRMED    = "{callsign}, отбой принят. Возврат на базу. Курс {heading}.",
        SAY_AGAIN_NONE     = "{callsign}, предыдущих передач нет.",
    }
}


-- Transmit a dictionary message to the player.
-- unitName   — DCS unit name string
-- messageKey — key into Dictionary
-- vars       — optional {key=value} substitutions
-- isPriority — bypasses 30-second throttle
function SovietGCI.Transmit(unitName, messageKey, vars, isPriority)
    isPriority = isPriority or false
    local player = SovietGCI.Players[unitName]
    if not player then return end

    -- Build substitution table, always include callsign
    local subs = vars or {}
    subs.callsign = player.callsign or unitName

    -- Throttle
    local lastTime = (SovietGCI.TransmissionHistory[unitName] or {})[messageKey] or 0
    local elapsed  = timer.getTime() - lastTime
    local phaseChanged = (player.lastTransmitPhase ~= player.phase)

    if not isPriority and not phaseChanged and elapsed < 30 then return end

    local lang  = player.language or "EN"
    local dict  = SovietGCI.Dictionary[lang] or SovietGCI.Dictionary.EN
    local msg   = dict[messageKey]
    if not msg then
        env.error("SovietGCI: Missing dictionary key: " .. tostring(messageKey))
        return
    end

    for k, v in pairs(subs) do
        msg = string.gsub(msg, "{" .. k .. "}", tostring(v))
    end

    -- Hardcoded to RED coalition — change if supporting BLUE
    trigger.action.outTextForCoalition(coalition.side.RED, "[GCI] " .. msg, 12, isPriority)

    if not SovietGCI.TransmissionHistory[unitName] then
        SovietGCI.TransmissionHistory[unitName] = {}
    end
    SovietGCI.TransmissionHistory[unitName][messageKey] = timer.getTime()
    player.lastTransmitPhase = player.phase
    player.lastTransmitMsg   = msg
end


-- ============================================================
--  DCS API DATA UPDATER
-- ============================================================

function SovietGCI.UpdatePlayerData(playerRecord, playerUnit)
    if not playerUnit or not playerUnit:isExist() then
        playerRecord.isActive = false
        return
    end

    -- Fuel
    local fuelFraction = playerUnit:getFuel()
    playerRecord.currentFuelKg = fuelFraction * SovietGCI.FuelConstants.MaxInternalFuelKg

    -- Ammo
    local shortCount  = 0
    local r27RCount   = 0
    local r27TCount   = 0
    local gunAmmo     = 0
    local gunCapacity = 0

    local ammoTable = playerUnit:getAmmo()
    if ammoTable then
        for _, item in ipairs(ammoTable) do
            local desc = item.desc
            if desc then
                if desc.category == Weapon.Category.MISSILE
                   and desc.missileCategory == Weapon.MissileCategory.AAM then

                    -- Attempt to distinguish R-27R (semi-active radar) from R-27T (IR)
                    -- via guidance type. Falls back to range-based heuristic if unavailable.
                    local isIR = false
                    if desc.guidance ~= nil then
                        isIR = (desc.guidance == Weapon.GuidanceType.IR
                             or desc.guidance == Weapon.GuidanceType.HEAT)
                    end

                    local isLongRange = desc.rangeMaxAlt and desc.rangeMaxAlt >= 15000

                    if isLongRange then
                        if isIR then
                            r27TCount = r27TCount + item.count
                        else
                            r27RCount = r27RCount + item.count
                        end
                    else
                        -- Short-range: R-60, R-73
                        shortCount = shortCount + item.count
                    end

                elseif desc.category == Weapon.Category.SHELL then
                    gunAmmo    = gunAmmo    + item.count
                    if desc.capacity and desc.capacity > 0 then
                        gunCapacity = gunCapacity + desc.capacity
                    end
                end
            end
        end
    end

    -- If we could not distinguish R-27 variants (guidance field absent),
    -- treat the combined total as R-27R (more conservative — needs radar)
    -- and leave r27T at 0. This ensures we don't silently authorize
    -- a passive shot when the missile type is unknown.
    playerRecord.shortRangeMissiles = shortCount
    playerRecord.r27RMissiles       = r27RCount
    playerRecord.r27TMissiles       = r27TCount
    playerRecord.r27Missiles        = r27RCount + r27TCount   -- for Winchester check
    playerRecord.gunAmmoPercent     = (gunCapacity > 0) and (gunAmmo / gunCapacity) or 0
end


-- ============================================================
--  CONTACT LOST CHECK  — §10 + ghost track integration
-- ============================================================

function SovietGCI.CheckContactStatus(unitName)
    local player = SovietGCI.Players[unitName]
    if not player or not player.targetUnit then return end
    if player.phase == SovietGCI.States.IDLE
       or player.phase == SovietGCI.States.RTB
       or player.phase == SovietGCI.States.AUTONOMOUS then return end

    -- [FIX-9] Guard: target unit may have been destroyed
    if not player.targetUnit:isExist() then
        -- Unit destroyed, not just lost — treat as kill for scoring
        -- (S_EVENT_DEAD handles the proper kill confirmation;
        --  this is a safety fallback)
        player.targetUnit = nil
        player.phase      = SovietGCI.States.RTB
        return
    end

    local unit = Unit.getByName(unitName)
    local sensorController = GetSensorController(unit)
    if not sensorController then return end

    local detected = sensorController:isTargetDetected(
        player.targetUnit,
        Controller.Detection.RADAR,
        Controller.Detection.DLINK)

    if detected then
        player.contactLostTime = nil
        player.lastContactTime = timer.getTime()
        if player.phase == SovietGCI.States.CONTACT_LOST then
            SovietGCI.ClearGhostTrack(player.targetUnit:getName())
            local unit2   = Unit.getByName(unitName)
            local pic     = SovietGCI.Math.GetFullPicture(unit2, player.targetUnit)
            local iHead, _= SovietGCI.Math.GetInterceptCourse(
                unit2:getPoint(), player.targetUnit:getPoint(),
                player.targetUnit:getVelocity(), pic.interceptorSpeed)
            player.phase  = SovietGCI.States.VECTOR
            SovietGCI.Transmit(unitName, "CONTACT_REGAINED", {
                bearing  = math.floor(pic.bearing),
                distance = math.floor(pic.range),
                heading  = math.floor(iHead),
            }, true)
        end
    else
        if not player.contactLostTime then
            player.contactLostTime = timer.getTime()
        end
        local lostDuration = timer.getTime() - player.contactLostTime

        if lostDuration > 45 then
            -- [FIX-9] Guard before getPoint on potentially dead unit
            local lastPos = (player.targetUnit:isExist())
                            and player.targetUnit:getPoint()
                            or  { x = 0, y = 0, z = 0 }
            SovietGCI.RegisterGhostTrack(player.targetUnit:getName(),
                player.targetPriority, lastPos)
            player.phase = SovietGCI.States.AUTONOMOUS
            SovietGCI.Transmit(unitName, "AUTONOMOUS", nil, true)
        elseif lostDuration > 15 then
            if player.phase ~= SovietGCI.States.CONTACT_LOST then
                local lastPos = (player.targetUnit:isExist())
                                and player.targetUnit:getPoint()
                                or  { x = 0, y = 0, z = 0 }
                SovietGCI.RegisterGhostTrack(player.targetUnit:getName(),
                    player.targetPriority, lastPos)
                player.phase = SovietGCI.States.CONTACT_LOST
                SovietGCI.Transmit(unitName, "CONTACT_LOST",
                    { bearing = math.floor(player.lastKnownBearing or 0) }, true)
            end
        end
    end
end


-- ============================================================
--  FUEL WARNING EVALUATION  [NEW — was never called before]
-- ============================================================

local function EvaluateFuelWarnings(unitName)
    local player = SovietGCI.Players[unitName]
    if not player then return end
    local fc  = SovietGCI.FuelConstants
    local ft  = SovietGCI.FuelThresholds
    local fkg = player.currentFuelKg

    -- Emergency 15% — force RTB regardless of phase
    if fkg <= (fc.MaxInternalFuelKg * ft.EMERGENCY) and not player.fuelEmergencyIssued then
        player.fuelEmergencyIssued = true
        player.phase = SovietGCI.States.RTB
        SovietGCI.Transmit(unitName, "FUEL_EMERGENCY_15", nil, true)
        return true
    end

    -- Critical 20% — abort intercept, RTB
    if fkg <= (fc.MaxInternalFuelKg * ft.CRITICAL) and not player.fuelCriticalIssued then
        player.fuelCriticalIssued = true
        if player.phase ~= SovietGCI.States.RTB then
            player.phase = SovietGCI.States.RTB
            SovietGCI.Transmit(unitName, "FUEL_CRITICAL_20", nil, true)
        end
        return true
    end

    -- Warning 30% — advisory only, do not abort
    if fkg <= (fc.MaxInternalFuelKg * ft.WARNING) and not player.fuelWarningIssued then
        player.fuelWarningIssued = true
        SovietGCI.Transmit(unitName, "FUEL_WARNING_30", nil, false)
    end

    return false  -- not a RTB-forcing condition
end


-- ============================================================
--  RANGE BRACKET CHECK  [NEW — transmits at crossing only]
-- ============================================================

local function CheckRangeBrackets(unitName, rangeKm, bearing)
    local player = SovietGCI.Players[unitName]
    if not player then return end

    local brackets = { 50, 25, 15, 10, 5 }
    local keys     = {
        [50] = "RANGE_50",
        [25] = "RANGE_25",
        [15] = "RANGE_15",
        [10] = "RANGE_10",
        [5]  = "RANGE_5",
    }

    for _, bracket in ipairs(brackets) do
        if rangeKm <= bracket then
            -- Fire if we haven't announced this bracket yet
            if (player.lastRangeBracket or 999) > bracket then
                player.lastRangeBracket = bracket
                SovietGCI.Transmit(unitName, keys[bracket],
                    { bearing = math.floor(bearing), distance = math.floor(rangeKm) }, true)
            end
            return  -- only fire the innermost crossed bracket this tick
        end
    end
end


-- ============================================================
--  EMCON / IRST PROGRESSION  [NEW — systematic clearance]
-- ============================================================

local function UpdateEmconProgression(unitName, rangeKm, bearing)
    local player = SovietGCI.Players[unitName]
    if not player then return end
    if player.emconState == SovietGCI.EmconStates.RADAR_FREE then return end

    local clearRange = SovietGCI.EmconClearanceRanges[player.targetType]
                    or SovietGCI.EmconClearanceRanges.UNKNOWN

    -- Step 1: IRST order — issued leadDist km before radar clearance
    local irstRange = clearRange + SovietGCI.IrstLeadDistanceKm
    if not player.irstOrdered and rangeKm <= irstRange then
        player.irstOrdered = true
        player.emconState  = SovietGCI.EmconStates.IRST_ONLY
        SovietGCI.Transmit(unitName, "IRST_ON",
            { bearing = math.floor(bearing), distance = math.floor(rangeKm) }, true)
    end

    -- Step 2: Radar clearance
    if player.emconState == SovietGCI.EmconStates.IRST_ONLY
       and rangeKm <= clearRange then
        player.emconState = SovietGCI.EmconStates.RADAR_FREE
        -- Choose clearance message based on available weapons
        if player.r27RMissiles > 0 then
            SovietGCI.Transmit(unitName, "EMCON_CLEAR_R27R", nil, true)
        elseif player.r27TMissiles > 0 then
            SovietGCI.Transmit(unitName, "EMCON_CLEAR_R27T", nil, true)
        else
            SovietGCI.Transmit(unitName, "EMCON_CLEAR_GEN",
                { bearing = math.floor(bearing) }, true)
        end
    end
end


-- ============================================================
--  MAIN PHASE STATE MACHINE  — major rewrite
-- ============================================================

local function GetUnitHeading(unit)
    local vel    = unit:getVelocity()
    local speed2D= math.sqrt(vel.x*vel.x + vel.z*vel.z)
    if speed2D < 1 then return 0 end
    return NormaliseAngle(ToDeg(math.atan2(vel.z, vel.x)))
end

local function AngleDelta(a, b)
    local diff = math.abs(a - b)
    return diff > 180 and (360 - diff) or diff
end

local function IsAtCombatAltitude(unit, targetAlt)
    return unit:getPoint().y >= (targetAlt or 5000) * 0.9
end

-- Find the closest hostile that is actively closing on the interceptor.
-- [FIX-7] Now requires positive closure to trigger defensive mode.
local function FindClosingThreat(unit)
    local posI        = unit:getPoint()
    local velI        = unit:getVelocity()
    local coalitionI  = unit:getCoalition()
    local enemySide   = (coalitionI == coalition.side.RED)
                        and coalition.side.BLUE or coalition.side.RED

    local minDist     = SovietGCI.Config.DefenseThreatCheckKm
    local bestUnit    = nil
    local categories  = { Group.Category.AIRPLANE, Group.Category.HELICOPTER }

    for _, cat in ipairs(categories) do
        local groups = coalition.getGroups(enemySide, cat)
        for _, grp in ipairs(groups) do
            if grp:isExist() then
                for _, enemy in ipairs(grp:getUnits()) do
                    if enemy:isActive() then
                        local posE = enemy:getPoint()
                        local velE = enemy:getVelocity()
                        local dist = SovietGCI.Math.GetDistance(posI, posE)
                        if dist < minDist then
                            -- [FIX-7] Only trigger if the threat is actively closing
                            local closure = SovietGCI.Math.GetClosureRate(posE, velE, posI, velI)
                            if closure > 50 then  -- > 50 m/s closing rate (~180 km/h) — intentional
                                minDist  = dist
                                bestUnit = enemy
                            end
                        end
                    end
                end
            end
        end
    end
    return bestUnit, minDist
end


function SovietGCI.UpdatePlayerPhase(unitName)
    local player = SovietGCI.Players[unitName]
    local unit   = Unit.getByName(unitName)
    if not player or not unit or not unit:isExist() then return end

    -- --------------------------------------------------------
    -- PRIORITY 0: Bingo fuel check (hard deck)
    -- --------------------------------------------------------
    if player.currentFuelKg <= SovietGCI.FuelConstants.BingoFuelKg then
        if player.phase ~= SovietGCI.States.RTB then
            player.phase = SovietGCI.States.RTB
            local baseHdg = 270  -- fallback; ideally compute heading to home base
            SovietGCI.Transmit(unitName, "RTB_BINGO",
                { heading = baseHdg }, true)
        end
        return
    end

    -- --------------------------------------------------------
    -- PRIORITY 1: Graduated fuel warnings
    -- --------------------------------------------------------
    if EvaluateFuelWarnings(unitName) then return end

    -- --------------------------------------------------------
    -- PRIORITY 2: Winchester
    -- --------------------------------------------------------
    if SovietGCI.CheckWinchester(player) then
        if player.phase ~= SovietGCI.States.RTB then
            player.phase = SovietGCI.States.RTB
            SovietGCI.Transmit(unitName, "RTB_WINCHESTER", nil, true)
        end
        return
    end

     -- --------------------------------------------------------
    -- PRIORITY 3: Defensive threat detection
    -- Only active once we are actually committed to an intercept
    -- (prevents random "merge / fight alone" messages on the ground or in IDLE)
    -- --------------------------------------------------------
    if player.phase ~= SovietGCI.States.IDLE
       and player.phase ~= SovietGCI.States.RTB
       and player.phase ~= SovietGCI.States.SCRAMBLE then   -- <--- new guard

        local posI = unit:getPoint()
        local threatUnit, threatDist = FindClosingThreat(unit)

        if threatUnit and player.phase ~= SovietGCI.States.POTENTIAL_DEFENSE then
            player.prevPhaseBeforeDef = player.phase
            player.phase     = SovietGCI.States.POTENTIAL_DEFENSE
            player.threatUnit= threatUnit

            local threatPos = threatUnit:getPoint()
            local threatVel = threatUnit:getVelocity()
            local iSpeed    = SovietGCI.Math.GetSpeed(unit:getVelocity())
            local iCoal     = unit:getCoalition()
            local samPos    = SovietGCI.GetNearestFriendlySAM(posI, iCoal)

            local tBearing = math.floor(SovietGCI.Math.GetBearing(posI, threatPos))
            local tRange   = math.floor(threatDist)
            SovietGCI.Transmit(unitName, "THREAT_TURNING_HOT",
                { bearing = tBearing, range = tRange }, true)

            local decision, _, _ = SovietGCI.Math.GetDefensiveSurvivalResult(
                posI, iSpeed, threatPos, threatVel, samPos)

            if decision == "FLEE" and samPos then
                local fleeHdg = math.floor(SovietGCI.Math.GetBearing(posI, samPos))
                SovietGCI.Transmit(unitName, "DEFENSE_FLEE", { heading = fleeHdg }, true)
            elseif decision == "FLEE" and not samPos then
                local awayHdg = math.floor(SovietGCI.Math.GetBearing(threatPos, posI))
                SovietGCI.Transmit(unitName, "DEFENSE_FLEE_NOSAM", { heading = awayHdg }, true)
            else
                SovietGCI.Transmit(unitName, "DEFENSE_FIGHT", nil, true)
            end
            return
        end
    end

    -- --------------------------------------------------------
    -- IDLE — waiting for assignment
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.IDLE then return end

    -- --------------------------------------------------------
    -- Require valid target for all active phases
    -- --------------------------------------------------------
    if not player.targetUnit or not player.targetUnit:isExist() then
        if player.phase ~= SovietGCI.States.RTB then
            player.phase = SovietGCI.States.RTB
        end
        return
    end

    -- Get full picture
    local pic = SovietGCI.Math.GetFullPicture(unit, player.targetUnit)
    local interceptHeading, canIntercept = SovietGCI.Math.GetInterceptCourse(
        posI, player.targetUnit:getPoint(),
        player.targetUnit:getVelocity(), pic.interceptorSpeed)

    local targetBearing  = pic.bearing
    local targetDistance = pic.range
    local altDelta       = pic.altDelta

    -- Cache last known contact data
    player.lastKnownBearing = targetBearing
    player.lastKnownRange   = targetDistance
    player.lastKnownAlt     = player.targetUnit:getPoint().y

    -- --------------------------------------------------------
    -- SCRAMBLE — one-time launch order
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.SCRAMBLE then
        local altM  = math.floor(player.targetAlt or 5000)
        local hdg   = math.floor(interceptHeading or targetBearing)
        if player.powerMode == "AB" then
            SovietGCI.Transmit(unitName, "SCRAMBLE_AB",
                { heading = hdg, altitude = altM }, true)
        else
            SovietGCI.Transmit(unitName, "SCRAMBLE_MIL",
                { heading = hdg, altitude = altM }, true)
        end
        player.phase = SovietGCI.States.CLIMB
        return
    end

    -- --------------------------------------------------------
    -- CLIMB — monitor altitude, give bearing/range progress
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.CLIMB then
        if IsAtCombatAltitude(unit, player.targetAlt) then
            player.phase = SovietGCI.States.VECTOR
            -- First vector call on reaching altitude
            SovietGCI.Transmit(unitName, "VECTOR_TO_TARGET", {
                heading  = math.floor(interceptHeading or targetBearing),
                distance = math.floor(targetDistance),
            }, true)
        else
            SovietGCI.Transmit(unitName, "CLIMB_REPORT", {
                bearing  = math.floor(targetBearing),
                distance = math.floor(targetDistance),
                altitude = math.floor(player.targetAlt or 5000),
            })
        end
        return
    end

    -- --------------------------------------------------------
    -- VECTOR — main vectoring, EMCON, brackets, alt corrections
    -- [FIX-8] Now transitions to FINAL at 25km (was 10km)
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.VECTOR then

        -- EMCON / IRST progression
        UpdateEmconProgression(unitName, targetDistance, targetBearing)

        -- Range bracket announcements
        CheckRangeBrackets(unitName, targetDistance, targetBearing)

        -- Heading correction using funnel tolerance
        local currentHeading = GetUnitHeading(unit)
        local funnelTol      = SovietGCI.Math.GetVectorFunnelTolerance(targetDistance)
        local headingErr     = AngleDelta(currentHeading, interceptHeading or targetBearing)

        if headingErr > funnelTol then
            SovietGCI.Transmit(unitName, "VECTOR_CORRECT", {
                heading = math.floor(interceptHeading or targetBearing)
            })
        end

        -- Altitude correction — only if delta > 1500m and not spamming
        local now = timer.getTime()
        if math.abs(altDelta) > 1500 and (now - player.lastAltCorrectionTime) > 30 then
            player.lastAltCorrectionTime = now
            local corrAlt  = math.floor(player.targetAlt or 5000)
            local absDelta = math.floor(math.abs(altDelta))
            if altDelta > 0 then
                SovietGCI.Transmit(unitName, "ALTITUDE_CLIMB",
                    { altitude = corrAlt, delta = absDelta })
            else
                SovietGCI.Transmit(unitName, "ALTITUDE_DESCEND",
                    { altitude = corrAlt, delta = absDelta })
            end
        end

        -- [FIX-8] Transition to FINAL at 25km
        if targetDistance <= 25 then
            player.phase = SovietGCI.States.FINAL
            SovietGCI.Transmit(unitName, "FINAL_ENTRY",
                { distance = math.floor(targetDistance) }, true)
        end
        return
    end

    -- --------------------------------------------------------
    -- FINAL — precision updates 8–25km, weapon prep
    -- [FIX-8] Transitions to ATTACK at 8km (was 5km)
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.FINAL then

        -- Continue EMCON/IRST progression (might not have cleared yet)
        UpdateEmconProgression(unitName, targetDistance, targetBearing)

        -- Inner range bracket announcements
        CheckRangeBrackets(unitName, targetDistance, targetBearing)

        -- [FIX-8] Commit to attack at 8km
        if targetDistance <= 8 then
            player.phase = SovietGCI.States.ATTACK
            -- Reset attack pass tracking
            player.attackPassMinRange  = math.huge
            player.weaponFiredThisPass = false
            SovietGCI.Transmit(unitName, "ATTACK_COMMIT", nil, true)
        end
        return
    end

    -- --------------------------------------------------------
    -- ATTACK — weapon employment, kill confirmation, re-attack
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.ATTACK then

        -- Track minimum range achieved this pass
        if targetDistance < player.attackPassMinRange then
            player.attackPassMinRange = targetDistance
        end

        -- Merge: hand off to autonomous — pilot is in a dogfight
        if targetDistance <= SovietGCI.Config.MergeAutonomousKm then
            player.phase = SovietGCI.States.AUTONOMOUS
            SovietGCI.Transmit(unitName, "MERGE_AUTONOMOUS", nil, true)
            return
        end

        -- Determine if we've completed an attack pass:
        -- Target was within 3km and range is now opening
        local passComplete = (player.attackPassMinRange <= SovietGCI.Config.ReattackPassCompleteKm)
                          and (targetDistance > player.attackPassMinRange + 5)

        if passComplete then
            -- Target survived the pass
            player.attackPassMinRange  = math.huge  -- reset for possible re-attack
            player.weaponFiredThisPass = false

            if player.currentFuelKg > SovietGCI.FuelConstants.BingoFuelKg + 200 then
                -- Fuel OK — re-attack
                local reHdg = math.floor(interceptHeading or targetBearing)
                SovietGCI.Transmit(unitName, "REATTACK", { heading = reHdg }, true)
                -- Stay in ATTACK for re-attack pass
            else
                SovietGCI.Transmit(unitName, "REATTACK_RTB", nil, true)
                player.phase = SovietGCI.States.RTB
            end
            return
        end

        -- Weapon employment — try to authorize a shot
        if not player.weaponFiredThisPass then
            -- Ensure radar is cleared for the shot we need
            UpdateEmconProgression(unitName, targetDistance, targetBearing)

            local phraseKey = SovietGCI.DetermineWeaponEmployment(player, pic)
            if phraseKey then
                player.weaponFiredThisPass  = true
                player.lastWeaponFireTime   = timer.getTime()
                SovietGCI.Transmit(unitName, phraseKey, nil, true)
            else
                -- Not in envelope yet — close the range
                SovietGCI.Transmit(unitName, "NOT_IN_ENVELOPE",
                    { distance = math.floor(targetDistance) })
            end
        end

        return
    end

    -- --------------------------------------------------------
    -- RTB
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.RTB then
        -- Scheduler handles cleanup; just stay silent (heading to base)
        return
    end

    -- --------------------------------------------------------
    -- CONTACT_LOST — handled by CheckContactStatus
    -- --------------------------------------------------------
    if player.phase == SovietGCI.States.CONTACT_LOST then
        SovietGCI.Transmit(unitName, "CONTACT_LOST",
            { bearing = math.floor(player.lastKnownBearing or 0) })
        return
    end

    -- --------------------------------------------------------
    -- AUTONOMOUS — silent, pilot is on their own
    -- --------------------------------------------------------
    -- (no transmission)
end


-- ============================================================
--  CONFIG — add this near the top with the other Config table
-- ============================================================
SovietGCI.Config = SovietGCI.Config or {}
SovietGCI.Config.SupportedCoalitions = {
    coalition.side.RED,   -- change to {coalition.side.BLUE} or both if you want
    -- coalition.side.BLUE,
}

-- ============================================================
--  F10 COMMS MENU — FIXED (Group-based + spawn-timing safe)
-- ============================================================

function SovietGCI.BuildCommsMenu(unit)
    if not unit or not unit:isExist() then return end

    local group = unit:getGroup()
    if not group then return end
    local groupId = group:getID()

    -- Tear down any old menu first (safe)
    SovietGCI.TearDownCommsMenu(groupId)

    -- Root menu (GCI — КП ПВО)
    local root = missionCommands.addSubMenuForGroup(groupId, "GCI — КП ПВО")
    SovietGCI.MenuHandles[groupId] = { root = root, items = {} }

    local items = SovietGCI.MenuHandles[groupId].items

    -- Request Intercept
    items.reqIntercept = missionCommands.addCommandForGroup(
        groupId, "Request Intercept", root,
        function()
            local player = SovietGCI.Players[unit:getName()]
            if not player then return end

            local bestUnit, bestScore = SovietGCI.FindPriorityTarget(unit)

            if bestScore == -999 then
                SovietGCI.Transmit(unit:getName(), "RTB_WINCHESTER", nil, true)
                return
            end
            if not bestUnit then
                SovietGCI.Transmit(unit:getName(), "NO_TARGET", nil, true)
                return
            end

            local posP = unit:getPoint()
            local posT = bestUnit:getPoint()
            local bearing = math.floor(SovietGCI.Math.GetBearing(posP, posT))
            local dist    = math.floor(SovietGCI.Math.GetDistance(posP, posT))
            local alt     = math.floor(posT.y)

            SovietGCI.Transmit(unit:getName(), "INTERCEPT_ASSIGNED",
                { bearing = bearing, altitude = alt, distance = dist }, true)

            player.phase = SovietGCI.States.SCRAMBLE
        end
    )

    -- Say Again
    items.sayAgain = missionCommands.addCommandForGroup(
        groupId, "Say Again", root,
        function()
            local player = SovietGCI.Players[unit:getName()]
            if player and player.lastTransmitMsg and player.lastTransmitMsg ~= "" then
                trigger.action.outTextForGroup(groupId, "[GCI — Say Again] " .. player.lastTransmitMsg, 12)
            else
                SovietGCI.Transmit(unit:getName(), "SAY_AGAIN_NONE", nil, true)
            end
        end
    )

    -- Request Status
    items.status = missionCommands.addCommandForGroup(
        groupId, "Request Status", root,
        function()
            local player = SovietGCI.Players[unit:getName()]
            if not player or not player.targetUnit or not player.targetUnit:isExist() then
                SovietGCI.Transmit(unit:getName(), "NO_TARGET", nil, true)
                return
            end
            local unitObj = Unit.getByName(unit:getName())
            local posP = unitObj:getPoint()
            local posT = player.targetUnit:getPoint()
            local bearing = math.floor(SovietGCI.Math.GetBearing(posP, posT))
            local dist    = math.floor(SovietGCI.Math.GetDistance(posP, posT))
            local alt     = math.floor(posT.y)
            SovietGCI.Transmit(unit:getName(), "STATUS_REPLY",
                { bearing = bearing, distance = dist, altitude = alt }, true)
        end
    )

       -- Abort 
    items.abort = missionCommands.addCommandForGroup(
        groupId, "Abort Intercept", root,
        function()
            local player = SovietGCI.Players[unit:getName()]
            if not player then return end

            player.phase      = SovietGCI.States.RTB
            player.targetUnit = nil

            local rtbHeading = SovietGCI.GetRTBHeading(unit)   -- new helper below
            SovietGCI.Transmit(unit:getName(), "ABORT_CONFIRMED",
                { heading = rtbHeading }, true)
        end
    )
end

function SovietGCI.TearDownCommsMenu(groupId)
    local handles = SovietGCI.MenuHandles[groupId]
    if not handles then return end
    if handles.items then
        for _, handle in pairs(handles.items) do
            pcall(function() missionCommands.removeItemForGroup(groupId, handle) end)
        end
    end
    if handles.root then
        pcall(function() missionCommands.removeItemForGroup(groupId, handles.root) end)
    end
    SovietGCI.MenuHandles[groupId] = nil
end
-- ============================================================
--  DCS EVENT HANDLER — FIXED
-- ============================================================

SovietGCI.EventHandler = {}

function SovietGCI.EventHandler:onEvent(event)
    if event.id == world.event.S_EVENT_PLAYER_ENTER_UNIT then
        local unit = event.initiator
        if not unit or not unit:isExist() then return end

        local coal = unit:getCoalition()
        if not SovietGCI.IsSupportedCoalition(coal) then return end   -- new helper below

        local unitName = unit:getName()
        if not SovietGCI.Players[unitName] then
            SovietGCI.CreatePlayerRecord(unitName)
        end

        -- Real callsign
        local playerName = net and net.getUnitProperty and net.getUnitProperty(unit:getID(), net.DCS_UNIT_PLAYERNAME)
        if playerName and playerName ~= "" then
            SovietGCI.Players[unitName].callsign = playerName
        end

        SovietGCI.BuildCommsMenu(unit)
        trigger.action.outTextForGroup(unit:getGroup():getID(), "[Soviet GCI] GCI online for " .. unitName, 8)
    end

    if event.id == world.event.S_EVENT_PLAYER_LEAVE_UNIT then
        local unit = event.initiator
        if not unit then return end
        local group = unit:getGroup()
        if group then
            SovietGCI.TearDownCommsMenu(group:getID())
        end
        SovietGCI.Players[unit:getName()] = nil
        SovietGCI.TransmissionHistory[unit:getName()] = nil
    end

    if event.id == world.event.S_EVENT_DEAD then
        local deadUnit = event.initiator
        if not deadUnit then return end

        local deadUnitName = deadUnit.getName and deadUnit:getName() or nil
        if not deadUnitName or deadUnitName == "" then return end

        -- Target kill confirmation / assignment cleanup.
        for unitName, player in pairs(SovietGCI.Players) do
            if player and player.targetUnit and player.targetUnit == deadUnitName then
                SovietGCI.Transmit(unitName, "TARGET_DESTROYED", {}, true)

                player.targetUnit = nil
                SovietGCI.ClearGhostTrack(unitName)
                SovietGCI.CommittedAttackers[unitName] = nil

                -- Return to base after confirmed kill.
                player.phase = SovietGCI.States.RTB
            end
        end

        -- Player-death cleanup (idempotent).
        local trackedPlayer = SovietGCI.Players[deadUnitName]
        if trackedPlayer then
            local group = deadUnit.getGroup and deadUnit:getGroup() or nil
            if group and group.getID then
                SovietGCI.TearDownCommsMenu(group:getID())
            end

            SovietGCI.ClearGhostTrack(deadUnitName)
            SovietGCI.CommittedAttackers[deadUnitName] = nil
            SovietGCI.TransmissionHistory[deadUnitName] = nil
            SovietGCI.Players[deadUnitName] = nil
        end
    end
end

-- Helper
function SovietGCI.IsSupportedCoalition(coal)
    for _, c in ipairs(SovietGCI.Config.SupportedCoalitions) do
        if c == coal then return true end
    end
    return false
end

world.addEventHandler(SovietGCI.EventHandler)

-- ============================================================
--  MAIN SCHEDULER LOOP
-- ============================================================

function SovietGCI.Scheduler()
    for unitName, playerData in pairs(SovietGCI.Players) do
        local unit = Unit.getByName(unitName)

        if unit and unit:isExist() and unit:isActive() then
            -- 1. Read live DCS data
            SovietGCI.UpdatePlayerData(playerData, unit)
            -- 2. Check if assigned target is still visible (ghost track logic)
            SovietGCI.CheckContactStatus(unitName)     -- [FIX-3]
            -- 3. Check for higher-priority new contacts mid-intercept
            SovietGCI.CheckForHigherPriorityTarget(unitName)
            -- 4. Run the phase state machine
            SovietGCI.UpdatePlayerPhase(unitName)
        else
            -- Unit dead or left — clean up
            SovietGCI.TearDownCommsMenu(unitName)
            SovietGCI.Players[unitName] = nil
            SovietGCI.TransmissionHistory[unitName] = nil
        end
    end

    timer.scheduleFunction(SovietGCI.Scheduler, nil, timer.getTime() + 5)
end

function SovietGCI.StartScheduler()
    if not SovietGCI.SchedulerRunning then
        SovietGCI.SchedulerRunning = true
        timer.scheduleFunction(SovietGCI.Scheduler, nil, timer.getTime() + 5)
    end
end


-- ============================================================
--  INITIALIZATION  — [FIX-1, FIX-14]
-- ============================================================

function SovietGCI.Init()

    -- [FIX-14] Auto-populate ProtectedAssets from coalition RED airbases
    local redAirbases = world.getAirbases(coalition.side.RED)
    if redAirbases then
        for _, ab in ipairs(redAirbases) do
            local abPos  = ab:getPoint()
            local abName = ab:getName() or "Unknown"
            table.insert(SovietGCI.Config.ProtectedAssets, {
                name = abName,
                x    = abPos.x,
                z    = abPos.z,
            })
        end
    end

    -- Mission designers can manually add SAM sites here if not named with SAM keywords:
    -- table.insert(SovietGCI.Config.FriendlySAMSites, { name="SA-10", x=0, z=0 })

    if trigger and trigger.action then
        trigger.action.outText(
            string.format("[Soviet GCI] Online. %d assets registered.",
            #SovietGCI.Config.ProtectedAssets), 10)
    end

function SovietGCI.Init()
    -- [existing ProtectedAssets code...]

    -- =============================================
    -- AUTO-DETECT GCI RADAR / EWR  (new)
    -- If you placed any ground unit with "ewr", "radar", "pvo" or "srd" in its name,
    -- the script will automatically use it for the full GCI picture.
    -- This is why you weren't getting intercepts before — GCI now has its own eyes.
    -- =============================================
    if not SovietGCI.Config.GCIRadarUnitName then
        local redGroups = coalition.getGroups(coalition.side.RED, Group.Category.GROUND)
        for _, grp in ipairs(redGroups or {}) do
            if grp and grp:isExist() then
                local units = grp:getUnits()
                for _, u in ipairs(units or {}) do
                    if u and u:isActive() then
                        local name = u:getName():lower()
                        if name:find("ewr") or name:find("radar") or name:find("pvo") or name:find("srd") or name:find("station") then
                            SovietGCI.Config.GCIRadarUnitName = u:getName()
                            trigger.action.outText("[Soviet GCI] Auto-detected GCI radar: " .. u:getName(), 15)
                            break
                        end
                    end
                end
            end
        end
    end

    if trigger and trigger.action then
        trigger.action.outText(
            string.format("[Soviet GCI] Online. %d assets | GCI radar: %s",
                #SovietGCI.Config.ProtectedAssets,
                SovietGCI.Config.GCIRadarUnitName or "none (using player sensor)"), 10)
    end

    -- [existing StartScheduler() and spawn-timing safety net...]
end

    -- [FIX-1] Actually start the scheduler
    SovietGCI.StartScheduler()

    -- ====================================================================
    -- SPAWN-TIMING SAFETY NET (added exactly here)
    -- This fixes the case where the player is already seated when the script loads.
    -- ====================================================================
    timer.scheduleFunction(function()
        for _, coal in ipairs(SovietGCI.Config.SupportedCoalitions) do
            local groups = coalition.getGroups(coal, Group.Category.AIRPLANE)
            for _, grp in ipairs(groups or {}) do
                if grp and grp:isExist() then
                    local units = grp:getUnits()
                    for _, u in ipairs(units or {}) do
                        if u and u:isActive() and u:getPlayerName() then
                            local unitName = u:getName()
                            if not SovietGCI.Players[unitName] then
                                SovietGCI.CreatePlayerRecord(unitName)
                            end
                            SovietGCI.BuildCommsMenu(u)
                        end
                    end
                end
            end
        end
    end, nil, timer.getTime() + 3)
end

-- ============================================================
--  ENTRY POINT
-- ============================================================

SovietGCI.Init()


-- ============================================================
-- END OF SCRIPT
-- ============================================================
