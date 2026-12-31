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
local water = util.table.deepcopy(data.raw.tile.water)
water.name = "rct-test-water"
water.autoplace = { probability_expression = "1", default_enabled = false }
data:extend({ water })
data:extend({ { type = "collision-layer", name = "rct-test-seafloor-layer" } })
local seafloor = util.table.deepcopy(data.raw.resource["iron-ore"])
seafloor.name = "rct-test-seafloor-ore"
seafloor.collision_mask = { layers = { ["rct-test-seafloor-layer"] = true } }
seafloor.autoplace = {
  probability_expression = "if(x >= 138 & x < 142 & y >= 128 & y < 144, 1, 0)",
  richness_expression = "100", default_enabled = false
}
data:extend({ seafloor })
for _, name in ipairs({ "enemy-decal", "enemy-decal-transparent", "worms-decal", "shroom-decal",
  "lichen-decal", "red-croton", "red-pita", "muddy-stump" }) do
  data.raw["optimized-decorative"][name].autoplace = {
    probability_expression = "if(x >= 128 & x < 160 & y >= 128 & y < 136, 1, 0)", default_enabled = false
  }
end
for _, name in ipairs({ "light-mud-decal", "dark-mud-decal" }) do
  data.raw["optimized-decorative"][name].autoplace = {
    probability_expression = "if(x >= 274 & x < 280 & y >= 150 & y < 156, 1, 0)", default_enabled = false
  }
end
data:extend({ { type = "noise-expression", name = "rct-test-creep-nest-probability",
  expression = "if(x >= 248 & x < 264 & y >= 128 & y < 160, 1, 0)" } })
data.raw["optimized-decorative"]["nuclear-ground-patch"].autoplace = {
  probability_expression = "if(x >= 128 & x < 136 & y >= 128 & y < 136, 1, 0)", default_enabled = false
}
local rail_rock = util.table.deepcopy(data.raw["optimized-decorative"]["medium-rock"])
rail_rock.name = "rct-test-rail-rock"
rail_rock.collision_mask = { layers = { water_tile = true }, colliding_with_tiles_only = true }
rail_rock.autoplace = {
  probability_expression = "if(x >= 141 & x < 149 & y >= 132 & y < 142, 1, 0)", default_enabled = false
}
local rail_grass = util.table.deepcopy(data.raw["optimized-decorative"]["green-small-grass"])
rail_grass.name = "rct-test-rail-grass"
rail_grass.autoplace = { probability_expression = "0", default_enabled = false }
data:extend({ rail_rock, rail_grass })
