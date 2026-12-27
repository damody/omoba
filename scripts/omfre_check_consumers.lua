-- 從各產品的 Cargo 解析結果查依賴方向。只讀取本機來源，沒有產品 checkout 也可單獨驗引擎。
-- tools\lua\lua.exe scripts\omfre_check_consumers.lua --moba client --rkks D:/rkks/rkks --autochess D:/rnobu/omoba/rnobu-autochess
local boot = require("scripts._bootstrap")
local proc, json, path = boot.lib("process"), boot.lib("json"), boot.lib("path")
local M = {}
local function norm(s) return s:gsub("\\", "/"):gsub("/+$", ""):lower() end
local function metadata(dir, platform)
  local r = proc.run("cargo", {"metadata", "--format-version", "1", "--offline", "--locked",
    "--filter-platform", platform or "x86_64-pc-windows-msvc", "--manifest-path", path.join(dir, "Cargo.toml")})
  return json.decode(r.stdout)
end

-- 使用實際 package 名稱與 manifest 路徑，避免 Cargo 別名掩蓋重複來源。
function M.inspect(label, graph, engine, products)
  local seen, errors, roots = {}, {}, {}
  local function fail(s) errors[#errors+1] = label .. " / " .. s end
  for _, p in ipairs(graph.packages) do
    local file = norm(p.manifest_path)
    if engine[p.name] then
      if seen[p.name] then fail("同一引擎套件有兩個來源 " .. p.name) end
      seen[p.name] = true
      local suffix = "/crates/" .. p.name .. "/cargo.toml"
      if file:sub(-#suffix) ~= suffix or (p.source and p.source ~= json.null) then
        fail("非預期的引擎套件來源 " .. file)
      else
        roots[file:sub(1, -#suffix-1)] = true
      end
    elseif label == "engine" and (not p.source or p.source == json.null) then
      fail("引擎引用工作區外的本機套件 " .. file)
    elseif label == "moba-android" and p.name == "nobu-assets" then
      fail("手機執行期不應包含桌面素材掃描器 " .. file)
    elseif label ~= "moba" and label ~= "moba-android" and products[p.name] then
      fail("引用 MOBA 前端 " .. file)
    elseif label ~= "rkks" and p.name:match("^ok%-") then
      fail("引用 rkks " .. file)
    elseif label ~= "century-client" and label ~= "century-shot" and label ~= "century-view" and p.name:match("^century%-") then
      fail("引用自走棋 " .. file)
    end
  end
  local root = next(roots)
  if not root or next(roots,root) then fail("引擎來源目錄必須恰好一個") end
  if not seen["om-render"] or not seen["om-vk"] then fail("缺少渲染依賴") end
  return errors, root
end

local function members(graph)
  local ids, names = {}, {}
  for _, id in ipairs(graph.workspace_members) do ids[id] = true end
  for _, p in ipairs(graph.packages) do if ids[p.id] then names[p.name] = true end end
  return names
end

local function contents(f)
  local bytes = path.read(f,true)
  if bytes:find("\0",1,true) then return bytes end
  return (bytes:gsub("\r\n","\n"))
end

local function version(dir)
  if path.exists(path.join(dir,".git")) then
    return proc.run("git",{"-C",dir,"rev-parse","HEAD"}).stdout:match("%x+")
  end
end

local function main(args)
  local cases = {}
  for i=1,#args,2 do
    local dir = assert(args[i+1], "缺少產品資料夾")
    if args[i] == "--autochess" then
      for _, name in ipairs({"century-shot","century-client","century-view"}) do cases[name] = path.join(dir,name) end
    elseif args[i] == "--moba" then
      cases.moba = dir
      cases["moba-android"] = path.join(dir,"android","app")
    elseif args[i] == "--rkks" then cases.rkks = dir
    else error("未知選項 " .. args[i]) end
  end
  local base = path.join(boot.root, "omfre")
  local graph = metadata(base)
  local engine = members(graph)
  local products = next(cases) and members(metadata(path.join(boot.root, "client"))) or {}
  local revision = version(base)
  local files = proc.run("git", {"-C",base,"-c","core.quotepath=false","ls-files","-co","--exclude-standard","--","crates","fixtures","docs/spec/frozen","docs/baseline/log-markers.md","tools","Cargo.toml","Cargo.lock","rust-toolchain.toml"}).stdout
  local failed = false
  cases.engine = base
  for label, dir in pairs(cases) do
    local errors, root = M.inspect(label, label == "engine" and graph or metadata(dir, label == "moba-android" and "aarch64-linux-android" or nil), engine, products)
    local actual = root and version(root)
    if actual and actual ~= revision then errors[#errors+1] = label .. " / 引擎提交不同 " .. actual end
    if root and norm(root) ~= norm(base) then
      for file in files:gmatch("[^\r\n]+") do
        local from, to = path.join(base,file), path.join(root,file)
        if path.is_file(from) and (not path.is_file(to) or contents(from) ~= contents(to)) then
          errors[#errors+1] = label .. " / 引擎內容不同 " .. file
        end
      end
    end
    print(("%s  %s  %s  %d 個問題"):format(label,root or "-",actual or "來源快照",#errors))
    for _, message in ipairs(errors) do print(message); failed = true end
  end
  if failed then os.exit(1) end
end
if ... == "scripts.omfre_check_consumers" then return M end
main(arg)
