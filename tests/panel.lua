-- Run from project root with Lua 5.3. The real UI handlers render a deterministic state.
local function noop() end
local function control()
  local o={text="",hidden=false}
  function o:SetText(s) self.text=s end
  function o:GetText() return self.text end
  function o:SetHide(b) self.hidden=b end
  function o:IsHidden() return self.hidden end
  function o:RegisterCallback(event,fn) self[event]=fn; if event==1 then self.click=fn end end
  function o:SetSizeVal(w,h) self.w=w; self.h=h end
  function o:SetOffsetVal(x,y) self.x=x; self.y=y end
  function o:RegisterCommitCallback(fn) self.commit=fn end
  return setmetatable(o,{__index=function() return noop end})
end
Controls=setmetatable({},{__index=function(t,k) local v=control(); rawset(t,k,v);return v end})
Drag={eDown=2,eDrag=3,eDrop=4}; Mouse={eLClick=1}; ExposedMembers={}; GameConfiguration={IsAnyMultiplayer=function() return false end}
Events=setmetatable({},{__index=function(t,k) local e={};e.Add=function(fn)e.fire=fn end;rawset(t,k,e);return e end})
ContextPtr=control()
function ContextPtr:SetUpdate(fn) self.tick=fn end
local items={}
local settingsItems={}
function ContextPtr:BuildInstanceForControl(kind,obj)
  if kind=="SettingChoice" then obj.Caption=control(); obj.Choice=control(); table.insert(settingsItems,obj);return end
  for _,k in ipairs({"Root","Select","Symbol","Title","Score","Accent","Why","Cost","Lead","Focus","Body","Apply","Location"}) do obj[k]=control() end
  table.insert(items,obj)
end
local focus
local selected
local second={GetID=function()return 102 end,GetX=function()return 4 end,GetY=function()return 4 end}
local first={GetID=function()return 101 end}
Players={[0]={GetUnits=function()return {FindID=function(_,id) return id==102 and second or first end} end}}
Game={GetLocalPlayer=function() return 0 end}
UIManager={GetScreenSizeVal=function() return 1440,900 end}
function Controls.Panel:GetScreenOffset() return 698,62 end
UI={LookAtPlotScreenPosition=function(x,y,screenX) assert(screenX<.5);focus={x,y} end,GridToWorld=function(x,y)return x*10,y*10,0 end,
    SelectUnit=function(u)selected=u end,GetHeadSelectedUnit=function()return selected end}
local state
function include()
  dofile("mod/AdvisorState.lua")
  AdvisorCapture=function() return state end
end
dofile("mod/TurnAdvisor.lua")
local a=ExposedMembers.TurnAdvisor
state={turn=1,choices={{id="settle",title="Found Ottawa here",category="settlement",x=3,y=5},{id="scout",title="Move warrior",category="move",unitID=102,unitLabel="Warrior 2",origin="west of Ottawa",startX=4,startY=4,targetLabel="Move here",x=4,y=5}},coverage={}}
-- The UI mocks have plain non-array tables; keep the test's serialization stable like the live encoder.
AdvisorJSON=function(v)
  if v==state then return "snapshot:"..state.turn..":"..(state.choices[1] and state.choices[1].id or "empty") end
  if v.token then _G.status=v;return "status" end
