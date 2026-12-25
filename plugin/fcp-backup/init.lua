--- FCP Backup: a CommandPost plugin that backs up Final Cut Pro libraries
--- while Final Cut Pro is running, and once more after it quits.

local require     = require
local hs          = _G.hs

local application = require "hs.application"
local appWatcher  = require "hs.application.watcher"
local dialog      = require "hs.dialog"
local fs          = require "hs.fs"
local menubar     = require "hs.menubar"
local notify      = require "hs.notify"
local settings    = require "hs.settings"
local task        = require "hs.task"
local timer       = require "hs.timer"
local log         = require "hs.logger".new "fcpBackup"

local VERSION     = "1.1.0"
local HOME        = os.getenv("HOME")
local LOGFILE     = HOME .. "/Library/Logs/fcp-backup.log"
local INTERVALS   = { 5, 10, 15, 30, 60 }
local FCP         = {
    ["com.apple.FinalCut"]      = true,     -- one-time purchase
    ["com.apple.FinalCutApp"]   = true,     -- Apple Creator Studio
    ["com.apple.FinalCutTrial"] = true,
}

local STRINGS = {
    en = {
        lastSaved     = "Last backup: %s",
        noneSaved     = "No changes to back up yet",
        lastChecked   = "Last check: %s",
        noneChecked   = "Not checked yet",
        backupNow     = "Back Up Now",
        automatic     = "Back Up Automatically",
        interval      = "Interval",
        minutes       = "%d minutes",
        destination   = "Destination: %s",
        notSet        = "not set",
        choose        = "Choose Destination…",
        openFolder    = "Open Destination",
        restore       = "Restore a Backup…",
        restoring     = "Restoring…",
        openLog       = "Open Log",
        chooseMessage = "Where should the backups be stored?",
        welcome       = "Choose where to store your Final Cut Pro backups, for example a Google Drive, Dropbox or external drive folder.",
        later         = "Later",
        chooseButton  = "Choose Folder…",
        pickBackup    = "Choose a backup. The file name is the date and time of the backup:",
        pickTarget    = "Where should the library be restored? Use a local folder that is not synced to a cloud.",
        restored      = "The library has been restored. To only test it, turn off automatic backup before opening it, or it will be backed up as a separate library.",
        restoreFailed = "The backup could not be restored. See the log for details.",
        failed        = "Some items could not be backed up. See the log for details.",
        lowSpace      = "There is not enough free space on this Mac.",
        unavailable   = "The backup destination is not available. Is the cloud app running or the drive connected?",
    },
    hu = {
        lastSaved     = "Utolsó mentés: %s",
        noneSaved     = "Még nem volt mit menteni",
        lastChecked   = "Utolsó ellenőrzés: %s",
        noneChecked   = "Még nem volt ellenőrzés",
        backupNow     = "Mentés most",
        automatic     = "Automatikus mentés",
        interval      = "Gyakoriság",
        minutes       = "%d perc",
        destination   = "Célmappa: %s",
        notSet        = "nincs beállítva",
        choose        = "Célmappa választása…",
        openFolder    = "Célmappa megnyitása",
        restore       = "Mentés visszaállítása…",
        restoring     = "Visszaállítás folyamatban…",
        openLog       = "Napló megnyitása",
        chooseMessage = "Hova készüljenek a mentések?",
        welcome       = "Válaszd ki, hova készüljenek a Final Cut Pro mentései, például egy Google Drive-, Dropbox-mappába vagy külső meghajtóra.",
        later         = "Később",
        chooseButton  = "Mappa választása…",
        pickBackup    = "Válassz egy mentést. A fájl neve a mentés dátuma és ideje:",
        pickTarget    = "Hova állítsam vissza a library-t? Helyi mappát válassz, ami nem szinkronizál felhőbe.",
        restored      = "A library visszaállítva. Ha csak kipróbálnád, megnyitás előtt kapcsold ki az automatikus mentést, különben külön library-ként ezt is elmenti.",
        restoreFailed = "A mentést nem sikerült visszaállítani. Részletek a naplóban.",
        failed        = "Nem sikerült mindent menteni. Részletek a naplóban.",
        lowSpace      = "Nincs elég szabad hely ezen a Macen.",
        unavailable   = "A célmappa nem érhető el. Fut a felhőalkalmazás, illetve csatlakozik a meghajtó?",
    },
}

local mod = {}

local plugin = {
    id           = "fcpbackup.manager",
    group        = "finalcutpro",
    dependencies = {},
}

