-- Tests of the menu and timing logic with a simulated CommandPost. Run: lua tests/test_plugin.lua
local T = { tasks = {}, timers = {}, set = {}, notes = {}, language = "en-US", pick = {} }
local watcher = { launched = 1, terminated = 2 }
function watcher.new(fn) T.event = fn return { start = function() end } end
local function newTimer(kind)
    return function(seconds, fn)
        local t = { seconds = seconds, fn = fn, kind = kind, on = true }
        function t:stop() self.on = false end
        T.timers[#T.timers + 1] = t
        return t
    end
end
_G.hs = { execute = function(command) T.executed = command end }
local modules = {
    ["hs.application"] = { applicationsForBundleID = function() return {} end },
    ["hs.application.watcher"] = watcher,
    ["hs.dialog"] = {
        chooseFileOrFolder = function() local p = table.remove(T.pick, 1) return p and { ["1"] = p } end,
        blockAlert = function(_, _, first) T.welcomed = true return first end,
    },
    ["hs.fs"] = { attributes = function(path) return path ~= "/gone" and "directory" or nil end },
    ["hs.host"] = { locale = { preferredLanguages = function() return { T.language } end } },
    ["hs.menubar"] = { new = function()
        T.bar = { setTitle = function(s, t) s.title = t end, setMenu = function(s, f) s.items = f end, delete = function() T.bar = nil end }
        return T.bar
    end },
    ["hs.notify"] = { show = function(_, _, message) T.notes[#T.notes + 1] = message end },
    ["hs.settings"] = { get = function(k) return T.set[k] end, set = function(k, v) T.set[k] = v end },
    ["hs.task"] = { new = function(_, done, args)
        local t = { done = done, args = args, start = function(s) return s end }
        T.tasks[#T.tasks + 1] = t
        return t
    end },
    ["hs.timer"] = { doEvery = newTimer("every"), doAfter = newTimer("after") },
    ["hs.logger"] = { new = function() return { i = function() end } end },
    ["cp.apple.finalcutpro"] = { activeLibraryPaths = function() return { "/ext/Open.fcpbundle" } end },
}
local realRequire = require
_G.require = function(name) return assert(modules[name], "unexpected module " .. name) end
local plugin = dofile("plugin/fcp-backup/init.lua")
_G.require = realRequire

local env = { pathToAbsolute = function(_, f) return f == "backup.sh" and "/p/backup.sh" or nil end }
plugin.init({}, env)
local fcp = { bundleID = function() return "com.apple.FinalCut" end, pid = function() return 7 end }
local quit = { bundleID = function() end, pid = function() return 7 end }
local function item(title)
    for _, i in ipairs(T.bar.items()) do if i.title:find(title, 1, true) then return i end end
    error("no menu item: " .. title)
end
local function last(list) return list[#list] end

assert(#T.timers == 0 and not T.bar, "nothing runs without Final Cut Pro")
T.event("Final Cut Pro", 1, fcp)
assert(T.timers[1].kind == "every" and T.timers[1].seconds == 300)
assert(T.bar.title == "FCP ⚠︎", "warns while there is no destination")
T.pick = { "/dest" }
last(T.timers).fn()
assert(T.welcomed and T.set["fcpBackup.destination"] == "/dest", "first run asks for a folder")
assert(table.concat(T.tasks[1].args, "|") == "-n|10|/bin/bash|/p/backup.sh|backup|/dest|/ext/Open.fcpbundle")
assert(T.bar.title == "FCP ↻")

T.timers[1].fn()
assert(#T.tasks == 1, "no parallel backups")
T.tasks[1].done(0, "SAVED\n")
assert(#T.tasks == 2, "a queued backup follows")
T.tasks[2].done(3, "")
assert(last(T.notes):find("free space") and T.bar.title == "FCP ⚠︎")
T.timers[1].fn() last(T.tasks).done(1, "")
assert(#T.notes == 1, "repeated failures are not repeated to the user")
T.timers[1].fn() last(T.tasks).done(0, "")
assert(T.bar.title == "FCP ✓")

item("Interval").menu[3].fn()
assert(not T.timers[1].on and last(T.timers).seconds == 900)
item("Automatically").fn()
assert(T.bar.title == "FCP ⏸" and not last(T.timers).on)
item("Automatically").fn()
assert(last(T.timers).on)

T.pick = { "/dest/x.tar.gz", "/target" }
item("Restore").fn()
assert(table.concat(last(T.tasks).args, "|") == "/p/backup.sh|restore|/dest/x.tar.gz|/target")
last(T.tasks).done(0, "RESTORED:/target/It's.fcpbundle\n")
assert(T.executed == "/usr/bin/open -R '/target/It'\\''s.fcpbundle'")

local n = #T.tasks
T.event("Final Cut Pro", 2, quit)
assert(not T.bar and last(T.timers).kind == "after", "a final backup is scheduled on quit")
last(T.timers).fn()
assert(#T.tasks == n + 1)
last(T.tasks).done(0, "")

T.set["fcpBackup.destination"] = nil
T.set["fcpMentes.celmappa"] = "/gone"
T.event("Final Cut Pro", 1, fcp)
last(T.timers).fn()
assert(last(T.notes):find("not available"), "old settings are used, missing folder reported")
print("All tests passed")
