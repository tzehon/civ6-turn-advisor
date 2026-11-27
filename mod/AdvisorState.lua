-- Player-facing UI queries only. This module never issues an operation or command.
local function quoted(s)
  return '"' .. s:gsub('[%z\1-\31\\"]',function(c)
    return string.format("\\u%04x",string.byte(c))
  end) .. '"'
end
local function array()
  return setmetatable({}, {__advisorArray=true})
end
function AdvisorJSON(v)
  local t=type(v)
  if t=="string" then return quoted(v) end
  if t=="number" or t=="boolean" then return tostring(v) end
  if t~="table" then return "null" end
  local items={}
  if getmetatable(v) and getmetatable(v).__advisorArray then
    for _,x in ipairs(v) do table.insert(items,AdvisorJSON(x)) end
    return "["..table.concat(items,",").."]"
  end
  for k,x in pairs(v) do table.insert(items,quoted(k)..":"..AdvisorJSON(x)) end
  table.sort(items)
  return "{"..table.concat(items,",").."}"
end
local function tile(x,y) return "("..x..", "..y..")" end
local function add(s,id,category,title,fact,x,y,order)
  table.insert(s.choices,{id=id,category=category,title=title,fact=fact,x=x,y=y,order=order})
end
local function tileFacts(p,player,vis)
  local parts={Locale.Lookup(GameInfo.Terrains[p:GetTerrainType()].Name)}
  if p:IsFreshWater() then table.insert(parts,"fresh water") end
  if p:IsCoastalLand() then table.insert(parts,"coastal") end
  if p:IsHills() then table.insert(parts,"hills") end
  local resource=GameInfo.Resources[p:GetResourceType()]
  if resource and player:GetResources():IsResourceVisible(resource.Hash) then table.insert(parts,Locale.Lookup(resource.Name)) end
  local feature=GameInfo.Features[p:GetFeatureType()]
  if feature then table.insert(parts,Locale.Lookup(feature.Name)) end
  table.insert(parts,p:GetYield(YieldTypes.YIELD_FOOD).." food, "..p:GetYield(YieldTypes.YIELD_PRODUCTION).." production")
  local frontier=0
  for d=0,5 do
    local adjacent=Map.GetAdjacentPlot(p:GetX(),p:GetY(),d)
    if adjacent and not vis:IsRevealed(adjacent:GetX(),adjacent:GetY()) then frontier=frontier+1 end
  end
  if frontier>0 then table.insert(parts,frontier.." adjacent unexplored hexes") end
  return table.concat(parts,", ")
end
local function occupied(p,vis)
  for _,other in ipairs(Units.GetUnitsInPlotLayerID(p:GetX(),p:GetY(),MapLayers.ANY) or {}) do
    if vis:IsUnitVisible(other) then return true end
  end
  return false
