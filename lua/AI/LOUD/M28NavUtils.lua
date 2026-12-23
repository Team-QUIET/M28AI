
--******************************************************************************************************
--** Copyright (c) 2022  Willem 'Jip' Wijnia
--**
--** Permission is hereby granted, free of charge, to any person obtaining a copy
--** of this software and associated documentation files (the "Software"), to deal
--** in the Software without restriction, including without limitation the rights
--** to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
--** copies of the Software, and to permit persons to whom the Software is
--** furnished to do so, subject to the following conditions:
--**
--** The above copyright notice and this permission notice shall be included in all
--** copies or substantial portions of the Software.
--**
--** THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
--** IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
--** FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
--** AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
--** LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
--** OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
--** SOFTWARE.
--******************************************************************************************************

local Shared = import('/mods/M28AI/lua/AI/LOUD/M28SharedNavGenerator.lua') --import("/lua/shared/navgenerator.lua")
local Colors = import('/mods/M28AI/lua/AI/LOUD/M28SharedColor.lua') --import("/lua/shared/color.lua")
local NavGenerator = import('/mods/M28AI/lua/AI/LOUD/M28NavGenerator.lua') --import("/lua/sim/navgenerator.lua")
local NavDatastructures = import('/mods/M28AI/lua/AI/LOUD/M28NavDataStructures.lua') --import("/lua/sim/navdatastructures.lua")

-- upvalue scope for performance
local TableGetn = table.getn

local MathSqrt = math.sqrt

-------------------------------------------------------------------------------
--#region Debugging functionality

local Debug = false
local DebugPathRenderThread
local DebugPathRender
-- @intent Enables debug path recording and lazily starts DebugPathRenderThread if not already running.
function EnableDebugging()
    Debug = true
    if not DebugPathRenderThread and DebugPathRender then
        DebugPathRenderThread = ForkThread(DebugPathRender)
    end
end

-- @intent Disables debug path recording and kills any active DebugPathRenderThread to avoid leaked coroutines.
function DisableDebugging()
    Debug = false
    if DebugPathRenderThread then
        KillThread(DebugPathRenderThread)
        DebugPathRenderThread = nil
    end
end

---@type { PathTo: { Tick: number, Path: Vector[], Origin: Vector, Destination: Vector }[] , PathToWithThreatThreshold: { Tick: number, Path: Vector[], Origin: Vector, Destination: Vector }[] }
local paths = {
    PathTo = { },
    PathToWithThreatThreshold = { }
}

---@param path Vector[]
---@param type 'PathTo' | 'PathToWithThreatThreshold'
-- @intent Appends a timed debug path record to paths[type] when Debug rendering is enabled.
local function DebugRegisterPath(type, path, origin, destination)
    if Debug then
        ---@type { Tick: number, Path: Vector[], Origin: Vector, Destination: Vector }[]
        local cache = paths[type]
        if cache then
            local n = TableGetn(cache)
            cache[n + 1] = {
                Tick = GetGameTick(),
                Path = path,
                Origin = origin,
                Destination = destination,
            }
        end
    end
end

-- @intent Coroutine started lazily by EnableDebugging that renders fading debug paths and expires entries older than 150 ticks.
DebugPathRender = function()
    local DrawCircle = DrawCircle
    local DrawLinePop = DrawLinePop
    local GetGameTick = GetGameTick
    local TableGetn = TableGetn
    local ColorsRGB = Colors.ColorRGB

    local duration = 150

    while true do
        local tick = GetGameTick()
        for type, cache in paths do
            for id, info in cache do
                local fraction = (tick - info.Tick) / (duration)
                if fraction > 1 then
                    fraction = 1
                elseif fraction < 0 then
                    fraction = 0
                end

                local color = ColorsRGB(1 - fraction, 1 - fraction, 1 - fraction)

                -- draw start
                DrawCircle(info.Origin, 1.9, '000000')
                DrawCircle(info.Origin, 2, color)
                DrawCircle(info.Origin, 2.1, '000000')

                -- draw end
                DrawCircle(info.Destination, 1.9, '000000')
                DrawCircle(info.Destination, 2, color)
                DrawCircle(info.Destination, 2.1, '000000')

                -- draw path
                local path = info.Path
                local n = TableGetn(path)
                if n >= 2 then
                    local last = path[1]
                    for k = 2, n do
                        DrawLinePop(last, path[k], color)
                        last = path[k]
                    end
                end

                -- remove paths we're no longer interested in
                if info.Tick + duration < tick then
                    cache[id] =  nil
                end
            end
        end

        WaitTicks(1)
    end
end

-- DebugPathRenderThread starts lazily inside EnableDebugging()

--- Called by the module manager when this module is dirty due to a disk change
-- @intent Module hot-reload teardown hook that destroys DebugPathRenderThread when M28NavUtils is marked dirty.
function __moduleinfo.OnDirty()
    if DebugPathRenderThread then
        DebugPathRenderThread:Destroy()
    end
end

--#endregion Debugging functionality
-------------------------------------------------------------------------------

--- Returns true if the navigational mesh is generated
---@return boolean
-- @intent Returns true iff NavGenerator.IsGenerated() reports the navmesh is ready.
function IsGenerated()
    return NavGenerator.IsGenerated()
end

--- Generates the navigational mesh if it is not generated yet
-- @intent Lazily triggers NavGenerator.Generate() if the navigation mesh has not yet been built.
function Generate()
    if not IsGenerated() then
        NavGenerator.Generate()
    end
end

---@type NavHeap
local PathToHeap = NavDatastructures.NavHeap()

---@type number
local PathToIdentifier = 1

---@return number
-- @intent Increments and returns a monotonically increasing positive search-visit token for A*/BFS deduplication.
-- @verify L2
-- @param PathToIdentifier : Int
-- @requires PathToIdentifier >= 1
-- @ensures result >= 2
local function PathToGetUniqueIdentifier()
    PathToIdentifier = PathToIdentifier + 1
    return PathToIdentifier
end

