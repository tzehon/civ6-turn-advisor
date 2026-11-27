include("AdvisorState")
local token=tostring({}):gsub("[^%w]","")..tostring(Automation and Automation.GetTime and Automation.GetTime() or "")
local rev,sequence,shown=0,0,0
local cached,live,request=nil,nil,nil
local dirty,quiet,age=true,0,0
local connectedAge=0
local picks={}
local pending=nil
local kept,keptTurn={},nil
local chatMode=false
local chatList=0
local transcript={}
local focusNotice=nil
local menu,field=nil,nil
local changes={}
local changeID=0
local initialSettings=true
local moved=false
local bounds={}
local screenWidth,screenHeight=0,0
local minimumWidth=300
local settingRows={}
local function queueChange(key,value)
  changeID=changeID+1
  table.insert(changes,{id=changeID,field=key,value=value})
end
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,math.floor(v+.5))) end
local function fitCard(item,w)
  item.Apply:SetSizeX(w-108)
  item.Root:SetSizeX(w-30)
  item.Select:SetSizeX(w-30)
  item.Title:SetWrapWidth(w-152)
  item.Select:SetSizeY(math.max(48,(item.Title:GetSizeY() or 0)+12))
  for _,label in ipairs({item.Why,item.Cost,item.Lead,item.Location}) do label:SetWrapWidth(w-57) end
  item.Body:CalculateSize()
  item.Root:CalculateSize()
end
local function layout(x,y,w,h)
  screenWidth,screenHeight=UIManager:GetScreenSizeVal()
  w=clamp(w,math.min(minimumWidth,screenWidth),screenWidth)
  h=clamp(h,math.min(318,screenHeight),screenHeight)
  local compact=Controls.Panel:IsHidden()
  x=clamp(x,0,screenWidth-(compact and 157 or w))
  y=clamp(y,0,screenHeight-(compact and 34 or h))
  local sizeChanged=bounds.w~=w or bounds.h~=h
  bounds={x=x,y=y,w=w,h=h}
  Controls.Panel:SetOffsetVal(math.min(x,screenWidth-w),math.min(y,screenHeight-h))
  Controls.Toggle:SetOffsetVal(x,y)
  if not sizeChanged then return end
  Controls.Panel:SetSizeVal(w,h)
  local modelWidth=math.floor((w-30)*.46)
  local effortWidth=math.floor((w-30)*.29)
  Controls.ModelSlot:SetSizeX(modelWidth)
  Controls.EffortSlot:SetSizeX(effortWidth)
  Controls.SpeedSlot:SetSizeX(w-30-modelWidth-effortWidth)
  Controls.EffortSlot:SetOffsetVal(15+modelWidth,37)
  Controls.SpeedSlot:SetOffsetVal(18+modelWidth+effortWidth,37)
  local half=math.floor((w-28)/2)
  for i,pair in ipairs({{Controls.MovesTab,Controls.MoveMark},{Controls.ChatTab,Controls.ChatMark}}) do
    local left=12+(i-1)*(half+4)
    pair[1]:SetOffsetVal(left,84); pair[1]:SetSizeX(half)
    pair[2]:SetOffsetVal(left+12,115); pair[2]:SetSizeX(half-24)
  end
  Controls.Status:SetWrapWidth(w-122)
  Controls.Scroll:SetSizeVal(w-20,h-220)
  Controls.ChatScroll:SetSizeVal(w-32,h-232)
  Controls.Reply:SetWrapWidth(w-54)
  Controls.CompareArea:SetOffsetVal(10,h-68)
  Controls.CompareArea:SetSizeX(w-20)
  Controls.Composer:SetSizeX(w-24)
  Controls.Composer:SetOffsetVal(13,h-71)
  Controls.InputFrame:SetSizeX(w-110)
  Controls.InputFill:SetSizeX(w-112)
  Controls.Draft:SetSizeX(w-123)
  Controls.Send:SetOffsetVal(w-103,18)
  for _,item in ipairs(picks) do fitCard(item,w) end
  Controls.PickerPopup:SetHide(true)
  field=nil
  Controls.Picks:CalculateSize()
  Controls.Scroll:CalculateInternalSize()
  Controls.ChatScroll:CalculateInternalSize()
  Controls.SettingsList:CalculateSize()
  Controls.SettingsScroll:CalculateInternalSize()
