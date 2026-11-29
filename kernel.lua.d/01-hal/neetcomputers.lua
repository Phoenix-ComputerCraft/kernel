---@class HAL
---@field terminalRedraw fun(tty:TTY,full:boolean)
---@field baseTerminal table
---@field nativePalette [number, number, number][16]
---@field term_getSize fun():number,number
---@field termHasGraphics boolean
---@field headlessWrite fun(text:string)
---@field panic fun(message:string)
---@field filesystems filesystem[]
---@field defaultFilesystem string
---@field fs_combine fun(...:string):string
---@field fs_getName fun(path:string):string
---@field fs_getDir fun(path:string):string
---@field openNativeFile fun(path:string,mode:string):ccTweaked.fs.Handle
---@field keys table
---@field pullEvent fun():...
---@field queueEvent fun(event:string,...)
---@field http table|nil
---@field initDrivers fun()
---@field getComputerLabel fun():string|nil
---@field setComputerLabel fun(label: string|nil)
---@field getComputerID fun():number
---@field getUUID fun(makeUUID:fun(parent:string,child:string):string):string
---@field epoch fun(type:string|nil):number
---@field shutdown fun()
---@field reboot fun()
---@field startTimer fun(timeout:number):number
---@field cancelTimer fun(id:number)
---@field setAlarm fun(timeout:number):number
---@field cancelAlarm fun(id:number)
HAL = {
    baseTerminal = screen,
    nativePalette = {
        [0] = {1, 1, 1},
        {1, 0.5, 0},
        {1, 0.5, 1},
        {0.5, 0.5, 1},
        {1, 1, 0.5},
        {0.5, 1, 0.5},
        {1, 0.5, 0.5},
        {0.33, 0.33, 0.33},
        {0.66, 0.66, 0.66},
        {0, 0.5, 0.5},
        {0.5, 0, 0.5},
        {0, 0, 0.5},
        {0.5, 0.5, 0},
        {0, 0.5, 0},
        {0.5, 0, 0},
        {0, 0, 0}
    },
    term_getSize = function()
        local w, h = screen.getSize()
        return math.floor(w / 6), math.floor(h / 9)
    end,
    termHasGraphics = true,
    headlessWrite = function() end,
    panic = chip.crash,
    filesystems = {neet = {}},
    defaultFilesystem = "neet",
    queueEvent = function(...) return event.queueEvent("unlabeled", ...) end,
    getComputerLabel = chip.getMachine,
    setComputerLabel = function() end,
    getComputerID = function() return tonumber(chip.getUUID():sub(-8), 16) end,
    getUUID = function() return chip.getUUID() end,
    epoch = function(type)
        if type == "utc" then return chip.getUnixTime() * 1000 end
        error("unknown type", 2)
    end,
    shutdown = chip.shutdown,
    reboot = chip.reboot,
    http = {},
}

_G._HOST = chip.version()
_G.os = {date = function() return ("%.3f"):format(chip.getTime()) end, clock = chip.getTime}

HAL.keys = {}
for i = 0, 0x7F do HAL.keys[i] = i end
for i = 134, 134 + 24 do HAL.keys[i] = i - 5 end
HAL.keys[13] = 0x0A
HAL.keys[14] = 0xB4
HAL.keys[128] = 0xC2
HAL.keys[129] = 0xC3
HAL.keys[130] = 0xC0
HAL.keys[131] = 0xC1
HAL.keys[132] = 0xB0
HAL.keys[133] = 0xB2

local function wrapFile(file)
    if file.read then
        file.readLine = function(nl) return file.read(nl and 'L' or 'l') end
        file.readAll = function() return file.read('a') end
    end
    if file.write then
        file.writeLine = function(t) return file.write(t .. "\n") end
    end
    return file
end

