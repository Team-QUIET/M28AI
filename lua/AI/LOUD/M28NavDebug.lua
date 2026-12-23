--**********************************************************************************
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
--**********************************************************************************

local Shared = import('/mods/M28AI/lua/AI/LOUD/M28SharedNavGenerator.lua')
local NavGenerator = import('/mods/M28AI/lua/AI/LOUD/M28NavGenerator.lua') --import("/lua/sim/navgenerator.lua")
local M28Utilities = import('/mods/M28AI/lua/AI/M28Utilities.lua')
local NavUtils = M28Utilities.NavUtils --import('/mods/M28AI/lua/AI/LOUD/M28NavUtils.lua') --import("/lua/sim/navutils.lua")

local Debug = false
local ScanningThread
local Scan
-- @intent Enables navigation mesh debug rendering in NavUtils and lazily starts the ScanningThread loop if not already running.
function EnableDebugging()
    NavUtils.EnableDebugging()
    Debug = true
    if not ScanningThread and Scan then
        ScanningThread = ForkThread(Scan)
    end
end

-- @intent Disables navigation mesh debug rendering in NavUtils and terminates any active ScanningThread.
function DisableDebugging()
    NavUtils.DisableDebugging()
    Debug = false
    if ScanningThread then
        KillThread(ScanningThread)
        ScanningThread = nil
    end
end

local ScanState = {
    LandLayer = false,
    AirLayer = false,
    WaterLayer = false,
    HoverLayer = false,
    AmphibiousLayer = false,

    LandLabels = false,
    AirLabels = false,
    WaterLabels = false,
    HoverLabels = false,
    AmphibiousLabels = false,
}

-- @intent Toggles debug grid-layer rendering for data.Layer and clears the mutually exclusive label-overlay flag for that layer.
function ToggleScanLayer(data)
    local keyLayer = string.format('%sLayer', data.Layer)
    local keyLabels = string.format('%sLabels', data.Layer)
    ScanState[keyLayer] = not ScanState[keyLayer]
    ScanState[keyLabels] = false
end

-- @intent Toggles debug label-overlay rendering for data.Layer and clears the mutually exclusive grid-layer flag for that layer.
function ToggleScanLabels(data)
    local keyLayer = string.format('%sLayer', data.Layer)
    local keyLabels = string.format('%sLabels', data.Layer)
    ScanState[keyLabels] = not ScanState[keyLabels]
    ScanState[keyLayer] = false
end

-- @intent Publishes NavGenerator.NavLayerData to Sync.NavLayerData for debug UI display.
function StatisticsToUI()
    Sync.NavLayerData = NavGenerator.NavLayerData
end

---@type NavDebugCanPathToState
local CanPathToState = {}

-- @intent Stores UI debug query parameters for the CanPathTo overlay preview.
function CanPathTo(data)
    CanPathToState = data
end

---@type NavDebugPathToState
local PathToState = {}

-- @intent Stores UI debug query parameters for the DetailedPathTo overlay preview.
function PathTo(data)
    PathToState = data
end

---@type NavDebugPathToStateWithThreatThreshold
local PathToWithThreatThresholdState = {}

-- @intent Stores UI debug query parameters for the threat-threshold pathfinding overlay preview.
function PathToWithThreatThreshold(data)
    PathToWithThreatThresholdState = data
end

---@type NavDebugGetLabelState
local GetLabelState = {}

-- @intent Stores UI debug query parameters for the GetLabel overlay preview.
function GetLabel(data)
    GetLabelState = data
end

---@param data NavDebugGetLabelMetadataState
---@return unknown
-- @intent Looks up navigation label metadata for data.Id via NavUtils.GetLabelMetadata and publishes the area, layer, and resource counts to Sync.NavDebugGetLabelMetadata.
function GetLabelMeta(data)
    local content, msg = NavUtils.GetLabelMetadata(data.Id)

    if content then
        Sync.NavDebugGetLabelMetadata = {
            data = {
                Area = content.Area,
                Layer = content.Layer,
                NumberOfExtractors = content.NumberOfExtractors,
                NumberOfHydrocarbons = content.NumberOfHydrocarbons,
            },
            msg = msg
        }
    else
        Sync.NavDebugGetLabelMetadata = {
            data = nil,
            msg = msg,
        }
    end
end