---@param a NavSection
---@param b NavSection
---@return number
-- @intent Computes squared planar XZ Euclidean distance between two NavSection centers.
local SquaredDistanceToSection = function(a, b)
    local dx = a.Center[1] - b.Center[1]
    local dz = a.Center[3] - b.Center[3]
    return dx * dx + dz * dz
end

---@param a NavSection
---@param b NavSection
---@return number
-- @intent Computes planar XZ Euclidean distance between two NavSection centers.
local DistanceToSection = function(a, b)
    local dx = a.Center[1] - b.Center[1]
    local dz = a.Center[3] - b.Center[3]
    return MathSqrt(dx * dx + dz * dz)
end

---@param a NavLeaf
---@param b NavLeaf
---@return number
-- @intent Computes planar XZ Euclidean distance between two NavLeaf centers.
local DistanceToLeaf = function(a, b)
    local dx = a.px - b.px
    local dz = a.pz - b.pz
    return MathSqrt(dx * dx + dz * dz)
end

---@param grid NavGrid
---@param position Vector A position in world space
---@return NavTree?
-- @intent Looks up the root NavTree containing 3D world position on grid via FindRootXZ.
-- @verify L2
-- @param position : Pos3
local FindRoot = function(grid, position)
    return grid:FindRootXZ(position[1], position[3])
end

--- Converts a world distance into grid distance
---@param distance number
---@return number
-- @intent Converts a non-negative world distance into a 1-based grid cell span, guarding sizeOfCell >= 1 against division by zero.
-- @verify L2
-- @param distance : Scalar
-- @requires distance >= 0
-- @ensures result >= 1
function ToGridDistance(distance)
    local sizeOfCell = math.max(1, NavGenerator.SizeOfCell() or 1)
    return math.floor(distance / sizeOfCell) + 1
end

---@param layer NavLayers
---@return NavGrid?
---@return 'InvalidLayer'?
-- @intent Looks up NavGenerator.NavGrids[layer], returning (grid) or (nil, 'InvalidLayer').
local function FindGrid(layer)
    local grid = NavGenerator.NavGrids[layer] --[[@as NavGrid]]
    if not grid then
        return nil, 'InvalidLayer'
    end

    return grid
end

---@param grid NavGrid
---@param x number
---@param z number
---@return boolean | nil
---@return 'OutsideMap' | nil
-- @intent Checks whether world point (x, z) on grid is clear of unpathable or narrow (Size <= 4) obstacle leaves within 16 units, returning true/false or (nil, 'OutsideMap').
-- @verify L2
-- @param x : Scalar
-- @param z : Scalar
local function FreeOfObstaclesXZ(grid, label, x, z)
    -- check position argument
    local leaf = grid:FindLeafXZ(x, z)
    if not leaf then
        return nil, 'OutsideMap'
    end

    -- we're an obstacle
    if leaf.Label == -1 then
        return false
    end

    -- we're very close to an obstacle
    if leaf.Size <= 4 then
        return false
    end

    -- we're big and therefore likely far away from an obstacle
    if leaf.Size >= 32 then
        return true
    end

    -- find obstacles nearby
    local NavLeaves = NavGenerator.NavLeaves
    for k = 1, TableGetn(leaf) do
        local neighbor = NavLeaves[leaf[k]]

        -- confirm we're nearby the neighbor
        local dx = neighbor.px - x
        local dz = neighbor.pz - z
        if dx * dx + dz * dz < 256 then
            -- neighbor is an obstacle
            if neighbor.Label == -1 then
                return false
            end

            -- small neighbor therefore an obstacle is nearby
            if neighbor.Size <= 4 then
                return false
            end
        end
    end

    return true
end

---@param grid NavGrid
---@param position Vector
---@return boolean | nil
---@return 'OutsideMap' | nil
-- @intent Delegates 3D position obstacle clearance check to FreeOfObstaclesXZ.
-- @verify L2
-- @param position : Pos3
local function FreeOfObstacles(grid, label, position)
    return FreeOfObstaclesXZ(grid, label, position[1], position[3])
end

---@param grid NavGrid
---@param position Vector
---@return NavLeaf | nil
---@return 'OutsideMap' | nil
-- @intent Resolves the NavLeaf at 3D position (reusing resolvedLeaf if supplied); when unpathable (-1), snaps to the nearest pathable neighbor within 2*neighbor.Size if one exists.
-- @verify L2
-- @param position : Pos3
local function FindLeaf(grid, position, resolvedLeaf)
    -- Reuse an exact lookup when the caller already has the unpathable leaf.
    local leaf = resolvedLeaf or grid:FindLeafXZ(position[1], position[3])
    if not leaf then
        return nil, 'OutsideMap'
    end

    if leaf.Label == -1 then
        local distance = 1048576
        local nearest = nil
        local px = position[1]
        local pz = position[3]

        -- try and find nearest valid neighbor
        for k = 1, TableGetn(leaf) do
            local neighbor = NavGenerator.NavLeaves[leaf[k]]
            if neighbor.Label > 0 then
                local size = 2 * neighbor.Size
                size = size * size

                local dx = px - neighbor.px
                local dz = pz - neighbor.pz
                local d = dx * dx + dz * dz
                if d < distance and d < size then
                    distance = d
                    nearest = neighbor
                end
            end
        end

        return nearest or leaf
    end

    return leaf
end

---@type NavSection[]
local NavSectionCache = { }

---@type NavSection[]
local NavSectionStack = { }

---@param grid NavGrid
---@param position Vector
---@return NavSection | nil
---@return 'OutsideMap' | nil
-- @intent Resolves the NavSection containing 3D position on grid via FindLeaf, or returns (nil, msg) if outside map.
-- @verify L2
-- @param position : Pos3
local function FindSection(grid, position)
    local leaf, msg = FindLeaf(grid, position)
    if not leaf then
        return nil, msg
    end

    return NavGenerator.NavSections[leaf.Section]
end