local function detectLanguage()
    local ok, languages = pcall(function() return require("hs.host").locale.preferredLanguages() end)
    local first = ok and type(languages) == "table" and languages[1] or "en"
    return STRINGS[first:sub(1, 2)] or STRINGS.en
end

local text = STRINGS.en

-- Settings, with the names used before version 1.0 as a fallback.
local function get(key, oldKey)
    local value = settings.get("fcpBackup." .. key)
    if value == nil and oldKey then value = settings.get(oldKey) end
    return value
end
local function set(key, value) settings.set("fcpBackup." .. key, value) end

local function destination() return get("destination", "fcpMentes.celmappa") or mod.migratedDestination end
local function isPaused() return get("paused", "fcpMentes.kikapcsolva") == true end
local function interval() return get("interval") or INTERVALS[1] end

local function isDir(path) return path ~= nil and fs.attributes(path, "mode") == "directory" end
local function quoted(path) return "'" .. path:gsub("'", "'\\''") .. "'" end
local function open(path, flag) hs.execute("/usr/bin/open " .. (flag or "") .. quoted(path)) end
local function alert(message) notify.show("FCP Backup", "", message) end

local function updateIcon()
    if not mod.menu then return end
    local icon = "✓"
    if mod.task or mod.restoreTask then icon = "↻"
    elseif mod.failed or not destination() then icon = "⚠︎"
    elseif isPaused() then icon = "⏸" end
    mod.menu:setTitle("FCP " .. icon)
end

-- Only the first of several consecutive failures is announced.
local function fail(message)
    if not mod.failed then alert(message) end
    mod.failed = true
    updateIcon()
end

-- Open libraries are backed up wherever they are, not only in ~/Movies.
local function openLibraries()
    local ok, paths = pcall(function() return require("cp.apple.finalcutpro"):activeLibraryPaths() end)
    if ok and type(paths) == "table" then mod.libraries = paths end
    return mod.libraries or {}
end

