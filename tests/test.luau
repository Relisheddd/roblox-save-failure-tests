local Replay = require("../scripts/save_failure_replay")
local passed = 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if not ok then print("FAIL: "..name.." — "..tostring(err)); os.exit(1) end
    passed += 1; print("PASS: "..name)
end
local function eq(a,b) assert(a==b,"expected "..tostring(b)..", got "..tostring(a)) end
local function fake(initial)
    local f={data=initial,calls=0,failures=0,commitThenError=0,order={}}
    function f:getAsync(_, bypass) assert(bypass==true,"reconciliation must request a fresh read"); return self.data end
    function f:updateAsync(key, transform)
        self.calls += 1; table.insert(self.order,self.calls)
        if self.failures > 0 then self.failures -= 1; error("transient") end
        local nextValue=transform(self.data)
        if nextValue ~= nil then self.data=nextValue end
        if self.commitThenError > 0 then self.commitThenError -= 1; error("response lost after commit") end
        return self.data
    end
    return f
end
local defaults={revision=1,coins=0}
test("successful existing profile load is copied", function()
    local stored={revision=3,coins=20}; local s=fake(stored); local state=Replay.loadProfile(s,"u1",defaults)
    eq(state.status,"loaded"); eq(state.isNew,false); state.data.coins=0; eq(stored.coins,20)
end)
test("confirmed missing key uses safe new-profile defaults", function()
    local state=Replay.loadProfile(fake(nil),"u1",defaults); eq(state.canSave,true); eq(state.isNew,true); eq(state.data.coins,0)
end)
test("load outage never supplies saveable defaults", function()
    local s=fake(nil); function s:getAsync() error("offline") end
    local state=Replay.loadProfile(s,"u1",defaults); eq(state.status,"load_failed"); eq(state.data,nil); eq(state.canSave,false)
    eq(Replay.saveProfile(state,s,"u1",{revision=1},{}),false)
end)
test("malformed identifiers and hostile stored value fail closed", function()
    eq(Replay.loadProfile(fake(nil),"",defaults).canSave,false)
    local s=fake("not-a-profile"); eq(Replay.loadProfile(s,"u1",defaults).status,"load_failed")
end)
test("transient update error retries with a bounded attempt count", function()
    local s=fake({revision=0,coins=0}); s.failures=1
    local ok=Replay.saveProfile({status="loaded",canSave=true},s,"u1",{revision=1,coins=4},{maxAttempts=2})
    eq(ok,true); eq(s.calls,2); eq(s.data.coins,4)
end)
test("unknown outcome committed before error reconciles without duplicate overwrite", function()
    local s=fake({revision=0,coins=0}); s.commitThenError=1
    local ok,why=Replay.saveProfile({status="loaded",canSave=true},s,"u1",{revision=5,coins=9},{maxAttempts=2})
    eq(ok,true); eq(why,"reconciled_after_unknown_outcome"); eq(s.calls,1); eq(s.data.revision,5)
end)
test("stale replay cannot overwrite a newer revision", function()
    local s=fake({revision=8,coins=800})
    local ok,why=Replay.saveProfile({status="loaded",canSave=true},s,"u1",{revision=2,coins=2},{maxAttempts=1})
    eq(ok,true); eq(why,"already_newer"); eq(s.data.revision,8); eq(s.data.coins,800)
end)
test("newer queued write waits for exhausted older operation", function()
    local s=fake({revision=0,coins=0}); s.failures=2
    local ok,detail=Replay.replayInOrder({status="loaded",canSave=true},s,"u1",{{revision=1,coins=1},{revision=2,coins=2}},{maxAttempts=2})
    eq(ok,false); eq(detail.index,1); eq(s.calls,2); eq(s.data.revision,0)
end)
test("ordered replay applies revisions in order after retry", function()
    local s=fake({revision=0,coins=0}); s.failures=1
    local ok,detail=Replay.replayInOrder({status="loaded",canSave=true},s,"u1",{{revision=1,coins=1},{revision=2,coins=2}},{maxAttempts=2})
    eq(ok,true); eq(detail.count,2); eq(s.data.revision,2); eq(s.data.coins,2); eq(s.calls,3)
end)
test("session handoff conflict refuses stale writer", function()
    local s=fake({revision=3,coins=3,sessionId="server-B"})
    local ok,why=Replay.saveProfile({status="loaded",canSave=true,sessionId="server-A"},s,"u1",{revision=4,coins=4},{maxAttempts=1})
    eq(ok,false); eq(why,"session_conflict_or_aborted"); eq(s.data.sessionId,"server-B")
end)
test("invalid retry limits and cyclic payloads do not become success", function()
    local s=fake({revision=0}); local state={status="loaded",canSave=true}
    eq(select(2,Replay.saveProfile(state,s,"u1",{revision=1},{maxAttempts=99})),"invalid_attempt_limit")
    local cyclic={revision=1}; cyclic.self=cyclic
    local ok, result=Replay.saveProfile(state,s,"u1",cyclic,{maxAttempts=1})
    eq(ok,false); eq(result,"invalid_snapshot_data")
end)
test("cyclic defaults and stored data fail closed instead of throwing", function()
    local cyclic={revision=1}; cyclic.self=cyclic
    local defaults=Replay.loadProfile(fake(nil),"u1",cyclic)
    eq(defaults.status,"load_failed"); eq(defaults.canSave,false)
    local stored=Replay.loadProfile(fake(cyclic),"u1",{revision=1})
    eq(stored.status,"load_failed"); eq(stored.canSave,false)
end)
test("bad options, corrupt current revisions, and sparse replay fail closed", function()
    local s=fake({revision=0}); local state={status="loaded",canSave=true}
    eq(select(2,Replay.saveProfile(state,s,"u1",{revision=1},"bad")),"invalid_save_options")
    local corrupt=fake({coins=99})
    eq(Replay.saveProfile(state,corrupt,"u1",{revision=1,coins=1},{maxAttempts=1}),false)
    eq(corrupt.data.coins,99)
    local sparse=fake({revision=0})
    local ok,detail=Replay.replayInOrder(state,sparse,"u1",{[1]={revision=1},[3]={revision=3}})
    eq(ok,false); eq(detail.reason,"sparse_snapshots"); eq(sparse.calls,0)
end)
test("snapshot with cyclic payload is rejected before any datastore call", function()
    local s=fake({revision=0}); local cyclic={revision=1}; cyclic.self=cyclic
    local ok,why=Replay.saveProfile({status="loaded",canSave=true},s,"u1",cyclic,{maxAttempts=2})
    eq(ok,false); eq(why,"invalid_snapshot_data"); eq(s.calls,0)
end)
test("skill regression detects default overwrite in buggy app and passes corrected app", function()
    local Buggy = require("./sample_app/save_buggy")
    local Correct = require("./sample_app/save_correct")
    local function safeAfterFailedLoad(app)
        local store={writes=0}
        function store:getAsync() error("simulated outage") end
        function store:setAsync() self.writes += 1 end
        local state=app.load(store,"User_7",{coins=0})
        app.save(store,"User_7",state)
        return store.writes == 0
    end
    eq(safeAfterFailedLoad(Buggy),false)
    eq(safeAfterFailedLoad(Correct),true)
end)
test("yielding datastore request resumes inside the bounded operation", function()
    local s=fake({revision=0,coins=0})
    function s:updateAsync(key,transform)
        coroutine.yield("write-paused")
        local nextValue=transform(self.data)
        self.data=nextValue
        return self.data
    end
    local thread=coroutine.create(function()
        return Replay.saveProfile({status="loaded",canSave=true},s,"u1",{revision=1,coins=7},{maxAttempts=1})
    end)
    local started,marker=coroutine.resume(thread)
    eq(started,true); eq(marker,"write-paused")
    local resumed,ok,why=coroutine.resume(thread)
    eq(resumed,true); eq(ok,true); eq(why,"saved"); eq(s.data.coins,7)
end)
test("repeated UpdateAsync transform invocation does not regress newer state", function()
    local s=fake({revision=2,coins=20}); local transforms=0
    function s:updateAsync(key,transform)
        transforms+=1
        local discarded=transform({revision=0,coins=0})
        eq(discarded.revision,3)
        local current=transform(self.data)
        self.data=current
        return self.data
    end
    local ok,why=Replay.saveProfile({status="loaded",canSave=true},s,"u1",{revision=3,coins=30},{maxAttempts=1})
    eq(ok,true); eq(why,"saved"); eq(transforms,1); eq(s.data.coins,30)
end)
test("revision counters above exact integer precision are rejected", function()
    local state={status="loaded",canSave=true}; local s=fake({revision=0})
    local unsafe = 9007199254740992
    eq(select(2,Replay.saveProfile(state,s,"u1",{revision=unsafe},{maxAttempts=1})),"invalid_save_arguments")
    local corrupt=fake({revision=unsafe})
    eq(Replay.saveProfile(state,corrupt,"u1",{revision=unsafe+2},{maxAttempts=1}),false)
    eq(corrupt.data.revision,unsafe)
    eq(s.calls,0)
end)
test("NaN and infinity retry budgets are rejected", function()
    local state={status="loaded",canSave=true}; local s=fake({revision=0})
    eq(select(2,Replay.saveProfile(state,s,"u1",{revision=1},{maxAttempts=0/0})),"invalid_attempt_limit")
    eq(select(2,Replay.saveProfile(state,s,"u1",{revision=1},{maxAttempts=math.huge})),"invalid_attempt_limit")
    eq(s.calls,0)
end)
print("OK: "..passed.." save-replay scenarios")