---comment
---@param mouse Vector
---@param layer NavLayers
-- @intent Draws the navmesh leaf under world position mouse for layer (green/layer color with neighbors when Label >= 0, red when unpathable -1); safely no-ops if mouse or navGrid is nil.
-- @verify L2
-- @param mouse : Pos3?
-- @param layer : String
function ScanOver(mouse, layer)
    if mouse then
        ---@type NavGrid
        local navGrid = NavGenerator.NavGrids[layer]
        if not navGrid then return end
        local over = navGrid:FindLeaf(mouse)
        if over then
            if over.Label and over.Label >= 0 then
                local color = Shared.LayerColors[navGrid.Layer]
                local size = over.Size
                local h = 0.5 * size
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.1)
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.15)
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.2)

                for k = 1, table.getn(over) do
                    local neighbor = NavGenerator.NavLeaves[over[k]]
                    local size = neighbor.Size
                    local h = 0.5 * size
                    NavGenerator.DrawSquare(neighbor.px - h, neighbor.pz - h, size, color, 0.1)
                end
            else
                local color = 'ff0000'
                local size = over.Size
                local h = 0.5 * size
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.1)
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.15)
                NavGenerator.DrawSquare(over.px - h, over.pz - h, size, color, 0.2)
            end
        end

        -- local points, n = NavUtils.DirectionsFrom(layer, mouse, 45)
        -- if points then
        --     for k = 1, n do
        --         DrawCircle(points[k], 5, 'ffffff')
        --     end
        -- end
    end
end

