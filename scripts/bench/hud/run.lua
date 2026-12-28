-- Run from clone root: tools\lua\lua.exe scripts\bench\hud\run.lua [candidate words.rs]
local lfs = require "lfs"
local dir = "target/hud-perf/"
for _, path in ipairs {"target", dir} do
    if not lfs.attributes(path) then assert(lfs.mkdir(path)) end
end
local path = "crates/om-ui/src/hud/words.rs"
local function read(f)
    local text = f:read("a"):gsub("\r", "")
    assert(f:close())
    return text
end
local old = read(assert(io.popen("git -C client show bd38689cf1e63c7f8f5ce61f7cc8ecda2f639d35:" .. path)))
local new = read(assert(io.open(arg[1] or "client/" .. path, "rb")))
local out = assert(io.open(dir .. "bench.rs", "wb"))
local function section(s, a, b)
    local start = assert(s:find(a, 1, true), a)
    return s:sub(start, assert(s:find(b, start, true), b)-1)
end
-- Extract entire source blocks. Use minimal presentation data to avoid linking the renderer.
for _, name in ipairs {'before', 'after'} do
    local s = name == 'before' and old or new
    out:write("mod ",name," {\nuse super::*;\n")
    out:write(section(s,"pub fn seconds(", "/// 圖示上的冷卻"))
    out:write(section(s,"pub fn valid_scoreboard(", "/// 離下一級"))
    out:write(section(s,"#[derive(Clone, Debug, Default, PartialEq)]\npub struct UnitMarks", "/// 要顯示的單位"))
    out:write("impl UnitMarks {\n", section(s,"    pub fn segments_text(", "    pub fn jungle_text("), "}\n}\n")
end
out:write(read(assert(io.open("scripts/bench/hud/bench.rs", "rb"))))
assert(out:close())
for _, mode in ipairs {"counts", "time"} do
    local exe = dir .. mode .. ".exe"
    local flags = mode == "counts" and "--cfg count " or ""
    assert(os.execute("rustc -A dead_code --edition=2021 -O " .. flags .. dir .. "bench.rs -o " .. exe))
    assert(os.execute((exe:gsub("/", "\\"))))
end
