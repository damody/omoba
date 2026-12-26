-- JSON output shared by the presentation generators (gen_ue_cue_table, gen_nobu_terrain,
-- gen_nobu_scenery): `--format json` writes the same data as the Unreal .inl for omfre's om-content.
-- The caller fixes the field order, and long lists take one row a line, so a change reads as a small diff.
local json = require("_bootstrap").lib("json")
local M = {}
M.DIR = "client/crates/om-content/data/"

-- fields: { { name, value }, ... }. A list of tables is written one element a line; row_width puts
-- that many elements of a flat list on a line.
function M.render(fields)
  local out = {}
  for _, field in ipairs(fields) do
    local name, value, width = field[1], field[2], field.row_width or (type(field[2]) == "table" and type(field[2][1]) == "table" and 1)
    local text
    if width and #value > 0 then
      local lines = {}
      for first = 1, #value, width do
        local row = {}
        for i = first, math.min(first + width - 1, #value) do row[#row + 1] = M.value(value[i]) end
        lines[#lines + 1] = "    " .. table.concat(row, ",")
      end
      text = "[\n" .. table.concat(lines, ",\n") .. "\n  ]"
    else
      text = M.value(value)
    end
    out[#out + 1] = ("  %s: %s"):format(json.encode(name), text)
  end
  return "{\n" .. table.concat(out, ",\n") .. "\n}\n"
end

-- { fields = {...} } keeps the order of its fields; anything else is encoded as is.
function M.value(value)
  if type(value) ~= "table" or not value.fields then return json.encode(value) end
  local out = {}
  for _, field in ipairs(value.fields) do out[#out + 1] = json.encode(field[1]) .. ":" .. M.value(field[2]) end
  return "{" .. table.concat(out, ",") .. "}"
end

return M