--- Retrieves all sections within the given radius.
---@param grid NavGrid
---@param position Vector
---@param distance number
---@param cache NavSection[]    # Cache to store the intermediate results in
---@return NavSection[] | nil
---@return number | ('NotGenerated'| 'OutsideMap' | 'NoResults')?
-- @intent Flood-fills all reachable NavSections starting at position within world radius distance into cache (preserving sectionOrigin at cache[1] with head=2), returning (cache, count) or (nil, error).
-- @verify L2
-- @param position : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
local function FindSections(grid, position, distance, cache)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- setup search
    local seenIdentifier = PathToGetUniqueIdentifier()
    local sectionOrigin = FindSection(grid, position)

    -- sanity check
    if not sectionOrigin then
        return nil, 'OutsideMap'
    end

    -- local scope for performance
    local NavSections = NavGenerator.NavSections
    local ox = position[1]
    local oz = position[3]

    -- 0th iteration of search
    sectionOrigin.HeapIdentifier = seenIdentifier

    local stack = NavSectionStack
    stack[1] = sectionOrigin
    local current = 1

    cache[1] = sectionOrigin
    local head = 2

    -- allows us to skip the square root
    local distanceSquared = distance * distance

    while current > 0 do
        local section = stack[current]
        current = current - 1

        -- look for the neighbors
        local neighbors = section.Neighbors
        for k = 1, TableGetn(neighbors) do
            local neighbor = NavSections[neighbors[k]]
            if neighbor.HeapIdentifier != seenIdentifier then
        -- flag the neighbor as seen
        neighbor.HeapIdentifier = seenIdentifier

        -- store the neighbor in the cache
        cache[head] = neighbor
        head = head + 1

        -- flag the neighbor as the next place to search
        local neighborCenter = neighbor.Center
        local dx = ox - neighborCenter[1]
        local dz = oz - neighborCenter[3]
        if dx * dx + dz * dz < distanceSquared then
        current = current + 1
        stack[current] = neighbor
            end
            end
        end
    end

    if head == 1 then
        return nil, 'NoResults'
    end

    return cache, head - 1
end

---@param destination NavLeaf
---@param cache? NavLeaf[]
---@return Vector[]
---@return number   # Number of points in path
-- @intent Reconstructs and reverses the HeapFrom leaf chain ending at destination into cache using Lua 5.0-safe math.floor(0.5*head), returning (cache, count).
local function TraceLeaves(destination, cache)
    -- local scope for performance
    local NavLeaves = NavGenerator.NavLeaves

    ---@type number
    local head = 1

    ---@type NavLeaf[]
    local cache = cache or { }

    ---@type NavLeaf | nil
    local section = NavLeaves[destination.HeapFrom]

    -- trace path from destination
    while true do
        if not section then
            break
        end

        local leafFrom = NavLeaves[section.HeapFrom]
        if leafFrom and leafFrom == destination then
            break
        end

        cache[head] = section
        head = head + 1

        section = leafFrom
    end

    -- reverse the path
    for k = 1, math.floor(0.5 * head) do
        local temp = cache[k]
        cache[k] = cache[head - k]
        cache[head - k] = temp
    end

    cache[head] = destination

    return cache, head
end

---@param destination NavSection
---@param cache? NavSection[]
---@return Vector[]
---@return number   # Number of points in path
-- @intent Reconstructs and reverses the HeapFrom section chain ending at destination into cache using Lua 5.0-safe math.floor(0.5*head), returning (cache, count).
local function TraceSections(destination, cache)

    -- local scope for performance
    local NavSections = NavGenerator.NavSections

    ---@type number
    local head = 1

    ---@type NavSection[]
    local cache = cache or { }

    ---@type NavSection | nil
    local section = NavSections[destination.HeapFrom]

    -- trace path from destination
    while true do
        if not section then
            break
        end

        local sectionFrom = NavSections[section.HeapFrom]
        if sectionFrom and sectionFrom == destination then
            break
        end

        cache[head] = section
        head = head + 1

        section = sectionFrom
    end

    -- reverse the path
    for k = 1, math.floor(0.5 * head) do
        local temp = cache[k]
        cache[k] = cache[head - k]
        cache[head - k] = temp
    end

    cache[head] = destination

    return cache, head
end

---@param grid NavGrid
---@param label NavLabelIdentifier
---@param origin NavSection
---@param destination Vector
---@param sections NavSection[]
---@param count number
-- @intent Converts a traced NavSection sequence into smoothed world waypoints ending at destination (clamping outCount >= 1) and returns (positions, count, totalDistance).
-- @verify L2
-- @param destination : Pos3
-- @param count : Int
-- @requires count >= 1
local function SectionsToPositions(grid, label, origin, destination, sections, count)
    ---@type number
    local distance = 0

    ---@type Vector[]
    local positions = {  }

    -- turn the path into positions
    local sectionLast = origin
    for k = 2, count do
        local sectionNext = sections[k]
        distance = distance + DistanceToSection(sectionLast, sectionNext)

        if k > 1 then
            positions[k - 1] = { unpack(sectionNext.Center) }
        end

        sectionLast = sectionNext
    end

    -- add in the destination
    local outCount = math.max(1, count - 1)
    positions[outCount] = destination
    count = outCount

    -- basic path smoothing
    if count > 3 then
        for k = 2, count - 1 do
            local positionPrev = positions[k - 1]
            local positionCurr = positions[k]
            local positionNext = positions[k + 1]

            local pax = 0.5 * (positionPrev[1] + positionNext[1])
            local paz = 0.5 * (positionPrev[3] + positionNext[3])

            if FreeOfObstaclesXZ(grid, label, pax, paz) then
                positionCurr[1] = pax
                positionCurr[2] = GetSurfaceHeight(pax, paz)
                positionCurr[3] = paz
            else
                local px = 0.5 * pax + 0.5 * positionCurr[1]
                local pz = 0.5 * paz + 0.5 * positionCurr[3]

                if FreeOfObstaclesXZ(grid, label, px, pz) then
                    positionCurr[1] = px
                    positionCurr[2] = GetSurfaceHeight(px, pz)
                    positionCurr[3] = pz
                end
            end
        end
    end

    return positions, count, distance
end

