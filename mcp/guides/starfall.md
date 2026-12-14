# Starfall guide

StarfallEx runs Lua in a sandbox on a chip, on the server and on each player's game. This guide
covers how Starfall code is written and how it runs, checked against StarfallEx in the game. It
does not list every function: use search_api for exact names, parameters, return types and the
realm each function runs in. Every `lua` code block below runs on a chip as it stands.

## Essentials

Read this before writing Starfall code.

1. **Code runs in two places.** A file runs on the server *and* on every player's client unless
   it says `--@server` or `--@client` ("shared" is the default). Split shared code with
   `if SERVER then ... else ... end`.
2. **Every function has a realm**: server, client or shared. A server-only library such as
   `prop` or `wire` is nil on the client, and `render` or `input` is nil on the server. search_api
   shows each function's realm: check it before using a function.
3. **The two realms are separate Lua states.** A variable set on the server doesn't exist on the
   client. Send data with `net.start` / `net.write*` / `net.send` and `net.receive`.
4. **Don't loop forever; use hooks and timers.** `hook.add("think", "id", fn)` runs every tick;
   `timer.create("id", seconds, reps, fn)` (0 reps = forever) and `timer.simple(seconds, fn)`.
   Hook names ignore case.
5. **The CPU quota stops a chip that works too hard.** Keep `cpuAverage()` well under `cpuMax()`.
   Spread big jobs over several ticks with a coroutine (see "CPU quota").
6. **Methods use a colon**: `chip():getPos()`, `owner():getName()`, `v:getLength()`.
   Libraries use a dot: `hologram.create(...)`, `render.drawRect(...)`.
7. **Types**: `Vector(x, y, z)`, `Angle(p, y, r)`, `Color(r, g, b, a)` with 0-255 values.
   `Vector:rotate(ang)` changes the vector itself and returns nothing; `getRotated` returns a
   new one.
8. **`chip()`** is the chip entity, **`owner()`** the player who placed it, **`player()`** the
   player whose game runs this (client side).
9. **Client code only changes that player's own game.** To show something to everyone, use
   holograms, or draw on a Starfall screen that the chip is linked to.
10. **`print` goes to the owner's chat** (server side, and client side on the owner's game).
    `error("msg")` stops the chip; `pcall(fn)` catches errors.
11. **Unsure of a name, its parameters or its realm? Call search_api** (lang "starfall"). It
    searches the StarfallEx installed in this game. Don't guess.

A good starting shape:

```lua
--@name Example Chip
--@author CodingMate
--@shared

if SERVER then
    local holo = hologram.create(chip():getPos() + Vector(0, 0, 40), Angle(), "models/holograms/cube.mdl", Vector(1, 1, 1))
    holo:setColor(Color(0, 200, 255))
    holo:setParent(chip())

    timer.create("spin", 0.05, 0, function()
        holo:setAngles(holo:getAngles() + Angle(0, 4, 0))
    end)

    net.receive("hello", function(len, ply)
        print(ply:getName() .. " says: " .. net.readString())
    end)
else
    if player() == owner() then
        net.start("hello")
        net.writeString("hi from my client")
        net.send()
    end
end
```

## Directives

Directives are comments at the top of a file.

| Directive | Use |
|---|---|
| `--@name Text` | The script's name, shown on the chip and as the editor tab title |
| `--@author Name` | Shown on the chip's overlay |
| `--@server`, `--@client`, `--@shared` | Where this file runs (default: shared) |
| `--@model path.mdl` | The chip's model |
| `--@include path.txt` | Upload another file with this one; load it with `require("path.txt")` |
| `--@includedir folder` | Upload a whole folder |
| `--@clientmain path.txt` | Use another included file as the client's main file |
| `--@owneronly` | Send this file's client code to the owner only |

CodingMate writes one file per tab. A file used with `--@include` must exist in the player's
Starfall folder before the chip is uploaded, so keep scripts in one file unless the player has
the other files.

## Lua in Starfall

Starfall is Lua 5.1 (LuaJIT) in a sandbox: no `_G` of the game, no `require` of game files, no
raw file access. What differs from other languages:

- `local` for every variable unless it must be chip-wide. Tables count from 1; `#t` is the
  length; `..` joins strings; `~=` is not-equal. Garry's Mod extras also work: `!=`, `&&`, `||`,
  `!`, `continue`, `//` comments.
- `string`, `math`, `table`, `bit`, `json`, `os` (time only) are there, with Starfall additions
  such as `math.clamp`, `math.round` and `table.copy`.