end
local function builds(s,c)
  local q=c:GetBuildQueue()
  local name=Locale.Lookup(c:GetName())
  local current=q:GetCurrentProductionTypeHash()
  local city={name=name,id=c:GetID(),population=c:GetPopulation(),capital=c:IsCapital(),x=c:GetX(),y=c:GetY(),queue="Idle"}
  table.insert(s.cities,city)
  local vis=PlayersVisibility[s.player]
  city.tiles=array()
  for _,idx in ipairs(Map.GetCityPlots():GetPurchasedPlots(c) or {}) do
    local plot=Map.GetPlotByIndex(idx)
    if vis:IsVisible(plot:GetX(),plot:GetY()) then
      table.insert(city.tiles,tile(plot:GetX(),plot:GetY()).." "..tileFacts(plot,Players[s.player],vis))
    end
  end
  if c.GetCulturalIdentity then city.loyalty=c:GetCulturalIdentity():GetLoyalty(); city.loyaltyPerTurn=c:GetCulturalIdentity():GetLoyaltyPerTurn() end
  for _,group in ipairs({"Units","Buildings","Districts","Projects"}) do
    for row in GameInfo[group]() do
      local title=Locale.Lookup(row.Name)
      local key="build/"..city.id.."/"..row.Hash
      local subject=row.Hash
      if group=="Units" then subject={UnitType=row.Hash,MilitaryFormationType=MilitaryFormationTypes.STANDARD_MILITARY_FORMATION} end
      local build={group=group,hash=row.Hash,city=city.id,name=title}
      if row.Hash==current then
        build.keep=true
        city.queue=title
        add(s,key,"production","Continue "..title.." in "..name,q:GetTurnsLeft().." turns remaining in the current queue.",city.x,city.y,build)
      elseif not row.MustPurchase and not row.InternalOnly and q:CanProduce(subject,true) and q:CanProduce(subject,false) then
        local turns=q:GetTurnsLeft(row.Hash)
        local fact=name.." has "..city.population.." population. Build time: "..turns.." turns."
        if group=="Districts" or (group=="Buildings" and row.IsWonder) then
          local param=group=="Districts" and CityOperationTypes.PARAM_DISTRICT_TYPE or CityOperationTypes.PARAM_BUILDING_TYPE
          local targets=CityManager.GetOperationTargets(c,CityOperationTypes.BUILD,{[param]=row.Hash})
          for _,idx in ipairs(targets and targets[CityOperationResults.PLOTS] or {}) do
            local p=Map.GetPlotByIndex(idx)
            if p and p:GetOwner()==s.player then
              add(s,key.."/"..idx,"placement","Place "..title.." in "..name.." at "..tile(p:GetX(),p:GetY()),fact,p:GetX(),p:GetY(),build)
            end
          end
        else
          add(s,key,"production","Build "..title.." in "..name,fact,city.x,city.y,build)
        end
      end
    end
  end
end
local function direction(x,y,dx,dy)
  local n=Map.GetPlotDistance(x,y,dx,dy)
  for _,dir in ipairs({"NORTHEAST","EAST","SOUTHEAST","SOUTHWEST","WEST","NORTHWEST"}) do
    local q=Map.GetAdjacentPlot(x,y,DirectionTypes["DIRECTION_"..dir])
    if q and q:GetX()==dx and q:GetY()==dy then return "one tile "..dir:lower() end
  end
  return n.." tiles away"
end
local function landmark(s,x,y)
  local best,dist
  for _,c in ipairs(s.cities) do
    local d=Map.GetPlotDistance(c.x,c.y,x,y)
    if not dist or d<dist then best,dist=c,d end
  end
  if best and dist==0 then return "in "..best.name end
  if best and dist==1 then return direction(best.x,best.y,x,y).." of "..best.name end
  if best then return dist.." tiles from "..best.name end
  return "on "..Locale.Lookup(GameInfo.Terrains[Map.GetPlot(x,y):GetTerrainType()].Name)