---@param grid NavGrid
---@param label NavLabelIdentifier
---@param origin NavLeaf
---@param destination Vector
---@param leaves NavLeaf[]
---@param count number
-- @intent Converts a traced NavLeaf sequence into surface-height world waypoints ending at destination (clamping outCount >= 1) and returns (positions, count, totalDistance).
-- @verify L2
-- @param destination : Pos3
-- @param count : Int
-- @requires count >= 1
local function LeavesToPositions(grid, label, origin, destination, leaves, count)
    ---@type number
    local distance = 0

    ---@type Vector[]
    local positions = {  }

    -- turn the path into positions
    local leafLast = origin
    for k = 1, count do
        local leafNext = leaves[k]
        distance = distance + DistanceToLeaf(leafLast, leafNext)

        if k > 1 then
            local px = leafNext.px
            local pz = leafNext.pz
            local py = GetSurfaceHeight(px, pz)
            positions[k - 1] = { px, py, pz }
        end

        leafLast = leafNext
    end

    -- add in the destination
    local outCount = math.max(1, count - 1)
    positions[outCount] = destination
    count = outCount

    return positions, count, distance
end

--- Returns true when you can path from the origin to the destination
---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@return boolean?
---@return ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'DestinationUnpathable' | 'Unpathable')?
-- @intent Tests whether origin and destination share the same positive connected-component label on layer, returning true, (false, 'Unpathable'), or (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
function CanPathTo(layer, origin, destination)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- check origin argument
    local originLeaf = FindLeaf(grid, origin)
    if not originLeaf then
        return nil, 'OriginOutsideMap'
    end

    if originLeaf.Label == -1 then
        return nil, 'OriginUnpathable'
    end

    if originLeaf.Label == 0 then
        return nil, 'SystemError'
    end

    -- check destination argument
    local destinationLeaf = FindLeaf(grid, destination)
    if not destinationLeaf then
        return nil, 'DestinationOutsideMap'
    end

    if destinationLeaf.Label == -1 then
        return nil, 'DestinationUnpathable'
    end

    if destinationLeaf.Label == 0 then
        return nil, 'SystemError'
    end

    if originLeaf.Label == destinationLeaf.Label then
        return true
    else
        return false, 'Unpathable'
    end
end

--- A more generous version of `CanPathTo`. Returns true when the root cell of the destination has a label that matches the label of the origin. Is in general less accurate
---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@return boolean?
---@return ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'Unpathable')?
-- @intent Tests coarsely whether the destination's root NavTree contains origin's connected-component label on layer, returning true, (false, 'Unpathable'), or (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
function CanPathToCell (layer, origin, destination)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- check origin argument
    local originLeaf = FindLeaf(grid, origin)
    if not originLeaf then
        return nil, 'OriginOutsideMap'
    end

    if originLeaf.Label == -1 then
        return nil, 'OriginUnpathable'
    end

    if originLeaf.Label == 0 then
        return nil, 'SystemError'
    end

    -- check destination argument
    local destinationRoot = FindRoot(grid, destination)
    if not destinationRoot then
        return nil, 'DestinationOutsideMap'
    end

    if destinationRoot.Labels[originLeaf.Label] then
        return true
    else
        return false, 'Unpathable'
    end
end

---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@param thresholdLeafSize number      # Minimum size of a leaf to consider it pathable. Size is in ogrids. Defaults to 4
---@param multiplierLeafSize number     # Multiplier to prefer larger leaves. Defaults to 1. Smaller values reduces the preference. A value of 0 removes the preference all together
---@return Vector[]?            # List of positions
---@return ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'DestinationUnpathable' | 'Unpathable') | number   # Error message, or the number of positions
---@return number?              # Length of path
-- @intent Validates navmesh generation, layer, origin/destination bounds, pathability, and shared label; returns (grid, originLeaf, destinationLeaf) or (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
local function ResolvePathLeaves(layer, origin, destination)
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end
    local originLeaf = FindLeaf(grid, origin)
    if not originLeaf then
        return nil, 'OriginOutsideMap'
    end
    if originLeaf.Label == -1 then
        return nil, 'OriginUnpathable'
    end
    if originLeaf.Label == 0 then
        return nil, 'SystemError'
    end
    local destinationLeaf = FindLeaf(grid, destination)
    if not destinationLeaf then
        return nil, 'DestinationOutsideMap'
    end
    if destinationLeaf.Label == -1 then
        return nil, 'DestinationUnpathable'
    end
    if destinationLeaf.Label == 0 then
        return nil, 'SystemError'
    end
    if originLeaf.Label ~= destinationLeaf.Label then
        return nil, 'Unpathable'
    end
    return grid, originLeaf, destinationLeaf
end

-- @intent Runs leaf-level A* from origin to destination on layer (allowing entry into destinationLeaf even below thresholdLeafSize, biasing toward larger leaves), returning (positions, count, distance) or (nil, error).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
-- @param thresholdLeafSize : Scalar?
-- @param multiplierLeafSize : Scalar?
function DetailedPathTo(layer, origin, destination, thresholdLeafSize, multiplierLeafSize)

    thresholdLeafSize = thresholdLeafSize or 4
    multiplierLeafSize = multiplierLeafSize or 1

    local grid, originLeaf, destinationLeaf = ResolvePathLeaves(layer, origin, destination)
    if not grid then
        return nil, originLeaf, nil
    end
    local NavLeaves = NavGenerator.NavLeaves
    local seenIdentifier = PathToGetUniqueIdentifier()

    --A shared leaf already connects both positions and has no predecessor.
    if originLeaf == destinationLeaf then
        local dx, dz = origin[1] - destination[1], origin[3] - destination[3]
        return { destination }, 1, MathSqrt(dx * dx + dz * dz)
    end

    -- 0th iteration of search
    originLeaf.HeapFrom = nil
    originLeaf.HeapAcquiredCosts = 0
    originLeaf.HeapTotalCosts = DistanceToLeaf(originLeaf, destinationLeaf)
    originLeaf.HeapIdentifier = seenIdentifier

    -- start using the navigational heap
    PathToHeap:Clear()
    PathToHeap:Insert(originLeaf)

    destinationLeaf.HeapFrom = nil
    destinationLeaf.HeapAcquiredCosts = 0
    destinationLeaf.HeapTotalCosts = 0
    destinationLeaf.HeapIdentifier = 0

    -- search iterations
    while not PathToHeap:IsEmpty() do

        local leaf = PathToHeap:ExtractMin() --[[@as NavLeaf]]

        -- final state
        if leaf == destinationLeaf then
            break
        end

        -- continue state
        for k = 1, TableGetn(leaf) do
            local neighbor = NavLeaves[leaf[k]]
            if neighbor.Label > 0 and (neighbor.HeapIdentifier != seenIdentifier) and (neighbor == destinationLeaf or neighbor.Size >= thresholdLeafSize) then
        neighbor.HeapIdentifier = seenIdentifier
        neighbor.HeapFrom = leaf.Identifier
        neighbor.HeapAcquiredCosts = leaf.HeapAcquiredCosts + DistanceToLeaf(leaf, neighbor) + multiplierLeafSize * 0.01 * (513 - neighbor.Size)
            neighbor.HeapTotalCosts = neighbor.HeapAcquiredCosts + DistanceToLeaf(destinationLeaf, neighbor)
        PathToHeap:Insert(neighbor)
            end
        end
    end

    -- check if we found a path
    if destinationLeaf.HeapIdentifier ~= seenIdentifier then
        return nil, 'SystemError'
    end

    local sections, sectionCount = TraceLeaves(destinationLeaf)
    local positions, positionCount, distance = LeavesToPositions(grid, originLeaf.Label, originLeaf, destination, sections, sectionCount)

    -- debugging!
    DebugRegisterPath('PathTo', positions, origin, destination)

    -- return all the goodies!!
    return positions, positionCount, distance
end

---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@return Vector[]?            # List of positions
---@return ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'DestinationUnpathable' | 'Unpathable') | number   # Error message, or the number of positions
---@return number?              # Length of path
-- @intent Runs section-level A* from origin to destination on layer with path smoothing, returning (positions, count, distance) or (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
function PathTo(layer, origin, destination)
    local grid, originLeaf, destinationLeaf = ResolvePathLeaves(layer, origin, destination)
    if not grid then
        return nil, originLeaf
    end
    local NavSections = NavGenerator.NavSections
    local seenIdentifier = PathToGetUniqueIdentifier()
    local originSection = NavSections[originLeaf.Section]
    local destinationSection = NavSections[destinationLeaf.Section]

    --Do not reset the origin's search marker when both positions share a section.
    if originSection == destinationSection then
        local dx, dz = origin[1] - destination[1], origin[3] - destination[3]
        return { destination }, 1, MathSqrt(dx * dx + dz * dz)
    end

    -- 0th iteration of search
    originSection.HeapFrom = nil
    originSection.HeapAcquiredCosts = 0
    originSection.HeapTotalCosts = DistanceToSection(originSection, destinationSection)
    originSection.HeapIdentifier = seenIdentifier

    -- start using the navigational heap
    PathToHeap:Clear()
    PathToHeap:Insert(originSection)

    destinationSection.HeapFrom = nil
    destinationSection.HeapAcquiredCosts = 0
    destinationSection.HeapTotalCosts = 0
    destinationSection.HeapIdentifier = 0

    -- search iterations
    while not PathToHeap:IsEmpty() do

        local section = PathToHeap:ExtractMin() --[[@as NavSection]]

        -- final state
        if section == destinationSection then
            break
        end

        local neighbors = section.Neighbors

        -- continue state
        for k = 1, TableGetn(neighbors) do
            local neighbor = NavSections[neighbors[k]]
            if neighbor.Label > 0 and neighbor.HeapIdentifier != seenIdentifier then
        neighbor.HeapIdentifier = seenIdentifier
        neighbor.HeapFrom = section.Identifier
        neighbor.HeapAcquiredCosts = section.HeapAcquiredCosts + DistanceToSection(section, neighbor)
        neighbor.HeapTotalCosts = neighbor.HeapAcquiredCosts + DistanceToSection(destinationSection, neighbor)
        PathToHeap:Insert(neighbor)
        end
        end
    end

    -- check if we found a path
    if destinationSection.HeapIdentifier ~= seenIdentifier then
        return nil, 'SystemError'
    end

    local sections, sectionCount = TraceSections(destinationSection)
    local positions, positionCount, distance = SectionsToPositions(grid, originSection.Label, originSection, destination, sections, sectionCount)

    -- debugging!
    DebugRegisterPath('PathTo', positions, origin, destination)

    -- return all the goodies!!
    return positions, positionCount, distance
end

ThreatFunctions = Shared.ThreatFunctions

---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@param aibrain AIBrain
---@param threatFunc fun(aiBrain: AIBrain, position: Vector, radius: number) : number
---@param threatThreshold number
---@param threatRadius number
---@return Vector[]?            # List of positions
---@return (number | ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'DestinationUnpathable' | 'Unpathable' | 'NoResults' | 'TooMuchThreat')?   # Error message, or the number of positions
---@return number?  # Length of path
---@return BrainPositionThreat[]? # all locations with their threat that is at least the threat threshold
---@return number? # number of threat found
-- @intent Runs section-level A* avoiding sections where threatFunc exceeds threatThreshold (recording blocked threats and registering debug paths under 'PathToWithThreatThreshold'), returning (positions, count, distance, threats, threatCount) or (nil, error, nil, threats, threatCount).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
-- @param threatThreshold : Scalar
-- @param threatRadius : Scalar
function PathToWithThreatThreshold(layer, origin, destination, aibrain, threatFunc, threatThreshold, threatRadius)
    local grid, originLeaf, destinationLeaf = ResolvePathLeaves(layer, origin, destination)
    if not grid then
        return nil, originLeaf, nil, nil, nil
    end
    local NavSections = NavGenerator.NavSections
    local seenIdentifier = PathToGetUniqueIdentifier()
    local originSection = NavSections[originLeaf.Section]
    local destinationSection = NavSections[destinationLeaf.Section]

    --No section transition needs a predecessor or a threat check.
    if originSection == destinationSection then
        local dx, dz = origin[1] - destination[1], origin[3] - destination[3]
        return { destination }, 1, MathSqrt(dx * dx + dz * dz), {}, 0
    end

    -- 0th iteration of search
    originSection.HeapFrom = nil
    originSection.HeapAcquiredCosts = 0
    originSection.HeapTotalCosts = DistanceToSection(originSection, destinationSection)
    originSection.HeapIdentifier = seenIdentifier

    -- start using the navigational heap
    PathToHeap:Clear()
    PathToHeap:Insert(originSection)

    destinationSection.HeapFrom = nil
    destinationSection.HeapAcquiredCosts = 0
    destinationSection.HeapTotalCosts = 0
    destinationSection.HeapIdentifier = 0

    local tHead = 1
    ---@type BrainPositionThreat[]
    local threats = { }

    -- search iterations
    while not PathToHeap:IsEmpty() do

        local section = PathToHeap:ExtractMin() --[[@as NavSection]]

        -- final state
        if section == destinationSection then
            break
        end

        local neighbors = section.Neighbors

        -- continue state
        for k = 1, TableGetn(neighbors) do
            local neighbor = NavSections[neighbors[k]]
            if neighbor.Label > 0 and neighbor.HeapIdentifier != seenIdentifier then
                local threat = threatFunc(aibrain, neighbor.Center, threatRadius)
        if threat > threatThreshold then
        neighbor.HeapIdentifier = seenIdentifier

        threats[tHead] = { neighbor.Center[1], neighbor.Center[3], threat }
            tHead = tHead + 1
            else
            neighbor.HeapIdentifier = seenIdentifier
        neighbor.HeapFrom = section.Identifier
        neighbor.HeapAcquiredCosts = section.HeapAcquiredCosts + DistanceToSection(section, neighbor)
        neighbor.HeapTotalCosts = neighbor.HeapAcquiredCosts + DistanceToSection(destinationSection, neighbor)
        PathToHeap:Insert(neighbor)
            end
            end
        end
    end

    -- check if we found a path
    if not destinationSection.HeapFrom then
        return nil, 'TooMuchThreat', nil, threats, tHead - 1
    end

    local sections, sectionCount = TraceSections(destinationSection)
    local positions, positionCount, distance = SectionsToPositions(grid, originSection.Label, originSection, destination, sections, sectionCount)

    -- debugging!
    DebugRegisterPath('PathToWithThreatThreshold', positions, origin, destination)

    -- return all the goodies!!
    return positions, positionCount, distance, threats, tHead - 1
end

--- Returns a label that indicates to what sub-graph it belongs to. Unlike `GetTerrainLabel` this function will try to find the nearest valid neighbor
---@see GetTerrainLabel
---@param layer NavLayers
---@param position Vector
---@return number?
---@return ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable')?
-- @intent Returns the positive connected-component label at position on layer (snapping to the nearest pathable neighbor if unpathable), or (nil, errorReason).
-- @verify L2
-- @param position : Pos3
function GetLabel(layer, position)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check layer argument
    local grid = NavGenerator.NavGrids[layer]
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- check position argument
    local leaf = grid:FindLeafXZ(position[1], position[3])
    if leaf and leaf.Label == -1 then leaf = FindLeaf(grid, position, leaf) end
    if not leaf then
        return nil, 'OutsideMap'
    end

    if leaf.Label == 0 then
        return nil, 'SystemError'
    end

    if leaf.Label == -1 then
        return nil, 'Unpathable'
    end

    return leaf.Label, nil
end

--- Returns a table with all labels in the current iMAP cell. The keys represent the labels. The values represent the ratio of area it occupies in the cell
---@param layer NavLayers
---@param gx number
---@param gz number
---@return table<number, number>?
---@return ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable')?
-- @intent Returns the label-to-area-ratio map for 1-based iMAP grid cell (gx, gz) on layer, or (nil, errorReason).
-- @verify L2
-- @param gx : Int
-- @param gz : Int
function GetLabelsofIMAP(layer, gx, gz)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- check position argument
    local root = grid:FindRootGridspaceXZ(gx - 1, gz - 1)
    if not root then
        return nil, 'OutsideMap'
    end

    if not root.Labels then
        return nil, 'SystemError'
    end

    return root.Labels, nil
end

--- Returns a label that indicates to what sub-graph it belongs to. Unlike `GetLabel` this function does not try to find valid neighbors
---@see GetLabel
---@param layer NavLayers
---@param x number
---@param z number
---@return number?
---@return ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable')?
-- @intent Returns the exact terrain connected-component label at world (x, z) on layer without neighbor snapping, or (nil, errorReason).
-- @verify L2
-- @param x : Scalar
-- @param z : Scalar
function GetTerrainLabelXZ(layer, x, z)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- check position argument
    local leaf = grid:FindLeafXZ(x, z)
    if not leaf then
        return nil, 'OutsideMap'
    end

    if leaf.Label == 0 then
        return nil, 'SystemError'
    end

    if leaf.Label == -1 then
        return nil, 'Unpathable'
    end

    return leaf.Label, nil
end

--- Returns a label that indicates to what sub-graph it belongs to. Unlike `GetLabel` this function does not try to find valid neighbors
---@see GetLabel
---@param layer NavLayers
---@param position Vector
---@return number?
---@return ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable')?
-- @intent Returns the exact terrain connected-component label at 3D world position on layer via GetTerrainLabelXZ without neighbor snapping.
-- @verify L2
-- @param position : Pos3
function GetTerrainLabel(layer, position)
    return GetTerrainLabelXZ(layer, position[1], position[3])
end

---@param layer NavLayers
---@param position Vector
---@param distance number
---@param thresholdSize? number
---@param cache? Vector[]
---@return Vector[] | nil
---@return number | ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable' | 'NoData' | 'NoResults')?
-- @intent Collects NavSection centers within world distance of position that exist on layer into cache, returning (cache, count) or (nil, errorReason).
-- @verify L2
-- @param position : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
function GetPositionsInRadius(layer, position, distance, thresholdSize, cache)
    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    local gridAir = FindGrid('Air')
    if not gridAir then
        return nil, 'SystemError'
    end

    -- find surrounding points of interest
    local sections, count = FindSections(gridAir, position, distance, NavSectionCache)
    if not sections then
        local msg = count --[[@as string]]
        return nil, msg
    end

    -- try and use the cache
    local head = 1
    cache = cache or { }

    -- transform sections into positions
    for k = 1, count do
        local sectionCenter = sections[k].Center

        -- see if the section exists in the layer/grid that we're interested in
        if FindSection(grid, sectionCenter) then
            cache[head] = sectionCenter
            head = head + 1
        end
    end

    -- clear up remainder of the cache
    for k = head, TableGetn(cache) do
        cache[k] = nil
    end

    return cache, head - 1
end

---@param layer NavLayers
---@param position Vector
---@param distance number
---@param thresholdSize? number
---@param cache? Vector[]
---@return Vector[] | nil
---@return number | ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable' | 'NoData' | 'NoResults')?
-- @intent Collects NavLeaf surface positions strictly larger than (thresholdSize or 0) across sections within distance of position on layer into cache, returning (cache, count) or (nil, errorReason).
-- @verify L2
-- @param position : Pos3
-- @param distance : Scalar
-- @param thresholdSize : Scalar?
-- @requires distance >= 0
function GetDetailedPositionsInRadius(layer, position, distance, thresholdSize, cache)
    -- check layer argument
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    local gridAir = FindGrid('Air')
    if not gridAir then
        return nil, 'SystemError'
    end

    -- find surrounding points of interest
    local sections, count = FindSections(gridAir, position, distance, NavSectionCache)
    if not sections then
        local msg = count --[[@as string]]
        return nil, msg
    end

    -- try and use the cache
    local head = 1
    cache = cache or { }

    -- transform sections into positions
    for k = 1, count do
        local sectionCenter = sections[k].Center

        -- see if the section exists in the layer/grid that we're interested in
        local section = FindSection(grid, sectionCenter)
        if section then
            local minSize = thresholdSize or 0
            local leaves = section.Leaves
            for l = 1, TableGetn(leaves) do
                local leaf = leaves[l]
                if leaf.Size > minSize then
                    cache[head] = { leaf.px, GetSurfaceHeight(leaf.px, leaf.pz), leaf.pz }
                    head = head + 1
                end
            end
        end
    end

    -- clear up remainder of the cache
    for k = head, TableGetn(cache) do
        cache[k] = nil
    end

    return cache, head - 1
end

--- Returns the metadata of a label.
---@param id number
---@return NavLabelMetadata?
---@return ('NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'SystemError' | 'Unpathable' | 'NoData' )?
-- @intent Returns NavLabelMetadata for connected-component id when generated and valid, or (nil, errorReason).
-- @verify L2
-- @param id : Int
function GetLabelMetadata(id)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- check id argument
    if id == 0 then
        return nil, 'SystemError'
    end

    if id == -1 then
        return nil, 'Unpathable'
    end

    local meta = NavGenerator.NavLabels[id]
    if not meta then
        return nil, 'NoData'
    end

    return meta, nil
end

--- Computes a list of waypoints that represent random directions that we can navigate to
---@param layer NavLayers
---@param origin Vector
---@param distance number
---@param threshold? number  # legacy, unused
---@param cache? Vector[]
---@return Vector[] | nil
---@return number | ('NotGenerated' | 'OutsideMap' | 'NoResults' | 'InvalidLayer')
-- @intent Returns reachable NavSection perimeter waypoints farther than distance from origin on layer in cache, or (nil, 'NoResults'/error) when none lie beyond distance.
-- @verify L2
-- @param origin : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
function DirectionsFrom(layer, origin, distance, threshold, cache)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated'
    end

    -- sanity check on the grid
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer'
    end

    -- compute directions
    local sections, count = FindSections(grid, origin, distance, NavSectionCache)
    if not sections then
        local msg = count --[[@as string]]
        return nil, msg
    end

    -- try and use the cache for performance
    local head = 1
    cache = cache or { }

    -- only keep sections that are on the edge
    local ox = origin[1]
    local oz = origin[3]
    local ds = distance * distance
    for k = 1, count do

        local point = sections[k].Center
        local dx = ox - point[1]
        local dz = oz - point[3]

        if dx * dx + dz * dz > ds then
            cache[head] = point
            head = head + 1
        end
    end

    -- clear up remainder of the cache
    for k = head, TableGetn(cache) do
        cache[k] = nil
    end

    if head == 1 then
        return nil, 'NoResults'
    end

    return cache, head - 1
end

--- Computes a list of waypoints that represent random directions that we can navigate to
---@param layer NavLayers
---@param origin Vector
---@param distance number
---@param aibrain AIBrain
---@param threatFunc fun(aiBrain: AIBrain, position: Vector, radius: number) : number
---@param threatThreshold number
---@param threatRadius number
---@return Vector[] | nil
---@return number | ('NotGenerated' | 'OutsideMap' | 'NoResults' | 'InvalidLayer' | 'TooMuchThreat')
---@return BrainPositionThreat[]? # all locations with their threat that is at least the threat threshold
---@return number? # number of threat found
-- @intent Returns reachable NavSection waypoints within distance of origin on layer whose threatFunc score is below threatThreshold, or (nil, 'TooMuchThreat'/error, threats, threatCount).
-- @verify L2
-- @param origin : Pos3
-- @param distance : Scalar
-- @param threatThreshold : Scalar
-- @param threatRadius : Scalar
-- @requires distance >= 0
function DirectionsFromWithThreatThreshold(layer, origin, distance, aibrain, threatFunc, threatThreshold, threatRadius)
    -- check if generated
    if not NavGenerator.IsGenerated() then
        return nil, 'NotGenerated', nil, nil
    end

    -- sanity check on the grid
    local grid = FindGrid(layer)
    if not grid then
        return nil, 'InvalidLayer', nil, nil
    end

    -- compute directions
    local sections, count = FindSections(grid, origin, distance, NavSectionCache)
    if not sections then
        local msg = count --[[@as string]]
        return nil, msg, nil, nil
    end

    ---@type BrainPositionThreat[]
    local threats = { }
    local tHead = 1

    ---@type Vector[]
    local points = { }
    local head = 1

    for k = 1, count do
        local point = sections[k].Center
        local threat = threatFunc(aibrain, point, threatRadius)
        if threat < threatThreshold then
            points[head] = point
            head = head + 1
        else
            threats[tHead] = { point[1], point[3], threat }
            tHead = tHead + 1
        end
    end

    -- clear out remaining points
    if head == 1 then
        return nil, 'TooMuchThreat', threats, tHead - 1
    end

    return points, head - 1, threats, tHead - 1
end

--- Computes a waypoint that represents a random direction that we can navigate to
---@param layer NavLayers
---@param origin Vector
---@param distance number
---@return Vector | nil
---@return ('NotGenerated' | 'OutsideMap' | 'NoResults')?
-- @intent Picks a uniformly random reachable perimeter waypoint at distance from origin on layer via DirectionsFrom, or returns (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
function RandomDirectionFrom(layer, origin, distance)
    -- TODO: use a cache as we're not interested in all the positions
    local positions, count = DirectionsFrom(layer, origin, distance)

    if not positions then
        local msg = count --[[@as ('NotGenerated' | 'OutsideMap' | 'NoResults')]]
        return nil, msg
    end

    local total = count --[[@as number]]
    return positions[Random(1, total)]
end

--- Computes a waypoint that represents a retreat direction that is a valid location to path to
---@param layer NavLayers
---@param origin Vector
---@param threat Vector
---@param distance number
---@return Vector | nil
---@return ('NotGenerated' | 'OutsideMap' | 'NoResults')?
-- @intent Selects the reachable perimeter waypoint at distance from origin on layer minimizing dot-product alignment with the vector toward threat (guarding zero-length norms), or returns (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param threat : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
function RetreatDirectionFrom(layer, origin, threat, distance)
    -- TODO: use a cache as we're not interested in all the positions
    local positions, count = DirectionsFrom(layer, origin, distance)

    if not positions then
        local msg = count --[[@as ('NotGenerated' | 'OutsideMap' | 'NoResults')]]
        return nil, msg
    end

    -- find best retreat direction
    local ox = origin[1]
    local oz = origin[3]

    local tx = threat[1] - ox
    local tz = threat[3] - oz

    local dThreat = MathSqrt(tx * tx + tz * tz)
    if dThreat > 0 then
        local dt = 1 / dThreat
        tx = tx * dt
        tz = tz * dt
    end

    local lowest = 1000
    local result = positions[1]

    for k, position in positions do
        local px = position[1]
        local pz = position[3]

        local dx = px - ox
        local dz = pz - oz

        local d = MathSqrt(dx * dx + dz * dz)
        if d > 0 then
            local di = 1 / d

            local nx = di * dx
            local nz = di * dz

            local radians = nx * tx + nz * tz
            if radians < lowest then
                lowest = radians
                result = position
            end
        end
    end

    return result
end

--- Computes a waypoint that represents the direction towards a destination
---@param layer NavLayers
---@param origin Vector
---@param destination Vector
---@return Vector?
---@return ('SystemError' | 'NotGenerated' | 'InvalidLayer' | 'OutsideMap' | 'OriginOutsideMap' | 'OriginUnpathable' | 'DestinationOutsideMap' | 'DestinationUnpathable' | 'Unpathable') | number
-- @intent Computes a surface waypoint at arc-length distance along PathTo(layer, origin, destination) (returning destination when shorter than distance, guarding zero-length segments), or (nil, errorReason).
-- @verify L2
-- @param origin : Pos3
-- @param destination : Pos3
-- @param distance : Scalar
-- @requires distance >= 0
function DirectionTo(layer, origin, destination, distance)
    local path, count, length = PathTo(layer, origin, destination)

    if not path then
        return nil, count
    end

    -- too close to the destination
    if length < distance then
        return destination, length
    end

    -- try to match the distance that we intend to move
    local toTravel = distance
    local curr = origin
    for k = 1, count do
        local next = path[k]
        local dx = curr[1] - next[1]
        local dz = curr[3] - next[3]
        local d = MathSqrt(dx * dx + dz * dz)

        if toTravel > d then
            toTravel = toTravel - d
        else
            local factor = (d > 0) and (toTravel / d) or 0
            local px = (1 - factor) * curr[1] + (factor) * next[1]
            local pz = (1 - factor) * curr[3] + (factor) * next[3]
            return {
                px,
                GetSurfaceHeight(px, pz),
                pz
            }, distance
        end

        curr = next
    end

    -- fallback that should never happen
    return destination, distance
end

--- Returns true when the origin is in the playable area
---@param origin Vector
---@param offset number | nil
---@return boolean
-- @intent Returns true iff 3D world position origin lies within PlayableRect (falling back to ScenarioInfo.size) shrunk inward by optional offset.
-- @verify L2
-- @param origin : Pos3
-- @param offset : Scalar?
function IsInPlayableArea(origin, offset)
    offset = offset or 0

    -- determine playable area
    local playableArea = ScenarioInfo.MapData and ScenarioInfo.MapData.PlayableRect
    local tlx, tlz, brx, brz
    if playableArea then
        tlx = playableArea[1]
        tlz = playableArea[2]
        brx = playableArea[3]
        brz = playableArea[4]
    else
        tlx = 0
        tlz = 0
        brx = ScenarioInfo.size[1]
        brz = ScenarioInfo.size[2]
    end

    -- take into account offset
    tlx = tlx + offset
    tlz = tlz + offset
    brx = brx - offset
    brz = brz - offset

    local x = origin[1]
    local z = origin[3]

    return (tlx <= x and brx >= x) and (tlz <= z and brz >= z)
end

--- Returns true when the origin is in the buildable area
---@param origin Vector
---@return boolean
-- @intent Returns true iff 3D world position origin lies at least 8 oGrids inside the playable area via IsInPlayableArea(origin, 8).
-- @verify L2
-- @param origin : Pos3
function IsInBuildableArea(origin)
    return IsInPlayableArea(origin, 8)
end