function mod.backup()
    if mod.task then mod.again = true return end
    if not destination() then updateIcon() return end
    if not isDir(destination()) then fail(text.unavailable) return end

    local args = { "-n", "10", "/bin/bash", mod.script, "backup", destination() }
    for _, path in ipairs(openLibraries()) do args[#args + 1] = path end

    mod.task = task.new("/usr/bin/nice", function(code, output)
        mod.task = nil
        if (output or ""):find("SAVED", 1, true) then mod.saved = os.date("%H:%M") end
        if code == 0 then
            mod.failed = false
            mod.checked = os.date("%H:%M")
        else
            fail(code == 3 and text.lowSpace or code == 4 and text.unavailable or text.failed)
        end
        updateIcon()
        if mod.again then mod.again = nil mod.backup() end
    end, args)
    if not mod.task:start() then mod.task = nil fail(text.failed) end
    updateIcon()
end

local function choose(message, start, files)
    local result = dialog.chooseFileOrFolder(message, start, files, not files, false)
    for _, path in pairs(result or {}) do return path end
end

function mod.chooseDestination()
    local path = choose(text.chooseMessage, isDir(destination()) and destination() or HOME, false)
    if not path then return end
    set("destination", path)
    mod.failed = false
    mod.backup()
end

local function list(path)
    local names = {}
    pcall(function()
        for name in fs.dir(path) do
            if name:sub(1, 1) ~= "." then names[#names + 1] = name end
        end
    end)
    table.sort(names)
    return names
end

-- The backed up libraries, with the folder that holds their .tar.gz files.
-- The second name of each folder was used before version 1.0.
local function backedUpLibraries()
    local found = {}
    for _, root in ipairs({ "FCP Backup", "FCP mentés" }) do
        local rootPath = (destination() or "") .. "/" .. root
        for _, library in ipairs(isDir(rootPath) and list(rootPath) or {}) do
            for _, sub in ipairs({ "Projects", "Projektek" }) do
                local path = rootPath .. "/" .. library .. "/" .. sub
                for _, name in ipairs(isDir(path) and list(path) or {}) do
                    if name:sub(-7) == ".tar.gz" then
                        found[#found + 1] = { name = library, path = path }
                        break
                    end
                end
            end
        end
    end
    return found
end

function mod.restore(folder)
    local start = folder or (isDir(destination()) and destination()) or HOME
    local archive = choose(text.pickBackup, start, true)
    if not archive then return end
    local target = choose(text.pickTarget, HOME .. "/Downloads", false)
    if not target then return end

    mod.restoreTask = task.new("/bin/bash", function(code, output)
        mod.restoreTask = nil
        updateIcon()
        local path = (output or ""):match("RESTORED:([^\n]+)")
        if code == 0 and path then
            alert(text.restored)
            open(path, "-R ")
        else
            alert(code == 3 and text.lowSpace or text.restoreFailed)
        end
    end, { mod.script, "restore", archive, target })
    if not mod.restoreTask:start() then mod.restoreTask = nil alert(text.restoreFailed) end
    updateIcon()
end

local function startTimer()
    if mod.timer then mod.timer:stop() mod.timer = nil end
    if mod.pid and not isPaused() then
        mod.timer = timer.doEvery(interval() * 60, function() mod.backup() end)
    end
    updateIcon()
end

local function intervalMenu()
    local items = {}
    for _, minutes in ipairs(INTERVALS) do
        items[#items + 1] = {
            title   = text.minutes:format(minutes),
            checked = interval() == minutes,
            fn      = function() set("interval", minutes) startTimer() end,
        }
    end
    return items
end

-- With several libraries, a submenu asks which one to restore.
local function restoreItem()
    if mod.restoreTask then return { title = text.restoring, disabled = true } end
    local libraries = backedUpLibraries()
    if #libraries < 2 then
        local folder = libraries[1] and libraries[1].path
        return { title = text.restore, fn = function() mod.restore(folder) end }
    end
    local items = {}
    for _, library in ipairs(libraries) do
        items[#items + 1] = { title = library.name, fn = function() mod.restore(library.path) end }
    end
    return { title = text.restore, menu = items }
end

local function menuItems()
    local dest = destination()
    return {
        { title = mod.saved and text.lastSaved:format(mod.saved) or text.noneSaved, disabled = true },
        { title = mod.checked and text.lastChecked:format(mod.checked) or text.noneChecked, disabled = true },
        { title = "-" },
        { title = text.backupNow, disabled = not dest, fn = function() mod.backup() end },
        { title = text.automatic, checked = not isPaused(), fn = function() set("paused", not isPaused()) startTimer() end },
        { title = text.interval, menu = intervalMenu() },
        { title = "-" },
        { title = text.destination:format(dest and (dest:match("([^/]+)/?$") or dest) or text.notSet), disabled = true },
        { title = text.choose, fn = mod.chooseDestination },
        { title = text.openFolder, disabled = not dest, fn = function() open(dest) end },
        { title = "-" },
        restoreItem(),
        { title = text.openLog, fn = function() open(LOGFILE) end },
        { title = "FCP Backup " .. VERSION, disabled = true },
    }
end

local function welcome()
    if destination() or not mod.pid then return end
    if dialog.blockAlert("FCP Backup", text.welcome, text.chooseButton, text.later) == text.chooseButton then
        mod.chooseDestination()
    end
end

local function fcpStarted(app)
    if mod.pid then return end
    mod.pid = app:pid()
    mod.menu = menubar.new()
    if mod.menu then mod.menu:setMenu(menuItems) end
    startTimer()
    if not destination() then mod.welcomeTimer = timer.doAfter(10, welcome) end
end

local function fcpQuit()
    mod.pid = nil
    startTimer()
    if mod.menu then mod.menu:delete() mod.menu = nil end
    if not isPaused() then
        mod.finalTimer = timer.doAfter(5, function() mod.backup() end)
    end
end

function plugin.init(_, env)
    text = detectLanguage()
    mod.script = env:pathToAbsolute("backup.sh")

    -- Written by the installer when it replaces a version older than 1.0.
    local migrated = env:pathToAbsolute("migrated-destination.txt")
    local file = migrated and io.open(migrated, "r")
    if file then
        mod.migratedDestination = file:read("a")
        file:close()
    end

    mod.watcher = appWatcher.new(function(_, event, app)
        if not app then return end
        if event == appWatcher.launched and FCP[app:bundleID() or ""] then
            fcpStarted(app)
        elseif event == appWatcher.terminated and mod.pid and app:pid() == mod.pid then
            fcpQuit()
        end
    end)
    mod.watcher:start()

    for id in pairs(FCP) do
        local running = application.applicationsForBundleID(id)
        if running and running[1] then fcpStarted(running[1]) end
    end

    log.i("FCP Backup " .. VERSION .. " loaded")
    return mod
end

return plugin
