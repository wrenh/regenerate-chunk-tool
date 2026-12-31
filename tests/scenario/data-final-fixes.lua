local util = require("__core__.lualib.util")
local fixtures = {
  { type = "resource", base = "iron-ore", name = "rct-test-ore", left = 128, right = 136 },
  { type = "resource", base = "crude-oil", name = "rct-test-oil", left = 144, right = 152, lower = true },
  { type = "tree", base = "tree-01", name = "rct-test-tree", left = 136, right = 144 },
  { type = "simple-entity", base = "big-rock", name = "rct-test-rock", left = 144, right = 152 },
  { type = "unit-spawner", base = "biter-spawner", name = "rct-test-nest", left = 152, right = 160 },
  { type = "simple-entity", base = "big-rock", name = "rct-test-remnant", left = 128, right = 160, lower = true }
}
for _, fixture in ipairs(fixtures) do
  local prototype = util.table.deepcopy(data.raw[fixture.type][fixture.base])
  prototype.name = fixture.name
  prototype.autoplace = {
    probability_expression = "if(x >= " .. fixture.left .. " & x < " .. fixture.right
      .. " & y >= " .. (fixture.lower and 144 or 128) .. " & y < " .. (fixture.lower and 160 or 144) .. ", 1, 0)",
    richness_expression = "100"
  }
  if fixture.type == "unit-spawner" then
    prototype.max_count_of_owned_units = 2
    prototype.spawning_cooldown = { 1, 1 }
  end
  data:extend({ prototype })
end
local decorative = util.table.deepcopy(data.raw["optimized-decorative"]["green-small-grass"])
decorative.name = "rct-test-decoration"
decorative.autoplace = { probability_expression = "1" }
data:extend({ decorative })
data:extend({ { type = "noise-expression", name = "rct-test-no-richness", expression = "0" } })