end
local function unitChoices(s,u,vis,name)
  local row=GameInfo.Units[u:GetUnitType()]
  local x,y=u:GetX(),u:GetY()
  local here=tile(x,y)
  local origin=landmark(s,x,y)
  local first=#s.choices+1
  local moves=u:GetMovesRemaining()
  table.insert(s.units,{name=name,x=x,y=y,moves=moves,health=100-u:GetDamage(),charges=u:GetBuildCharges()})
  if moves<=0 then return end
  local key="unit/"..u:GetID().."/"
  local fact=name.." is "..origin.." with "..moves.." movement remaining."
  if UnitManager.CanStartOperation(u,UnitOperationTypes.FOUND_CITY,nil,false) then
    add(s,key.."settle","settlement","Found a city here with "..name,fact.." Current site: "..tileFacts(Map.GetPlot(x,y),Players[s.player],vis),x,y)
  end
  if u:GetBuildCharges()>0 then
    local args={[UnitOperationTypes.PARAM_X]=x,[UnitOperationTypes.PARAM_Y]=y}
    local valid,results=UnitManager.CanStartOperation(u,UnitOperationTypes.BUILD_IMPROVEMENT,nil,args,true)
    for _,id in ipairs(valid and results and results[UnitOperationResults.IMPROVEMENTS] or {}) do
      args[UnitOperationTypes.PARAM_IMPROVEMENT_TYPE]=id
      if UnitManager.CanStartOperation(u,UnitOperationTypes.BUILD_IMPROVEMENT,nil,args,true) then
        add(s,key.."improve/"..id,"improvement","Build "..Locale.Lookup(GameInfo.Improvements[id].Name).." with "..name,u:GetBuildCharges().." builder charges remain.",x,y,{improvement=GameInfo.Improvements[id].Hash})
      end
    end
  end
  local canMove=not row.Spy and not row.MakeTradeRoute and not u:HasMovedIntoZOC()
  for _,idx in ipairs(canMove and UnitManager.GetReachableMovement(u) or {}) do
    local p=Map.GetPlotByIndex(idx)
    local dx,dy=p:GetX(),p:GetY()
    if (dx~=x or dy~=y) and vis:IsVisible(dx,dy) and not occupied(p,vis) then
      local owner=p:GetOwner()
      local params={[UnitOperationTypes.PARAM_X]=dx,[UnitOperationTypes.PARAM_Y]=dy}
      if (owner<0 or owner==s.player) and UnitManager.CanStartOperation(u,UnitOperationTypes.MOVE_TO,nil,params) then
        local terrain=tileFacts(p,Players[s.player],vis)
        add(s,key.."move/"..idx,"move","Move "..name.." to "..Locale.Lookup(GameInfo.Terrains[p:GetTerrainType()].Name).." "..direction(x,y,dx,dy),fact.." Visible "..terrain..".",dx,dy)
      end
    end
  end
  for i=first,#s.choices do
    local c=s.choices[i]
    c.unitID=u:GetID()
    c.unitLabel=name
    c.startX,c.startY=x,y
    c.origin=origin
    c.targetLabel=c.category=="settlement" and "Found city here" or (c.category=="improvement" and "Improve here" or "Move here")
  end
end
local function research(s,player)
  local tech,culture=player:GetTechs(),player:GetCulture()
  for _,isTech in ipairs({true,false}) do
    local group=isTech and "Technologies" or "Civics"
    local current=isTech and tech:GetResearchingTech() or culture:GetProgressingCivic()
    for row in GameInfo[group]() do
      local legal=(isTech and tech:CanResearch(row.Index)) or (not isTech and culture:CanProgress(row.Index))
      if current==row.Index then
        if isTech then s.research=Locale.Lookup(row.Name) else s.civic=Locale.Lookup(row.Name) end
      end
      if legal then
        local title=Locale.Lookup(row.Name)
        local prefix=current==row.Index and "Continue " or (isTech and "Research " or "Pursue ")
        local boosted=(isTech and tech:HasBoostBeenTriggered(row.Index)) or (not isTech and culture:HasBoostBeenTriggered(row.Index))
        add(s,group.."/"..row.Index,group,prefix..title,(current==-1 and "No selection. " or "")..(boosted and "Boost triggered." or "Boost has not triggered."),nil,nil,{hash=row.Hash,name=title,keep=current==row.Index})
      end
    end
  end