-- 9 bytes per character, 6 bits +48
local font_data = "0000000000>AKAEA>00>OEOAK>000:OOO>40004>O>40004>4OO4>0004>OO4>0000<NN<000OOC11COO00000000000000000000LHF99600>AAA>4>400000000000NBN233000N2N2CC00017O710000@LOL@0004>O44O>40BBBBB0B00NEEFDDD00N3=AFH?0000000NN004>O4O>4O04>O4444004444O>40004<O<4000046O64000000011O0000BOB0000044>>O0000O>>44000000000000444440400DD:000000::O:O::004N1>@?400A9842BA004:4F=9F00884000000H42224H0068@@@860000B<B0000044O44000000004440000O00000000004400@88422100>AIECA>00464444O00>A@<2AO00>A@<@A>00HDBAO@@00O1?@@A>00<21?AA>00OA@844400>AA>AA>00>AAN@8600044004400044004440@84248@0000O00O000248@84200>A@840400N1==M1N00>AOAAAA00?A?AAA?00>A111A>00?AAAAA?00O17111O00O17111100N1IAAA>00AAOAAAA00>44444>00@@@@@A>00A979AAA00111111O00AKEAAAA00ACEIAAA00>AAAAA>00?A?111100>AAAA9F00?A?AAAA00N1>@@A>00O44444400AAAAAA>00AAAA::400AAAAEKA00A:4:AAA00A:4444400O@8421O00>22222>00122488@00>88888>004:A0000000000000O044800000000>@NAN0011=CAA?0000>A1A>00@@FIAAN0000>AO1N00H4N44440000NAAN@?011=CAAA00404444400@0@@@AA>022B:6:B0044444480000;EEAA0000?AAAA0000>AAA>0000=CA?11000FIAN@@000=C1110000N1>@?0044>44480000AAAAN0000AAA:40000AAEEN0000A:4:A0000AAAN@?000O842O00H44244H00444444400688@886006I0000000B94B94B9000000000777700000HHHH00000OOOO00000000077700777777700HHHH77700OOOO777000000HHH007777HHH00HHHHHHH00OOOOHHH000000OOO007777OOO00HHHHOOO00OOOOOOO00000000077777700077HHHH00077OOOO00077000077777777777777HHHH77777OOOO777770000HHH777777HHH77HHHHHHH77OOOOHHH770000OOO777777OOO77HHHHOOO77OOOOOOO77000000000040444440004>A1A>40<B2?22O000A>AAA>A0A:O4O4400444044400N3=AFH?00:000000000N9559N0068>9>000000D:5:D00000O@@000000O000000N==E1N00O00000000699600000044O440O012313000032323000021000000000AAAA?10NEEFDDD00000<<00000000008402322700000>AAA>000005:D:500A984JJA00A984B:I00C:;4JJA0040421A>0030>AOAA00H0>AOAA00>A>AOAA00:5>AOAA00:0>AOAA0040>AOAA00N55?55M00>A11A>84030O1?1O00H0O1?1O00>AO1?1O00:0O1?1O0060>444>00<0>444>004:>444>00:0>444>00?AACAA?00D:ACEIA003>AAAA>00H>AAAA>00>A>AAA>00:5>AAA>00:>AAAA>000A:4:A000>AIECA>0030AAAA>00H0AAAA>004:0AAA>00:0AAAA>00H0A:44400>4<D<4>00?A=AAA=1030>@NAN00H0>@NAN00>A>@NAN00:5>@NAN00:0>@NAN0040>@NAN0000J5O5J000>A1A>84030>AO1N00H0>AO1N00>A>AO1N00:0>AO1N00604444400<044444004:4444400:0444440048NAAA>00:5?AAAA0030>AAA>00H0>AAA>00>A>AAA>00:5>AAA>00:0>AAA>00040O0400000>IEC>0030AAAAN00H0AAAAN004:0AAAN00:0AAAAN00H0AAAN@?064<D<4>00:0AAAN@?"
local fontCache = {}
for i = 0, 255 do
    local buf = ""
    for y = 1, 9 do
        local n = font_data:byte(i * 9 + y) - 48
        for x = 1, 6 do
            if (n & (1 << (x - 1))) ~= 0 then buf = buf .. "\4\5\6\255"
            else buf = buf .. "\1\2\3\255" end
        end
    end
    fontCache[string.char(i)] = buf
end

