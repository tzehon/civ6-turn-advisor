include("AdvisorState")
local token=tostring({}):gsub("[^%w]","")..tostring(Automation and Automation.GetTime and Automation.GetTime() or "")
local rev,sequence,shown=0,0,0
local cached,live,request=nil,nil,nil
local dirty,quiet,age=true,0,0
local connectedAge=0
local picks={}
local chatMode=false
local chatList=0
local transcript={}
local focusNotice=nil
local function tab(chat)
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
  local data=state and AdvisorJSON(state) or ""
  if data~=cached then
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
  Controls.Panel:SetHide(hidden)
  Controls.Toggle:SetHide(not hidden)
end
Controls.ClearPins:RegisterCallback(Mouse.eLClick,clearPins)
Controls.MovesTab:RegisterCallback(Mouse.eLClick,function() tab(false) end)
Controls.ChatTab:RegisterCallback(Mouse.eLClick,function() tab(true) end)
Controls.Toggle:RegisterCallback(Mouse.eLClick,function() clearPins(); collapse(false) end)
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
  return AdvisorJSON({token=token,revision=rev,bytes=cached and #cached or 0,dirty=dirty,request=request,shown=shown,focus=focusNotice})
end
local function matching(t,r)
  if t~=token or dirty then return false end
  -- Recheck against the engine immediately before presenting a model answer.
  capture()
  return live~=nil and rev==r
end
ExposedMembers.TurnAdvisor={
  Status=status,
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
      item.Unit:SetHide(c.unitID==nil)
      item.Location:SetHide(c.unitID==nil)
      if c.unitID then item.Location:SetText(c.unitLabel.." · "..c.origin) end
      item.Focus:SetText(c.category=="move" and "Show destination" or "Show tile")
      local function locate(findUnit)
        if not matching(t,r) then return end
        clearPins()
        local u=nil
        if c.unitID then
          u=Players[Game.GetLocalPlayer()]:GetUnits():FindID(c.unitID)
          if not u or u:GetX()~=c.startX or u:GetY()~=c.startY then return end
          UI.SelectUnit(u)
          if findUnit or c.startX~=c.x or c.startY~=c.y then
            pin(Controls.OriginPin,Controls.OriginText,c.startX,c.startY,"[ICON_Strength] "..c.unitLabel)
          end
        end
        if not findUnit then
          pin(Controls.TargetPin,Controls.TargetText,c.x,c.y,"[ICON_Capital] "..(c.targetLabel or "Target tile"))
        end
        local x=findUnit and c.startX or c.x
        local y=findUnit and c.startY or c.y
        local left=Controls.Panel:GetScreenOffset()
        local width=UIManager:GetScreenSizeVal()
        local cameraX=math.max(.12,math.min(.46,(left-48)/width))
        UI.LookAtPlotScreenPosition(x,y,cameraX,.55)
        Controls.ClearPins:SetHide(false)
        local selected=UI.GetHeadSelectedUnit()
        focusNotice={kind=findUnit and "unit" or "tile",unit=c.unitID,selected=selected and selected:GetID() or nil,
          x=findUnit and c.startX or c.x,y=findUnit and c.startY or c.y,originVisible=not Controls.OriginPin:IsHidden(),
          targetVisible=not Controls.TargetPin:IsHidden(),panelOpen=not Controls.Panel:IsHidden()}
      end
      if c.unitID then item.Unit:RegisterCallback(Mouse.eLClick,function() locate(true) end) end
      if c.x then item.Focus:RegisterCallback(Mouse.eLClick,function() locate(false) end) end
      item.Root:CalculateSize()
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
  age=age+delta
  quiet=quiet+delta
  connectedAge=connectedAge+delta
  if connectedAge>10 then Controls.Status:SetText("Companion disconnected — run ./advisor") end
end)
ContextPtr:SetHide(GameConfiguration.IsAnyMultiplayer())
