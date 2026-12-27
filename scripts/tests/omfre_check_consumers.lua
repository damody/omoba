local check = require("scripts.omfre_check_consumers")
local engine = {["om-render"]=true, ["om-vk"]=true}
local products = {["om-world"]=true, ["nobu-assets"]=true}
local function pkg(name, root)
  return {name=name,manifest_path=(root or "D:/app/omfre").."/crates/"..name.."/Cargo.toml"}
end
local function count(label, ...)
  local errors = check.inspect(label,{packages={pkg("om-render"),pkg("om-vk"),...}},engine,products)
  return #errors
end
assert(count("engine") == 0)
assert(count("engine",pkg("external")) == 1)
assert(count("moba",pkg("om-world")) == 0)
assert(count("century-client",pkg("om-world")) == 1)
assert(count("century-shot",pkg("ok-app")) == 1)
assert(count("rkks",pkg("century-view")) == 1)
assert(count("rkks",pkg("om-vk","D:/old/omfre")) == 2)
assert(count("moba",pkg("om-render")) == 1)
local remote = pkg("om-render")
remote.source = "git+https://example.invalid/another-copy"
assert(count("rkks",remote) == 2)
assert(count("moba-android",pkg("om-world")) == 0)
assert(count("moba-android",pkg("nobu-assets")) == 1)
assert(count("century-view",pkg("century-view")) == 0)
assert(count("century-view",pkg("nobu-assets")) == 1)
assert(count("rkks",pkg("nobu-assets")) == 1)
print("omfre_check_consumers: 14 passed")
