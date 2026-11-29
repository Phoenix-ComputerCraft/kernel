--- Stores a list of used timers.
timerMap = {}
--- Stores a list of used alarms.
alarmMap = {}

local serviceRegistry = {}

function syscalls.kill(process, thread, pid, signal)
    expect(1, pid, "number")
    expect(2, signal, "number")
    local target = processes[pid]
    if not target then error("No such process", 2) end
    if process.user ~= "root" and process.user ~= target.user then error("Permission denied", 2) end
    --syslog.debug("Sending signal", signal, "to PID", pid)
    if signal == 9 then
        reap_process(target)
        if processes[target.parent] then syscalls.queueEvent(processes[target.parent], nil, "process_complete", {id = pid, result = 9}) end
        processes[pid] = nil
    elseif target.signalHandlers[signal] then
        userModeCallback(target, target.signalHandlers[signal], signal)
    else
        syscalls.queueEvent(target, nil, "signal", {signal = signal})
    end
end

--- Sends a signal to a process from the kernel asynchronously.
function killProcess(pid, signal)
    expect(1, pid, "number")
    expect(2, signal, "number")
    local target = processes[pid]
    if not target then return end
    --syslog.debug("Sending signal", signal, "to PID", pid)
    if signal == 9 then
        reap_process(target)
        if processes[target.parent] then syscalls.queueEvent(processes[target.parent], nil, "process_complete", {id = pid, result = 9}) end
        processes[pid] = nil
    elseif target.signalHandlers[signal] then
        local id = syscalls.newthread(target, nil, target.signalHandlers[signal], signal)
        target.threads[id].name = "<signal handler:" .. signal .. ">"
    else
        syscalls.queueEvent(target, nil, "signal", {signal = signal})
    end
end

function syscalls.signal(process, thread, signal, handler)
    expect(1, signal, "number")
    expect(2, handler, "function", "nil")
    process.signalHandlers[signal] = handler
end

function syscalls.queueEvent(process, thread, name, params)
    expect(1, name, "string")
    expect(2, params, "table")
    process.eventQueue[#process.eventQueue+1] = {name, params}
end

function syscalls.sendEvent(process, thread, pid, name, params)
    expect(1, pid, "number")
    expect(2, name, "string")
    local target = processes[pid]
    if not target then return false end
    target.eventQueue[#target.eventQueue+1] = {"remote_event", {type = name, sender = process.id, data = params}}
    wakeup(target)
    return true
end

function syscalls.peekEvent(process, thread)
    local ev = process.eventQueue[#process.eventQueue]
    if not ev then return nil end
    local args = {}
    for k, v in pairs(ev[2]) do args[k] = v end
    return ev[1], args
end

function syscalls.register(process, thread, name)
    expect(1, name, "string")
    if serviceRegistry[name] then return false end
    serviceRegistry[name] = process.id
    process.dependents[#process.dependents+1] = {gc = function() serviceRegistry[name] = nil end}
    return true
end

function syscalls.lookup(process, thread, name)
    expect(1, name, "string")
    return serviceRegistry[name]
end

function syscalls.timer(process, thread, timeout)
    expect(1, timeout, "number")
    local tm = HAL.startTimer(timeout)
    timerMap[tm] = process
    return bit32.band(tm, 0x7FFFFFFF)
end

-- TODO: Determine the type of time for the alarm + how to expose it to userland
function syscalls.alarm(process, thread, timeout)
    expect(1, timeout, "number")
    local tm = HAL.setAlarm(timeout)
    alarmMap[tm] = process
    return bit32.bor(tm, 0x80000000)
end

function syscalls.cancel(process, thread, tm)
    expect(1, tm, "number")
    if bit32.btest(tm, 0x80000000) then
        tm = bit32.band(tm, 0x7FFFFFFF)
        if alarmMap[tm] ~= process then error("No such alarm") end
        HAL.cancelAlarm(tm)
        alarmMap[tm] = nil
    else
        if timerMap[tm] ~= process then error("No such timer") end
        HAL.cancelTimer(tm)
        timerMap[tm] = nil
    end
end

eventHooks.terminate = eventHooks.terminate or {}
eventHooks.terminate[#eventHooks.terminate+1] = function()
    if currentTTY.frontmostProcess then killProcess(currentTTY.frontmostProcess.id, 2) terminal.write(currentTTY, "^T") end
end

eventParameterMap = {
    alarm = {"id"},
    char = {"character"},
    key = {"keycode", "isRepeat"},
    key_up = {"keycode"},
    mouse_click = {"button", "x", "y"},
    mouse_drag = {"button", "x", "y"},
    mouse_up = {"button", "x", "y"},
    mouse_scroll = {"direction", "x", "y"},
    paste = {"text"},
    redstone = {},
    term_resize = {},
    timer = {"id"},
    turtle_inventory = {}
}

keymap = HAL.keys