local string_char = string.char
function HAL.terminalRedraw(tty, full)
    if tty.process then tty.process.eventQueue[#tty.process.eventQueue+1] = {"tty_redraw", {id = tty.id}} return
    elseif currentTTY ~= tty and not tty.isMonitor then return end
    local screen = tty.term
    local buffer = tty
    if tty.isLocked then
        if tty.isGraphics then
            if full then
                --term.drawPixels(0, 0, tty.graphicsBuffer)
                --for i = 0, 255 do term.setPaletteColor(i, tty.graphicsBuffer.palette[i][1], tty.graphicsBuffer.palette[i][2], tty.graphicsBuffer.palette[i][3]) end
            else
                if tty.graphicsBuffer.frozen then
                    return
                end
                for _, v in ipairs(tty.graphicsBuffer.dirtyRects) do
                    --if v.color then term.setPixel(v.x, v.y, v.color, v.width, v.height)
                    --else term.drawPixels(v.x, v.y, v) end
                end
                --for i in pairs(tty.graphicsBuffer.dirtyPalette) do term.setPaletteColor(i, tty.graphicsBuffer.palette[i][1], tty.graphicsBuffer.palette[i][2],tty.graphicsBuffer.palette[i][3]) end
            end
            buffer.dirtyRects, buffer.dirtyPalette = {}, {}
            return
        end
        buffer = tty.textBuffer
    elseif tty.isGraphics then
        tty.isGraphics = false
    end
    local sub = {}
    -- TODO: we can optimize dirty palette changes by line
    if full or next(buffer.dirtyPalette) then
        -- TODO: determine if constructing one whole buffer to write is faster
        -- hypothesis is that constructing in Lua is slower than multiple writes in Java
        for y = 1, tty.size.height do
            local text, fg, bg = buffer[y][1], buffer[y][2], buffer[y][3]
            for x = 1, tty.size.width do
                local f, b = buffer.palette[tonumber(fg:sub(x, x), 16)], buffer.palette[tonumber(bg:sub(x, x), 16)]
                sub["\1"] = string_char(b[1] * 255)
                sub["\2"] = string_char(b[2] * 255)
                sub["\3"] = string_char(b[3] * 255)
                sub["\4"] = string_char(f[1] * 255)
                sub["\5"] = string_char(f[2] * 255)
                sub["\6"] = string_char(f[3] * 255)
                screen.writeData((x-1)*6, (y-1)*9, fontCache[text:sub(x, x)]:gsub("[\1-\6]", sub), 6)
            end
        end
    else
        for y in pairs(buffer.dirtyLines) do
            if not buffer[y] then error(debug.traceback(y)) end
            if #buffer[y][1] ~= #buffer[y][2] or #buffer[y][2] ~= #buffer[y][3] then
                syslog.log({level = "critical"}, "Bug in text writer! Inequal lengths: " .. #buffer[y][1] .. ", " .. #buffer[y][2] .. ", " .. #buffer[y][3])
                error("Invalid lengths")
            end
            local text, fg, bg = buffer[y][1], buffer[y][2], buffer[y][3]
            for x = 1, tty.size.width do
                local f, b = buffer.palette[tonumber(fg:sub(x, x), 16)], buffer.palette[tonumber(bg:sub(x, x), 16)]
                sub["\1"] = string_char(b[1] * 255)
                sub["\2"] = string_char(b[2] * 255)
                sub["\3"] = string_char(b[3] * 255)
                sub["\4"] = string_char(f[1] * 255)
                sub["\5"] = string_char(f[2] * 255)
                sub["\6"] = string_char(f[3] * 255)
                screen.writeData((x-1)*6, (y-1)*9, fontCache[text:sub(x, x)]:gsub("[\1-\6]", sub), 6)
            end
        end
        for i in pairs(buffer.dirtyPalette) do term.setPaletteColor(2^i, buffer.palette[i][1], buffer.palette[i][2], buffer.palette[i][3]) end
    end
    if buffer.cursorBlink then
        local c = buffer.palette[tonumber(buffer.colors.fg, 16)]
        screen.fill((buffer.cursor.x-1)*6, (buffer.cursor.y-1)*9+8, (buffer.cursor.x-1)*6+5, (buffer.cursor.y-1)*9+8, c[1] * 255, c[2] * 255, c[3] * 255)
    end
    screen.draw()
    buffer.dirtyLines, buffer.dirtyPalette = {}, {}
end

function HAL.fs_combine(...)
    local components = {}
    for _, v in ipairs{...} do
        for p in v:gmatch "[^/\\]+" do
            if p == ".." then
                if #components == 0 then return ".." end
                components[#components] = nil
            elseif not p:match "^%.*$" then components[#components+1] = p end
        end
    end
    return table.concat(components, "/")
end

function HAL.fs_getName(path)
    return HAL.fs_combine(path):match "[^/]*$"
end

function HAL.fs_getDir(path)
    return (HAL.fs_combine(path):gsub("/[^/]*$", ""))
end

function HAL.openNativeFile(path, mode)
    local ok, file = pcall(files.open, path, mode)
    if ok then return wrapFile(file) end
    return nil, file
end

local timers = {} ---@type {[number]: {type: "timer"|"alarm", timeout: number}}
local nextTimerID = 0
local nextEvent ---@type any[] | nil
local httpRedirects = {} ---@type {[number]: {id: number, url: string, headers?: table, body?: string, method: string}}

local function makeHTTPResponse(body, headers, code, message)
    local pos = 1
    return {
        read = function(n)
            if pos == nil then error("attempt to read a closed file", 2) end
            if pos > #body then return nil end
            if n then
                local retval = body:sub(pos, pos + n - 1)
                pos = pos + n
                return retval
            end
            local c = body:byte(pos)
            pos = pos + 1
            return c
        end,
        readLine = function(nl)
            if pos == nil then error("attempt to read a closed file", 2) end
            if pos > #body then return nil end
            local res, p = body:match(nl and "([^\n]*\n?)()" or "([^\n]*)\n?()", pos)
            if res then
                pos = p
                return res
            else
                pos = #body + 1
                return ""
            end
        end,
        readAll = function()
            if pos == nil then error("attempt to read a closed file", 2) end
            if pos > #body then return nil end
            local b = body:sub(pos)
            pos = #body + 1
            return b
        end,
        seek = function(whence, offset)
            if pos == nil then error("attempt to read a closed file", 2) end
            if whence == "cur" then pos = pos + offset
            elseif whence == "set" then pos = offset + 1
            elseif whence == "end" then pos = #body - offset
            else error("bad argument #1 (invalid whence)", 2) end
            if pos < 1 then pos = 1 end
            return pos - 1
        end,
        getResponseHeaders = function() return headers end,
        getResponseCode = function() return code, message end,
        close = function() pos = nil end
    }
end

---@param category string
---@param event any[]
local function convertEvent(category, ev)
    local event = ev[1]
    if category == "system" then
        if event == "peripheralAttached" then return "peripheral", ev[3]
        elseif event == "peripheralDetached" then return "peripheral_detach", ev[3] end
    elseif category == "user" then
        if event == "keyPressed" then
            if ev[3] and ev[3] >= ' ' and ev[3] < '\127' then nextEvent = {"char", ev[3]} end
            return "key", ev[2]
        elseif event == "keyReleased" then return "key_up", ev[2]
        elseif event == "mouseClicked" then return "mouse_click", ev[4] + 1, ev[2], ev[3]
        elseif event == "mouseReleased" then return "mouse_up", ev[4] + 1, ev[2], ev[3]
        elseif event == "mouseMoved" then return "mouse_move", nil, ev[2], ev[3]
        elseif event == "mouseDragged" then return "mouse_drag", ev[4] + 1, ev[2], ev[3]
        elseif event == "mouseScrolled" then return "mouse_scroll", ev[5], ev[2], ev[3] end
    elseif category == "network" then
        if event == "networkMessage" then return "modem_message", "lo", 0, 0, ev, 0
        elseif event == "HttpResponse" then
            if httpRedirects[ev[2]] and ev[3] >= 300 and ev[3] <= 399 then
                local info = httpRedirects[ev[2]]
                httpRedirects[ev[2]] = nil
                local location
                for k, v in pairs(ev[5]) do if k:lower() == "location" then location = v break end end
                if not location then return "http_failure", info.id, "No location in redirect response" end
                local ok, id = pcall(internet[info.method], ev, info.headers, info.body)
                if ok then
                    httpRedirects[id] = info
                    return ""
                else return "http_failure", info.id, id or "Failed to redirect" end
            end
            local id = ev[2]
            if httpRedirects[id] then
                id = httpRedirects[id].id
                httpRedirects[ev[2]] = nil
            end
            if ev[3] < 400 then return "http_success", id, makeHTTPResponse(ev[6], ev[5], ev[3], ev[4])
            else return "http_success", id, ev[4], makeHTTPResponse(ev[6], ev[5], ev[3], ev[4]) end
        elseif event == "WebsocketOpened" then return "websocket_success", ev[2], {send = ev[3], close = ev[4]}
        elseif event == "WebsocketClosed" then return "websocket_closed", ev[2], ev[3], ev[4]
        elseif event == "WebsocketMessage" then return "websocket_message", ev[2], ev[3], ev[4] end
    elseif category == "peripheral" then
        -- TODO: waiting for docs
    end
    return table.unpack(ev)
end

local EVENT_CATEGORIES = {"unlabeled", "user", "system", "network", "peripheral", "compatibility"}
function HAL.pullEvent()
    if nextEvent then
        local e = nextEvent
        nextEvent = nil
        return table.unpack(e)
    end
    while true do
        local now = chip.getUnixTime()
        for k, v in pairs(timers) do
            if v.timeout <= now then
                timers[k] = nil
                return v.type, k
            end
        end
        for _, v in ipairs(EVENT_CATEGORIES) do
            local ev = event.getFirst(v)
            if ev then return convertEvent(v, ev) end
        end
        if chip.sleep then chip.sleep(10) end
    end
end

function HAL.startTimer(timeout)
    local id = nextTimerID
    nextTimerID = nextTimerID + 1
    timers[id] = {type = "timer", timeout = chip.getUnixTime() + timeout}
    return id
end

function HAL.cancelTimer(id)
    timers[id] = nil
end

function HAL.setAlarm(time)
    local id = nextTimerID
    nextTimerID = nextTimerID + 1
    local timeout
    if time * 1000 > chip.getLunarTime() then timeout = (time * 1000 - chip.getLunarTime()) * 0.05
    else timeout = (time * 1000 + 24000 - chip.getLunarTime()) * 0.05 end
    timers[id] = {type = "alarm", timeout = chip.getUnixTime() + timeout}
    return id
end

function HAL.cancelAlarm(id)
    timers[id] = nil
end

function HAL.filesystems.neet:getmeta(user, path, nolink)
    local stack = {}
    local t = self.meta
    local parts = split(path, "/\\")
    for i, p in ipairs(parts) do
        if p == ".." then
            t = table.remove(stack)
            if not t then return nil end
        elseif not p:match "^%.*$" then
            if not t then return nil
            elseif t.meta.type ~= "directory" then error("Not a directory", 2)
            elseif t.meta.permissions[user] then if not t.meta.permissions[user].execute then error("Permission denied", 2) end
            elseif not t.meta.worldPermissions.execute then error("Permission denied", 2) end
            stack[#stack+1] = t
            t = t.contents[p]
            if t and t.meta.type == "link" and not nolink then
                local link = filesystem.combine(t.meta.link, table.unpack(parts, i + 1))
                if HAL.fs_combine(link) == HAL.fs_combine(path) then error("Loop in link", 2) end
                error {link = true, path = link, orig = path}
            end
        end
    end
    return t and t.meta
end

function HAL.filesystems.neet:setmeta(user, path, meta, nolink)
    local stack = {}
    local t = self.meta
    local name
    local parts = split(path, "/\\")
    for i, p in ipairs(parts) do
        if p == ".." then
            t = table.remove(stack)
            if not t then error("Not a directory", 2) end
        elseif not p:match "^%.*$" then
            if t.meta.type ~= "directory" then error("Not a directory", 2)
            elseif t.meta.permissions[user] then if not t.meta.permissions[user].execute then error("Permission denied", 2) end
            elseif not t.meta.worldPermissions.execute then error("Permission denied", 2) end
            if not t.contents[p] then t.contents[p] = { -- Initialize with default directory meta if not present
                meta = {                                -- This means the directory was created on-disk but the metadata was never set
                    type = "directory",                 -- We'll set it properly at the end (or something)
                    owner = t.meta.owner or "root",
                    permissions = {
                        root = {read = true, write = true, execute = true}
                    },
                    worldPermissions = {read = true, write = false, execute = true},
                    setuser = false
                },
                contents = {}
            } end
            stack[#stack+1] = t
            t = t.contents[p]
            name = p
            if t and t.meta.type == "link" and not nolink then
                local link = filesystem.combine(t.meta.link, table.unpack(parts, i + 1))
                if HAL.fs_combine(link) == HAL.fs_combine(path) then error("Loop in link", 2) end
                error {link = true, path = link, orig = path}
            end
        end
    end
    if meta ~= nil then
        t.meta = {
            type = meta.type,
            owner = meta.owner,
            permissions = deepcopy(meta.permissions),
            worldPermissions = deepcopy(meta.worldPermissions),
            setuser = meta.setuser,
            link = meta.link
        }
        if meta.type ~= "directory" then t.contents = nil end
    else stack[#stack].contents[name] = nil end
    if not self.nometa and chip.getUnixTime() - self.lastDispatch > 1 then
        local file = files.open(self.partition .. "META:/.phoenix_meta", "w", self.disk)
        file.write(serialize(self.meta, {minified = true}))
        file.close()
        self.lastDispatch = chip.getUnixTime()
    end
end

-- partition is the disk partition name, optionally preceded by disk ID: "<id>:<name>"
-- metadata is stored in a partition named "<name>META" (in `.phoenix_meta`) unless `nometa` is set
-- options: nometa (do not use metadata partition), ro (read only)
function HAL.filesystems.neet:new(process, partition, options)
    expect.field(options, "ro", "boolean", "nil")
    expect.field(options, "nometa", "boolean", "nil")
    local info = setmetatable({
        readOnly = options.ro,
        nometa = options.nometa,
        meta = {
            meta = {
                type = "directory",
                owner = "root",
                permissions = {
                    root = {read = true, write = true, execute = true}
                },
                worldPermissions = {read = true, write = false, execute = true},
                setuser = false
            },
            contents = {}
        },
        lastDispatch = chip.getUnixTime()
    }, {__index = self})
    if partition:match "^%d+:" then
        info.disk, info.partition = partition:match "^(%d+):(.*)$"
        info.disk = tonumber(info.disk)
    else info.partition = partition end
    if info.disk and not files.diskExists(info.disk) then error("Could not mount " .. partition .. ": Disk does not exist", 3) end
    local pinfo = files.getPartition(info.partition, info.disk)
    if not pinfo then error("Could not mount " .. partition .. ": Partition does not exist", 3) end
    if pinfo.readonly then info.readOnly = true end
    if not options.nometa then
        pinfo = files.getPartition(info.partition .. "META", info.disk)
        if pinfo and pinfo.readonly and not info.readOnly then error("Could not mount " .. partition .. ": Meta partition is read-only but requesting read-write mount, use either `ro` or `nometa` options", 3) end
        if not pinfo and not info.readOnly then
            if not files.createPartition(info.partition .. "META", info.disk) then error("Could not mount " .. partition .. ": Failed to create meta partition", 3) end
            files.setPartitionHidden(info.partition .. "META", true, info.disk)
        end
        if not (not pinfo and info.readOnly) then
            local ok, file = pcall(files.open, info.partition .. "META:/.phoenix_meta", "r", info.disk)
            if ok then
                local meta = unserialize(file.read("a"))
                file.close()
                if meta then
                    local function merge(src, dest)
                        for k, v in pairs(src) do
                            if dest[k] and type(dest[k]) == "table" and type(v) == "table" then merge(v, dest[k])
                            else dest[k] = v end
                        end
                    end
                    merge(meta, info.meta)
                end
            end
        end
    end
    return info
end

function HAL.filesystems.neet:open(process, path, mode)
    local ok, stat = pcall(self.stat, self, process, path)
    if not ok then
        if type(stat) == "table" then error(stat) end
        return nil, stat
    elseif not stat then
        if mode:sub(1, 1) == "w" or mode:sub(1, 1) == "a" then
            if self.readOnly then return nil, "Read-only filesystem" end
            local pok, pstat = pcall(self.stat, self, process, HAL.fs_getDir(path))
            if not pok or not pstat then
                if type(pstat) == "table" then error(pstat) end
                local mok, err = pcall(self.mkdir, self, process, HAL.fs_getDir(path))
                if not mok then
                    if type(err) == "table" then error(err) end
                    return nil, err:gsub("kernel:%d: ", "")
                end
                pstat = self:stat(process, HAL.fs_getDir(path))
                if not pstat then return nil, "Could not stat " .. HAL.fs_getDir(path) end
            end
            if process.user ~= "root" then
                local perms = pstat.permissions[process.user] or pstat.worldPermissions
                if not perms.write then return nil, "Permission denied" end
            end
            local meta = {
                type = "file",
                owner = process.user,
                permissions = deepcopy(pstat.permissions),
                worldPermissions = deepcopy(pstat.worldPermissions),
                setuser = false
            }
            -- We do a swap here so it doesn't break if pstat.owner == process.user
            if pstat.owner then
                local t = meta.permissions[pstat.owner]
                meta.permissions[pstat.owner] = nil
                meta.permissions[process.user] = t
            end
            self:setmeta(process.user, HAL.fs_combine(path), meta)
            local ok, file = pcall(files.open, self.partition .. ":/" .. HAL.fs_combine(path), mode, self.disk)
            if not ok then return nil, file end
            return setmetatable(wrapFile(file), {__name = "file"})
        else return nil, "File not found" end
    elseif stat.type == "directory" then return nil, "Is a directory" end
    local perms = stat.permissions[process.user] or stat.worldPermissions
    --syslog.debug(path, mode, perms.read, perms.write, perms.execute)
    if process.user ~= "root" and ((mode:sub(1, 1) == "r" and not perms.read) or ((mode:sub(1, 1) == "w" or mode:sub(1, 1) == "a") and not perms.write)) then return nil, "Permission denied" end
    if stat.type == "fifo" then
        local meta = self:getmeta(process.user, HAL.fs_combine(path))
        local fifo = fifos[meta]
        if not fifo then
            fifo = {data = ""}
            fifos[meta] = fifo
        end
        return filesystem.fifohandle(process, fifo, mode)
    end
    local ok, file = pcall(files.open, self.partition .. ":/" .. HAL.fs_combine(path), mode, self.disk)
    if not ok then return nil, file end
    return setmetatable(wrapFile(file), {__name = "file"})
end

function HAL.filesystems.neet:list(process, path)
    local stat = self:stat(process, path)
    if not stat or stat.type ~= "directory" then error(path .. ": Not a directory", 2) end
    if process.user ~= "root" then
        local perms = stat.permissions[process.user] or stat.worldPermissions
        if not perms.read then error(path .. ": Permission denied", 2) end
    end
    return files.getChildren(self.partition .. ":/" .. HAL.fs_combine(path), self.disk)
end

function HAL.filesystems.neet:stat(process, path, nolink)
    local p = HAL.fs_combine(path)
    local attr = {modified = 0, created = 0, special = {}}
    if files.isFile(self.partition .. ":/" .. p, self.disk) then attr.type = "file"
    elseif files.isDir(self.partition .. ":/" .. p, self.disk) then attr.type = "directory"
    else return nil end
    local sizes = files.fsSize and files.fsSize(self.partition .. ":/" .. p, self.disk) or {total = math.huge, free = math.huge}
    attr.capacity = sizes.total
    attr.freeSpace = sizes.free
    local meta = self:getmeta(process.user, p, nolink)
    -- The path may exist on the filesystem but have no metadata.
    if meta then
        attr.owner = meta.owner
        attr.permissions = deepcopy(meta.permissions)
        attr.worldPermissions = deepcopy(meta.worldPermissions)
        attr.type = meta.type or attr.type
        attr.setuser = meta.setuser
        attr.link = meta.link
    else
        attr.owner = "root" -- all files are root-owned by default
        attr.permissions = {
            root = {read = true, write = true, execute = true}
        }
        attr.worldPermissions = {read = true, write = false, execute = true}
        attr.setuser = false
    end
    if self.readOnly then
        attr.worldPermissions.write = false
        for _, v in pairs(attr.permissions) do v.write = false end
    end
    return attr
end

function HAL.filesystems.neet:remove(process, path)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path, true)
    if not stat then return end
    local function checkWriteRecursive(p)
        local s = self:stat(process, p, true)
        local perms = s.permissions[process.user] or s.worldPermissions
        if process.user ~= "root" and not perms.write then error(p .. ": Permission denied", 3) end
        if s.type == "directory" then
            if process.user ~= "root" and not perms.read then error(p .. ": Permission denied", 3) end
            for _, v in ipairs(files.getChildren(self.partition .. ":/" .. HAL.fs_combine(p), self.disk)) do checkWriteRecursive(HAL.fs_combine(p, v)) end
        end
    end
    checkWriteRecursive(path)
    files.delete(self.partition .. ":/" .. HAL.fs_combine(path), self.disk)
    self:setmeta(process.user, HAL.fs_combine(path), nil, true)
end

function HAL.filesystems.neet:rename(process, from, to)
    -- TODO
end

function HAL.filesystems.neet:mkdir(process, path)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path)
    if stat then
        if stat.type == "directory" then return
        else error(path .. ": File already exists", 2) end
    end
    local parts = split(path, "/\\")
    local i = #parts
    repeat
        i=i-1
        stat = self:stat(process, table.concat(parts, "/", 1, i))
        if stat then
            if stat.type == "directory" then break
            else error(path .. ": File already exists", 2) end
        end
    until stat or i <= 0
    if not stat then
        if path:match "^/" then stat = assert(self:stat(process, "/"))
        else stat = assert(filesystem.stat(process, process.dir)) end
    end
    if process.user ~= "root" then
        local perms = stat.permissions[process.user] or stat.worldPermissions
        if not perms.write then error(path .. ": Permission denied", 2) end
    end
    local meta = {
        type = "directory",
        owner = process.user,
        permissions = deepcopy(stat.permissions),
        worldPermissions = deepcopy(stat.worldPermissions)
    }
    if stat.owner then
        local t = meta.permissions[stat.owner]
        meta.permissions[stat.owner] = nil
        meta.permissions[process.user] = t
    end
    i=i+1
    while i <= #parts do
        self:setmeta(process.user, HAL.fs_combine(table.concat(parts, "/", 1, i)), deepcopy(meta))
        i=i+1
    end
    files.makeDir(self.partition .. ":/" .. HAL.fs_combine(path), self.disk)
end

function HAL.filesystems.neet:link(process, path, location)
    local stat = self:stat(process, path, true)
    if stat then error(path .. ": File exists", 2) end
    self:setmeta(process.user, HAL.fs_combine(path), nil, true)
    assert(self:open(process, path, "w")).close()
    local meta = self:getmeta(process.user, HAL.fs_combine(path), true)
    meta.type, meta.link = "link", location
    self:setmeta(process.user, HAL.fs_combine(path), meta, true)
end

function HAL.filesystems.neet:mkfifo(process, path)
    local stat = self:stat(process, path)
    if stat then error(path .. ": File exists", 2) end
    self:setmeta(process.user, HAL.fs_combine(path), nil, true)
    assert(self:open(process, path, "w")).close()
    local meta = self:getmeta(process.user, HAL.fs_combine(path), true)
    meta.type = "fifo"
    self:setmeta(process.user, HAL.fs_combine(path), meta, true)
end

function HAL.filesystems.neet:chmod(process, path, user, mode)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path, true)
    if not stat then error(path .. ": No such file or directory", 2) end
    if not stat.owner or (process.user ~= "root" and process.user ~= stat.owner) then error(path .. ": Permission denied", 2) end
    local perms
    if user == nil then perms = stat.worldPermissions
    else
        perms = stat.permissions[user]
        if not perms then
            perms = deepcopy(stat.worldPermissions)
            stat.permissions[user] = perms
        end
    end
    if type(mode) == "string" then
        if mode:match "^[%+%-=][rwxs]+$" then
            local m = mode:sub(1, 1)
            local t = {}
            for c in mode:gmatch("[rwxs]") do
                if c == "r" then t.read = true
                elseif c == "w" then t.write = true
                elseif c == "s" then t.setuser = true
                else t.execute = true end
            end
            if m == "+" then
                if t.read then perms.read = true end
                if t.write then perms.write = true end
                if t.execute then perms.execute = true end
                if t.setuser then stat.setuser = true end
            elseif m == "-" then
                if t.read then perms.read = false end
                if t.write then perms.write = false end
                if t.execute then perms.execute = false end
                if t.setuser then stat.setuser = false end
            else
                perms.read = t.read or false
                perms.write = t.write or false
                perms.execute = t.execute or false
                stat.setuser = t.setuser or false
            end
        else
            perms.read = mode:sub(1, 1) ~= "-"
            perms.write = mode:sub(2, 2) ~= "-"
            perms.execute = mode:sub(3, 3) ~= "-"
            stat.setuser = mode:sub(3, 3) == "s"
        end
    elseif type(mode) == "number" then
        stat.setuser = (mode & 8) ~= 0
        perms.read = (mode & 4) ~= 0
        perms.write = (mode & 2) ~= 0
        perms.execute = (mode & 1) ~= 0
    else
        if mode.read ~= nil then perms.read = mode.read end
        if mode.write ~= nil then perms.write = mode.write end
        if mode.execute ~= nil then perms.execute = mode.execute end
        if mode.setuser ~= nil then stat.setuser = mode.setuser end
    end
    self:setmeta(process.user, HAL.fs_combine(path), deepcopy(stat), true)
end

function HAL.filesystems.neet:chown(process, path, owner)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path, true)
    if not stat then error(path .. ": No such file or directory", 2) end
    if not stat.owner or (process.user ~= "root" and process.user ~= stat.owner) then error(path .. ": Permission denied", 2) end
    stat.owner = owner
    stat.setuser = false
    self:setmeta(process.user, HAL.fs_combine(path), deepcopy(stat), true)
end

function HAL.filesystems.neet:info()
    return "neet", (self.disk or 0) .. ":" .. self.partition, {ro = self.readOnly, nometa = self.nometa}
end

-- built-in devices: crypto, headsup, disk (neet:disk, for partition access)
-- peripherals: access_point (modem?), color_display (monitor), computer (computer), drive_bay (drive, neet:disk), dynamic_light (?), keyboard (?), redstone_controller (redstone), simple_display (monitor)

local drivers = {}

--#region Root driver

local function killall()
    syslog.log("Sending SIGTERM to all processes")
    local living = false
    for pid, process in pairs(processes) do if pid ~= 0 then
        killProcess(pid, 15)
        local gotev, ev = false, nil
        local dead = true
        for tid, thread in pairs(process.threads) do
            if not gotev and thread.status == "suspended" then
                ev = table.remove(process.eventQueue, 1) -- TODO: decide whether to optimize this
                gotev = true
            end
            if ev or thread.status ~= "suspended" then dead = executeThread(process, thread, ev or {n = 0}, dead, true)
            else dead = false end
        end
        if dead then
            process.isDead = true
            if process.parent ~= 0 and processes[process.parent] then
                processes[process.parent].eventQueue[#processes[process.parent].eventQueue+1] = {"process_complete", process.lastReturnValue}
                wakeup(processes[process.parent])
            end
            reap_process(process)
            processes[pid] = nil
        else living = true end
    end end
    terminal.redraw(currentTTY)
    if living then
        syslog.log("Sending SIGKILL to all processes")
        for pid in pairs(processes) do if pid ~= 0 then killProcess(pid, 9) end end
    end
end

drivers.root = {
    name = "root",
    type = "computer",
    properties = {
        "isOn",
        "label"
    },
    methods = {}
}

function drivers.root.methods:getIsOn(process)
    return true
end

function drivers.root.methods:getLabel(process)
    return HAL.getComputerLabel()
end

function drivers.root.methods:setLabel(process, label)
    expect(1, label, "string", "nil")
    HAL.setComputerLabel(label)
end

function drivers.root.methods:turnOn(process) end -- do nothing

function drivers.root.methods:shutdown(process, retval)
    if process.user ~= "root" then error("Permission denied", 2) end
    syslog.log("System is shutting down.")
    function postkill()
        hardware.deregister(deviceTreeRoot, drivers.root)
        syslog.log("Halting system")
        for _, v in ipairs(shutdownHooks) do v() end
        HAL.shutdown(retval)
        mainThread = nil
        while true do coroutine.yield() end
    end
    killall()
end

function drivers.root.methods:reboot(process)
    if process.user ~= "root" then error("Permission denied", 2) end
    syslog.log("System is restarting.")
    function postkill()
        hardware.deregister(deviceTreeRoot, drivers.root)
        syslog.log("Rebooting system")
        for _, v in ipairs(shutdownHooks) do v() end
        HAL.reboot()
        mainThread = nil
        while true do coroutine.yield() end
    end
    killall()
end

function drivers.root:init()
    --[[
    local rsdev = hardware.add(self, "redstone")
    for _, v in ipairs{"top", "bottom", "left", "right", "front", "back"} do
        local d = hardware.add(rsdev, v)
        d.internalState.redstone = {side = v}
        hardware.register(d, drivers.root_redstone)
    end
    ]]
    --hardware.register(hardware.add(deviceTreeRoot, "lo"), drivers.loopback_modem)
    --registerLoopback()
    --[[
    for v in pairs(localPeripherals) do
        if HAL.peripheral.isPresent(v) then
            hardware.add(self, v)
        end
    end
    ]]
    self.displayName = HAL.getComputerLabel()
    self.metadata.id = HAL.getComputerID()
end

function drivers.root:deinit()
    --[[
    for v in pairs(localPeripherals) do
        if HAL.peripheral.isPresent(v) and self.children[v] then
            hardware.remove(self.children[v])
        end
    end
    ]]
    --hardware.remove(hardware.get("/lo"))
    --hardware.remove(hardware.get("/redstone"))
end

--[=[
eventHooks.peripheral = eventHooks.peripheral or {}
eventHooks.peripheral[#eventHooks.peripheral+1] = function(ev)
    if localPeripherals[ev[2]] then
        local node, err = hardware.add(deviceTreeRoot, ev[2])
        if node then
            if not next(node.drivers) then
                syslog.log({module = "Hardware", level = "warn"}, "No suitable driver found for " .. hardware.path(node) .. ", adding generic fallback")
                for _, typ in ipairs{HAL.peripheral.getType(ev[2])} do hardware.register(node, genericDriver(HAL.peripheral, ev[2], typ)) end
            end
            hardware.broadcast(deviceTreeRoot, "device_added", {device = hardware.path(node)})
        else syslog.log({level = "error", module = "Hardware"}, "Could not create new device: " .. err) end
    else
        -- We don't know the parent of this peripheral, so we have to traverse all modems :(
        for k in pairs(localPeripherals) do
            if HAL.peripheral.getType(k) == "modem" and not HAL.peripheral.call(k, "isWireless") and HAL.peripheral.call(k, "isPresentRemote", ev[2]) then
                if not deviceTreeRoot.children[k] then hardware.add(deviceTreeRoot, k) end
                local node, err = hardware.add(deviceTreeRoot.children[k], ev[2])
                if node then
                    if not next(node.drivers) then
                        syslog.log({module = "Hardware", level = "warn"}, "No suitable driver found for " .. hardware.path(node) .. ", adding generic fallback")
                        for _, typ in ipairs{HAL.peripheral.call(k, "getTypeRemote", ev[2])} do hardware.register(node, genericDriver(wrapModem(k), ev[2], typ)) end
                    end
                    hardware.broadcast(deviceTreeRoot.children[k], "device_added", {device = hardware.path(node)})
                else syslog.log({level = "error", module = "Hardware"}, "Could not create new device: " .. err) end
                break
            end
        end
    end
end

eventHooks.peripheral_detach = eventHooks.peripheral_detach or {}
eventHooks.peripheral_detach[#eventHooks.peripheral_detach+1] = function(ev)
    local node = getNodeById(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    local path, parent = hardware.path(node), node.parent
    hardware.remove(node)
    hardware.broadcast(parent, "device_removed", {device = path})
end
]=]

rootDriver = drivers.root

--#endregion

function HAL.initDrivers()

end

if internet.hasAccess() then

    ---@param info {url: string, body?: string, headers?: table, binary: boolean, method?: string, redirect?: boolean}
    ---@return boolean, string|number
    function HAL.http.request(info)

    end

    ---@return boolean, string|number
    function HAL.http.websocket(url, headers)

    end

else HAL.http = nil end
