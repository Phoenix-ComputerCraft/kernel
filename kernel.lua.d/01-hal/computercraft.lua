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
    baseTerminal = term,
    nativePalette = {},
    term_getSize = term.getSize,
    termHasGraphics = term.drawPixels ~= nil,
    filesystems = {
        craftos = {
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
                contents = {
                    ["meta.ltn"] = {
                        meta = {
                            type = "file",
                            owner = nil,
                            permissions = {},
                            worldPermissions = {read = false, write = false, execute = false},
                            setuser = false
                        }
                    }
                }
            },
            metapath = "/meta.ltn",
            lastDispatch = 0
        },
        drivefs = {},
    },
    headlessWrite = term.write,
    defaultFilesystem = "craftos",
    fs_combine = fs.combine,
    fs_getName = fs.getName,
    fs_getDir = fs.getDir,
    openNativeFile = fs.open,
    pullEvent = coroutine.yield,
    queueEvent = os.queueEvent,
    http = http,
    peripheral = peripheral,
}
for i = 0, 15 do HAL.nativePalette[i] = {term.nativePaletteColor(2^i)} end
for k, v in pairs(os) do HAL[k] = v end

-- We need the keys API from CraftOS to be able to meaningfully decipher key constants.
do
    local file = fs.open("/rom/apis/keys.lua", "r")
    local env = setmetatable({dofile = function() return expect end}, {__index = _G})
    if _VERSION < "Lua 5.2" then env._ENV = env end
    local fn
    if loadstring and setfenv then
        fn = loadstring(file.readAll(), "@/rom/apis/keys.lua")
        setfenv(fn, env)
    else
        fn = load(file.readAll(), "@/rom/apis/keys.lua", "t", env)
    end
    file.close()
    fn()
    local keys = env
    local keymap = {}
    HAL.keys = keymap
    local maxkey = 0
    for _, v in pairs(keys) do if type(v) == "number" then maxkey = math.max(maxkey, v) end end
    if table.create then keymap = table.create(maxkey, 0) else
        -- We're using some sneaky hacks here to be able to ensure the LUT is allocated as an array and not a hashmap
        -- Essentially, we load a pre-assembled function with the instructions `NEWTABLE 0 $maxkey 0; RETURN 0 2`
        -- This depends on the Lua version, so we implement it specially for each version detected
        -- (Note: This no longer works as of CC:T 1.109, but we'll keep it here because it's cool.)
        local code
        local dump_ok, template = pcall(string.dump, function() end)
        if dump_ok then
            local tabsize = (function(x)
                if x < 8 then return x end
                local e = 0
                while x >= 128 do x, e = bit32.rshift(x + 0xf, 4), e + 4 end
                while x >= 16 do x, e = bit32.rshift(x + 1, 1), e + 1 end
                return bit32.bor((e + 1) * 8, x - 8)
            end)(maxkey)
            syslog.debug("Key table sizes:", maxkey, tabsize)
            if _VERSION == "Lua 5.1" then code = template:sub(1, 12) .. ("I" .. template:byte(9) .. "IIBBBBIIIIIIII"):pack(0, 0, 0, 0, 0, 0, 1, 2, tabsize * 0x800000 + 10, 0x0100001E, 0, 0, 0, 0, 0)
            elseif _VERSION == "Lua 5.2" then code = template:sub(1, 18) .. ("IIBBBIIIIIIIIII"):pack(0, 0, 0, 0, 1, 2, tabsize * 0x800000 + 11, 0x0100001F, 0, 0, 0, 0, 0, 0, 0)
            elseif _VERSION == "Lua 5.3" then code = template:sub(1, 17 + ("jn"):packsize()) .. ("BBIIBBBIIIIIIIII"):pack(0, 0, 0, 0, 0, 0, 1, 2, tabsize * 0x800000 + 11, 0x01000026, 0, 0, 0, 0, 0, 0)
            elseif _VERSION == "Lua 5.4" then code = template:sub(1, 15 + ("jn"):packsize()) .. ("BBBBBBBBIIIBBBBBBB"):pack(0, 0x80, 0x80, 0x80, 0, 0, 1, 0x83, 0x00000013, maxkey * 0x80 + 82, 0x00008048, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80) end
            if code then
                local fn, err = load(code, nil, "b")
                if fn then keymap = fn() else syslog.debug("Could not load key table code:", err) end
            end
        end
        if not keymap then
            -- Fall back on text Lua allocation method
            --- Stores a mapping of CraftOS keys to Phoenix keycodes.
            keymap = load("return {" .. ("nil,"):rep(maxkey) .. "}")()
        end
    end
    -- Letters, numpad numbers and function keys are easy
    for i = 0x61, 0x7A do keymap[keys[string.char(i)]] = i end
    for i = 0x81, 0x99 do if keys["f" .. bit32.band(i, 31)] then keymap[keys["f" .. bit32.band(i, 31)]] = i end end
    for i = 0xA0, 0xA9 do keymap[keys["numPad" .. bit32.band(i, 15)]] = i end
    -- The rest have to be added manually
    keymap[keys.backspace] = 0x08
    keymap[keys.tab] = 0x09
    keymap[keys.enter or keys["return"]] = 0x0A
    keymap[keys.space] = 0x20
    keymap[keys.apostrophe] = 0x27
    keymap[keys.comma] = 0x2C
    keymap[keys.minus] = 0x2D
    keymap[keys.period] = 0x2E
    keymap[keys.slash] = 0x2F
    keymap[keys.zero] = 0x30
    keymap[keys.one] = 0x31
    keymap[keys.two] = 0x32
    keymap[keys.three] = 0x33
    keymap[keys.four] = 0x34
    keymap[keys.five] = 0x35
    keymap[keys.six] = 0x36
    keymap[keys.seven] = 0x37
    keymap[keys.eight] = 0x38
    keymap[keys.nine] = 0x39
    keymap[keys.semicolon or keys.semiColon] = 0x3B
    keymap[keys.equals] = 0x3D
    keymap[keys.leftBracket] = 0x5B
    keymap[keys.backslash] = 0x5C
    keymap[keys.rightBracket] = 0x5D
    keymap[keys.grave] = 0x60
    keymap[keys.delete] = 0x7F
    keymap[keys.insert] = 0x80
    if keys.convert then keymap[keys.convert] = 0x9A end
    if keys.noconvert then keymap[keys.noconvert] = 0x9B end
    if keys.kana then keymap[keys.kana] = 0x9C end
    if keys.kanji then keymap[keys.kanji] = 0x9D end
    if keys.yen then keymap[keys.yen] = 0x9E end
    keymap[keys.numPadDecimal] = 0x9F
    keymap[keys.numPadAdd] = 0xAA
    keymap[keys.numPadSubtract] = 0xAB
    if keys.numPadMultiply then keymap[keys.numPadMultiply] = 0xAC end
    keymap[keys.numPadDivide] = 0xAD
    keymap[keys.numPadEqual or keys.numPadEquals] = 0xAE
    keymap[keys.numPadEnter] = 0xAF
    keymap[keys.leftCtrl] = 0xB0
    keymap[keys.rightCtrl] = 0xB1
    keymap[keys.leftAlt] = 0xB2
    keymap[keys.rightAlt] = 0xB3
    keymap[keys.leftShift] = 0xB4
    keymap[keys.rightShift] = 0xB5
    if keys.leftSuper then keymap[keys.leftSuper] = 0xB6 end
    if keys.rightSuper then keymap[keys.rightSuper] = 0xB7 end
    keymap[keys.capsLock] = 0xB8
    keymap[keys.numLock] = 0xB9
    keymap[keys.scrollLock or keys.scollLock] = 0xBA
    if keys.printScreen then keymap[keys.printScreen] = 0xBB end
    keymap[keys.pause] = 0xBC
    if keys.menu then keymap[keys.menu] = 0xBD end
    if keys.stop then keymap[keys.stop] = 0xBE end
    if keys.ax then keymap[keys.ax] = 0xBF end
    keymap[keys.up] = 0xC0
    keymap[keys.down] = 0xC1
    keymap[keys.left] = 0xC2
    keymap[keys.right] = 0xC3
    keymap[keys.pageUp] = 0xC4
    keymap[keys.pageDown] = 0xC5
    keymap[keys.home] = 0xC6
    keymap[keys["end"]] = 0xC7
    if keys.circumflex or keys.cimcumflex then keymap[keys.circumflex or keys.cimcumflex] = 0xC8 end
    if keys.at then keymap[keys.at] = 0xC9 end
    if keys.colon then keymap[keys.colon] = 0xCA end
    if keys.underscore then keymap[keys.underscore] = 0xCB end
end

-- Fix fs.combine on older versions to allow variable arguments
if tonumber(_HOST:match "ComputerCraft 1.(%d+)") < 95 then
    -- The verbosity here fixes some issues with the sumneko Lua LSP.
    ---@param base string
    ---@param extra string
    ---@return string
    local oldc = fs.combine
    ---@param p string
    ---@param ... string
    ---@return string
    function fs.combine(p, ...)
        if (...) ~= nil then
            return oldc(p, fs.combine(...))
        else
            return p
        end
    end
end

