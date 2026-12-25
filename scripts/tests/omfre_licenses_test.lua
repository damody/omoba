local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local L=require('omfre_licenses')
local json=require('_bootstrap').lib('json')

-- cargo tree 的一行：外部套件、本地套件、重複標記。
local row=L.tree_line('ring v0.17.14|Apache-2.0 AND ISC|https://github.com/briansmith/ring (*)')
assert(row.name=='ring' and row.version=='0.17.14' and row.license=='Apache-2.0 AND ISC' and row.url=='https://github.com/briansmith/ring' and not row.here)
assert(L.tree_line('specs v0.20.0 (D:\\omoba\\specs)|MIT|').here=='D:\\omoba\\specs')
assert(L.tree_line('')==nil)

-- 沒附授權檔：有得選就用 MIT；要同時守兩種的不能用標準全文頂替；沒見過的授權回 nil，讓打包失敗。
local manifest='\n[package]\nauthors = ["甲 <a@b>", "乙"]\n'
assert(L.standard('x','MIT OR Apache-2.0',manifest,'APACHE'):find('^Copyright %(c%) 甲 <a@b>, 乙\n\nPermission'))
assert(L.standard('x','Apache-2.0','','APACHE')=='Copyright (c) the x contributors\n\nAPACHE')
assert(L.standard('x','(MIT OR Apache-2.0) AND IJG','','')==nil)
assert(L.standard('x','BSD-3-Clause','','')==nil)

-- 標準程式庫的授權頁。
local page='<h2 id="out-of-tree-dependencies">x</h2><h3>📦 cfg-if-1.0.4</h3><p><b>License:</b> MIT OR Apache-2.0</p><pre>A &lt;b&gt;</pre><h3>📦 fortanix-sgx-abi-0.6.1</h3>'
local rows=L.standard_library(page,'')
assert(#rows==1 and rows[1].name=='cfg-if' and rows[1].version=='1.0.4' and rows[1].texts[1]=='A <b>')

-- 檢查：字型全文要在，每個元件都要有全文。
local function data(components,texts) return json.encode({schema='omfre.licenses.v1',components=components,texts=texts}) end
local font={kind='font',name='字型',texts={0}}
assert(L.problem(data({font},{'SIL OPEN FONT LICENSE'}))==nil)
assert(L.problem(data({font},{'別的'})):find('字型'))
assert(L.problem(data({font,{kind='rust',name='甲',texts={}}},{'SIL OPEN FONT LICENSE'})):find('甲'))
assert(L.problem(data({font,{kind='rust',name='乙',texts={3}}},{'SIL OPEN FONT LICENSE'})):find('乙'))
assert(L.problem('壞掉'))
-- 登入器不附字型，但每個元件還是都要有全文。
assert(L.problem(data({{kind='rust',name='丙',texts={0}}},{'MIT'}),'launcher')==nil)
assert(L.problem(data({{kind='rust',name='丙',texts={0}}},{'MIT'}),'windows'):find('字型'))
assert(L.problem(data({{kind='rust',name='丁',texts={}}},{'MIT'}),'launcher'):find('丁'))
assert(L.render({components={},texts={}},'launcher'):find('^登入器使用'))
assert(L.render({components={},texts={}},'windows'):find('^本遊戲使用'))
print('omfre_licenses_test ok')