end
ContextPtr.tick(1);a.Status()
local t,r=status.token,status.revision
local rows={{id="settle",score=94,reason="Fresh water",tradeoff="Commits the site"},{id="scout",score=78,reason="Reachable hill",tradeoff="Leaves border"}}
Controls.Draft:SetText("My draft")
assert(a.Rank(t,r,17,rows,"Settle before moving."))
assert(Controls.Draft:GetText()=="My draft" and not items[1].Body:IsHidden() and items[2].Body:IsHidden())
items[1].Focus.click(); assert(focus[1]==3)
items[2].Select.click();assert(not items[2].Body:IsHidden())
items[2].Focus.click();assert(focus[2]==5 and selected==second and not Controls.TargetPin:IsHidden() and not Controls.OriginPin:IsHidden())
assert(not Controls.Panel:IsHidden() and not items[2].Body:IsHidden())
Controls.ClearPins.click();assert(Controls.TargetPin:IsHidden())
Controls.Compare.click();a.Status();assert(status.request.list==17 and Controls.Draft:GetText()=="My draft")
state.choices={{id="build",title="Build Scout in Ottawa",category="production"}}
Events.CityAddedToMap.fire();assert(not a.Message(t,r,status.request.id,"stale"))
ContextPtr.tick(1);a.Status();assert(status.revision~=r and status.request.list==17)
assert(not a.Rank(t,r,18,rows,"stale"))
assert(a.Message(t,status.revision,status.request.id,"The list you saw ranked founding first."))
assert(Controls.Reply:GetText():match("ranked founding first"))
Controls.Collapse.click();assert(Controls.Panel:IsHidden());Controls.OpenBar.click();assert(not Controls.Panel:IsHidden())
print("Native UI handlers passed: initial settlement, city founded, accordion, map focus, stale answers, numbered references, draft, collapse")

local mx,my=300,200
UIManager.GetMousePos=function()return mx,my end
Controls.MoveHandle[Drag.eDown]();mx=70;my=240;Controls.MoveHandle[Drag.eDrag]();Controls.MoveHandle[Drag.eDrop]()
a.Status();assert(status.change.field=="window" and status.change.value.x==468)
local menu={}
for _,k in ipairs({"model","effort","speed"}) do menu[k]={selected="",label="Default",choices={{id="",label="Default"},{id="other",label="Other"}}} end
assert(a.Settings(t,status.change.id,menu,nil,""))
Controls.ResizeHandle[Drag.eDown]();mx=170;my=340;Controls.ResizeHandle[Drag.eDrop]()
a.Status();assert(status.change.value.w==476 and status.change.value.h==552)
assert(a.Settings(t,status.change.id,menu,nil,""))
-- Side grips keep the opposite edge fixed and ignore vertical mouse movement.
local function checkWidth(handle,dx,dy,x,width)
  handle[Drag.eDown]()
  mx,my=mx+dx,my+dy
  handle[Drag.eDrag]()
  assert(Controls.Panel.x==x and Controls.Panel.w==width and Controls.Panel.h==552)
  handle[Drag.eDrop]()
  a.Status()
  local saved=status.change.value
  assert(saved.x==x and saved.y==102 and saved.w==width and saved.h==552)
  assert(a.Settings(t,status.change.id,menu,nil,""))
