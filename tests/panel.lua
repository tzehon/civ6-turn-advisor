-- Run from project root with Lua 5.3. The real UI handlers render a deterministic state.
local function noop() end
local function control()
  local o={text="",hidden=false}
  function o:SetText(s) self.text=s end
  function o:GetText() return self.text end
  function o:SetHide(b) self.hidden=b end
  function o:IsHidden() return self.hidden end
  function o:RegisterCallback(_,fn) self.click=fn end
  function o:RegisterCommitCallback(fn) self.commit=fn end
  return setmetatable(o,{__index=function() return noop end})
end
Controls=setmetatable({},{__index=function(t,k) local v=control(); rawset(t,k,v);return v end})
Mouse={eLClick=1}; ExposedMembers={}; GameConfiguration={IsAnyMultiplayer=function() return false end}
Events=setmetatable({},{__index=function(t,k) local e={};e.Add=function(fn)e.fire=fn end;rawset(t,k,e);return e end})
ContextPtr=control()
function ContextPtr:SetUpdate(fn) self.tick=fn end
local items={}
function ContextPtr:BuildInstanceForControl(_,obj)
  for _,k in ipairs({"Root","Select","Symbol","Title","Score","Accent","Why","Cost","Lead","Focus","Body","Unit","Location"}) do obj[k]=control() end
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
  if v==state then return "snapshot:"..state.turn..":"..state.choices[1].id end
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
items[2].Unit.click();assert(selected==second and focus[1]==4 and focus[2]==4 and not Controls.OriginPin:IsHidden())
assert(not Controls.Panel:IsHidden() and not items[2].Body:IsHidden())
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
Controls.Collapse.click();assert(Controls.Panel:IsHidden());Controls.Toggle.click();assert(not Controls.Panel:IsHidden())
print("Native UI handlers passed: initial settlement, city founded, accordion, map focus, stale answers, numbered references, draft, collapse")