end
local function defaultLayout()
  local sw=UIManager:GetScreenSizeVal()
  layout(sw-742,62,376,452)
end
local function drag(handle,mode)
  local start=nil
  local function down()
    local mx,my=UIManager:GetMousePos()
    start={mx=mx,my=my,x=bounds.x,y=bounds.y,w=bounds.w,h=bounds.h}
  end
  local function update()
    if not start then down() end
    local mx,my=UIManager:GetMousePos()
    local dx,dy=mx-start.mx,my-start.my
    if mode=="move" then
      layout(start.x+dx,start.y+dy,start.w,start.h)
    elseif mode=="left" then
      local right=start.x+start.w
      local width=clamp(start.w-dx,math.min(minimumWidth,right),right)
      layout(right-width,start.y,width,start.h)
    else
      local width=math.min(screenWidth-start.x,start.w+dx)
      local height=mode=="corner" and math.min(screenHeight-start.y,start.h+dy) or start.h
      layout(start.x,start.y,width,height)
    end
  end
  handle:RegisterCallback(Drag.eDown,down)
  handle:RegisterCallback(Drag.eDrag,update)
  handle:RegisterCallback(Drag.eDrop,function()
    if start then update(); start=nil; moved=true; queueChange("window",bounds) end
  end)
end
local names={model="Model",effort="Reasoning effort",speed="Speed"}
local pickers={model=Controls.ModelPicker,effort=Controls.EffortPicker,speed=Controls.SpeedPicker}
local function closePicker()
  Controls.PickerPopup:SetHide(true)
  field=nil
end
local function toolbar()
  for key,button in pairs(pickers) do
    local row=menu and menu[key]
    button:SetDisabled(not row)
    if row then
      local label=row.label:gsub("^Default · ",""):gsub(" %(.+ unavailable%)$","")
      for _,change in ipairs(changes) do if change.field==key then label="Saving…" end end
      button:SetText(label.." ▾")
      button:SetToolTipString(names[key].."  ·  "..row.choices[1].label)
    end
  end