end
local function rivals(s,p,vis)
  local dip=p:GetDiplomacy()
  for _,id in ipairs(PlayerManager.GetAliveMajorIDs()) do
    if id~=s.player and dip:HasMet(id) then
      local name=Locale.Lookup(PlayerConfigurations[id]:GetCivilizationDescription())
      table.insert(s.contacts,{civilization=name,atWar=dip:IsAtWarWith(id)})
      for _,key in ipairs({"DIPLOACTION_DIPLOMATIC_DELEGATION","DIPLOACTION_RESIDENT_EMBASSY","DIPLOACTION_DECLARE_FRIENDSHIP"}) do
        local action=GameInfo.DiplomaticActions[key]
        if action then
          local ok,result=dip:IsDiplomaticActionValid(key,id,true)
          local cost=dip:GetDiplomaticActionCost(key)
          if ok and (not result or not result.FailureReasons or #result.FailureReasons==0) and cost<=s.gold then
            add(s,"diplo/"..id.."/"..key,"diplomacy",Locale.Lookup(action.Name).." — "..name,"Current cost is "..cost.." gold; treasury "..s.gold..".",nil,nil,{other=id,action=key})
          end
        end
      end
    end
  end
  -- Inspect only currently visible plots, then apply the game's per-unit visibility test.
  local w,h=Map.GetGridSize()
  for idx=0,w*h-1 do
    local plot=Map.GetPlotByIndex(idx)
    local x,y=plot:GetX(),plot:GetY()
    if vis:IsVisible(x,y) then
      for _,u in ipairs(Units.GetUnitsInPlotLayerID(x,y,MapLayers.ANY) or {}) do
        if u:GetOwner()~=s.player and vis:IsUnitVisible(u) then
          local owner=PlayerConfigurations[u:GetOwner()]
          table.insert(s.sightings,{turn=s.turn,unitID=u:GetID(),x=x,y=y,owner=Locale.Lookup(owner:GetCivilizationDescription()),unit=Locale.Lookup(GameInfo.Units[u:GetUnitType()].Name)})
        end
      end
    end
  end
end
function AdvisorCapture()
  local id=Game.GetLocalPlayer()
  if id<0 or GameConfiguration.IsAnyMultiplayer() then return nil end
  local p=Players[id]
  if not p or not p:IsTurnActive() then return nil end
  local cfg=PlayerConfigurations[id]
  local civ=cfg:GetCivilizationTypeName()
  local seed=GameConfiguration.GetValue("GAME_SYNC_RANDOM_SEED")
  local mapSeed=MapConfiguration.GetValue("RANDOM_SEED")
  assert(seed~=nil,"Game seed unavailable")
  local speed=GameInfo.GameSpeeds[GameConfiguration.GetGameSpeedType()]
  local diff=GameInfo.Difficulties[cfg:GetHandicapTypeID()]
  local s={campaign=table.concat({civ,seed,tostring(mapSeed),id,GameConfiguration.GetRuleSet()},"/"),
    player=id,turn=Game.GetCurrentGameTurn(),civilization=civ,leader=cfg:GetLeaderTypeName(),ruleset=GameConfiguration.GetRuleSet(),
    speed=speed.GameSpeedType,difficulty=diff.DifficultyType,gold=p:GetTreasury():GetGoldBalance(),
    choices=array(),cities=array(),units=array(),contacts=array(),sightings=array(),coverage=array(),abilities=array()}
  for _,kind in ipairs({"Civilization","Leader"}) do
    for link in GameInfo[kind.."Traits"]() do
      if link[kind.."Type"]==(kind=="Civilization" and civ or s.leader) then
        local trait=GameInfo.Traits[link.TraitType]
        if trait and trait.Description then table.insert(s.abilities,Locale.Lookup(trait.Description)) end
      end
    end
  end
  if p.GetFavor then s.diplomaticFavor=p:GetFavor() end
  local vis=PlayersVisibility[id]
  local function section(name,fn,...)
    local ok,err=pcall(fn,...)
    if not ok then table.insert(s.coverage,name..": "..tostring(err)) end
  end
  for _,c in p:GetCities():Members() do section("production",builds,s,c) end
  local units,counts,seen={},{},{}
  for _,u in p:GetUnits():Members() do
    local name=Locale.Lookup(u:GetName())
    counts[name]=(counts[name] or 0)+1
    table.insert(units,{unit=u,name=name})
  end
  table.sort(units,function(a,b) return a.unit:GetID()<b.unit:GetID() end)
  for _,entry in ipairs(units) do
    local name=entry.name
    seen[name]=(seen[name] or 0)+1
    local label=counts[name]>1 and (name.." "..seen[name]) or name
    section("unit",unitChoices,s,entry.unit,vis,label)
  end
  section("research",research,s,p)
  section("diplomacy and sightings",rivals,s,p,vis)
  local blocker=NotificationManager.GetFirstEndTurnBlocking(id)
  local ranged=NotificationManager.FindType(NotificationTypes.CITY_RANGE_ATTACK,id)
  if blocker==EndTurnBlockingTypes.NO_ENDTURN_BLOCKING and not p:GetUnits():GetFirstReadyUnit() and (not ranged or ranged:IsDismissed()) then
    add(s,"end","turn","End turn "..s.turn,"No turn-blocking choice, ready unit or pending city strike.")
  end
  table.sort(s.choices,function(a,b) return a.id<b.id end)
  return s
end
