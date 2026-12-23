
local M28Map = import('/mods/M28AI/lua/AI/M28Map.lua')

--Approach of hooking to get around adaptive map issues is based on Softels DilliDalli AI - alternative is using CanBuildStructureAt to check, but that runs into issues if the resource point has reclaim on it
local M28OldCreateResourceDeposit = CreateResourceDeposit
local M28Events = import('/mods/M28AI/lua/AI/M28Events.lua')

-- @intent Chains CreateResourceDeposit and forks M28Map.RecordResourcePoint so M28AI captures dynamically spawned adaptive-map mass/hydrocarbon deposits.
CreateResourceDeposit = function(t,x,y,z,size)
    M28OldCreateResourceDeposit(t,x,y,z,size)
    ForkThread(M28Map.RecordResourcePoint,t,x,y,z,size)
end

--Put anything we want to only run once (not once per aiBrain) below
local M28BeginSession = BeginSession
-- @intent Chains BeginSession and invokes M28Events.OnGameStart() once per match to trigger global M28AI initialization.
function BeginSession()
    M28BeginSession()
    M28Events.OnGameStart()
end

local M28OldOnCreateArmyBrain = OnCreateArmyBrain
-- @intent Chains OnCreateArmyBrain and, for safely guarded human armies in ScenarioInfo.ArmySetup, records the latest check time and forks M28Events.OnCreateBrain(..., true).
OnCreateArmyBrain = function(index, brain, name, nickname)
    M28OldOnCreateArmyBrain(index, brain, name, nickname)
    local tSetup = ScenarioInfo.ArmySetup and name and ScenarioInfo.ArmySetup[name]
    if tSetup and tSetup.Human then
        local M28Overseer = import('/mods/M28AI/lua/AI/M28Overseer.lua')
        M28Overseer.iTimeOfLatestBrainToCheckForM28Logic = GetGameTimeSeconds()
        ForkThread(import('/mods/M28AI/lua/AI/M28Events.lua').OnCreateBrain, brain, name, true)
    end
end