end
local function openPicker(key)
  if field==key then closePicker(); return end
  if not menu then return end
  local row=menu[key]
  field=key
  Controls.SettingsList:DestroyAllChildren()
  settingRows={}
  local height=math.min(246,bounds.h-90,40+#row.choices*35)
  local x=key=="model" and 12 or (key=="effort" and math.floor(bounds.w*.45) or bounds.w-257)
  Controls.PickerPopup:SetOffsetVal(math.min(x,bounds.w-253),80)
  Controls.PickerPopup:SetSizeY(height)
  Controls.SettingsScroll:SetSizeY(height-37)
  Controls.PickerTitle:SetText(names[key])
  for _,option in ipairs(row.choices) do
    local item={}
    ContextPtr:BuildInstanceForControl("SettingChoice",item,Controls.SettingsList)
    item.Caption:SetHide(true)
    item.Choice:SetSizeX(220)
    item.Choice:SetText((option.id==row.selected and "[ICON_Checkmark] " or "")..option.label)
    local id=option.id
    item.Choice:RegisterCallback(Mouse.eLClick,function()
      queueChange(key,id)
      closePicker()
      toolbar()
    end)
    table.insert(settingRows,item)
  end
  Controls.PickerPopup:SetHide(false)
  Controls.SettingsList:CalculateSize()
  Controls.SettingsScroll:CalculateInternalSize()
  Controls.SettingsScroll:SetScrollValue(0)
end
defaultLayout()
drag(Controls.MoveHandle,"move")
drag(Controls.BarHandle,"move")
drag(Controls.ResizeHandle,"corner")
drag(Controls.LeftResizeHandle,"left")
drag(Controls.RightResizeHandle,"right")
for key,button in pairs(pickers) do
  button:RegisterCallback(Mouse.eLClick,function() openPicker(key) end)
end
Controls.ClosePicker:RegisterCallback(Mouse.eLClick,closePicker)
toolbar()
local function tab(chat)
  closePicker()
  if chat and not chatMode then chatList=shown end
  chatMode=chat
  Controls.MoveMark:SetHide(chat)
  Controls.ChatMark:SetHide(not chat)
  Controls.Scroll:SetHide(chat)
  Controls.ChatScroll:SetHide(not chat)
  Controls.Composer:SetHide(not chat)
  Controls.CompareArea:SetHide(chat)
  if chat and #transcript==0 then Controls.Reply:SetText("What would you like to know about this turn?") end
end
local function chatLine(speaker,text)
  table.insert(transcript,"[COLOR_Gold]"..speaker.."[ENDCOLOR][NEWLINE]"..text)
  if #transcript>20 then table.remove(transcript,1) end
  Controls.Reply:SetText(table.concat(transcript,"[NEWLINE][NEWLINE]"))
  Controls.ChatScroll:CalculateInternalSize()
  Controls.ChatScroll:SetScrollValue(1)
end
local function resize()
  Controls.Picks:CalculateSize()
  Controls.Scroll:CalculateInternalSize()
end
local function clearPins()
  focusNotice=nil
  Controls.ClearPins:SetHide(true)
  Controls.OriginPin:SetHide(true)
  Controls.TargetPin:SetHide(true)
end
local function pin(anchor,label,x,y,text)
  local worldX,worldY,worldZ=UI.GridToWorld(x,y)
  anchor:SetWorldPositionVal(worldX,worldY,(worldZ or 0)+8)
  label:SetText(text)
  anchor:SetHide(false)
end
local function clearRows()
  clearPins()
  Controls.Picks:DestroyAllChildren()
  picks={}
  Controls.Compare:SetDisabled(true)
  shown=0
  resize()
end
local function changed()
  dirty=true
  quiet=0
end
local function capture()
  local ok,state=pcall(AdvisorCapture)
  if not ok then
    Controls.Status:SetText("Waiting for game data. Reconnecting…")
    error(state)
  end
  if state then
    if state.turn~=keptTurn then kept={}; keptTurn=state.turn end
    for i=#state.choices,1,-1 do
      local c=state.choices[i]
      if c.order and c.order.keep and kept[c.id] then table.remove(state.choices,i) end
    end
  end
  local data=state and AdvisorJSON(state) or ""
  if data~=cached then
    pending=nil
    rev=rev+1
    cached=data
    live=state
    clearRows()
    Controls.Status:SetText(state and "Updating advice…" or "Waiting for your turn")
  end
  dirty=false
  age=0
end
local function ask(kind)
  if request or not live then return end
  local draft=Controls.Draft:GetText()
  if kind=="chat" and (not draft or draft=="") then return end
  sequence=sequence+1
  request={id=sequence,kind=kind,text=draft or "",list=chatMode and chatList or shown,turn=live.turn}
  if kind=="chat" then Controls.Draft:SetText("") end
  tab(true)
  chatLine("You · Turn "..live.turn,draft)
  Controls.Status:SetText("Reading your position…")
  resize()
end
local function collapse(hidden)
  closePicker()
  Controls.Panel:SetHide(hidden)
  Controls.Toggle:SetHide(not hidden)
  layout(bounds.x,bounds.y,bounds.w,bounds.h)
end
Controls.ClearPins:RegisterCallback(Mouse.eLClick,clearPins)
Controls.MovesTab:RegisterCallback(Mouse.eLClick,function() tab(false) end)
Controls.ChatTab:RegisterCallback(Mouse.eLClick,function() tab(true) end)
Controls.OpenBar:RegisterCallback(Mouse.eLClick,function() clearPins(); collapse(false) end)
Controls.Collapse:RegisterCallback(Mouse.eLClick,function() collapse(true) end)
Controls.Compare:RegisterCallback(Mouse.eLClick,function()
  if not request and #picks>=2 then
    local old=Controls.Draft:GetText()
    Controls.Draft:SetText("Why is #1 better than #2?")
    ask("chat")
    Controls.Draft:SetText(old)
  end
end)
Controls.Draft:RegisterCommitCallback(function() ask("chat") end)
Controls.Send:RegisterCallback(Mouse.eLClick,function() ask("chat") end)
local function status()
  connectedAge=0
  if GameConfiguration.IsAnyMultiplayer() then return "" end
  if (dirty and quiet>=0.45) or age>=5 or not cached then capture() end
  if request and (not live or request.turn~=live.turn) then
    request=nil
    chatLine("Advisor","Turn changed. Send your question again.")
  end
  return AdvisorJSON({token=token,revision=rev,bytes=cached and #cached or 0,dirty=dirty,request=request,shown=shown,focus=focusNotice,settingsVersion=1,change=changes[1]})
end
local function matching(t,r)
  if t~=token or dirty then return false end
  -- Recheck against the engine immediately before presenting a model answer.
  capture()
  return live~=nil and rev==r
end
-- Only the clicked card calls this dispatcher. All arguments come from a fresh UI snapshot.
local function actionLabel(c)
  local o=c.order or {}
  if o.keep then return "Keep "..o.name end
  if c.category=="production" then return "Build "..o.name end
  if c.category=="placement" then return "Place "..o.name end
  if c.category=="Technologies" then return "Research "..o.name end
  if c.category=="Civics" then return "Pursue "..o.name end
  if c.category=="move" then return "Move "..c.unitLabel end
  if c.category=="diplomacy" then return Locale.Lookup(GameInfo.DiplomaticActions[o.action].Name) end
  return ({settlement="Found city",improvement="Build improvement",turn="End turn"})[c.category]
end

local function submit(c)
  local player=Game.GetLocalPlayer()
  local o=c.order or {}
  if o.keep then
    kept[c.id]=true
    return true
  end
  if c.unitID then
    local unit=Players[player]:GetUnits():FindID(c.unitID)
    if not unit or unit:GetX()~=c.startX or unit:GetY()~=c.startY then return false end
    if c.category=="settlement" then
      UnitManager.RequestOperation(unit,UnitOperationTypes.FOUND_CITY)
    else
      local params={[UnitOperationTypes.PARAM_X]=c.x,[UnitOperationTypes.PARAM_Y]=c.y}
      local operation=UnitOperationTypes.MOVE_TO
      if c.category=="improvement" then
        operation=UnitOperationTypes.BUILD_IMPROVEMENT
        params[UnitOperationTypes.PARAM_IMPROVEMENT_TYPE]=o.improvement
      elseif c.category~="move" then return false end
      if not UnitManager.CanStartOperation(unit,operation,nil,params) then return false end
      UnitManager.RequestOperation(unit,operation,params)
    end
  elseif c.category=="production" or c.category=="placement" then
    local city=CityManager.GetCity(player,o.city)
    if not city then return false end
    local types=CityOperationTypes
    local keys={Units=types.PARAM_UNIT_TYPE,Buildings=types.PARAM_BUILDING_TYPE,
      Districts=types.PARAM_DISTRICT_TYPE,Projects=types.PARAM_PROJECT_TYPE}
    local params={[keys[o.group]]=o.hash,[types.PARAM_INSERT_MODE]=types.VALUE_REPLACE_AT,
      [types.PARAM_QUEUE_DESTINATION_LOCATION]=0}
    if c.category=="placement" then
      params[types.PARAM_X]=c.x
      params[types.PARAM_Y]=c.y
      if not CityManager.CanStartOperation(city,types.BUILD,params,true) then return false end
    end
    CityManager.RequestOperation(city,types.BUILD,params)
  elseif c.category=="Technologies" or c.category=="Civics" then
    local tech=c.category=="Technologies"
    local types=PlayerOperations
    local params={[tech and types.PARAM_TECH_TYPE or types.PARAM_CIVIC_TYPE]=o.hash,
      [types.PARAM_INSERT_MODE]=types.VALUE_EXCLUSIVE}
    UI.RequestPlayerOperation(player,tech and types.RESEARCH or types.PROGRESS_CIVIC,params)
  elseif c.category=="diplomacy" then
    local sessions={DIPLOACTION_DECLARE_FRIENDSHIP="DECLARE_FRIEND",
      DIPLOACTION_RESIDENT_EMBASSY="RESIDENT_EMBASSY",DIPLOACTION_DIPLOMATIC_DELEGATION="DIPLOMATIC_DELEGATION"}
    if not sessions[o.action] then return false end
    DiplomacyManager.RequestSession(player,o.other,sessions[o.action])
  elseif c.category=="turn" then
    if not UI.CanEndTurn() or UI.HasSentTurnComplete() or UI.IsProcessingMessages() then return false end
    UI.RequestAction(ActionTypes.ACTION_ENDTURN)
  else return false end
  return true
end

local function lockActions(locked)
  for _,item in ipairs(picks) do item.Apply:SetDisabled(locked) end
end
local function clickAction(t,r,list,key)
  if t~=token or shown~=list or pending then return end
  capture()
  if not live or rev~=r or shown~=list then return end
  for _,candidate in ipairs(live.choices) do
    if candidate.id==key then
      pending={revision=r,elapsed=0}
      lockActions(true)
      local ok,sent=pcall(submit,candidate)
      if ok and sent then
        Controls.Status:SetText(candidate.order and candidate.order.keep and "Kept current choice" or "Sent to Civ VI…")
      else
        pending=nil
        lockActions(false)
        Controls.Status:SetText("Civ could not start that action. Checking again…")
        if not ok then print("Turn Advisor action: "..tostring(sent)) end
      end
      changed()
      return
    end
  end
end

ExposedMembers.TurnAdvisor={
  Status=status,
  Settings=function(t,id,fields,window,err)
    if t~=token then return false end
    if id~=0 and (not changes[1] or changes[1].id~=id) then return false end
    if id~=0 then table.remove(changes,1) end
    if initialSettings and window and not moved then layout(window.x,window.y,window.w,window.h) end
    initialSettings=false
    menu=fields
    closePicker()
    toolbar()
    if err~="" then Controls.Status:SetText(err) end
    return true
  end,
  Chunk=function(t,r,first,count)
    if t~=token or rev~=r then return "" end
    return (cached:sub(first,first+count-1):gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
  end,
  Rank=function(t,r,list,rows,edge)
    if not matching(t,r) then return false end
    local legal={}
    for _,c in ipairs(live.choices) do legal[c.id]=c end
    for _,row in ipairs(rows) do if not legal[row.id] then return false end end
    clearRows()
    for i,row in ipairs(rows) do
      local c=legal[row.id]
      local item={}
      ContextPtr:BuildInstanceForControl("Pick",item,Controls.Picks)
      local icons={production="[ICON_Production]",placement="[ICON_District]",Technologies="[ICON_Science]",
        Civics="[ICON_Culture]",move="[ICON_Movement]",settlement="[ICON_Capital]",improvement="[ICON_Charges]",
        diplomacy="[ICON_Favor]",turn="[ICON_Turn]"}
      item.Symbol:SetText(icons[c.category] or "[ICON_Bullet]")
      item.Title:SetText((i==1 and "[COLOR_Gold]" or "").."#"..i.."  "..c.title..(i==1 and "[ENDCOLOR]" or ""))
      item.Score:SetText(row.score.."/100")
      item.Accent:SetColorByName(i==1 and "COLOR_YELLOW" or "COLOR_BLUE")
      item.Why:SetText((i==1 and "[COLOR_Gold]Top pick[ENDCOLOR]   " or "")..row.reason)
      item.Cost:SetText("Trade-off  ·  "..row.tradeoff)
      item.Lead:SetText(i==1 and edge or "")
      item.Lead:SetHide(i~=1 or edge=="")
      item.Focus:SetHide(c.x==nil)
      item.Body:SetHide(i~=1)
      item.Body:CalculateSize()
      item.Select:RegisterCallback(Mouse.eLClick,function()
        item.Body:SetHide(not item.Body:IsHidden())
        item.Body:CalculateSize()
        item.Root:CalculateSize()
        resize()
      end)
      item.Apply:SetText(actionLabel(c))
      item.Apply:SetToolTipString(c.title)
      item.Apply:SetDisabled(pending~=nil)
      item.Apply:RegisterCallback(Mouse.eLClick,function() clickAction(t,r,list,c.id) end)
      item.Location:SetHide(c.unitID==nil)
      if c.unitID then item.Location:SetText(c.unitLabel.." · "..c.origin) end
      local function locate()
        if not matching(t,r) then return end
        clearPins()
        local u=nil
        if c.unitID then
          u=Players[Game.GetLocalPlayer()]:GetUnits():FindID(c.unitID)
          if not u or u:GetX()~=c.startX or u:GetY()~=c.startY then return end
          UI.SelectUnit(u)
          if c.startX~=c.x or c.startY~=c.y then
            pin(Controls.OriginPin,Controls.OriginText,c.startX,c.startY,"[ICON_Strength] "..c.unitLabel)
          end
        end
        pin(Controls.TargetPin,Controls.TargetText,c.x,c.y,"[ICON_Capital] "..(c.targetLabel or "Target tile"))
        local x=c.x
        local y=c.y
        local left=Controls.Panel:GetScreenOffset()
        local width=UIManager:GetScreenSizeVal()
        local right=width-left-bounds.w
        local cameraX=left>=right and math.max(.10,(left-52)/width) or math.min(.90,(left+bounds.w+52)/width)
        UI.LookAtPlotScreenPosition(x,y,cameraX,.55)
        Controls.ClearPins:SetHide(false)
        local selected=UI.GetHeadSelectedUnit()
        focusNotice={kind="tile",unit=c.unitID,selected=selected and selected:GetID() or nil,
          x=c.x,y=c.y,originVisible=not Controls.OriginPin:IsHidden(),
          targetVisible=not Controls.TargetPin:IsHidden(),panelOpen=not Controls.Panel:IsHidden()}
      end
      if c.x then item.Focus:RegisterCallback(Mouse.eLClick,locate) end
      item.Root:CalculateSize()
      fitCard(item,bounds.w)
      table.insert(picks,item)
    end
    shown=list
    Controls.Compare:SetDisabled(#rows<2)
    Controls.Scroll:SetScrollValue(0)
    Controls.Status:SetText("Turn "..live.turn.."  ·  "..#rows.." ranked moves")
    if #live.coverage>0 then Controls.Status:SetText("Turn "..live.turn.."  ·  Partial game data") end
    resize()
    return true
  end,
  Message=function(t,r,id,text)
    if not matching(t,r) or not request or request.id~=id then return false end
    request=nil
    chatLine("Advisor · Turn "..live.turn,text)
    Controls.Status:SetText("Turn "..live.turn.."  ·  Reply received")
    return true
  end,
  Notice=function(t,r,text)
    if t~=token or rev~=r then return false end
    Controls.Status:SetText(text)
    return true
  end
}
for _,name in ipairs({"LocalPlayerTurnBegin","LocalPlayerTurnEnd","UnitMoveComplete","UnitOperationStarted","UnitChargesChanged",
  "CityAddedToMap","CityProductionChanged","CityWorkerChanged","ResearchChanged","CivicChanged","UnitAddedToMap",
  "UnitRemovedFromMap","DiplomacyDeclareWar","UnitVisibilityChanged","CityProductionCompleted","ImprovementAddedToMap",
  "TreasuryChanged","DistrictAddedToMap","UnitDamageChanged","UnitCommandStarted"}) do
  if Events[name] then Events[name].Add(changed) end
end
Events.LocalPlayerTurnBegin.Add(function()
  collapse(false)
  tab(false)
end)
ContextPtr:SetUpdate(function(delta)
  local sw,sh=UIManager:GetScreenSizeVal()
  if sw~=screenWidth or sh~=screenHeight then layout(bounds.x,bounds.y,bounds.w,bounds.h) end
  if pending then
    pending.elapsed=pending.elapsed+delta
    if pending.elapsed>=6 then
      capture()
      if pending then
        pending=nil
        lockActions(false)
        Controls.Status:SetText("Position unchanged. Choose a move when ready.")
      end
    end
  end
  age=age+delta
  quiet=quiet+delta
  connectedAge=connectedAge+delta
  if connectedAge>10 then Controls.Status:SetText("Companion disconnected — run ./advisor") end
end)
ContextPtr:SetHide(GameConfiguration.IsAnyMultiplayer())
