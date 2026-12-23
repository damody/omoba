-- scripts/gen_linked_scripts.lua：每個 script 模組一個 crate，順序和 DLL 載入順序相同。
local script=debug.getinfo(1,'S').source:sub(2)
package.path=script:match('^(.*)[/\\]')..'/../?.lua;'..package.path
local M=require('gen_linked_scripts')
local modules={{module='base_content'},{module='items'},{module='hero_c17'},{module='hero_a02'}}
local heroes={{package='hero_a02',dir='heroes/inahime'},{package='hero_c17',dir='heroes/oichi'}}
local crates=M.crates(modules,heroes)
assert(#crates==4 and crates[3].crate=='hero_c17_impl' and crates[3].dir=='heroes/oichi')
local lib=M.lib_rs(crates)
assert(lib:find('base_content::get_manifest(),\n        items_impl::get_manifest(),\n        hero_c17_impl::get_manifest(),\n        hero_a02_impl::get_manifest(),',1,true))
assert(M.cargo_toml(crates):find('hero_a02_impl = { path = "../heroes/inahime", features = ["compiled-content-only"] }',1,true))
assert(not pcall(M.crates,{{module='hero_x'}},heroes),'a module without a crate is an error')
print('gen_linked_scripts_test ok')
