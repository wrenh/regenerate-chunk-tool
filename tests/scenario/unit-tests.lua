local reset = require("scripts.reset")

return function()
  local original_game = game
  game = { players = {} }
  local passed, failure = pcall(function()
    local surface = {
      is_chunk_generated = function() return true end,
      find_entities_filtered = function() return {} end
    }
    local function plan(left, top, right, bottom)
      return reset.prepare(surface, { left_top = { x = left, y = top }, right_bottom = { x = right, y = bottom } }, reset.defaults())
    end
    local exact = assert(plan(0, 0, 32, 32))
    assert(#exact.chunks == 1 and exact.chunks[1].x == 0 and exact.chunks[1].y == 0,
      "Exact right/bottom edges included adjacent chunks")
    local negative = assert(plan(-32, -32, 0, 0))
    assert(#negative.chunks == 1 and negative.chunks[1].x == -1 and negative.chunks[1].y == -1,
      "Negative chunk coordinates were rounded incorrectly")
    assert(#assert(plan(31, 31, 33, 33)).chunks == 4, "Partial overlap did not select all intersecting chunks")
    assert(#assert(plan(0, 0, 2048, 6144)).chunks == 12288, "The exact 12,288-chunk limit was rejected")
    local oversized, reason = plan(0, 0, 393248, 32)
    assert(not oversized and reason == "too-large", "An over-limit selection was accepted")
    local empty, empty_reason = plan(0, 0, 0, 32)
    assert(not empty and empty_reason == "empty-selection", "An empty selection was accepted")
  end)
  game = original_game
  if not passed then error(failure, 0) end
end