-- Early version of panic function, before log initialization finishes (this is redefined later to use syslog)
function HAL.panic(message)
    term.setBackgroundColor(32768)
    term.setTextColor(16384)
    term.setCursorBlink(false)
    local x, y = term.getCursorPos()
    x = 1
    local w, h = term.getSize()
    message = "panic: " .. (message or "unknown")
    for word in message:gmatch "%S+" do
        if x + #word >= w then
            x, y = 1, y + 1
            if y > h then
                term.scroll(1)
                y = y - 1
            end
        end
        term.setCursorPos(x, y)
        if x == 1 then term.clearLine() end
        term.write(word .. " ")
        x = x + #word + 1
    end
    x, y = 1, y + 1
    if y > h then
        term.scroll(1)
        y = y - 1
    end
    if debug then
        local traceback = debug.traceback(nil, 2)
        for line in traceback:gmatch "[^\n]+" do
            term.setCursorPos(1, y)
            term.write(line)
            y = y + 1
            if y > h then
                term.scroll(1)
                y = y - 1
            end
        end
    end
    term.setCursorPos(1, y)
    term.setTextColor(2)
    term.write("panic: We are hanging here...")
    mainThread = nil
    if _HEADLESS then os.shutdown(1) end
    while true do coroutine.yield() end
end

local function minver(version)
    local res
    if _CC_VERSION then res = version <= _CC_VERSION
    elseif not _HOST then res = false
    elseif _HOST:match("ComputerCraft 1%.1%d+") ~= version:match("1%.1%d+") then
      version = version:gsub("(1%.)([02-9])", "%10%2")
      local host = _HOST:gsub("(ComputerCraft 1%.)([02-9])", "%10%2")
      res = version <= host:match("ComputerCraft ([0-9%.]+)")
    else res = version <= _HOST:match("ComputerCraft ([0-9%.]+)") end
    return res
end

if not minver "1.87.0" then HAL.panic("Phoenix requires ComputerCraft 1.87.0 or later. Please upgrade your version of ComputerCraft.") end

local filesystems = HAL.filesystems

-- craftos fs implementation

do
    local file = fs.open("/meta.ltn", "r")
    if file then
        filesystems.craftos.meta = unserialize(file.readAll()) or filesystems.craftos.meta
        filesystems.craftos.lastDispatch = os.epoch "utc"
        file.close()
    end
end

shutdownHooks[#shutdownHooks+1] = function()
    syslog.log("Syncing filesystem")
    local file = fs.open(filesystems.craftos.metapath, "w")
    if file then
        file.write(serialize(filesystems.craftos.meta, {compact = true}))
        file.close()
    end
end

if args.fsmeta then
    local file = fs.open(args.fsmeta, "r")
    if file then
        local meta = unserialize(file.readAll())
        file.close()
        if meta then
            local function merge(src, dest)
                for k, v in pairs(src) do
                    if dest[k] and type(dest[k]) == "table" and type(v) == "table" then merge(v, dest[k])
                    else dest[k] = v end
                end
            end
            merge(meta, filesystems.craftos.meta)
        end
    end
end

function filesystems.craftos:getmeta(user, path, nolink)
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
                if fs.combine(link) == fs.combine(path) then error("Loop in link", 2) end
                error {link = true, path = link, orig = path}
            end
        end
    end
    return t and t.meta
end

function filesystems.craftos:setmeta(user, path, meta, nolink)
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
                if fs.combine(link) == fs.combine(path) then error("Loop in link", 2) end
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
    if os.epoch "utc" - self.lastDispatch > 1000 then
        local file = assert(fs.open(self.metapath, "w"))
        file.write(serialize(self.meta, {minified = true}))
        file.close()
        self.lastDispatch = os.epoch "utc"
    end
end

function filesystems.craftos:new(process, path, options)
    expect.field(options, "ro", "boolean", "nil")
    -- CraftOS mounts will always require root
    if process.user ~= "root" then error("Could not mount " .. path .. ": Permission denied", 3)
    elseif not fs.isDir(path) then error("Could not mount " .. path .. ": No such directory", 3) end
    return setmetatable({
        path = path,
        readOnly = options.ro
    }, {__index = self})
end

function filesystems.craftos:open(process, path, mode)
    local ok, stat = pcall(self.stat, self, process, path)
    if not ok then
        if type(stat) == "table" then error(stat) end
        return nil, stat
    elseif not stat then
        if mode:sub(1, 1) == "w" or mode:sub(1, 1) == "a" then
            if self.readOnly then return nil, "Read-only filesystem" end
            local pok, pstat = pcall(self.stat, self, process, fs.getDir(path))
            if not pok or not pstat then
                if type(pstat) == "table" then error(pstat) end
                local mok, err = pcall(self.mkdir, self, process, fs.getDir(path))
                if not mok then
                    if type(err) == "table" then error(err) end
                    return nil, err:gsub("kernel:%d: ", "")
                end
                pstat = self:stat(process, fs.getDir(path))
                if not pstat then return nil, "Could not stat " .. fs.getDir(path) end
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
            self:setmeta(process.user, fs.combine(self.path, path), meta)
            local file, err = fs.open(fs.combine(self.path, path), mode)
            if not file then return file, err end
            return setmetatable(file, {__name = "file"})
        else return nil, "File not found" end
    elseif stat.type == "directory" then return nil, "Is a directory" end
    local perms = stat.permissions[process.user] or stat.worldPermissions
    --syslog.debug(path, mode, perms.read, perms.write, perms.execute)
    if process.user ~= "root" and ((mode:sub(1, 1) == "r" and not perms.read) or ((mode:sub(1, 1) == "w" or mode:sub(1, 1) == "a") and not perms.write)) then return nil, "Permission denied" end
    if stat.type == "fifo" then
        local meta = self:getmeta(process.user, fs.combine(self.path, path))
        local fifo = fifos[meta]
        if not fifo then
            fifo = {data = ""}
            fifos[meta] = fifo
        end
        return filesystem.fifohandle(process, fifo, mode)
    end
    local file, err = fs.open(fs.combine(self.path, path), mode)
    if not file then return nil, err end
    return setmetatable(file, {__name = "file"})
end

function filesystems.craftos:list(process, path)
    local stat = self:stat(process, path)
    if not stat or stat.type ~= "directory" then error(path .. ": Not a directory", 2) end
    if process.user ~= "root" then
        local perms = stat.permissions[process.user] or stat.worldPermissions
        if not perms.read then error(path .. ": Permission denied", 2) end
    end
    return fs.list(fs.combine(self.path, path))
end

-- TODO: Block access when a parent directory isn't readable
function filesystems.craftos:stat(process, path, nolink)
    local p = fs.combine(self.path, path)
    if p:find(self.path:gsub("^/", ""):gsub("/$", ""), 1, false) ~= 1 then return nil end
    local ok, attr = pcall(fs.attributes, p)
    if not ok or not attr then return nil end
    attr.type = attr.isDir and "directory" or "file"
    attr.special = {}
    attr.isDir = nil
    if not attr.modified then attr.modified = attr.modification end
    attr.modification = nil
    attr.capacity = fs.getCapacity(p) or 0
    attr.freeSpace = fs.getFreeSpace(p)
    local ro = attr.isReadOnly
    attr.isReadOnly = nil
    local meta = self:getmeta(process.user, fs.combine(self.path, path), nolink)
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
    if ro then
        attr.worldPermissions.write = false
        for _, v in pairs(attr.permissions) do v.write = false end
    end
    return attr
end

function filesystems.craftos:remove(process, path)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path, true)
    if not stat then return end
    local function checkWriteRecursive(p)
        local s = self:stat(process, p, true)
        local perms = s.permissions[process.user] or s.worldPermissions
        if process.user ~= "root" and not perms.write then error(p .. ": Permission denied", 3) end
        if s.type == "directory" then
            if process.user ~= "root" and not perms.read then error(p .. ": Permission denied", 3) end
            for _, v in ipairs(fs.list(fs.combine(self.path, p))) do checkWriteRecursive(fs.combine(p, v)) end
        end
    end
    checkWriteRecursive(path)
    fs.delete(fs.combine(self.path, path))
    self:setmeta(process.user, fs.combine(self.path, path), nil, true)
end

function filesystems.craftos:rename(process, from, to)
    if self.readOnly then error("Read-only filesystem", 2) end
    local fromstat = self:stat(process, from, true)
    local tostat = self:stat(process, to, true)
    if not fromstat then error(from .. ": No such file or directory", 2)
    elseif tostat then error(to .. ": " .. tostat.type:gsub("%w", string.upper, 1) .. " already exists", 2) end
    tostat = self:stat(process, fs.getDir(to))
    if not tostat then
        self:mkdir(process, fs.getDir(to))
        tostat = self:stat(process, fs.getDir(to))
    end
    if process.user ~= "root" then
        local perms = tostat.permissions[process.user] or tostat.worldPermissions
        if not perms.write then error(to .. ": Permission denied", 2) end
    end
    fs.move(fs.combine(self.path, from), fs.combine(self.path, to))
    self:setmeta(process.user, fs.combine(self.path, to), self:getmeta(process.user, fs.combine(self.path, from), true), true)
    self:setmeta(process.user, fs.combine(self.path, from), nil, true)
end

function filesystems.craftos:mkdir(process, path)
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
        self:setmeta(process.user, fs.combine(self.path, table.concat(parts, "/", 1, i)), deepcopy(meta))
        i=i+1
    end
    fs.makeDir(fs.combine(self.path, path))
end

function filesystems.craftos:link(process, path, location)
    local stat = self:stat(process, path, true)
    if stat then error(path .. ": File exists", 2) end
    self:setmeta(process.user, fs.combine(self.path, path), nil, true)
    assert(self:open(process, path, "w")).close()
    local meta = self:getmeta(process.user, fs.combine(self.path, path), true)
    meta.type, meta.link = "link", location
    self:setmeta(process.user, fs.combine(self.path, path), meta, true)
end