- Errors inside hooks and timers stop the chip and show in the log.

```lua
--@name Lua Basics
--@server
local scores = { alice = 3, bob = 5 }
for name, score in pairs(scores) do
    print(name .. ": " .. score)
end
local list = { 3, 1, 2 }
table.sort(list)
for i, v in ipairs(list) do
    if v == 2 then continue end
    print(i, v)
end
print(string.format("%.2f", math.pi), math.clamp(15, 0, 10), #list)
local ok, err = pcall(function() error("broken") end)
print(ok, err)
```

## Realms and networking

`SERVER` and `CLIENT` say where the code runs. Net messages carry data between them: each
`net.write*` needs a matching `net.read*`, in the same order. `net.send()` on the server sends to
every client running the chip, or pass one player or a table of them. From a client, `net.send()`
goes to the server.

```lua
--@name Net Demo
--@shared
if SERVER then
    hook.add("playersay", "relay", function(ply, text)
        if ply == owner() and text == "!ping" then
            net.start("ping")
            net.writeString("pong")
            net.writeTable({ time = timer.curtime() })
            net.send()
        end
    end)
else
    net.receive("ping", function()
        local word = net.readString()
        local data = net.readTable()
        print("Server says " .. word .. " at " .. data.time)
    end)
end
```

Client code starts once the player's game has the chip, which can be after the server code ran.
Have the client ask (send a net message) when it needs data, rather than the server sending at
start-up.

## Hooks and timers

```lua
--@name Hooks and Timers
--@server
local count = 0
hook.add("think", "counter", function()
    count = count + 1
end)
timer.create("report", 1, 3, function()
    print("Thinks so far: " .. count)
end)
timer.simple(4, function()
    hook.remove("think", "counter")
    print("Stopped counting")
end)
```

- `hook.add(event, id, fn)` replaces an earlier hook with the same event and id.
  `hook.remove(event, id)` removes it.
- Common hooks: `think` and `tick` (both realms), `render` and `drawhud` (client),
  `playersay` (server), `keypress` and `keyrelease`, `input` (wire, server), `starfallused`
  (someone pressed E on the chip), `removed`. search_api "hook" plus a word finds others, with
  their parameters.
- Timers take seconds. `timer.remove(id)`, `timer.exists(id)`, `timer.adjust(...)` manage them.
  `timer.curtime()` is the game time.

## Holograms and props

Holograms are models the chip places; they have no physics. `hologram.create` returns nil when
the chip can't make more: check `hologram.canSpawn()`.

```lua
--@name Hologram Ring
--@server
local holos = {}
for i = 1, 8 do
    if not hologram.canSpawn() then break end
    local h = hologram.create(chip():getPos(), Angle(), "models/holograms/hq_sphere.mdl", Vector(0.5, 0.5, 0.5))
    h:setColor(Color(i * 45, 1, 1):hsvToRGB())
    h:setParent(chip())
    holos[i] = h
end

local angle = 0
timer.create("spin", 0.05, 0, function()
    angle = angle + 3
    for i, h in ipairs(holos) do
        local offset = Vector(40, 0, 30):getRotated(Angle(0, angle + i * 45, 0))
        h:setPos(chip():localToWorld(offset))
    end
end)
```

- Holograms have their own methods (`setPos`, `setAngles`, `setScale`, `setModel`, `setClip`,
  `remove`...) plus the Entity ones (`setColor`, `setMaterial`, `setParent`...). search_api
  finds a method on either.
- `prop.create(pos, ang, model, frozen)` makes a real prop (server only); check
  `prop.canSpawn()`. Props count toward the owner's limits.
- Holograms made on the client exist only on that player's game.

## Rendering: screens and HUD

Drawing happens on the client, in render hooks:

- **Screen**: `hook.add("render", ...)` draws on a Starfall screen the chip is linked to (the
  player links one with the Starfall tool). `render.getResolution()` gives the canvas size
  (512 by 512 on a normal screen).
- **HUD**: `hook.add("drawhud", ...)` draws on the player's own screen, once HUD drawing is on:
  `enableHud(player(), true)` for the owner's own HUD, or the player connects through a HUD
  component.

```lua
--@name Screen
--@client
local font = render.createFont("Roboto", 48, 600)
hook.add("render", "draw", function()
    local w, h = render.getResolution()
    render.setColor(Color(20, 20, 30))
    render.drawRect(0, 0, w, h)
    render.setFont(font)
    render.setColor(Color(255, 255, 255))
    render.drawText(w / 2, h / 2 - 24, "Hello!", TEXT_ALIGN.CENTER)
end)
```