--- Scans and draws the navigational mesh, is controllable by the UI for debugging purposes
-- @intent Coroutine started lazily by EnableDebugging that renders active nav layers, label overlays, CanPathTo/PathTo/threat-path previews, and cursor hover inspection every 2 ticks while Debug is true.
Scan = function()
    while true do
        if Debug then
            -- re-import it to catch disk ejections
            local NavGenerator = import('/mods/M28AI/lua/AI/LOUD/M28NavGenerator.lua')

            -- we can only work with it once it is finished generating
            if NavGenerator.IsGenerated() then

                local mouse = nil
                if rawget(_G, 'GetMouseWorldPos') then
                    mouse = GetMouseWorldPos()
                end

                if ScanState.LandLayer then
                    local layer = 'Land'
                    NavGenerator.NavGrids[layer]:Draw()
                    ScanOver(mouse, layer)
                end

                if ScanState.HoverLayer then
                    local layer = 'Hover'
                    NavGenerator.NavGrids[layer]:Draw()
                    ScanOver(mouse, layer)
                end

                if ScanState.WaterLayer then
                    local layer = 'Water'
                    NavGenerator.NavGrids[layer]:Draw()
                    ScanOver(mouse, layer)
                end

                if ScanState.AmphibiousLayer then
                    local layer = 'Amphibious'
                    NavGenerator.NavGrids[layer]:Draw()
                    ScanOver(mouse, layer)
                end

                if ScanState.AirLayer then
                    local layer = 'Air'
                    NavGenerator.NavGrids[layer]:Draw()
                    ScanOver(mouse, layer)
                end

                if ScanState.LandLabels then
                    NavGenerator.NavGrids['Land']:DrawLabels()
                end

                if ScanState.HoverLabels then
                    NavGenerator.NavGrids['Hover']:DrawLabels()
                end

                if ScanState.WaterLabels then
                    NavGenerator.NavGrids['Water']:DrawLabels()
                end

                if ScanState.AmphibiousLabels then
                    NavGenerator.NavGrids['Amphibious']:DrawLabels()
                end

                if ScanState.AirLabels then
                    NavGenerator.NavGrids['Air']:DrawLabels()
                end

                if CanPathToState.Origin then
                    DrawCircle(CanPathToState.Origin, 3.9, '000000')
                    DrawCircle(CanPathToState.Origin, 4, Shared.LayerColors[CanPathToState.Layer] or 'ffffff')
                    DrawCircle(CanPathToState.Origin, 4.1, '000000')
                end

                if CanPathToState.Destination then
                    DrawCircle(CanPathToState.Destination, 3.9, '000000')
                    DrawCircle(CanPathToState.Destination, 4, Shared.LayerColors[CanPathToState.Layer] or 'ffffff')
                    DrawCircle(CanPathToState.Destination, 4.1, '000000')
                end

                if CanPathToState.Origin and CanPathToState.Destination and CanPathToState.Layer then
                    local ok, msg = NavUtils.CanPathTo(CanPathToState.Layer, CanPathToState.Origin,
                            CanPathToState.Destination)

                    if ok then
                        DrawLinePop(CanPathToState.Origin, CanPathToState.Destination, 'ffffff')
                    else
                        DrawLinePop(CanPathToState.Origin, CanPathToState.Destination, 'ff0000')
                    end

                    Sync.NavCanPathToDebug = {
                        Ok = ok,
                        Msg = msg
                    }
                end

                if PathToState.Origin then
                    DrawCircle(PathToState.Origin, 3.9, '000000')
                    DrawCircle(PathToState.Origin, 4, Shared.LayerColors[PathToState.Layer] or 'ffffff')
                    DrawCircle(PathToState.Origin, 4.1, '000000')
                end

                if PathToState.Destination then
                    DrawCircle(PathToState.Destination, 3.9, '000000')
                    DrawCircle(PathToState.Destination, 4, Shared.LayerColors[PathToState.Layer] or 'ffffff')
                    DrawCircle(PathToState.Destination, 4.1, '000000')
                end

                if PathToState.Origin and PathToState.Destination then
                    local path, n, label = NavUtils.DetailedPathTo(PathToState.Layer, PathToState.Origin, PathToState.Destination)

                    if not path then
                        DrawLinePop(PathToState.Origin, PathToState.Destination, 'ff0000')
                    else
                        if n >= 2 then
                            local last = path[1]
                            for k = 2, n do
                                DrawLinePop(last, path[k], 'ff0000')
                                last = path[k]
                            end
                        end
                    end
                end

                if PathToWithThreatThresholdState.Origin then
                    DrawCircle(PathToWithThreatThresholdState.Origin, 3.9, '000000')
                    DrawCircle(PathToWithThreatThresholdState.Origin, 4,
                            Shared.LayerColors[PathToWithThreatThresholdState.Layer] or 'ffffff')
                    DrawCircle(PathToWithThreatThresholdState.Origin, 4.1, '000000')
                end

                if PathToWithThreatThresholdState.Destination then
                    DrawCircle(PathToWithThreatThresholdState.Destination, 3.9, '000000')
                    DrawCircle(PathToWithThreatThresholdState.Destination, 4,
                            Shared.LayerColors[PathToWithThreatThresholdState.Layer] or 'ffffff')
                    DrawCircle(PathToWithThreatThresholdState.Destination, 4.1, '000000')
                end

                if PathToWithThreatThresholdState.Origin and
                        PathToWithThreatThresholdState.Destination and
                        PathToWithThreatThresholdState.Layer and
                        PathToWithThreatThresholdState.Radius and
                        PathToWithThreatThresholdState.ThreatFunctionName and
                        PathToWithThreatThresholdState.Threshold and
                        PathToWithThreatThresholdState.Army
                then
                    local path, pn, distance, threats, tn = NavUtils.PathToWithThreatThreshold(
                            PathToWithThreatThresholdState.Layer,
                            PathToWithThreatThresholdState.Origin,
                            PathToWithThreatThresholdState.Destination,
                            ArmyBrains[PathToWithThreatThresholdState.Army],
                            NavUtils.ThreatFunctions[PathToWithThreatThresholdState.ThreatFunctionName],
                            PathToWithThreatThresholdState.Threshold,
                            PathToWithThreatThresholdState.Radius
                    )

                    if threats then
                        local position = { 0, 0, 0 }
                        for k = 1, tn do
                            local threat = threats[k]
                            local tx = threat[1]
                            local tz = threat[2]
                            local t = threat[3]

                            position[1] = tx
                            position[3] = tz
                            position[2] = GetSurfaceHeight(tx, tz)
                            DrawCircle(position, math.sqrt(t), 'ff0000')
                        end
                    end

                    if not path then
                        DrawLinePop(PathToWithThreatThresholdState.Origin, PathToWithThreatThresholdState.Destination,
                                'ff0000')
                    else
                        if pn >= 2 then
                            local last = path[1]
                            for k = 2, pn do
                                DrawLinePop(last, path[k], 'ff0000')
                                last = path[k]
                            end
                        end
                    end
                end

                if GetLabelState.Position then
                    local label, msg = NavUtils.GetLabel(GetLabelState.Layer, GetLabelState.Position)
                    if label then
                        local color = Shared.LabelToColor(label) or 'ffffff'
                        DrawCircle(GetLabelState.Position, 3.9, color)
                        DrawCircle(GetLabelState.Position, 4.0, color)
                        DrawCircle(GetLabelState.Position, 4.1, color)
                    else
                        DrawCircle(GetLabelState.Position, 3.9, '000000')
                        DrawCircle(GetLabelState.Position, 4.0, 'ffffff')
                        DrawCircle(GetLabelState.Position, 4.1, '000000')
                    end

                    Sync.NavDebugGetLabel = {
                        Label = label,
                        Msg = msg
                    }
                end
            end
        end

        WaitTicks(2)
    end
end

--- Called by the module manager when this module is dirty due to a disk change
-- @intent Module hot-reload teardown hook that destroys and clears ScanningThread when M28NavDebug is marked dirty.
function __moduleinfo.OnDirty()
    if ScanningThread then
        ScanningThread:Destroy()
        ScanningThread = nil
    end
end