function filesystems.craftos:mkfifo(process, path)
    local stat = self:stat(process, path)
    if stat then error(path .. ": File exists", 2) end
    self:setmeta(process.user, fs.combine(self.path, path), nil, true)
    assert(self:open(process, path, "w")).close()
    local meta = self:getmeta(process.user, fs.combine(self.path, path), true)
    meta.type = "fifo"
    self:setmeta(process.user, fs.combine(self.path, path), meta, true)
end

function filesystems.craftos:chmod(process, path, user, mode)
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
        stat.setuser = bit32.btest(mode, 8)
        perms.read = bit32.btest(mode, 4)
        perms.write = bit32.btest(mode, 2)
        perms.execute = bit32.btest(mode, 1)
    else
        if mode.read ~= nil then perms.read = mode.read end
        if mode.write ~= nil then perms.write = mode.write end
        if mode.execute ~= nil then perms.execute = mode.execute end
        if mode.setuser ~= nil then stat.setuser = mode.setuser end
    end
    self:setmeta(process.user, fs.combine(self.path, path), deepcopy(stat), true)
end

function filesystems.craftos:chown(process, path, owner)
    if self.readOnly then error(path .. ": Read-only filesystem", 2) end
    local stat = self:stat(process, path, true)
    if not stat then error(path .. ": No such file or directory", 2) end
    if not stat.owner or (process.user ~= "root" and process.user ~= stat.owner) then error(path .. ": Permission denied", 2) end
    stat.owner = owner
    stat.setuser = false
    self:setmeta(process.user, fs.combine(self.path, path), deepcopy(stat), true)
end

function filesystems.craftos:info()
    return "craftos", self.path, {ro = self.readOnly}
end

-- drivefs implementation
-- drivefs just inherits from craftos, but automatically locates drive mounts from hardware devices.

setmetatable(filesystems.drivefs, {__index = filesystems.craftos})

function filesystems.drivefs:stat(process, path)
    local res, err = filesystems.craftos.stat(self, process, path)
    if path == "" and res == nil then return {
        size = 0,
        type = "directory",
        created = 0,
        modified = 0,
        owner = self.owner,
        capacity = 0,
        freeSpace = 0,
        permissions = {[self.owner] = {read = false, write = true, execute = false}},
        worldPermissions = {read = false, write = false, execute = false},
        setuser = false
    } end
    return res, err
end

function filesystems.drivefs:new(process, src, options)
    local drive = hardware.get(src)
    if not drive then error("Could not find drive at " .. src) end
    local path = hardware.call(process, drive, "getMountPath")
    local fs = filesystems.craftos:new(process, path, options)
    fs.drive = drive.uuid
    fs.owner = process.user
    fs.meta = {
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
    }
    fs.metapath = fs.combine(path, ".meta.ltn")
    local file = fs.open(fs.metapath, "r")
    if file then
        fs.meta = unserialize(file.readAll()) or fs.meta
        file.close()
    end
    return setmetatable(fs, {__index = self})
end

function filesystems.drivefs:info()
    return "drivefs", self.drive, {ro = self.readOnly}
end

-- This syscall provides CraftOS APIs (and modules) without having to mount the entire ROM.
-- It uses the process's environment, so if the API requires other CraftOS APIs, load them
-- as globals in the process's environment first.
function syscalls.loadCraftOSAPI(process, thread, apiName)
    expect(1, apiName, "string")
    local env
    env = setmetatable({
        dofile = function(path)
            local file, err = fs.open(path, "rb")
            if not file then error("Could not open module: " .. err, 0) end
            local fn, err = load(file.readAll(), "@" .. path, nil, env)
            file.close()
            if not fn then error("Could not load module: " .. err, 0) end
            return fn()
        end,
        require = function(name)
            return env.dofile("rom/modules/main/" .. name:gsub("%.", "/") .. ".lua")
        end
    }, {__index = process.env})
    env._ENV = env
    if apiName:sub(1, 3) == "cc." then
        local path = fs.combine("rom/modules/main", apiName:gsub("%.", "/") .. ".lua")
        if not path:match "^/?rom/modules/main/" then error("Invalid module path", 0) end
        return env.dofile(path)
    else
        if not apiName:match "^[a-z]+$" then error("Invalid API name", 0) end
        local path = fs.combine("rom/apis", apiName .. ".lua")
        local file, err = fs.open(path, "rb")
        if not file then error("Could not open module: " .. err, 0) end
        local fn, err = load(file.readAll(), "@" .. path, nil, env)
        file.close()
        if not fn then error("Could not load module: " .. err, 0) end
        fn()
        local t = {}
        for k,v in pairs(env) do if k ~= "dofile" and k ~= "require" and k ~= "_ENV" then t[k] = v end end
        return t
    end
end

