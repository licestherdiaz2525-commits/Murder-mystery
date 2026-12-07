-- Script Hub | MM2 Eclipse Edition
-- v1.5.0 | Rayfield Gen2 stable | Client-side, untested in live MM2.
-- No anti-cheat bypass, no remote third-party payload besides the official UI.
if not game:IsLoaded() then game.Loaded:Wait() end
if game.PlaceId ~= 142823291 then warn('[SH] This script is intended for MM2.'); return end
local Players = game:GetService('Players')
local RS = game:GetService('ReplicatedStorage')
local Run = game:GetService('RunService')
local Tween = game:GetService('TweenService')
local UIS = game:GetService('UserInputService')
local LP = Players.LocalPlayer
local PG = LP:WaitForChild('PlayerGui')
local env = (getgenv and getgenv()) or _G
if type(env.SH_MM2_Stop) == 'function' then pcall(env.SH_MM2_Stop) end
local oldLauncher = PG:FindFirstChild('SH_Launcher')
if oldLauncher then oldLauncher:Destroy() end
local alive = true
local connections, marks, controls = {}, {}, {}
local cfg = {Murderer=false,Sheriff=false,Innocent=false,GunESP=false,CoinESP=false,Distance=true,
    Shoot=false,Grab=false,Aim=false,Farm=false,Next=true,
    SpeedOn=false,Speed=24,Jump=false,Noclip=false,FPS=true,AFK=false,FarmSpeed=10,
    StopFull=true,Alerts=true,MaxMarks=35,LowFPS=25,Adaptive=true,PauseEmpty=true,
    ResumeCoins=true,RetryDelay=4,MaxRetries=3,ScanInterval=0.35,Verbose=false,
    AutoDiagnostics=true}
local state = {map=nil,data={},role='Unknown',active=false,farm='OFF',combat='OFF',coins=0,
    seen={},skip={},attempts=0,gone=0,fps=0,round=0,blockedMap=nil,move=nil,
    errors={},originalSpeed={},collision={},lastShot=0,lastGrab=0}
local colors={Murderer=Color3.fromRGB(255,75,87),Sheriff=Color3.fromRGB(65,165,255),
    Hero=Color3.fromRGB(65,165,255),Innocent=Color3.fromRGB(70,222,130),Gun=Color3.fromRGB(100,180,255),Coin=Color3.fromRGB(255,207,70)}
local window, statusText, farmText, combatText, fpsStat, coinStat
-- Session telemetry is local only; it never sends or stores account information.
local metrics = {
    started=os.clock(), roundStarted=0, lastTick=os.clock(), samples={}, events={},
    workers={}, failures={}, transitions={}, counts={}, snapshots={}, lastStatus={},
    farmSeconds=0, idleSeconds=0, emptySeconds=0, bagSeconds=0, deadSeconds=0,
    distance=0, arrivals=0, aborts=0, moves=0, peakCoins=0, peakMarks=0,
    targetChanges=0, maxFPS=0, minFPS=nil, currentCoins=0, roundResults={},
    lastPosition=nil, lastFarmMode='OFF', lastRole='Unknown', lastRound=0,
    lastError=nil, lastErrorAt=0, lastTarget=nil, consecutiveFailures=0,
    coinAttempts={}, coinHistory={}, lastRateSample=0, rateSamples={},
    observedGone=0, lastSample=0, runHealth='Starting', lastReport='',
    maxEvents=80, maxSamples=120, maxRoundResults=12
}
local function finite(v)
    return type(v)=='number' and v==v and v~=math.huge and v~=-math.huge
end
local function bounded(v,lo,hi,fallback)
    if not finite(v) then return fallback end
    return math.max(lo,math.min(hi,v))
