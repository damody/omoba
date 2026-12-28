local root = "target/sim_codec/"
local lfs = require("lfs")
if not lfs.attributes("target") then assert(lfs.mkdir("target")) end
if not lfs.attributes(root) then assert(lfs.mkdir(root)) end
local here = arg[0]:match("^(.*[/\\])") or ""
if here:gsub("\\", "/") ~= root then
    local f=assert(io.open(here.."bench.rs","rb"))
    local data=f:read("a")
    f:close()
    f=assert(io.open(root.."bench.rs","wb"))
    f:write(data)
    f:close()
end
local src = "omoba-core/src/runtime/"
local function read(f)
    local s = f:read("a")
    assert(f:close())
    return s:gsub("\r\n","\n")
end
local function write(path, text)
    local f = assert(io.open(root..path, "wb"))
    assert(f:write(text))
    assert(f:close())
end
local fixed=read(assert(io.open("omoba-sim/src/fixed.rs","rb")))
write("fixed.rs","#[derive(Clone,Copy,Debug,PartialEq)]\n"..assert(fixed:match("(pub struct Fixed64.-impl Fixed64 {)"))..
    assert(fixed:match("(    pub const fn from_raw.-\n    })"))..assert(fixed:match("(    pub const fn raw.-\n    })")).."}")
local function load_codec(name)
    local path = src..name.."_visual_state.rs"
    local old = read(assert(io.popen("git show 51c75dda7b0eed492fef8f0cf716e5af47da369a:"..path)))
    local new = read(assert(io.open((arg[1] or src)..name.."_visual_state.rs","rb")))
    if name == "channel" then return old,new end
    local function isolate(s)
        return "use super::Fixed64;\n"..assert(s:match("(const MAX_RANGE_RAW.-;)"))..
            assert(s:match("(pub fn checked_range.-\n})\n/// One collection"))..
            assert(s:match("(const MAX_DURATION_RAW.-impl AttackVisualState {)"))..
            assert(s:match("(    pub fn is_valid.-\n})"))
    end
    return isolate(old),isolate(new)
end
local a,b=load_codec("attack")
local c,d=load_codec("channel")
write("old.rs",c.."\n"..a)
write("new.rs",d.."\n"..b)
for _,mode in ipairs({"--test","--cfg count",""}) do
    assert(os.execute("rustc --edition=2021 -O "..mode.." "..root.."bench.rs -o "..root.."bench.exe"))
    assert(os.execute(root:gsub("/","\\").."bench.exe"))
end
