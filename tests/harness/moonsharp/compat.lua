-- What the test scripts need from standard Lua that MoonSharp lacks. Only the
-- tests use these; the mod itself must not.
package = package or {}
package.path = ""
package.loaded = package.loaded or {}
xpcall = function(f)
    local r = { pcall(f) }
    return unpack(r, 1, 9)
end
debug = debug or {}
debug.traceback = debug.traceback or function(e) return e end
local script = arg[1]
math.randomseed(1)
for i = 1, 5 do arg[i - 1] = arg[i] end
dofile(script)