end
local function ringPush(list,value,limit)
    list[#list+1]=value
    while #list>limit do table.remove(list,1) end
end
local function countKeys(t)
    local n=0
    for _ in pairs(t) do n=n+1 end
    return n
end
local function increment(key,n)
    metrics.counts[key]=(metrics.counts[key] or 0)+(n or 1)
end
local function durationLabel(seconds)
    seconds=math.max(0,math.floor(seconds or 0))
    local h=math.floor(seconds/3600)
    local m=math.floor(seconds/60)%60
    local sec=seconds%60
    if h>0 then return string.format('%dh %02dm %02ds',h,m,sec) end
    return string.format('%02dm %02ds',m,sec)
end
local function numberLabel(number,places)
    if not finite(number) then return 'N/A' end
    return string.format('%.'..tostring(places or 1)..'f',number)
end
local function event(kind,message,force)
    local now=os.clock()
    message=tostring(message or ''):sub(1,220)
    local previous=metrics.events[#metrics.events]
    if not force and previous and previous.kind==kind and previous.message==message and now-previous.time<2 then
        previous.repeated=(previous.repeated or 1)+1
        return
    end
    ringPush(metrics.events,{time=now,kind=kind,message=message,repeated=1},metrics.maxEvents)
    if cfg.Verbose then print('[SH/'..kind..'] '..message) end
end
local function transition(key,value)
    local old=metrics.lastStatus[key]
    if old==value then return end
    metrics.lastStatus[key]=value
    metrics.transitions[key]=(metrics.transitions[key] or 0)+1
    event(key,tostring(old or 'Starting')..' -> '..tostring(value))
end
local function workerResult(name,elapsed,success)
    local w=metrics.workers[name]
    if not w then
        w={runs=0,errors=0,total=0,max=0,last=0,lastAt=0,consecutive=0}
        metrics.workers[name]=w
    end
    w.runs=w.runs+1
    w.last=elapsed
    w.lastAt=os.clock()
    w.total=w.total+elapsed
    w.max=math.max(w.max,elapsed)
    if success then w.consecutive=0 else
        w.errors=w.errors+1
        w.consecutive=w.consecutive+1
    end
end
local function rateStats(samples,key)
    local total,min,max,n=0,nil,nil,0
    for _,sample in ipairs(samples) do
        local v=sample[key]
        if finite(v) then
            total=total+v; n=n+1
            min=min and math.min(min,v) or v
            max=max and math.max(max,v) or v
        end
    end
    return n>0 and total/n or 0,min or 0,max or 0,n
end
local function recentCoinRate()
    local samples=metrics.rateSamples
    if #samples<2 then return 0 end
    local first,last=samples[1],samples[#samples]
    local dt=last.time-first.time
    if dt<5 then return 0 end
    return math.max(0,last.gone-first.gone)*60/dt
end
local function clearMetrics()
    metrics.started=os.clock()
    metrics.lastTick=metrics.started
    metrics.samples={}; metrics.events={}; metrics.workers={}; metrics.failures={}
    metrics.transitions={}; metrics.counts={}; metrics.lastStatus={}
    metrics.farmSeconds=0; metrics.idleSeconds=0; metrics.emptySeconds=0
    metrics.bagSeconds=0; metrics.deadSeconds=0; metrics.distance=0
    metrics.arrivals=0; metrics.aborts=0; metrics.moves=0; metrics.peakCoins=0
    metrics.peakMarks=0; metrics.targetChanges=0; metrics.maxFPS=0; metrics.minFPS=nil
    metrics.currentCoins=0; metrics.roundResults={}; metrics.lastPosition=nil
    metrics.lastError=nil; metrics.lastErrorAt=0; metrics.lastTarget=nil
    metrics.consecutiveFailures=0; metrics.rateSamples={}; metrics.observedGone=0
    metrics.lastRateSample=0; metrics.lastSample=0; metrics.roundStarted=os.clock()
    metrics.coinHistory={}; metrics.coinAttempts={}
    state.attempts=0; state.gone=0; metrics.roundAttempts=0; metrics.roundGone=0; metrics.roundPeak=0
    event('Session','Statistics reset',true)
end
local function validateConfiguration()
    local checks={
        Speed={16,45,24},FarmSpeed={4,16,10},
        MaxMarks={5,50,35},LowFPS={15,45,25},RetryDelay={2,15,4},
        MaxRetries={1,8,3},ScanInterval={.15,1,.35}
    }
    local changed=0
    for k,rule in pairs(checks) do
        local value=bounded(cfg[k],rule[1],rule[2],rule[3])
        if cfg[k]~=value then cfg[k]=value; changed=changed+1 end
    end
    if changed>0 then event('Settings','Repaired '..changed..' invalid settings') end
    return changed
end
local function connect(signal, fn)
    local c=signal:Connect(fn); connections[#connections+1]=c; return c
end
local function notice(title, body)
    if cfg.Alerts and window then pcall(function() window:Notify({title=title,content=body}) end) end
end
local function report(key, e)
    metrics.lastError=tostring(e); metrics.lastErrorAt=os.clock()
    metrics.failures[key]=(metrics.failures[key] or 0)+1
    event('Error',key..': '..tostring(e))
    if os.clock()-(state.errors[key] or -100)>12 then
        state.errors[key]=os.clock(); warn('[SH] '..key..': '..tostring(e)); notice(key,tostring(e))
    end
end
local function guarded(key, fn)
    local started=os.clock(); local ok, v=pcall(fn)
    workerResult(key,os.clock()-started,ok)
    if not ok then report(key,v) end; return ok,v
end
local function deep(root, path)
    for _,n in ipairs(path) do root=root and root:FindFirstChild(n); if not root then break end end
    return root
end
local function visible(gui)
    if not gui or not gui:IsA('GuiObject') then return false end
    local n=gui
    while n do
        if n:IsA('GuiObject') and not n.Visible then return false end
        if n:IsA('ScreenGui') and not n.Enabled then return false end
        n=n.Parent
    end
    return true
end
local function parts(p)
    local c=p and p.Character; local h=c and c:FindFirstChildOfClass('Humanoid')
    local r=c and c:FindFirstChild('HumanoidRootPart')
    return c,h,r
end
local function live(p)
    local _,h,r=parts(p); local d=state.data[p.Name]
    return h and r and h.Health>0 and not (type(d)=='table' and (d.Dead==true or d.Killed==true))
end
local function tool(p,name)
    local c=p.Character; local b=p:FindFirstChildOfClass('Backpack')
    local t=(c and c:FindFirstChild(name)) or (b and b:FindFirstChild(name))
    return t and t:IsA('Tool') and t or nil
end
local function role(p)
    if tool(p,'Knife') then return 'Murderer' end
    if tool(p,'Gun') then return 'Sheriff' end
    local d=state.data[p.Name]
    if type(d)=='table' and colors[d.Role] then return d.Role end
    if state.active and type(d)=='table' and d.Role=='Innocent' then return 'Innocent' end
    return 'Unknown'
end
local function findMap()
    for _,m in ipairs(workspace:GetChildren()) do
        if m.Name:lower()~='lobby' and m:FindFirstChild('CoinContainer') then return m end
    end
end
local function bagFull()
    return visible(deep(PG,{'MainGUI','Game','CoinBags','Container','Coin','FullBagIcon'}))
end
local function inLobby()
    return visible(deep(PG,{'MainGUI','Game','Waiting'}))
end
local function coinPart(o)
    if o:IsA('BasePart') then return o end
    local visual=o:FindFirstChild('CoinVisual')
    local p=visual and visual:FindFirstChild('MainCoin')
    if p and p:IsA('BasePart') then return p end
    return o:FindFirstChildWhichIsA('BasePart',true)
end
local function available(o,p)
    if not o or not p or not p:IsDescendantOf(workspace) then return false end
    if o:GetAttribute('Collected')==true then return false end
    if p.Transparency>=1 and not o:FindFirstChild('CoinVisual') then return false end
    return true
end
-- Shared coin cache: all UI, ESP and farming readers share a snapshot.
-- The cache is invalidated by container changes; a timed scan catches attribute changes.
local coinIndex={folder=nil,map=nil,items={},dirty=true,scannedAt=0,connections={},generation=0}
local function disconnectCoinIndex()
    for _,c in ipairs(coinIndex.connections) do pcall(function() c:Disconnect() end) end
    coinIndex.connections={}; coinIndex.folder=nil; coinIndex.map=nil
    coinIndex.items={}; coinIndex.dirty=true; coinIndex.scannedAt=0
    coinIndex.generation=coinIndex.generation+1
end
local function attachCoinIndex(folder)
    disconnectCoinIndex()
    coinIndex.folder=folder; coinIndex.map=state.map
    if not folder then return end
    local function dirty()
        coinIndex.dirty=true
        increment('coinContainerChanges')
    end
    coinIndex.connections[1]=folder.ChildAdded:Connect(dirty)
    coinIndex.connections[2]=folder.ChildRemoved:Connect(dirty)
    coinIndex.connections[3]=folder.DescendantAdded:Connect(dirty)
    coinIndex.connections[4]=folder.DescendantRemoving:Connect(dirty)
    event('Coins','Attached coin container')
end
local function coins(force)
    local folder=state.map and state.map:FindFirstChild('CoinContainer')
    if coinIndex.folder~=folder or coinIndex.map~=state.map then attachCoinIndex(folder) end
    if not folder then return {} end
    local now=os.clock()
    local interval=cfg.ScanInterval
    if cfg.Adaptive and state.fps>0 and state.fps<cfg.LowFPS then interval=math.max(interval,.65) end
    if force or coinIndex.dirty or now-coinIndex.scannedAt>=interval then
        local fresh={}
        for _,o in ipairs(folder:GetChildren()) do
            local part=coinPart(o)
            if available(o,part) then fresh[#fresh+1]={object=o,part=part} end
        end
        coinIndex.items=fresh; coinIndex.scannedAt=now; coinIndex.dirty=false
        increment('coinScans')
        metrics.peakCoins=math.max(metrics.peakCoins,#fresh)
        metrics.currentCoins=#fresh
    else increment('coinCacheHits') end
    -- Never expose the cached array to sorting or other callers that mutate it.
    local result={}
    for _,item in ipairs(coinIndex.items) do
        if available(item.object,item.part) then result[#result+1]=item end
    end
    return result
end
local function noteCoinAttempt(object,distance)
    local now=os.clock()
    local entry=metrics.coinAttempts[object]
    if not entry then entry={tries=0,first=now,last=now}; metrics.coinAttempts[object]=entry end
    entry.tries=entry.tries+1; entry.last=now; entry.distance=distance
    if metrics.lastTarget~=object then metrics.targetChanges=metrics.targetChanges+1 end
    metrics.lastTarget=object
    return entry
end
local function pruneCoinAttempts()
    local now=os.clock()
    for object,entry in pairs(metrics.coinAttempts) do
        if not object.Parent or now-entry.last>90 then metrics.coinAttempts[object]=nil end
    end
    for object,untilAt in pairs(state.skip) do
        if not object.Parent or now-untilAt>60 then state.skip[object]=nil end
    end
end
local function recordCoinResult(object,arrived,disappeared,elapsed)
    local entry=metrics.coinAttempts[object]
    local tries=entry and entry.tries or 1
    ringPush(metrics.coinHistory,{
        time=os.clock(),arrived=arrived,disappeared=disappeared,
        elapsed=elapsed,tries=tries,distance=entry and entry.distance or 0
    },60)
    if disappeared then
        metrics.observedGone=metrics.observedGone+1
        metrics.coinAttempts[object]=nil
        metrics.consecutiveFailures=0
        increment('coinDisappeared')
    else
        metrics.consecutiveFailures=metrics.consecutiveFailures+1
        increment('coinUnconfirmed')
    end
    if arrived then increment('coinArrivals') end
end
local function gunDrop()
    local o=state.map and state.map:FindFirstChild('GunDrop',true)
    if o and o:IsA('BasePart') then return o end
end
local function cancelMove()
    if state.move then pcall(function() state.move:Cancel() end); state.move=nil end
end
local function resetRound(newMap)
    if state.map then
        ringPush(metrics.roundResults,{
            round=state.round, duration=os.clock()-metrics.roundStarted,
            attempts=state.attempts-(metrics.roundAttempts or 0),
            disappeared=state.gone-(metrics.roundGone or 0),
            role=state.role, peak=metrics.roundPeak or 0
        },metrics.maxRoundResults)
        event('Round','Ended round '..state.round,true)
    end
    metrics.roundStarted=os.clock(); metrics.roundAttempts=state.attempts
    metrics.roundGone=state.gone; metrics.roundPeak=0
    metrics.coinAttempts={}; metrics.lastTarget=nil; metrics.consecutiveFailures=0
    disconnectCoinIndex()
    cancelMove(); state.map=newMap; state.data={}; state.seen={}; state.skip={}; state.coins=0
    state.blockedMap=nil; state.role='Unknown'; state.active=false
    if newMap then state.round=state.round+1; event('Round','Started round '..state.round,true) end
    if not cfg.Next and state.round>1 and cfg.Farm and controls.Farm then controls.Farm:Set(false) end
    -- Preserve requested settings during map transitions; workers still require an active round and the correct role.
    state.combat='Waiting for round'; state.farm=cfg.Farm and 'Waiting for round' or 'OFF'
end
local function updateRound()
    local m=findMap(); if m~=state.map then resetRound(m) end
    local _,h,r=parts(LP)
    local d=state.data[LP.Name]
    state.active=m~=nil and h~=nil and r~=nil and h.Health>0 and not inLobby()
        and not (type(d)=='table' and (d.Dead==true or d.Killed==true))
    state.role=role(LP)
    transition('Role',state.role); transition('Round state',state.active and 'Active' or 'Waiting')
    if not state.active then cancelMove() end
end
-- Role polling: only one request can be in flight; no per-frame server requests.
local roleBusy=false
local function refreshRoles()
    if roleBusy or not state.map then return end
    local remote=RS:FindFirstChild('GetPlayerData',true)
    if not remote or not remote:IsA('RemoteFunction') then return end
    roleBusy=true; local m=state.map
    task.spawn(function()
        local ok,data=pcall(function() return remote:InvokeServer() end)
        if alive and ok and type(data)=='table' and m==state.map then state.data=data end
        roleBusy=false
    end)
end
-- Visual layer: only create an adornment once per target, then update it.
local function removeMark(k)
    local a=marks[k]; if not a then return end
    if a.highlight then a.highlight:Destroy() end
    if a.bill then a.bill:Destroy() end
    marks[k]=nil
end
local function mark(k, target, p, label, color, keep)
    keep[k]=true; local a=marks[k]
    if a and (a.target~=target or a.part~=p or not a.highlight.Parent or not a.bill.Parent) then removeMark(k); a=nil end
    if not a then
        local h=Instance.new('Highlight'); h.Name='SH_Outline'; h.Adornee=target
        h.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop; h.FillTransparency=.78; h.OutlineTransparency=.08; h.Parent=target
        local b=Instance.new('BillboardGui'); b.Name='SH_Label'; b.Adornee=p; b.Size=UDim2.fromOffset(180,32)
        b.StudsOffset=Vector3.new(0,2.7,0); b.AlwaysOnTop=true; b.Parent=p
        local t=Instance.new('TextLabel'); t.Size=UDim2.fromScale(1,1); t.BackgroundTransparency=1
        t.Font=Enum.Font.GothamBold; t.TextSize=12; t.TextStrokeTransparency=.25; t.Parent=b
        a={highlight=h,bill=b,text=t,target=target,part=p}; marks[k]=a
    end
    a.highlight.FillColor=color; a.highlight.OutlineColor=color; a.text.TextColor3=color; a.text.Text=label
end
local function updateESP()
    local keep={}; local _,_,myRoot=parts(LP)
    local function label(base,p)
        if cfg.Distance and myRoot then return base..' | '..math.floor((p.Position-myRoot.Position).Magnitude)..' studs' end
        return base
    end
    if state.map then
        for _,p in ipairs(Players:GetPlayers()) do
            if p~=LP and live(p) then
                local r=role(p); local c,_,root=parts(p); local switch=r=='Hero' and 'Sheriff' or r
                if cfg[switch] and colors[r] and root then mark(p,c,root,label(p.DisplayName..' ['..r..']',root),colors[r],keep) end
            end
        end
        local gun=cfg.GunESP and gunDrop()
        if gun then mark(gun,gun,gun,label('GUN DROP',gun),colors.Gun,keep) end
        if cfg.CoinESP then
            local list=coins(); table.sort(list,function(a,b)
                if not myRoot then return false end
                return (a.part.Position-myRoot.Position).Magnitude<(b.part.Position-myRoot.Position).Magnitude
            end)
            local limit=cfg.MaxMarks
            if cfg.Adaptive and state.fps>0 and state.fps<cfg.LowFPS then limit=math.max(5,math.floor(limit/2)) end
            for i=1,math.min(#list,limit) do local v=list[i]; mark(v.object,v.part,v.part,label('COIN',v.part),colors.Coin,keep) end
        end
    end
    for k in pairs(marks) do if not keep[k] then removeMark(k) end end
    metrics.peakMarks=math.max(metrics.peakMarks,countKeys(marks))
end
local function equip(name)
    local t=tool(LP,name); local c,h=parts(LP)
    if not t or not c or not h or h.Health<=0 then return nil end
    if t.Parent~=c then h:EquipTool(t) end
    -- Do not dispatch an action until the tool is actually in the character.
    if t.Parent~=c then return nil end
    return t
end
local function nearest(filter, range)
    local _,_,root=parts(LP); if not root then return nil end
    local best,dist=nil,range or math.huge
    for _,p in ipairs(Players:GetPlayers()) do
        if p~=LP and live(p) and filter(p) then
            local _,_,r=parts(p); local d=(root.Position-r.Position).Magnitude
            if d<dist then best,dist=p,d end
        end
    end
    return best,dist
end
local function clearShot(target, destination)
    local c,_,r=parts(LP); local tc=target.Character
    if not r or not tc then return false end
    local params=RaycastParams.new(); params.FilterType=Enum.RaycastFilterType.Exclude; params.FilterDescendantsInstances={c}
    local hit=workspace:Raycast(r.Position,destination-r.Position,params)
    return not hit or hit.Instance:IsDescendantOf(tc)
end
local function targetPoint(p)
    local c,_,r=parts(p); local head=c and c:FindFirstChild('Head')
    return (head or r).Position
end
local shotBusy=false
local function shoot(target)
    if shotBusy then return false,'Waiting for shot' end
    local t=equip('Gun'); if not t then return false,'Gun missing' end
    local e=deep(t,{'KnifeLocal','CreateBeam','RemoteFunction'})
    if not e or not e:IsA('RemoteFunction') then return false,'Gun event unavailable' end
    local pos=targetPoint(target); if not clearShot(target,pos) then return false,'Target blocked' end
    shotBusy=true
    task.spawn(function()
        local ok,err=pcall(function() e:InvokeServer(1,pos,'AH2') end)
        shotBusy=false; if alive and not ok then report('Gun',err) end
    end)
    return true
end
local function combatStep()
    state.combat='OFF'
    if not (cfg.Shoot or cfg.Aim) then return end
    if not state.active then state.combat='Waiting for round'; return end
    local now=os.clock(); local r=state.role
    if r=='Sheriff' or r=='Hero' then
        if cfg.Aim or cfg.Shoot then
            local p=nearest(function(v) return role(v)=='Murderer' end,250)
            if not p then state.combat='Murderer not detected'; return end
            if cfg.Aim then
                local camera=workspace.CurrentCamera; local pos=targetPoint(p)
                if camera and clearShot(p,pos) then camera.CFrame=camera.CFrame:Lerp(CFrame.lookAt(camera.CFrame.Position,pos),.36) end
            end
            if cfg.Shoot and now-state.lastShot>=2.1 then
                state.lastShot=now; local ok,msg=shoot(p); state.combat=ok and ('Shot: '..p.Name) or msg
            else state.combat='Tracking '..p.Name end
        end
    elseif cfg.Shoot or cfg.Aim then state.combat='Incorrect role: '..tostring(r) end
end
-- One movement owner. A disappearing coin is not treated as confirmed currency.
local function travel(part,stillValid)
    local _,h,r=parts(LP); if not h or not r or h.Health<=0 then return false end
    cancelMove(); local pos=part.Position+Vector3.new(0,1.5,0)
    local distance=(r.Position-pos).Magnitude
    if not finite(distance) then return false end
    metrics.moves=metrics.moves+1; local origin=r.Position
    local speed=bounded(cfg.FarmSpeed,4,16,10)
    -- No upper duration cap: long travel must not exceed the chosen speed.
    local duration=math.max(distance/speed,.06)
    local tr=Tween:Create(r,TweenInfo.new(duration,Enum.EasingStyle.Linear),{CFrame=CFrame.new(pos)*r.CFrame.Rotation})
    state.move=tr; tr:Play(); local start=os.clock()
    repeat
        task.wait(.05)
        if not alive or not state.active or state.move~=tr or not stillValid() or LP.Character~=r.Parent or h.Health<=0 then
            tr:Cancel(); if state.move==tr then state.move=nil end
            metrics.aborts=metrics.aborts+1; increment('moveCancelled'); return false
        end
    until tr.PlaybackState~=Enum.PlaybackState.Playing or os.clock()-start>duration+.25
    if state.move==tr then state.move=nil end
    if tr.PlaybackState~=Enum.PlaybackState.Completed then
        tr:Cancel(); metrics.aborts=metrics.aborts+1; return false
    end
    metrics.distance=metrics.distance+(r.Position-origin).Magnitude
    local reached=(r.Position-pos).Magnitude<6
    if reached then metrics.arrivals=metrics.arrivals+1 else metrics.aborts=metrics.aborts+1 end
    return reached
end
local function farmStep()
    if not cfg.Farm then state.farm='OFF'; cancelMove(); return .3 end
    if not state.active then cancelMove(); state.farm='Waiting for round'; return .45 end
    if cfg.StopFull and bagFull() then cancelMove(); state.farm='Bag full - stopped'; return .6 end
    if state.blockedMap==state.map then state.farm='Round complete - stopped'; return .6 end
    local m=state.map; local list=coins(); state.coins=#list
    if #list==0 then
        cancelMove(); state.farm='No coins - stopped'; if not cfg.ResumeCoins then state.blockedMap=m end
        metrics.lastTarget=nil; increment('emptyPolls')
        return cfg.PauseEmpty and 1.2 or .6
    end
    local _,_,r=parts(LP); if not r then return .3 end
    local best,dist=nil,math.huge; local now=os.clock()
    for _,v in ipairs(list) do
        if (state.skip[v.object] or 0)<=now then
            local d=(r.Position-v.part.Position).Magnitude
            if d<dist then best,dist=v,d end
        end
    end
    if not best then cancelMove(); state.farm='No eligible coins - stopped'; return .6 end
    state.farm='Collecting nearest coin'; state.attempts=state.attempts+1
    local attempt=noteCoinAttempt(best.object,dist); local began=os.clock()
    local function valid() return alive and cfg.Farm and state.active and state.map==m and available(best.object,best.part) and not (cfg.StopFull and bagFull()) end
    local arrived=travel(best.part,valid)
    if arrived then task.wait(.2) end
    local disappeared=not available(best.object,best.part)
    recordCoinResult(best.object,arrived,disappeared,os.clock()-began)
    if disappeared then
        state.gone=state.gone+1; coinIndex.dirty=true
    else
        local delay=cfg.RetryDelay*math.min(attempt.tries,3)
        if attempt.tries>=cfg.MaxRetries then delay=math.max(delay,30) end
        state.skip[best.object]=os.clock()+delay
    end
    return .12
end
-- Player settings restore original values when disabled, on respawn, or unload.
local function restorePlayer()
    for h,s in pairs(state.originalSpeed) do if h.Parent then h.WalkSpeed=s end end
    for p,v in pairs(state.collision) do if p.Parent then p.CanCollide=v end end
    state.originalSpeed={}; state.collision={}
end
local function playerStep()
    local c,h=parts(LP); if not c or not h then return end
    if cfg.SpeedOn then
        if not state.originalSpeed[h] then state.originalSpeed[h]=h.WalkSpeed end
        if h.WalkSpeed~=cfg.Speed then h.WalkSpeed=cfg.Speed end
    elseif next(state.originalSpeed) then for obj,s in pairs(state.originalSpeed) do if obj.Parent then obj.WalkSpeed=s end end; state.originalSpeed={} end
    if cfg.Noclip then
        for _,p in ipairs(c:GetDescendants()) do if p:IsA('BasePart') then
            if state.collision[p]==nil then state.collision[p]=p.CanCollide end
            if p.CanCollide then p.CanCollide=false end
        end end
    elseif next(state.collision) then for p,v in pairs(state.collision) do if p.Parent then p.CanCollide=v end end; state.collision={} end
end
local function destroy()
    if not alive then return end
    alive=false; cancelMove(); restorePlayer(); disconnectCoinIndex()
    for _,c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    for k in pairs(marks) do removeMark(k) end
    if window then pcall(function() window:Unload() end) end
    if env.SH_MM2_Stop==destroy then env.SH_MM2_Stop=nil end
end
env.SH_MM2_Stop=destroy
local ok,rf=pcall(function() return loadstring(game:HttpGet('https://sirius.menu/gen2'))() end)
if not ok or not rf then destroy(); warn('[SH] Rayfield failed: '..tostring(rf)); return end
local made,w=pcall(function() return rf:CreateWindow({name='SCRIPT HUB',subtitle='MM2 | Eclipse Edition | v1.5',sidebarLayout=true,
    configuration={fileName='SH_MM2_Gen2',autoSave=true,autoLoad=true}}) end)
if not made or not w then destroy(); warn('[SH] Window failed: '..tostring(w)); return end
window=w
local function toggle(tab,key,name,description,persist)
    controls[key]=tab:CreateToggle({name=name,description=description,flag=key,value=cfg[key],forgetState=not persist,
        callback=function(v)
            cfg[key]=v==true
            event('Toggle',name..': '..(cfg[key] and 'ON' or 'OFF'),true)
            if key=='Farm' then
                cancelMove(); state.blockedMap=nil
                state.farm=not cfg.Farm and 'OFF' or (state.active and 'Scanning coins' or 'Waiting for active round')
            end
        end})
end
local function slider(tab,key,name,min,max,suffix)
    tab:CreateSlider({name=name,flag=key,value=cfg[key],range={min,max},increment=1,suffix=suffix,callback=function(v) if key=='FarmSpeed' then cfg[key]=bounded(v,4,16,10); cancelMove() else cfg[key]=v end end})
end
local home=window:CreateTab({name='Home'})
local visuals=window:CreateTab({name='Visuals'})
local combat=window:CreateTab({name='Combat'})
local farm=window:CreateTab({name='Auto Farm'})
local player=window:CreateTab({name='Player'})
local settings=window:CreateTab({name='Settings'})
local diagnostics=window:CreateTab({name='Diagnostics'})
home:CreateText({name='ECLIPSE EDITION',text='Rayfield Gen2 | PC / Mobile | All gameplay toggles default OFF.'})
statusText=home:CreateText({name='Live status',text='Waiting for map'})
fpsStat=home:CreateStat({name='FPS',value=0})
coinStat=farm:CreateStat({name='Map coins detected',value=0})
farmText=farm:CreateText({name='Farm status',text='OFF'})
combatText=combat:CreateText({name='Combat status',text='OFF'})
visuals:CreateSection({name='Role ESP'})
toggle(visuals,'Murderer','Murderer ESP','Red highlight',true)
toggle(visuals,'Sheriff','Sheriff / Hero ESP','Blue highlight',true)
toggle(visuals,'Innocent','Innocent ESP','Green highlight when role is known',true)
visuals:CreateSection({name='Objects'})
toggle(visuals,'GunESP','Gun ESP','Dropped gun marker',true)
toggle(visuals,'CoinESP','Coin ESP','Up to 35 nearest visible coins',true)
toggle(visuals,'Distance','Distance ESP','Show distance in studs',true)
combat:CreateSection({name='Sheriff / Hero'})
toggle(combat,'Aim','Aim Assist','Visible camera tracking; not silent aim',false)
toggle(combat,'Shoot','Auto Shoot Murderer','Attempts a shot with a clear line of sight',false)
toggle(combat,'Grab','Auto Grab Gun','Move toward dropped gun when not murderer',false)
farm:CreateSection({name='Coin collection'})
toggle(farm,'Farm','Slow Coin Farm','Nearest coin first; no movement without coins',false)
slider(farm,'FarmSpeed','Travel speed',4,16,' studs/s')
toggle(farm,'StopFull','Stop When Bag Full','Stops when full bag indicator is visible',true)
toggle(farm,'Next','Auto Farm Next Round','Keep farm enabled on new rounds',true)
toggle(farm,'ResumeCoins','Resume When Coins Appear','If OFF, wait for a new round after an empty map',true)
toggle(farm,'PauseEmpty','Low-power Empty Wait','No character movement when no coins remain',true)
slider(farm,'RetryDelay','Retry cooldown',2,15,' s')
slider(farm,'MaxRetries','Attempts before long cooldown',1,8,'')
local farmRateText=farm:CreateText({name='Collection activity',text='Waiting for data'})
local farmDetailText=farm:CreateText({name='Movement details',text='No movement yet'})
player:CreateSection({name='Movement'})
toggle(player,'SpeedOn','Speed Boost','Local walk speed',false)
slider(player,'Speed','Walk speed',16,45,' studs/s')
toggle(player,'Jump','Infinite Jump','Jump again while airborne',false)
toggle(player,'Noclip','Noclip','Local character collision toggle',false)
settings:CreateSection({name='Preferences'})
toggle(settings,'FPS','FPS Counter','Update FPS readout',true)
toggle(settings,'Alerts','Error notifications','Rate-limited warnings',true)
settings:CreateSection({name='Performance'})
toggle(settings,'Adaptive','Adaptive visual quality','Reduces coin markers and scan frequency at low FPS',true)
slider(settings,'MaxMarks','Maximum coin markers',5,50,'')
slider(settings,'LowFPS','Low FPS threshold',15,45,' FPS')
toggle(settings,'Verbose','Detailed console log','Local event history in developer console',true)
toggle(settings,'AutoDiagnostics','Live diagnostics','Updates diagnostic panels periodically',true)
toggle(settings,'AFK','Anti-AFK','VirtualUser support required',false)
settings:CreateButton({name='Save preferences',callback=function() local success=window:Save(); notice('Settings',success and 'Saved' or 'Save unavailable') end})
settings:CreateButton({name='Discord',callback=function() local url='https://discord.gg/qJPGNJdze'; if setclipboard then setclipboard(url); notice('Discord','Invite copied') else notice('Discord',url) end end})
settings:CreateButton({name='Stop all gameplay features',callback=function()
    for _,k in ipairs({'Shoot','Aim','Grab','Farm','SpeedOn','Jump','Noclip','AFK'}) do controls[k]:Set(false) end
    cancelMove(); restorePlayer(); notice('Script Hub','Gameplay stopped')
end})
settings:CreateButton({name='Unload Script Hub',callback=destroy})
connect(UIS.JumpRequest,function() if alive and cfg.Jump then local _,h=parts(LP); if h and h.Health>0 then h:ChangeState(Enum.HumanoidStateType.Jumping) end end end)
connect(LP.CharacterRemoving,function() cancelMove(); restorePlayer(); state.active=false; event('Character','Character removed'); metrics.lastPosition=nil end)
connect(LP.CharacterAdded,function() event('Character','Character spawned'); metrics.lastPosition=nil; coinIndex.dirty=true end)
connect(LP.Idled,function() if cfg.AFK and alive then guarded('Anti-AFK',function() local v=game:GetService('VirtualUser'); v:CaptureController(); v:ClickButton2(Vector2.new(0,0)) end) end end)
local frames,elapsed=0,0
connect(Run.RenderStepped,function(dt) frames=frames+1; elapsed=elapsed+dt; if elapsed>=1 then state.fps=math.floor(frames/elapsed+.5); frames=0; elapsed=0 end end)
connect(Run.Stepped,function() if alive then guarded('Movement',playerStep) end end)
-- Diagnostic inspection is read-only: it checks object availability but never fires remotes.
local function checkObject(root,path,className)
    local object=deep(root,path)
    if not object then return 'Not found' end
    if className and not object:IsA(className) then return 'Unexpected class: '..object.ClassName end
    return 'Found ('..object.ClassName..')'
end
local function inspectEnvironment()
    local entries={}
    local function add(label,status,detail)
        entries[#entries+1]={label=label,status=status,detail=detail or ''}
    end
    local function found(v) return v and 'OK' or 'WAIT' end
    local character,humanoid,root=parts(LP)
    add('Character',found(character),character and character.Name or 'Waiting for spawn')
    add('Humanoid',found(humanoid),humanoid and ('Health '..numberLabel(humanoid.Health,0)) or 'Unavailable')
    add('Root part',found(root),root and root.ClassName or 'Unavailable')
    add('Camera',found(workspace.CurrentCamera),'Required for camera assist')
    add('Map',found(state.map),state.map and state.map.Name or 'Waiting for round')
    local folder=state.map and state.map:FindFirstChild('CoinContainer')
    add('Coin container',found(folder),folder and (tostring(#folder:GetChildren())..' children') or 'No active container')
    local roleRemote=RS:FindFirstChild('GetPlayerData',true)
    add('Role data remote',found(roleRemote and roleRemote:IsA('RemoteFunction')),roleRemote and roleRemote.ClassName or 'Not discovered')
    local gun=tool(LP,'Gun')
    if gun then
        local value=checkObject(gun,{'KnifeLocal','CreateBeam','RemoteFunction'},'RemoteFunction')
        add('Gun interface',value:sub(1,5)=='Found' and 'OK' or 'WAIT',value)
    else add('Gun interface','N/A','No gun equipped or in backpack') end
    local bag=deep(PG,{'MainGUI','Game','CoinBags','Container','Coin','FullBagIcon'})
    add('Bag indicator',found(bag),bag and ('Visible: '..tostring(visible(bag))) or 'GUI path unavailable')
    local waiting=deep(PG,{'MainGUI','Game','Waiting'})
    add('Waiting indicator',found(waiting),waiting and ('Visible: '..tostring(visible(waiting))) or 'GUI path unavailable')
    add('Clipboard',type(setclipboard)=='function' and 'OK' or 'N/A','Optional; local copy only')
    add('Rayfield window',window and 'OK' or 'WAIT','Existing loaded interface')
    return entries
end
local function runLocalTests()
    local tests={}
    local function test(name,fn)
        local ok,result=pcall(fn)
        tests[#tests+1]={name=name,passed=ok and result==true,error=not ok and tostring(result) or nil}
    end
    test('Numeric bounds',function() return bounded(90,1,10,5)==10 and bounded(-3,1,10,5)==1 end)
    test('Non-finite settings',function() return bounded(math.huge,1,10,5)==5 and not finite(0/0) end)
    test('Ring capacity',function()
        local list={}; for i=1,12 do ringPush(list,i,5) end
        return #list==5 and list[1]==8 and list[5]==12
    end)
    test('Duration formatting',function() return durationLabel(65)=='01m 05s' and durationLabel(3601)=='1h 00m 01s' end)
    test('Sample statistics',function()
        local mean,lo,hi,n=rateStats({{value=10},{value=20},{value=30}},'value')
        return mean==20 and lo==10 and hi==30 and n==3
    end)
    test('Empty samples',function()
        local mean,lo,hi,n=rateStats({},'fps'); return mean==0 and lo==0 and hi==0 and n==0
    end)
    test('Dictionary count',function() return countKeys({a=true,b=false,c=0})==3 end)
    test('Coin empty snapshot',function()
        if not state.map then return #coins()==0 end
        return type(coins())=='table'
    end)
    test('Config validation',function() validateConfiguration(); return cfg.MaxMarks>=5 and cfg.MaxMarks<=50 end)
    local passed=0; local lines={}
    for _,result in ipairs(tests) do
        if result.passed then passed=passed+1 end
        lines[#lines+1]=(result.passed and 'PASS ' or 'FAIL ')..result.name..(result.error and (': '..result.error) or '')
    end
    event('Diagnostics','Local tests '..passed..'/'..#tests,true)
    return passed,#tests,table.concat(lines,' | ')
end
local function sampleSession()
    local now=os.clock()
    local dt=math.max(0,math.min(3,now-metrics.lastTick)); metrics.lastTick=now
    transition('Farm',state.farm); transition('Combat',state.combat)
    local mode=state.farm
    if cfg.Farm and state.active then
        if mode:find('Collecting',1,true) then metrics.farmSeconds=metrics.farmSeconds+dt
        elseif mode:find('No coins',1,true) or mode:find('No eligible',1,true) then metrics.emptySeconds=metrics.emptySeconds+dt
        elseif mode:find('Bag full',1,true) then metrics.bagSeconds=metrics.bagSeconds+dt
        else metrics.idleSeconds=metrics.idleSeconds+dt end
    elseif cfg.Farm and not state.active then metrics.deadSeconds=metrics.deadSeconds+dt end
    metrics.roundPeak=math.max(metrics.roundPeak or 0,state.coins)
    if state.fps>0 then
        metrics.minFPS=metrics.minFPS and math.min(metrics.minFPS,state.fps) or state.fps
        metrics.maxFPS=math.max(metrics.maxFPS,state.fps)
    end
    if now-metrics.lastSample>=1 then
        metrics.lastSample=now
        ringPush(metrics.samples,{time=now,fps=state.fps,coins=state.coins,marks=countKeys(marks)},metrics.maxSamples)
    end
    if now-metrics.lastRateSample>=2 then
        metrics.lastRateSample=now
        ringPush(metrics.rateSamples,{time=now,gone=state.gone},31)
    end
    pruneCoinAttempts()
    local warningCount=0
    for _,worker in pairs(metrics.workers) do if worker.consecutive>=3 then warningCount=warningCount+1 end end
    if warningCount>0 then metrics.runHealth='Worker errors: '..warningCount
    elseif state.fps>0 and state.fps<cfg.LowFPS then metrics.runHealth='Low FPS'
    elseif not state.active then metrics.runHealth='Waiting for active round'
    else metrics.runHealth='Workers responding' end
end
local function sessionReport()
    local mean,lo,hi,n=rateStats(metrics.samples,'fps')
    local coinMean,coinMin,coinMax=rateStats(metrics.samples,'coins')
    local efficiency=metrics.moves>0 and metrics.arrivals*100/metrics.moves or 0
    local lines={
        'Script Hub MM2 | v1.5 local diagnostics',
        'Runtime: '..durationLabel(os.clock()-metrics.started),
        'Health: '..metrics.runHealth,
        'Round: '..state.round..' | Role: '..state.role,
        'Farm: '..state.farm..' | Combat: '..state.combat,
        'Attempts: '..state.attempts..' | Coin objects disappeared: '..state.gone,
        'Disappearance is not proof of currency credited by server.',
        'Visible coins: '..state.coins..' | Peak: '..metrics.peakCoins,
        'Recent object disappearance/min: '..numberLabel(recentCoinRate(),1),
        'Active collection: '..durationLabel(metrics.farmSeconds),
        'Empty wait: '..durationLabel(metrics.emptySeconds),
        'Full bag wait: '..durationLabel(metrics.bagSeconds),
        'Other farm wait: '..durationLabel(metrics.idleSeconds+metrics.deadSeconds),
        'Movement attempts: '..metrics.moves..' | Arrivals: '..metrics.arrivals..' | Aborts: '..metrics.aborts,
        'Movement completion: '..numberLabel(efficiency,1)..'%',
        'Completed travel distance: '..numberLabel(metrics.distance,1)..' studs',
        'Coin scans: '..(metrics.counts.coinScans or 0)..' | Cache hits: '..(metrics.counts.coinCacheHits or 0),
        'FPS samples: '..n..' | Avg/min/max: '..numberLabel(mean,1)..'/'..lo..'/'..hi,
        'Coin samples avg/min/max: '..numberLabel(coinMean,1)..'/'..coinMin..'/'..coinMax,
        'Markers now: '..countKeys(marks)..' | Peak: '..metrics.peakMarks,
        'Worker results:'
    }
    local keys={}
    for key in pairs(metrics.workers) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local w=metrics.workers[key]
        local avg=w.runs>0 and w.total*1000/w.runs or 0
        lines[#lines+1]=string.format('%s: %d calls, %d errors, %.2f ms avg',key,w.runs,w.errors,avg)
    end
    lines[#lines+1]='Environment checks (read-only):'
    for _,entry in ipairs(inspectEnvironment()) do
        lines[#lines+1]=entry.status..' '..entry.label..' - '..entry.detail
    end
    lines[#lines+1]='Recent completed rounds:'
    for _,round in ipairs(metrics.roundResults) do
        lines[#lines+1]=string.format('Round %d | %s | %s | attempts %d | disappeared %d',round.round,round.role,durationLabel(round.duration),round.attempts,round.disappeared)
    end
    lines[#lines+1]='Recent events:'
    for i=math.max(1,#metrics.events-19),#metrics.events do
        local e=metrics.events[i]
        lines[#lines+1]='['..durationLabel(e.time-metrics.started)..'] '..e.kind..': '..e.message..(e.repeated>1 and (' x'..e.repeated) or '')
    end
    return table.concat(lines,'\n')
end
local diagHealth=diagnostics:CreateText({name='Worker health',text='Starting'})
local diagFPS=diagnostics:CreateText({name='Performance samples',text='Waiting for samples'})
local diagWorkers=diagnostics:CreateText({name='Worker activity',text='Starting'})
local diagRound=diagnostics:CreateText({name='Round summary',text='No completed rounds'})
local diagEvents=diagnostics:CreateText({name='Recent events',text='No events yet'})
local diagResult=diagnostics:CreateText({name='Inspection result',text='Run a local check below'})
local diagTests=diagnostics:CreateText({name='Self-test result',text='Not run'})
local diagErrors=diagnostics:CreateText({name='Errors',text='No recorded errors'})
local function updateDiagnostics()
    if not cfg.AutoDiagnostics then return end
    local mean,lo,hi,n=rateStats(metrics.samples,'fps')
    diagHealth:Set(metrics.runHealth..' | Uptime: '..durationLabel(os.clock()-metrics.started))
    diagFPS:Set('FPS avg/min/max: '..numberLabel(mean,1)..'/'..lo..'/'..hi..' | Samples: '..n)
    local jobs={}
    for name,worker in pairs(metrics.workers) do
        jobs[#jobs+1]=name..': '..worker.runs..' / '..worker.errors..' errors'
    end
    table.sort(jobs); diagWorkers:Set(table.concat(jobs,' | '))
    local last=metrics.roundResults[#metrics.roundResults]
    if last then diagRound:Set('Round '..last.round..' | '..last.role..' | '..durationLabel(last.duration)..' | '..last.disappeared..' objects disappeared') end
    local recent={}
    for i=math.max(1,#metrics.events-3),#metrics.events do
        local e=metrics.events[i]; recent[#recent+1]=e.kind..': '..e.message
    end
    if #recent>0 then diagEvents:Set(table.concat(recent,' | ')) end
    diagErrors:Set(metrics.lastError and ('Last: '..metrics.lastError:sub(1,160)) or 'No recorded errors')
end
diagnostics:CreateSection({name='Local verification'})
diagnostics:CreateButton({name='Inspect MM2 objects',callback=function()
    local entries=inspectEnvironment(); local lines={}; local ok=0
    for _,entry in ipairs(entries) do
        if entry.status=='OK' then ok=ok+1 end
        lines[#lines+1]=entry.label..': '..entry.status
    end
    diagResult:Set(ok..'/'..#entries..' available | '..table.concat(lines,' | '))
    event('Diagnostics','Environment inspected',true)
end})
diagnostics:CreateButton({name='Run local self-tests',callback=function()
    local passed,total,details=runLocalTests()
    diagTests:Set(passed..'/'..total..' passed | '..details)
end})
diagnostics:CreateButton({name='Copy local session report',callback=function()
    local reportText=sessionReport(); metrics.lastReport=reportText
    if type(setclipboard)=='function' then
        local success=pcall(setclipboard,reportText)
        if success then notice('Diagnostics','Report copied'); return end
    end
    print(reportText); notice('Diagnostics','Report printed to console')
end})
diagnostics:CreateButton({name='Reset session statistics',callback=function()
    clearMetrics(); notice('Diagnostics','Local session counters reset')
end})
local function loop(name,interval,fn)
    task.spawn(function() while alive do local yes,delay=guarded(name,fn); task.wait(yes and type(delay)=='number' and delay or interval) end end)
end
loop('Round',.25,updateRound)
loop('Roles',1.5,refreshRoles)
loop('ESP',.3,function() updateESP(); if cfg.Adaptive and state.fps>0 and state.fps<cfg.LowFPS then return .65 end; return .3 end)
loop('Combat',.12,combatStep)
loop('Farm',.4,function()
    -- Gun pickup and coin farm share this single worker so they never fight over movement.
    if cfg.Grab and state.active and state.role~='Murderer' and not tool(LP,'Gun') then
        local g=gunDrop(); local m=state.map
        if g and os.clock()-state.lastGrab>2 then
            state.lastGrab=os.clock(); state.farm='Moving to dropped gun'
            travel(g,function() return cfg.Grab and state.map==m and g:IsDescendantOf(workspace) and state.role~='Murderer' end)
            return .35
        end
    end
    return farmStep()
end)
loop('Status',.75,function()
    local list=coins(); state.coins=#list
    statusText:Set(string.format('Role: %s | Round: %d | %s',state.role,state.round,state.active and 'ACTIVE' or 'WAITING'))
    farmText:Set((cfg.Farm and 'Enabled' or 'Disabled')..' | '..state.farm..' | Attempts: '..state.attempts..' | Disappeared: '..state.gone..' (not confirmed currency)')
    combatText:Set('Role: '..tostring(state.role)..' | Aim: '..(cfg.Aim and 'ON' or 'OFF')..' | Auto Shoot: '..(cfg.Shoot and 'ON' or 'OFF')..' | '..state.combat); coinStat:Set(state.coins); fpsStat:Set(cfg.FPS and state.fps or 0)
    farmRateText:Set('Observed disappearances/min: '..numberLabel(recentCoinRate(),1)..' | Empty wait: '..durationLabel(metrics.emptySeconds)..' | Not confirmed currency')
    farmDetailText:Set('Moves: '..metrics.moves..' | Arrived: '..metrics.arrivals..' | Cancelled / failed: '..metrics.aborts..' | Cached scans: '..(metrics.counts.coinCacheHits or 0))
end)
loop('Session',1,sampleSession)
loop('Diagnostics',2,updateDiagnostics)
loop('Config check',12,function() validateConfiguration() end)
event('Session','Script Hub v1.5 initialized',true)
notice('Script Hub loaded','Rayfield Gen2 | Combat and farm default OFF')