--- Redraws the specified TTY if on-screen.
-- @tparam TTY tty The TTY to redraw
-- @tparam boolean full Whether to draw the full screen, or just the changed regions
function HAL.terminalRedraw(tty, full)
    if _HEADLESS and tty == TTY[1] and not tty.isLocked then return end -- in headless mode, terminal.write draws directly
    if tty.process then tty.process.eventQueue[#tty.process.eventQueue+1] = {"tty_redraw", {id = tty.id}} return
    elseif currentTTY ~= tty and not tty.isMonitor then return end
    local term = tty.term
    local buffer = tty
    if tty.isLocked then
        if tty.isGraphics then
            term.setGraphicsMode(2)
            if term.setFrozen then term.setFrozen(true) end
            if full then
                term.clear()
                term.drawPixels(0, 0, tty.graphicsBuffer)
                for i = 0, 255 do term.setPaletteColor(i, tty.graphicsBuffer.palette[i][1], tty.graphicsBuffer.palette[i][2], tty.graphicsBuffer.palette[i][3]) end
            else
                if tty.graphicsBuffer.frozen then
                    if term.setFrozen then term.setFrozen(false) end
                    return
                end
                for _, v in ipairs(tty.graphicsBuffer.dirtyRects) do
                    if v.color then term.setPixel(v.x, v.y, v.color, v.width, v.height)
                    else term.drawPixels(v.x, v.y, v) end
                end
                for i in pairs(tty.graphicsBuffer.dirtyPalette) do term.setPaletteColor(i, tty.graphicsBuffer.palette[i][1], tty.graphicsBuffer.palette[i][2],tty.graphicsBuffer.palette[i][3]) end
            end
            if term.setFrozen then term.setFrozen(false) end
            buffer.dirtyRects, buffer.dirtyPalette = {}, {}
            return
        end
        if term.setGraphicsMode then term.setGraphicsMode(false) end
        buffer = tty.textBuffer
    elseif tty.isGraphics then
        term.setGraphicsMode(false)
        tty.isGraphics = false
    end
    term.setCursorBlink(false)
    if full then
        term.clear()
        for y = 1, tty.size.height do
            term.setCursorPos(1, y)
            term.blit(buffer[y][1], buffer[y][2], buffer[y][3])
        end
        for i = 0, 15 do term.setPaletteColor(2^i, buffer.palette[i][1], buffer.palette[i][2], buffer.palette[i][3]) end
    else
        for y in pairs(buffer.dirtyLines) do
            if not buffer[y] then error(debug.traceback(y)) end
            term.setCursorPos(1, y)
            if #buffer[y][1] ~= #buffer[y][2] or #buffer[y][2] ~= #buffer[y][3] then
                syslog.log({level = "critical"}, "Bug in text writer! Inequal lengths: " .. #buffer[y][1] .. ", " .. #buffer[y][2] .. ", " .. #buffer[y][3])
                error("Invalid lengths")
            end
            term.blit(buffer[y][1], buffer[y][2], buffer[y][3])
        end
        for i in pairs(buffer.dirtyPalette) do term.setPaletteColor(2^i, buffer.palette[i][1], buffer.palette[i][2], buffer.palette[i][3]) end
    end
    term.setCursorPos(buffer.cursor.x, buffer.cursor.y)
    term.setCursorBlink(buffer.cursorBlink)
    term.setTextColor(2^tonumber(buffer.colors.fg, 16))
    buffer.dirtyLines, buffer.dirtyPalette = {}, {}
end

local PHOENIX_ROOT_UUID = "a6f53b7d-50f3-4e51-adef-8728c83e3f3a"

function HAL.getUUID(makeUUID) return makeUUID(PHOENIX_ROOT_UUID, tostring(os.getComputerID())) end

local driverTemplate = {
    name = "root",
    type = "computer",
    properties = {
        "label",
        "id"
    },
    methods = {
        getLabel = function() end,
        setLabel = function(label) end,
        getId = function() end,
        shutdown = function() end,
        reboot = function() end
    },
    init = function(node)
        -- initialize node
    end,
    deinit = function(node)
        -- deinitialize node
    end
}

local localPeripherals = {top = true, bottom = true, left = true, right = true, front = true, back = true}

local drivers = {}
---@type ({coro: thread, callback: function, error: fun(err: string)})[]
local taskQueue = {}
local nextTaskID = 1

function getNodeById(name)
    if localPeripherals[name] then
        if deviceTreeRoot.children[name] then
            return deviceTreeRoot.children[name]
        end
    else
        -- We don't know the parent of this peripheral, so we have to traverse all modems :(
        for k in pairs(localPeripherals) do
            if HAL.peripheral.getType(k) == "modem" and not HAL.peripheral.call(k, "isWireless") and deviceTreeRoot.children[k] and deviceTreeRoot.children[k].children[name] then
                return deviceTreeRoot.children[k].children[name]
            end
        end
    end
end

local function checkCall(self)
    self.internalState.peripheral = self.internalState.peripheral or {}
    if not self.internalState.peripheral.call then self.internalState.peripheral.call = HAL.peripheral.call end
    if self.internalState.peripheral.call == HAL.peripheral.call or not self.parent then
        self.internalState.peripheral.getMethods = HAL.peripheral.getMethods
    else
        self.internalState.peripheral.getMethods = function(id) return HAL.peripheral.call(self.parent.id, "getMethodsRemote", id) end
    end
end

local function shadowTable(process, mt)
    mt.__metatable = {}
    for _, v in pairs(mt) do
        setfenv(v, process.env)
        debug.protect(v)
    end
    return setmetatable({}, mt)
end

local function wrapModem(modem)
    return {
        call = function(...) return HAL.peripheral.call(modem, "callRemote", ...) end,
        getMethods = function(...) return HAL.peripheral.call(modem, "getMethodsRemote", ...) end,
    }
end

local function peripheralTypeCallback(driver, type)
    return function(node)
        local types, fn
        if node.parent == deviceTreeRoot then types, fn = {HAL.peripheral.getType(node.id)}, HAL.peripheral.call
        else types, fn = {HAL.peripheral.call(node.parent.id, "getTypeRemote", node.id)}, function(...) return HAL.peripheral.call(node.parent.id, "callRemote", ...) end end
        for _, v in ipairs(types) do if v == type then node.internalState.peripheral = {call = fn} return hardware.register(node, driver) end end
    end
end

local function register(type)
    return hardware.listen(peripheralTypeCallback(drivers["peripheral_" .. type], type), deviceTreeRoot)
end

local function _addTask(process, uuid, func, ...)
    local id = nextTaskID
    nextTaskID = nextTaskID + 1
    local res = {}
    local task = {
        coro = coroutine.create(func),
        callback = function(...)
            res.done = true
            res.n = select("#", ...)
            for i = 1, res.n do res[i] = select(i, ...) end
            process.eventQueue[#process.eventQueue+1] = {"task_complete", {device = uuid, id = id, n = select("#", ...), ...}}
            return true
        end,
        error = function(err)
            res.done = true
            res.error = err
            process.eventQueue[#process.eventQueue+1] = {"task_complete", {device = uuid, id = id, error = err}}
            return true
        end
    }
    local ok, err = coroutine.resume(task.coro, ...)
    if not ok then
        res.done = true
        res.error = err
        process.eventQueue[#process.eventQueue+1] = {"task_complete", {device = uuid, id = id, error = err}}
        return id, res
    end
    taskQueue[#taskQueue+1] = task
    return id, res
end

local function addTask(...)
    local id = _addTask(...)
    return id
end

local function awaitTask(process, uuid, func, ...)
    local id, res = _addTask(process, uuid, func, ...)
    while not res.done do coroutine.yield() end
    if res.error then error(res.error, 2) end
    return table.unpack(res, 1, res.n)
end

local function noArgMethod(method)
    return function(self)
        return self.internalState.peripheral.call(self.id, method)
    end
end

local function noArgRootMethod(method)
    return function(self, process)
        if process.user ~= "root" then error("Permission denied", 0) end
        return self.internalState.peripheral.call(self.id, method)
    end
end

local function noArgSyncMethod(method)
    return function(self, process)
        return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, method)
    end
end

local function noArgAsyncMethod(method)
    return function(self, process)
        return addTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, method)
    end
end

local function oneArgMethod(method)
    return function(...)
        local types = {...}
        return function(self, process, value)
            expect(1, value, table.unpack(types))
            return self.internalState.peripheral.call(self.id, method, value)
        end
    end
end

local function oneArgRootMethod(method)
    return function(...)
        local types = {...}
        return function(self, process, value)
            expect(1, value, table.unpack(types))
            if process.user ~= "root" then error("Permission denied", 0) end
            return self.internalState.peripheral.call(self.id, method, value)
        end
    end
end

local function oneArgSyncMethod(method)
    return function(...)
        local types = {...}
        return function(self, process, value)
            expect(1, value, table.unpack(types))
            return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, method, value)
        end
    end
end

local function oneArgAsyncMethod(method)
    return function(...)
        local types = {...}
        return function(self, process, value)
            expect(1, value, table.unpack(types))
            return addTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, method, value)
        end
    end
end

local function genericDriver(peripheral, name, typ)
    local driver = {
        name = "generic",
        type = typ,
        properties = {},
        methods = {}
    }
    for _, func in ipairs(peripheral.getMethods(name)) do
        driver.methods[func] = function(self, process, ...) return peripheral.call(name, func, ...) end
        if func:match "^get[A-Z]" then driver.properties[#driver.properties+1] = func:gsub("^get([A-Z])", string.lower) end
    end
    return driver
end

local function findTargetPeripheral(self, name, driver, typ, asyncType)
    if self.drivers[asyncType] then self = self.parent end
    local target
    local targets = {hardware.get(name)}
    if #targets == 1 then target = targets[1]
    else for _, v in ipairs(targets) do if v.parent == self.parent or (v.drivers[asyncType] and v.parent.parent == self.parent) then target = v break end end end
    if not target then error("No such device", 0) end
    if target.drivers[asyncType] then target = target.parent end
    if target.parent ~= self.parent then error("Devices must be on the same network", 0) end
    local ok = false
    for _, v in ipairs(target.drivers) do if v == driver then ok = true break end end
    if not ok then error("Target device is not a " .. typ .. " block", 0) end
    return target
end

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
    local rsdev = hardware.add(self, "redstone")
    for _, v in ipairs{"top", "bottom", "left", "right", "front", "back"} do
        local d = hardware.add(rsdev, v)
        d.internalState.redstone = {side = v}
        hardware.register(d, drivers.root_redstone)
    end
    hardware.register(hardware.add(deviceTreeRoot, "lo"), drivers.loopback_modem)
    registerLoopback()
    if turtle then hardware.register(hardware.add(deviceTreeRoot, "turtle"), drivers.turtle) end
    for v in pairs(localPeripherals) do
        if HAL.peripheral.isPresent(v) then
            hardware.add(self, v)
        end
    end
    self.displayName = HAL.getComputerLabel()
    self.metadata.id = HAL.getComputerID()
end

function drivers.root:deinit()
    for v in pairs(localPeripherals) do
        if HAL.peripheral.isPresent(v) and self.children[v] then
            hardware.remove(self.children[v])
        end
    end
    hardware.remove(hardware.get("/lo"))
    hardware.remove(hardware.get("/redstone"))
end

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

eventHooks.task_complete = eventHooks.task_complete or {}
eventHooks.task_complete[#eventHooks.task_complete+1] = function(ev)
    for i, v in ipairs(taskQueue) do
        local res = table.pack(coroutine.resume(v.coro, table.unpack(ev)))
        if coroutine.status(v.coro) == "dead" then
            table.remove(taskQueue, i)
            if res[1] then return v.callback(table.unpack(res, 2, res.n))
            else return v.error(res[2]) end
        end
    end
end

eventHooks.turtle_response = eventHooks.turtle_response or {}
eventHooks.turtle_response[#eventHooks.turtle_response+1] = function(ev)
    for i, v in ipairs(taskQueue) do
        local res = table.pack(coroutine.resume(v.coro, table.unpack(ev)))
        if coroutine.status(v.coro) == "dead" then
            table.remove(taskQueue, i)
            if res[1] then return v.callback(table.unpack(res, 2, res.n))
            else return v.error(res[2]) end
        end
    end
end

rootDriver = drivers.root

--#endregion
--#region Redstone driver

drivers.root_redstone = {
    name = "root_redstone",
    type = "redstone",
    properties = {
        "input",
        "output",
        "bundledInput",
        "bundledOutput"
    },
    methods = {}
}

local function zeronil(n) if n == 0 then return nil else return n end end

function drivers.root_redstone.methods:getInput() return zeronil(redstone.getAnalogInput(self.internalState.redstone.side)) end
function drivers.root_redstone.methods:getOutput() return zeronil(redstone.getAnalogOutput(self.internalState.redstone.side)) end
function drivers.root_redstone.methods:setOutput(process, n)
    n = expect(1, n, "number", "boolean", "nil") or 0
    if n == false then n = 0
    elseif n == true then n = 15 end
    expect.range(n, 0, 15)
    redstone.setAnalogOutput(self.internalState.redstone.side, n)
end
function drivers.root_redstone.methods:getBundledInput() return redstone.getBundledInput(self.internalState.redstone.side) end
function drivers.root_redstone.methods:getBundledOutput() return redstone.getBundledOutput(self.internalState.redstone.side) end
function drivers.root_redstone.methods:setBundledOutput(process, n) expect(1, n, "number") expect.range(n, 0, 65535) redstone.setBundledOutput(self.internalState.redstone.side, n) end

function drivers.root_redstone:init()
    if not self.internalState.redstone or not self.internalState.redstone.side then error("No assigned side on redstone device!", 2) end
    self.displayName = "Redstone I/O on side " .. self.internalState.redstone.side
end

--#endregion
--#region Command block peripheral

drivers.peripheral_command = {
    name = "peripheral_command",
    type = "command",
    properties = {
        "command"
    },
    methods = {}
}

drivers.peripheral_command.methods.getCommand = noArgRootMethod "getCommand"
drivers.peripheral_command.methods.setCommand = oneArgRootMethod "setCommand" ("string")
drivers.peripheral_command.methods.run = noArgRootMethod "runCommand"

function drivers.peripheral_command:init()
    checkCall(self)
    self.displayName = "Command block at " .. self.id
end



--#endregion
--#region Computer peripheral

drivers.peripheral_computer = {
    name = "peripheral_computer",
    type = "computer",
    properties = {
        "isOn",
        "label"
    },
    methods = {}
}

drivers.peripheral_computer.methods.getIsOn = noArgMethod "isOn"
drivers.peripheral_computer.methods.getLabel = noArgMethod "getLabel"
drivers.peripheral_computer.methods.turnOn = noArgRootMethod "turnOn"
drivers.peripheral_computer.methods.shutdown = noArgRootMethod "shutdown"
drivers.peripheral_computer.methods.reboot = noArgRootMethod "reboot"

function drivers.peripheral_command:init()
    checkCall(self)
    local label = self.internalState.peripheral.call(self.id, "getLabel")
    self.metadata.id = self.internalState.peripheral.call(self.id, "getID")
    self.displayName = (label or ("Computer " .. self.metadata.id)) .. " at " .. self.id
end



--#endregion
--#region Disk drive peripheral

drivers.peripheral_drive = {
    name = "peripheral_drive",
    type = "drive",
    properties = {
        "state",
        "label"
    },
    methods = {}
}

function drivers.peripheral_drive.methods:getState(process)
    if not self.internalState.peripheral.call(self.id, "isDiskPresent") then return nil end
    return {
        audio = self.internalState.peripheral.call(self.id, "getAudioTitle") or nil,
        label = self.internalState.peripheral.call(self.id, "getDiskLabel"),
        id = self.internalState.peripheral.call(self.id, "getDiskID")
    }
end

drivers.peripheral_drive.methods.getLabel = noArgMethod "getDiskLabel"
drivers.peripheral_drive.methods.setLabel = oneArgMethod "setDiskLabel" ("string", "nil")
drivers.peripheral_drive.methods.getMountPath = noArgMethod "getMountPath"

function drivers.peripheral_drive.methods:play(process)
    if not self.internalState.peripheral.call(self.id, "hasAudio") then error("Inserted disk is not an audio disc", 2) end
    return self.internalState.peripheral.call(self.id, "playAudio")
end

drivers.peripheral_drive.methods.stop = noArgMethod "stopAudio"
drivers.peripheral_drive.methods.eject = noArgMethod "ejectDisk"
drivers.peripheral_drive.methods.insert = oneArgRootMethod "insertDisk" ("string")

function drivers.peripheral_drive:init()
    checkCall(self)
    self.displayName = (self.internalState.peripheral.call(self.id, "getDiskLabel") or "No disk") .. " on drive " .. self.id
end



eventHooks.disk = eventHooks.disk or {}
eventHooks.disk[#eventHooks.disk+1] = function(ev)
    local node = getNodeById(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    hardware.broadcast(node, "disk", {device = hardware.path(node)})
end

eventHooks.disk_eject = eventHooks.disk_eject or {}
eventHooks.disk_eject[#eventHooks.disk_eject+1] = function(ev)
    local node = getNodeById(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    hardware.broadcast(node, "disk_eject", {device = hardware.path(node)})
end

--#endregion
--#region Generic energy storage peripheral

drivers.peripheral_energy_storage = {
    name = "peripheral_energy_storage",
    type = "energy_storage",
    properties = {
        "energy"
    },
    methods = {}
}

drivers.peripheral_energy_storage.methods.getEnergy = noArgMethod "getEnergy"

function drivers.peripheral_energy_storage:init()
    checkCall(self)
    self.displayName = "Energy storage block at " .. self.id
    self.metadata.capacity = self.internalState.peripheral.call(self.id, "getEnergyCapacity")
end



--#endregion
--#region Generic fluid storage peripheral

drivers.peripheral_fluid_storage = {
    name = "peripheral_fluid_storage",
    type = "fluid_storage",
    properties = {
        "tanks"
    },
    methods = {}
}

drivers.peripheral_fluid_storage.methods.getTanks = noArgSyncMethod "tanks"

function drivers.peripheral_fluid_storage.methods:push(process, to, limit, name)
    expect(1, to, "string")
    expect(2, limit, "number", "nil")
    expect(3, name, "string", "nil")
    local target = findTargetPeripheral(self, to, drivers.peripheral_fluid_storage, "fluid storage", "fluid_storage:async")
    return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, "pushFluid", target.id, limit, name)
end

function drivers.peripheral_fluid_storage.methods:pull(process, from, limit, name)
    expect(1, from, "string")
    expect(2, limit, "number", "nil")
    expect(3, name, "string", "nil")
    local target = findTargetPeripheral(self, from, drivers.peripheral_fluid_storage, "fluid storage", "fluid_storage:async")
    return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, "pullFluid", target.id, limit, name)
end

function drivers.peripheral_fluid_storage:init()
    checkCall(self)
    self.displayName = "Fluid storage block at " .. self.id
    local async = hardware.add(self, "async")
    async.internalState = self.internalState
    hardware.register(async, drivers.peripheral_fluid_storage_async)
end



drivers.peripheral_fluid_storage_async = {
    name = "peripheral_fluid_storage_async",
    type = "fluid_storage:async",
    properties = {},
    methods = {}
}

drivers.peripheral_fluid_storage_async.methods.getTanks = noArgAsyncMethod "tanks"

function drivers.peripheral_fluid_storage_async.methods:push(process, to, limit, name)
    expect(1, to, "string")
    expect(2, limit, "number", "nil")
    expect(3, name, "string", "nil")
    local target = findTargetPeripheral(self, to, drivers.peripheral_fluid_storage, "fluid storage", "fluid_storage:async")
    return addTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, "pushFluid", target.id, limit, name)
end

function drivers.peripheral_fluid_storage_async.methods:pull(process, from, limit, name)
    expect(1, from, "string")
    expect(2, limit, "number", "nil")
    expect(3, name, "string", "nil")
    local target = findTargetPeripheral(self, from, drivers.peripheral_fluid_storage, "fluid storage", "fluid_storage:async")
    return addTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, "pullFluid", target.id, limit, name)
end

function drivers.peripheral_fluid_storage_async:init()
    self.displayName = "Fluid storage block at " .. self.parent.id .. " (async)"
end

--#endregion
--#region Generic inventory peripheral

drivers.peripheral_inventory = {
    name = "peripheral_inventory",
    type = "inventory",
    properties = {
        "items"
    },
    methods = {}
}

drivers.peripheral_inventory.methods.getItems = noArgSyncMethod "list"
drivers.peripheral_inventory.methods.detail = oneArgSyncMethod "getItemDetail" ("number")
drivers.peripheral_inventory.methods.limit = oneArgSyncMethod "getItemLimit" ("number")

function drivers.peripheral_inventory.methods:push(process, to, slot, limit, toSlot)
    expect(1, to, "string")
    expect(2, slot, "number")
    expect(3, limit, "number", "nil")
    expect(4, toSlot, "number", "nil")
    local target = findTargetPeripheral(self, to, drivers.peripheral_inventory, "inventory", "inventory:async")
    return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, "pushItems", target.id, slot, limit, toSlot)
end

function drivers.peripheral_inventory.methods:pull(process, from, slot, limit, toSlot)
    expect(1, from, "string")
    expect(2, slot, "number")
    expect(3, limit, "number", "nil")
    expect(4, toSlot, "number", "nil")
    local target = findTargetPeripheral(self, from, drivers.peripheral_inventory, "inventory", "inventory:async")
    return awaitTask(process, self.uuid, self.internalState.peripheral.call, self.id, "pullItems", target.id, slot, limit, toSlot)
end

function drivers.peripheral_inventory:init()
    checkCall(self)
    self.displayName = "Inventory at " .. self.id
    self.metadata.size = self.internalState.peripheral.call(self.id, "size")
    local async = hardware.add(self, "async")
    async.internalState = self.internalState
    hardware.register(async, drivers.peripheral_inventory_async)
end



drivers.peripheral_inventory_async = {
    name = "peripheral_inventory_async",
    type = "inventory",
    properties = {},
    methods = {}
}

drivers.peripheral_inventory_async.methods.getItems = noArgAsyncMethod "list"
drivers.peripheral_inventory_async.methods.detail = oneArgAsyncMethod "getItemDetail" ("number")
drivers.peripheral_inventory_async.methods.limit = oneArgAsyncMethod "getItemLimit" ("number")

function drivers.peripheral_inventory.methods:push(process, to, slot, limit, toSlot)
    expect(1, to, "string")
    expect(2, slot, "number")
    expect(3, limit, "number", "nil")
    expect(4, toSlot, "number", "nil")
    local target = findTargetPeripheral(self, to, drivers.peripheral_inventory_async, "inventory", "inventory:async")
    local id = awaitTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, "pushItems", target.id, slot, limit, toSlot)
    return id
end

function drivers.peripheral_inventory_async.methods:pull(process, from, slot, limit, toSlot)
    expect(1, from, "string")
    expect(2, slot, "number")
    expect(3, limit, "number", "nil")
    expect(4, toSlot, "number", "nil")
    local target = findTargetPeripheral(self, from, drivers.peripheral_inventory_async, "inventory", "inventory:async")
    return addTask(process, self.uuid, self.internalState.peripheral.call, self.parent.id, "pullItems", target.id, slot, limit, toSlot)
end

function drivers.peripheral_inventory_async:init()
    self.displayName = "Inventory at " .. self.parent.id .. " (async)"
    self.metadata.size = self.internalState.peripheral.call(self.parent.id, "size")
end

--#endregion
--#region Monitor peripheral

drivers.peripheral_monitor = {
    name = "peripheral_monitor",
    type = "monitor",
    properties = {
        "scale",
        "size"
    },
    methods = {}
}

drivers.peripheral_monitor.methods.getScale = noArgMethod "getTextScale"
drivers.peripheral_monitor.methods.setScale = oneArgMethod "setTextScale" ("number")

function drivers.peripheral_monitor.methods:getSize()
    local w, h = self.internalState.peripheral.call(self.id, "getSize")
    return {width = w, height = h}
end

function drivers.peripheral_monitor.methods:write(process, ...)
    for i, v in ipairs{...} do
        if i > 1 then terminal.write(self.internalState.tty, "\t") end
        terminal.write(self.internalState.tty, v)
    end
    terminal.redraw(self.internalState.tty)
end

function drivers.peripheral_monitor.methods:termctl(process, flags)
    expect(1, flags, "table", "nil")
    if flags then
        expect.field(flags, "cbreak", "boolean", "nil")
        expect.field(flags, "delay", "boolean", "nil")
        expect.field(flags, "echo", "boolean", "nil")
        expect.field(flags, "keypad", "boolean", "nil")
        expect.field(flags, "nlcr", "boolean", "nil")
        expect.field(flags, "raw", "boolean", "nil")
        for k, v in pairs(flags) do if self.internalState.tty.flags[k] ~= nil then self.internalState.tty.flags[k] = v end end
    end
    local t = deepcopy(self.internalState.tty.flags)
    t.hasgfx = term.getGraphicsMode ~= nil
    return t
end

function drivers.peripheral_monitor.methods:openterm(process)
    return terminal.openterm(self.internalState.tty, process)
end

function drivers.peripheral_monitor.methods:opengfx(process)
    return terminal.opengfx(self.internalState.tty, process)
end

function drivers.peripheral_monitor:init()
    checkCall(self)
    local w, h = self.internalState.peripheral.call(self.id, "getSize")
    local scale = self.internalState.peripheral.call(self.id, "getTextScale")
    self.displayName = (w * scale) .. "x" .. (h * scale) .. " monitor at " .. self.id
    local term = {}
    for _, v in ipairs(self.internalState.peripheral.getMethods(self.id)) do
        term[v] = function(...) return self.internalState.peripheral.call(self.id, v, ...) end
    end
    self.internalState.tty = terminal.makeTTY(term, w, h)
    self.internalState.tty.isMonitor = true
    terminal.redraw(self.internalState.tty, true)
end

function drivers.peripheral_monitor:deinit()
    local tty = self.internalState.tty
    if tty.frontmostProcess then
        local v = tty.frontmostProcess
        if v.stdin == tty then v.stdin = nil end
        if v.stdout == tty then v.stdout = nil end
        if v.stderr == tty then v.stderr = nil end
    end
    for _, v in ipairs(tty.processList) do
        if v.stdin == tty then v.stdin = nil end
        if v.stdout == tty then v.stdout = nil end
        if v.stderr == tty then v.stderr = nil end
    end
end



eventHooks.monitor_resize = eventHooks.monitor_resize or {}
eventHooks.monitor_resize[#eventHooks.monitor_resize+1] = function(ev)
    local node = getNodeById(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    local size = drivers.peripheral_monitor.methods.getSize(node)
    terminal.resize(node.internalState.tty, size.width, size.height)
    hardware.broadcast(node, "monitor_resize", {device = hardware.path(node), width = size.width, height = size.height})
end

-- TODO: monitor_touch/mouse event handling

--#endregion
--#region Printer peripheral

drivers.peripheral_printer = {
    name = "peripheral_printer",
    type = "printer",
    properties = {
        "inkLevel",
        "paperLevel"
    },
    methods = {}
}

drivers.peripheral_printer.methods.getInkLevel = noArgMethod "getInkLevel"
drivers.peripheral_printer.methods.getPaperLevel = noArgMethod "getPaperLevel"

-- This is most definitely overengineered
function drivers.peripheral_printer.methods:page(process)
    if self.internalState.printer.open then
        self.internalState.peripheral.call(self.id, "endPage")
        self.internalState.printer.open = false
    end
    if not self.internalState.peripheral.call(self.id, "newPage") then return nil end
    self.internalState.printer.open = true
    local title, x, y
    local function write(...)
        if not self.internalState.printer.open then error("attempt to use closed page", 2) end
        return self.internalState.peripheral.call(self.id, "write", ...)
    end
    local function close()
        if not self.internalState.printer.open then return true end
        if not self.internalState.peripheral.call(self.id, "endPage") then return false end
        self.internalState.printer.open = false
    end
    setfenv(write, process.env)
    setfenv(close, process.env)
    debug.protect(write)
    debug.protect(close)
    return shadowTable(process, {
        __index = function(_, idx)
            if not self.internalState.printer.open then error("attempt to use closed page", 2) end
            if idx == "size" then
                local width, height = self.internalState.peripheral.call(self.id, "getPageSize")
                return shadowTable(process, {
                    __index = function(_, idx)
                        if idx == "width" then return width
                        elseif idx == "height" then return height end
                    end,
                    __newindex = function()
                        error("Cannot modify read-only table", 2)
                    end
                })
            elseif idx == "cursor" then
                x, y = self.internalState.peripheral.call(self.id, "getCursorPos")
                return shadowTable(process, {
                    __index = function(_, idx)
                        if idx == "x" then return x
                        elseif idx == "y" then return y end
                    end,
                    __newindex = function(_, idx, val)
                        if idx == "x" then
                            x = val
                            self.internalState.peripheral.call(self.id, "setCursorPos", x, y)
                        elseif idx == "y" then
                            y = val
                            self.internalState.peripheral.call(self.id, "setCursorPos", x, y)
                        else error("Cannot modify member '" .. idx .. "'", 2) end
                    end
                })
            elseif idx == "title" then return title
            elseif idx == "isOpen" then return self.internalState.printer.open
            elseif idx == "write" then return write
            elseif idx == "close" then return close end
        end,
        __newindex = function(_, idx, val)
            if not self.internalState.printer.open then error("attempt to use closed page", 2) end
            if idx == "cursor" then
                if type(val) ~= "table" then error("bad value for 'cursor' (expected table, got " .. type(val) .. ")", 2) end
                expect.field(val, "x", "number")
                expect.field(val, "y", "number")
                x, y = val.x, val.y
                self.internalState.peripheral.call(self.id, "setCursorPos", x, y)
            elseif idx == "title" then
                if type(val) ~= "string" and val ~= nil then error("bad value for 'title' (expected string, got " .. type(val) .. ")", 2) end
                title = val
                self.internalState.peripheral.call(self.id, "setPageTitle", title)
            else error("Cannot modify member '" .. idx .. "'", 2) end
        end
    })
end

function drivers.peripheral_printer:init()
    checkCall(self)
    self.displayName = "Speaker at " .. self.id
    self.internalState.printer = {open = false}
end



--#endregion
--#region Redstone relay peripheral

local peripheral_redstone_relay_side = {
    name = "peripheral_redstone_relay_side",
    type = "redstone",
    properties = {
        "input",
        "output",
        "bundledInput",
        "bundledOutput"
    },
    methods = {}
}

function peripheral_redstone_relay_side.methods:getInput() return zeronil(self.internalState.peripheral.call(self.id, "getAnalogInput", self.internalState.redstone.side)) end
function peripheral_redstone_relay_side.methods:getOutput() return zeronil(self.internalState.peripheral.call(self.id, "getAnalogOutput", self.internalState.redstone.side)) end
function peripheral_redstone_relay_side.methods:setOutput(process, n)
    n = expect(1, n, "number", "boolean", "nil") or 0
    if n == false then n = 0
    elseif n == true then n = 15 end
    expect.range(n, 0, 15)
    self.internalState.peripheral.call(self.id, "setAnalogOutput", self.internalState.redstone.side, n)
end
function peripheral_redstone_relay_side.methods:getBundledInput() return self.internalState.peripheral.call(self.id, "getBundledInput", self.internalState.redstone.side) end
function peripheral_redstone_relay_side.methods:getBundledOutput() return self.internalState.peripheral.call(self.id, "getBundledOutput", self.internalState.redstone.side) end
function peripheral_redstone_relay_side.methods:setBundledOutput(process, n) expect(1, n, "number") expect.range(n, 0, 65535) return self.internalState.peripheral.call(self.id, "setBundledOnput", self.internalState.redstone.side, n) end

function peripheral_redstone_relay_side:init()
    if not self.internalState.redstone or not self.internalState.redstone.side then error("No assigned side on redstone device!", 2) end
    self.displayName = "Redstone Relay '" .. self.id .. "' on side " .. self.internalState.redstone.side
end

drivers.peripheral_redstone_relay = {
    name = "peripheral_redstone_relay",
    type = "redstone_relay",
    properties = {},
    methods = {}
}

function drivers.peripheral_redstone_relay:init()
    for _, v in ipairs{"top", "bottom", "left", "right", "front", "back"} do
        local d = hardware.add(self, v)
        d.internalState.redstone = {side = v}
        hardware.register(d, peripheral_redstone_relay_side)
    end
end



--#endregion
--#region Speaker peripheral

drivers.peripheral_speaker = {
    name = "peripheral_speaker",
    type = "speaker",
    properties = {},
    methods = {}
}

function drivers.peripheral_speaker.methods:playNote(process, instrument, volume, pitch)
    expect(1, instrument, "string")
    expect(2, volume, "number", "nil")
    expect(3, pitch, "number", "nil")
    if volume then expect.range(volume, 0, 3) end
    if pitch then expect.range(pitch, 0, 24) end
    return self.internalState.peripheral.call(self.id, "playNote", instrument, volume, pitch)
end

function drivers.peripheral_speaker.methods:playSound(process, name, volume, speed)
    expect(1, name, "string")
    expect(2, volume, "number", "nil")
    expect(3, speed, "number", "nil")
    if volume then expect.range(volume, 0, 3) end
    if speed then expect.range(speed, 0.5, 2.0) end
    return self.internalState.peripheral.call(self.id, "playNote", name, volume, speed)
end

function drivers.peripheral_speaker.methods:playAudio(process, audio, volume)
    expect(1, audio, "table")
    expect(2, volume, "number", "nil")
    if volume then expect.range(volume, 0, 3) end
    return self.internalState.peripheral.call(self.id, "playAudio", audio, volume)
end

drivers.peripheral_speaker.methods.stop = noArgMethod "stop"

function drivers.peripheral_speaker:init()
    checkCall(self)
    self.displayName = "Speaker at " .. self.id
end



eventHooks.speaker_audio_empty = eventHooks.speaker_audio_empty or {}
eventHooks.speaker_audio_empty[#eventHooks.speaker_audio_empty+1] = function(ev)
    local node = getNodeById(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    hardware.broadcast(node, "speaker_audio_empty", {device = hardware.path(node)})
end

--#endregion
--#region Modem peripheral

local peripheralDrivers = {
    drivers.peripheral_command, drivers.peripheral_computer,
    drivers.peripheral_drive, drivers.peripheral_energy_storage,
    drivers.peripheral_fluid_storage, drivers.peripheral_inventory,
    drivers.peripheral_monitor, drivers.peripheral_printer,
    drivers.peripheral_redstone_relay, drivers.peripheral_speaker
}

--- Adds a driver to the list of drivers to listen for on the computer and attached modems.
-- @tparam Driver driver The driver to add
function registerDriver(driver)
    local init = driver.init
    driver.init = function(node)
        checkCall(node)
        if init then return init(node) end
    end
    driver.__callback = peripheralTypeCallback(driver, driver.type)
    hardware.listen(driver.__callback, deviceTreeRoot)
    peripheralDrivers[#peripheralDrivers+1] = driver
    for _, node in ipairs{hardware.find("modem")} do
        if not node.metadata.wireless then
            hardware.listen(driver.__callback, node)
            node.internalState.modem.callbacks[#node.internalState.modem.callbacks+1] = f
        end
    end
end

--- Removes a driver from the list of drivers to listen for on the computer and attached modems.
-- @tparam Driver driver The driver to remove
function deregisterDriver(driver)
    if not driver.__callback then return end
    hardware.unlisten(driver.__callback)
    for _, v in ipairs{hardware.find(driver.type)} do hardware.deregister(v, driver) end
    for i, v in ipairs(localPeripherals) do if v == driver then table.remove(localPeripherals, i) break end end
    for _, node in ipairs{hardware.find("modem")} do
        if not node.metadata.wireless then
            hardware.unlisten(driver.__callback)
            for i, v in ipairs(node.internalState.modem.callbacks) do if v == driver.__callback then table.remove(node.internalState.modem.callbacks, i) break end end
        end
    end
end

drivers.peripheral_modem = {
    name = "peripheral_modem",
    type = "modem",
    properties = {
        "remainingChannels"
    },
    methods = {}
}

function drivers.peripheral_modem.methods:getRemainingChannels()
    local num = 128
    for _ in pairs(self.internalState.modem) do num = num - 1 end
    return num
end

function drivers.peripheral_modem.methods:open(process, channel)
    if not self.internalState.modem[channel] then
        self.internalState.peripheral.call(self.id, "open", channel)
        self.internalState.modem[channel] = {}
    end
    self.internalState.modem[channel][process] = true
end

function drivers.peripheral_modem.methods:isOpen(process, channel)
    return not not (self.internalState.modem[channel] and self.internalState.modem[channel][process])
end

function drivers.peripheral_modem.methods:close(process, channel)
    if not self.internalState.modem[channel] then return end
    self.internalState.modem[channel][process] = nil
    if not next(self.internalState.modem[channel]) then
        self.internalState.peripheral.call(self.id, "close", channel)
        self.internalState.modem[channel] = nil
    end
end

function drivers.peripheral_modem.methods:closeAll(process)
    for channel = 0, 65535 do
        if self.internalState.modem[channel] then
            self.internalState.modem[channel][process] = nil
            if not next(self.internalState.modem[channel]) then
                self.internalState.peripheral.call(self.id, "close", channel)
                self.internalState.modem[channel] = nil
            end
        end
    end
end

function drivers.peripheral_modem.methods:transmit(process, channel, replyChannel, payload)
    expect(1, channel, "number")
    replyChannel = expect(2, replyChannel, "number", "nil") or channel
    return self.internalState.peripheral.call(self.id, "transmit", channel, replyChannel, payload)
end

function drivers.peripheral_modem:init()
    checkCall(self)
    self.metadata.wireless = self.internalState.peripheral.call(self.id, "isWireless")
    self.displayName = (self.metadata.wireless and "Wireless" or "Wired") .. " modem at " .. self.id
    self.internalState.modem = {}
    self.internalState.modem.channels = {}
    self.internalState.peripheral.call(self.id, "closeAll")
    if not self.metadata.wireless then
        self.internalState.modem.callbacks = {}
        for _, v in ipairs(peripheralDrivers) do
            local f = peripheralTypeCallback(v, v.type)
            hardware.listen(f, self)
            self.internalState.modem.callbacks[#self.internalState.modem.callbacks+1] = f
        end
        local f = peripheralTypeCallback(drivers["peripheral_computer"], "turtle")
        hardware.listen(f, self)
        self.internalState.modem.callbacks[#self.internalState.modem.callbacks+1] = f
        for _, name in ipairs(self.internalState.peripheral.call(self.id, "getNamesRemote")) do hardware.add(self, name) end
    end
end

function drivers.peripheral_modem:deinit()
    if not self.metadata.wireless then for _, v in ipairs(self.internalState.modem.callbacks) do hardware.unlisten(v) end end
end



eventHooks.modem_message = eventHooks.modem_message or {}
eventHooks.modem_message[#eventHooks.modem_message+1] = function(ev)
    local node = getNodeById(ev[2]) or hardware.get(ev[2])
    if not node then
        syslog.log({level = "notice", module = "Hardware"}, "Received " .. ev[1] .. " event for device ID " .. ev[2] .. ", but no device node was found; ignoring")
        return
    end
    local retval = false
    for v in pairs(node.listeners) do if (node.internalState.modem[ev[3]] or {})[v] then v.eventQueue[#v.eventQueue+1], retval = {"modem_message", {device = hardware.path(node), channel = ev[3], replyChannel = ev[4], message = ev[5], distance = ev[6]}}, true wakeup(v) end end
    return retval
end

--#endregion
--#region Loopback modem

drivers.loopback_modem = {
    name = "loopback_modem",
    type = "modem",
    properties = {
        "remainingChannels"
    },
    methods = {}
}

function drivers.loopback_modem.methods:getRemainingChannels()
    local num = 128
    for _ in pairs(self.internalState.modem) do num = num - 1 end
    return num
end

function drivers.loopback_modem.methods:open(process, channel)
    if not self.internalState.modem[channel] then
        self.internalState.modem[channel] = {}
    end
    self.internalState.modem[channel][process] = true
end

function drivers.loopback_modem.methods:isOpen(process, channel)
    return self.internalState.modem[channel] and self.internalState.modem[channel][process]
end

function drivers.loopback_modem.methods:close(process, channel)
    self.internalState.modem[channel][process] = nil
    if not next(self.internalState.modem[channel]) then
        self.internalState.modem[channel] = nil
    end
end

function drivers.loopback_modem.methods:closeAll(process)
    for channel = 0, 65535 do
        self.internalState.modem[channel][process] = nil
        if not next(self.internalState.modem[channel]) then
            self.internalState.modem[channel] = nil
        end
    end
end

function drivers.loopback_modem.methods:transmit(process, channel, replyChannel, payload)
    expect(1, channel, "number")
    replyChannel = expect(2, replyChannel, "number", "nil") or channel
    HAL.queueEvent("modem_message", self.uuid, channel, replyChannel, payload, 0)
end

function drivers.loopback_modem:init()
    self.metadata.wireless = true
    self.displayName = "Loopback modem"
    self.internalState.modem = {}
    self.internalState.modem.channels = {}
end

--#endregion
--#region Turtle driver

if turtle then

    drivers.peripheral_workbench = {
        name = "peripheral_workbench",
        type = "workbench",
        properties = {},
        methods = {}
    }

    drivers.peripheral_workbench.methods.craft = oneArgSyncMethod "craft" ("number", "nil")
    drivers.peripheral_workbench.methods.craftAsync = oneArgAsyncMethod "craft" ("number", "nil")

    function drivers.peripheral_workbench:init()
        checkCall(self)
        self.displayName = "Crafting table on side " .. self.id
    end

    

    local function directionalTurtleSyncMethod(name, typ)
        return function(self, process, side, arg)
            side = expect(1, side, "string", "nil") or "forward"
            if typ then expect(2, arg, typ, "nil") end
            if side == "forward" then return awaitTask(process, self.uuid, turtle[name], arg)
            elseif side == "up" then return awaitTask(process, self.uuid, turtle[name .. "Up"], arg)
            elseif side == "down" then return awaitTask(process, self.uuid, turtle[name .. "Down"], arg)
            else error("bad argument #1 (invalid side)", 0) end
        end
    end

    local function directionalTurtleAsyncMethod(name, typ)
        return function(self, process, side, arg)
            side = expect(1, side, "string", "nil") or "forward"
            if typ then expect(2, arg, typ, "nil") end
            if side == "forward" then return addTask(process, self.uuid, turtle[name], arg)
            elseif side == "up" then return addTask(process, self.uuid, turtle[name .. "Up"], arg)
            elseif side == "down" then return addTask(process, self.uuid, turtle[name .. "Down"], arg)
            else error("bad argument #1 (invalid side)", 0) end
        end
    end

    local function repeatTurtleSyncMethod(name)
        return function(self, process, count)
            count = expect(1, count, "number", "nil") or 1
            for i = 1, count do
                local ok, err = awaitTask(process, self.uuid, turtle[name])
                if not ok then return false, err, i end
            end
            return true
        end
    end

    local function repeatTurtleAsyncMethod(name)
        return function(self, process, count)
            count = expect(1, count, "number", "nil") or 1
            local id
            for _ = 1, count do id = addTask(process, self.uuid, turtle[name]) end
            return id
        end
    end

    local function noArgTurtleSyncMethod(method)
        return function(self, process)
            return awaitTask(process, self.uuid, turtle[method])
        end
    end

    local function noArgTurtleAsyncMethod(method)
        return function(self, process)
            return addTask(process, self.uuid, turtle[method])
        end
    end

    local function oneArgTurtleMethod(method)
        return function(...)
            local types = {...}
            return function(self, process, value)
                expect(1, value, table.unpack(types))
                return turtle[method](value)
            end
        end
    end

    local function oneArgTurtleSyncMethod(method)
        return function(...)
            local types = {...}
            return function(self, process, value)
                expect(1, value, table.unpack(types))
                return awaitTask(process, self.uuid, turtle[method], value)
            end
        end
    end

    local function oneArgTurtleAsyncMethod(method)
        return function(...)
            local types = {...}
            return function(self, process, value)
                expect(1, value, table.unpack(types))
                return addTask(process, self.uuid, turtle[method], value)
            end
        end
    end

    drivers.turtle = {
        name = "turtle",
        type = "turtle",
        properties = {
            "itemCount",
            "itemSpace",
            "fuelLevel",
            "selectedSlot",
            "equippedLeft",
            "equippedRight"
        },
        methods = {}
    }

    drivers.turtle.methods.forward = repeatTurtleSyncMethod "forward"
    drivers.turtle.methods.back = repeatTurtleSyncMethod "back"
    drivers.turtle.methods.left = repeatTurtleSyncMethod "left"
    drivers.turtle.methods.right = repeatTurtleSyncMethod "right"
    drivers.turtle.methods.turnLeft = noArgTurtleSyncMethod "turnLeft"
    drivers.turtle.methods.turnRight = noArgTurtleSyncMethod "turnRight"
    drivers.turtle.methods.dig = directionalTurtleSyncMethod ("dig", "string")
    drivers.turtle.methods.place = directionalTurtleSyncMethod ("place", "string")
    drivers.turtle.methods.attack = directionalTurtleSyncMethod ("attack", "string")
    drivers.turtle.methods.drop = directionalTurtleSyncMethod ("drop", "number")
    drivers.turtle.methods.suck = directionalTurtleSyncMethod ("suck", "number")
    drivers.turtle.methods.detect = directionalTurtleSyncMethod "detect"
    drivers.turtle.methods.compare = directionalTurtleSyncMethod "compare"
    drivers.turtle.methods.inspect = directionalTurtleSyncMethod "inspect"
    drivers.turtle.methods.getSelectedSlot = turtle.getSelectedSlot
    drivers.turtle.methods.setSelectedSlot = oneArgTurtleSyncMethod "select" ("number")
    drivers.turtle.methods.getItemCount = oneArgTurtleMethod "getItemCount" ("number", "nil")
    drivers.turtle.methods.getItemSpace = oneArgTurtleMethod "getItemSpace" ("number", "nil")
    drivers.turtle.methods.getFuelLevel = turtle.getFuelLevel
    drivers.turtle.methods.refuel = oneArgTurtleSyncMethod "refuel" ("number", "nil")
    drivers.turtle.methods.getEquippedLeft = turtle.getEquippedLeft
    drivers.turtle.methods.getEquippedRight = turtle.getEquippedRight
    drivers.turtle.methods.compareTo = oneArgTurtleSyncMethod "compareTo" ("number")

    function drivers.turtle.methods:turnAround(process)
        awaitTask(process, self.uuid, turtle.turnLeft)
        awaitTask(process, self.uuid, turtle.turnLeft)
    end

    function drivers.turtle.methods:setEquippedLeft(process, slot)
        expect(1, slot, "number", "nil")
        if slot then assert(awaitTask(process, self.uuid, turtle.select, slot)) end
        return awaitTask(process, self.uuid, turtle.equipLeft)
    end

    function drivers.turtle.methods:setEquippedRight(process, slot)
        expect(1, slot, "number", "nil")
        if slot then assert(awaitTask(process, self.uuid, turtle.select, slot)) end
        return awaitTask(process, self.uuid, turtle.equipRight)
    end

    function drivers.turtle.methods:transferTo(process, slot, count)
        expect(1, slot, "number")
        expect(2, count, "number", "nil")
        return awaitTask(process, self.uuid, turtle.transferTo, slot, count)
    end

    function drivers.turtle.methods:getItemDetail(slot, detailed)
        expect(1, slot, "number", "nil")
        expect(2, detailed, "boolean", "nil")
        if detailed then return awaitTask(process, self.uuid, turtle.getItemDetail, slot, true)
        else return turtle.getItemDetail(slot) end
    end

    function drivers.turtle:init()
        self.metadata.fuelLimit = turtle.getFuelLimit()
        hardware.register(hardware.add(self, "async"), drivers.turtle_async)
    end

    drivers.turtle_async = {
        name = "turtle_async",
        type = "turtle:async",
        properties = {
            "itemCount",
            "itemSpace",
            "fuelLevel",
            "selectedSlot",
            "equippedLeft",
            "equippedRight"
        },
        methods = {}
    }

    drivers.turtle_async.methods.forward = repeatTurtleAsyncMethod "forward"
    drivers.turtle_async.methods.back = repeatTurtleAsyncMethod "back"
    drivers.turtle_async.methods.left = repeatTurtleAsyncMethod "left"
    drivers.turtle_async.methods.right = repeatTurtleAsyncMethod "right"
    drivers.turtle_async.methods.turnLeft = noArgTurtleAsyncMethod "turnLeft"
    drivers.turtle_async.methods.turnRight = noArgTurtleAsyncMethod "turnRight"
    drivers.turtle_async.methods.dig = directionalTurtleAsyncMethod ("dig", "string")
    drivers.turtle_async.methods.place = directionalTurtleAsyncMethod ("place", "string")
    drivers.turtle_async.methods.attack = directionalTurtleAsyncMethod ("attack", "string")
    drivers.turtle_async.methods.drop = directionalTurtleAsyncMethod ("drop", "number")
    drivers.turtle_async.methods.suck = directionalTurtleAsyncMethod ("suck", "number")
    drivers.turtle_async.methods.detect = directionalTurtleAsyncMethod "detect"
    drivers.turtle_async.methods.compare = directionalTurtleAsyncMethod "compare"
    drivers.turtle_async.methods.inspect = directionalTurtleAsyncMethod "inspect"
    drivers.turtle_async.methods.getSelectedSlot = turtle.getSelectedSlot
    drivers.turtle_async.methods.setSelectedSlot = oneArgTurtleAsyncMethod "select" ("number")
    drivers.turtle_async.methods.getItemCount = oneArgTurtleMethod "getItemCount" ("number", "nil")
    drivers.turtle_async.methods.getItemSpace = oneArgTurtleMethod "getItemSpace" ("number", "nil")
    drivers.turtle_async.methods.getFuelLevel = turtle.getFuelLevel
    drivers.turtle_async.methods.refuel = oneArgTurtleAsyncMethod "refuel" ("number", "nil")
    drivers.turtle_async.methods.getEquippedLeft = turtle.getEquippedLeft
    drivers.turtle_async.methods.getEquippedRight = turtle.getEquippedRight
    drivers.turtle_async.methods.compareTo = oneArgTurtleAsyncMethod "compareTo" ("number")

    function drivers.turtle_async.methods:turnAround(process)
        addTask(process, self.uuid, turtle.turnLeft)
        return addTask(process, self.uuid, turtle.turnLeft)
    end

    function drivers.turtle_async.methods:setEquippedLeft(process, slot)
        expect(1, slot, "number", "nil")
        if slot then addTask(process, self.uuid, turtle.select, slot) end
        return addTask(process, self.uuid, turtle.equipLeft)
    end

    function drivers.turtle_async.methods:setEquippedRight(process, slot)
        expect(1, slot, "number", "nil")
        if slot then addTask(process, self.uuid, turtle.select, slot) end
        return addTask(process, self.uuid, turtle.equipRight)
    end

    function drivers.turtle_async.methods:transferTo(process, slot, count)
        expect(1, slot, "number")
        expect(2, count, "number", "nil")
        return addTask(process, self.uuid, turtle.transferTo, slot, count)
    end

    function drivers.turtle_async.methods:getItemDetail(slot, detailed)
        expect(1, slot, "number", "nil")
        expect(2, detailed, "boolean", "nil")
        if detailed then return addTask(process, self.uuid, turtle.getItemDetail, slot, true)
        else return turtle.getItemDetail(slot) end
    end

    function drivers.turtle_async:init()
        self.metadata.fuelLimit = turtle.getFuelLimit()
    end

end

--#endregion

function HAL.initDrivers()
    register "command"
    register "computer"
    register "drive"
    register "energy_storage"
    register "fluid_storage"
    register "inventory"
    register "monitor"
    register "printer"
    register "redstone_relay"
    register "speaker"
    register "modem"
    if turtle then register "workbench" end
    hardware.listen(peripheralTypeCallback(drivers["peripheral_computer"], "turtle"), deviceTreeRoot)
end