end
checkWidth(Controls.RightResizeHandle,-150,40,468,326)
checkWidth(Controls.RightResizeHandle,-90,-15,468,300)
checkWidth(Controls.LeftResizeHandle,-100,80,368,400)
checkWidth(Controls.LeftResizeHandle,200,-80,468,300)
checkWidth(Controls.RightResizeHandle,900,0,468,972)
checkWidth(Controls.LeftResizeHandle,-80,0,388,1052)
checkWidth(Controls.LeftResizeHandle,80,0,468,972)
checkWidth(Controls.RightResizeHandle,-496,0,468,476)
print("Horizontal resize passed for both edges, minimum width, screen boundary and saved bounds")
Controls.ModelPicker.click();assert(not Controls.PickerPopup:IsHidden())
settingsItems[#settingsItems].Choice.click()
a.Status();assert(status.change.field=="model" and status.change.value=="other")
assert(a.Settings(t,status.change.id,menu,nil,""));a.Status();assert(not status.change)
print("Window move, resize, settings selection and acknowledgment passed")

mx,my=170,340
Controls.Collapse.click()
Controls.BarHandle[Drag.eDown]();mx=1400;my=850;Controls.BarHandle[Drag.eDrop]()
a.Status();assert(status.change.field=="window" and Controls.Toggle.x==1283 and Controls.Panel:IsHidden())
Controls.OpenBar.click();assert(not Controls.Panel:IsHidden() and Controls.Panel.x<=1440-Controls.Panel.w)
print("Inline picker and collapsed bar dragging passed")

-- Drive the real card callback. Every engine mutation is recorded in this fixture.
local calls={}
local function record(...) table.insert(calls,{...}) end
local function constants() return setmetatable({},{__index=function(_,k)return k end}) end
UnitOperationTypes=constants(); CityOperationTypes=constants(); PlayerOperations=constants(); ActionTypes=constants()
UnitManager={CanStartOperation=function() return true end,RequestOperation=record}
CityManager={GetCity=function(player,id) assert(player==0 and id==33);return "Ottawa" end,
  CanStartOperation=function()return true end,RequestOperation=record}
UI.RequestPlayerOperation=record;UI.RequestAction=record
UI.CanEndTurn=function()return true end;UI.HasSentTurnComplete=function()return false end;UI.IsProcessingMessages=function()return false end
DiplomacyManager={RequestSession=record};Locale={Lookup=function(s)return s end}
GameInfo={DiplomaticActions={DIPLOACTION_DECLARE_FRIENDSHIP={Name="Friendship"}}}
local function card(category,order)
  state.turn=state.turn+1
  local c={id=category,title=category,category=category,order=order,x=5,y=3}
  if category=="settlement" or category=="improvement" or category=="move" then
    c.unitID=102;c.unitLabel="Warrior 2";c.origin="in Ottawa";c.startX=4;c.startY=4
    if category~="move" then c.x=4;c.y=4 end
  end
  state.choices={c}
  Events.CityAddedToMap.fire();ContextPtr.tick(1);a.Status()
  assert(a.Rank(t,status.revision,100+state.turn,{{id=c.id,score=90,reason="reason",tradeoff="cost"}},""))
  return items[#items].Apply.click
end
for _,entry in ipairs({
  {"move",{},"MOVE_TO"},{"settlement",{},"FOUND_CITY"},{"improvement",{improvement=9},"BUILD_IMPROVEMENT"},
  {"Technologies",{hash=91,name="Pottery"},"RESEARCH"},{"Civics",{hash=92,name="Code of Laws"},"PROGRESS_CIVIC"},
  {"production",{hash=41,city=33,group="Units",name="Scout"},"BUILD"},
  {"placement",{hash=42,city=33,group="Districts",name="Campus"},"BUILD"},
  {"diplomacy",{other=3,action="DIPLOACTION_DECLARE_FRIENDSHIP"},"DECLARE_FRIEND"},
  {"turn",{},"ACTION_ENDTURN"}}) do
  local n=#calls
  local click=card(entry[1],entry[2])
  assert(#calls==n);click();click();assert(#calls==n+1,entry[1])
  local msg=calls[#calls]; local kind=entry[1]
  if kind=="turn" then assert(msg[1]==entry[3])
  elseif kind=="diplomacy" then assert(msg[1]==0 and msg[2]==3 and msg[3]==entry[3])
  else
    assert(msg[2]==entry[3])
    if kind=="move" then assert(msg[1]==second and msg[3].PARAM_X==5 and msg[3].PARAM_Y==3) end
    if kind=="improvement" then assert(msg[3].PARAM_IMPROVEMENT_TYPE==9) end
    if kind=="Technologies" then assert(msg[1]==0 and msg[3].PARAM_TECH_TYPE==91) end
    if kind=="Civics" then assert(msg[3].PARAM_CIVIC_TYPE==92) end
    if kind=="production" then assert(msg[1]=="Ottawa" and msg[3].PARAM_UNIT_TYPE==41 and msg[3].PARAM_QUEUE_DESTINATION_LOCATION==0) end
    if kind=="placement" then assert(msg[3].PARAM_DISTRICT_TYPE==42 and msg[3].PARAM_X==5) end
  end
end
local n=#calls
local old=card("move",{})
state.choices={};old();assert(#calls==n)
local keep=card("production",{keep=true,name="Scout"});keep();ContextPtr.tick(1);a.Status()
assert(#calls==n and #state.choices==0)
print("Card actions passed: unit orders, research, civics, production, placement, diplomacy, end turn, keep, stale and repeat clicks")