```lua
--@name HUD
--@client
if player() == owner() then
    enableHud(player(), true)
end
hook.add("drawhud", "speed", function()
    local speed = math.round(player():getVelocity():getLength())
    render.setColor(Color(255, 200, 0))
    render.drawText(20, 20, "Speed: " .. speed)
end)
```

`render.*` functions only work inside render hooks (`createFont` is an exception). Set the
colour before each shape; it stays until changed.

## Wire inputs and outputs

```lua
--@name Wire Demo
--@server
wire.adjustPorts({ A = "number", Target = "entity" }, { Out = "number" })
hook.add("input", "inputs", function(name, value)
    if name == "A" then
        wire.ports.Out = value * 2
    end
end)
```

Port names start with a capital letter. Read an input any time with `wire.ports.A`; write an
output with `wire.ports.Out = value`. Types: number, string, vector, angle, entity, table,
wirelink...

## Players, entities and the world

```lua
--@name World
--@server
local me = owner()
print(me:getName(), me:getPos(), me:getHealth())

local tr = me:getEyeTrace()
print("Looking at", tr.Entity, tr.HitPos)

local props = find.byClass("prop_physics")
print(#props .. " props")
local near = find.inSphere(chip():getPos(), 500, function(e) return e:isPlayer() end)
print(#near .. " players nearby")

local down = trace.line(chip():getPos(), chip():getPos() - Vector(0, 0, 1000), chip())
if down.Hit then
    print("Ground at", down.HitPos)
end
```

- Check `isValid(ent)` (or `ent:isValid()`) before using an entity that may be gone.
- Changing an entity (`setPos`, `applyForce`, `setColor`...) only works on entities the owner
  owns, as prop protection decides.
- `find.*` calls are rate-limited: call them in a timer, not every tick.

## Keys and chat

```lua
--@name Keys and Chat
--@server
hook.add("keypress", "use", function(ply, key)
    if ply == owner() and key == IN_KEY.USE then
        print("Owner pressed E")
    end
end)
hook.add("playersay", "commands", function(ply, text)
    if ply == owner() and text == "!hello" then
        print("Hello, " .. ply:getName())
    end
end)
```

`keypress` gives `IN_KEY` values (use, jump, attack...). For any keyboard key on the client,
`input.isKeyDown(KEY.E)` works but needs the player's permission (see "Permissions").

## CPU quota and coroutines

A chip has a CPU budget measured over recent ticks. If `cpuAverage()` goes over `cpuMax()`,
the chip stops with a quota error. Split long work with a coroutine that yields when the
budget gets tight, and resume it each tick:

```lua
--@name Chunked Work
--@server
local total = 0
local work = coroutine.wrap(function()
    for i = 1, 200000 do
        total = total + i
        if cpuAverage() > cpuMax() * 0.5 then
            coroutine.yield()
        end
    end
    return true
end)
hook.add("think", "work", function()
    if work() then
        hook.remove("think", "work")
        print("Done: " .. total)
    end
end)
```

## Permissions

Client-side functions that act on a player's game (play sounds from URLs, read keys, draw on
the HUD, make HTTP requests...) need that player's permission. The owner usually has them by
default; other players are asked. Ask with `setupPermissionRequest({ "bass.loadURL" }, "Why", true)`,
check with `hasPermission("bass.loadURL")`, and react in the `permissionrequest` hook. Names
include `bass.loadURL`, `http.get`, `input`, `render.hud`, `sound.create`,
`hologram.create`.

## Common mistakes

| Mistake | Fix |
|---|---|
| Calling `prop.create` or `wire.*` in client code | Put it under `if SERVER then` or `--@server` |
| Calling `render.*` on the server or outside a render hook | Client side, inside `render`/`drawhud` |
| Expecting a server variable on the client | Send it with `net` |
| `while true do ... end` | Use `hook.add("think", ...)` or a timer |
| `local v2 = v:rotate(a)` | `rotate` returns nothing: use `v:getRotated(a)` |
| `holo:SetPos(...)` (GLua style) | Starfall methods start lowercase: `holo:setPos(...)` |
| Using an entity that was removed | Check `isValid(ent)` first (lowercase i in Starfall) |
| Big loops in one tick | A coroutine that yields when `cpuAverage()` gets high |
| `hologram.create` returning nil | Check `hologram.canSpawn()`; the chip hit its limit |
| `timer.create("t", 500, ...)` expecting 500 ms | Seconds: `timer.create("t", 0.5, 0, ...)` |
