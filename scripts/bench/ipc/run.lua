-- From clone root: tools\lua\lua.exe scripts\bench\ipc\run.lua [candidate perf_window.rs]
-- Build one executable with both send paths. Keep each revision's meter and recorder together.
local p = require('tools.lua.lib.path')
local dir = 'target/bench-ipc/'
local runtime = 'omoba-client-runtime/'
local rev = '51c75dda7b0eed492fef8f0cf716e5af47da369a'
local function save(file, data) p.write(dir..file, data, true, true) end
local function old(file)
    local pipe = assert(io.popen('git show '..rev..':'..file))
    local data = pipe:read('a')
    assert(pipe:close())
    return data
end
for _, version in ipairs({'before', 'after'}) do
    local read = version == 'before' and old or p.read
    local meter = 'omoba-core/src/comp/perf_window.rs'
    if version == 'after' and arg[1] then meter = arg[1] end
    save(version..'/meter.rs', read(meter))
    save(version..'/recording.rs', read(runtime..'src/envelope_recording.rs'))
    local bridge = read(runtime..'src/presentation_bridge.rs')
    local first = assert(bridge:find('pub async fn write_envelope(', 1, true))
    local last = assert(bridge:find('pub fn ready_envelope(', first, true))
    save(version..'/mod.rs', [[
use super::*;
pub mod meter;
pub mod recording;
use meter::PresentationIpcMeter;
use recording::EnvelopeRecorder;
]]..bridge:sub(first,last-1):gsub('async fn write_measured','pub(super) async fn write_measured'))
end
-- Use the runtime dependency versions, not a second protobuf generator.
local deps = assert(p.read(runtime..'Cargo.toml'):match('(%[dependencies%].-)%[dev%-dependencies%]'))
save('Cargo.toml', [=[
[package]
name = "bench-ipc"
edition = "2021"
version = "0.1.0"
[workspace]
[[bin]]
name = "bench-ipc"
path = "main.rs"
[features]
counts = []
# Optimize the measured code. Dependencies stay in dev.
[profile.dev.package.bench-ipc]
opt-level = 3
]=]..deps:gsub('path = "%.%.%/', 'path = "../../'))
save('Cargo.lock', p.read(runtime..'Cargo.lock'))
save('main.rs', p.read('scripts/bench/ipc/bench.rs'))
for _, flags in ipairs({' --features counts', ''}) do
    assert(os.execute('cargo run -j 4 --manifest-path '..dir..'Cargo.toml --target-dir '..runtime..'target'..flags))
end
