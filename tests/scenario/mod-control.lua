require("production")
local unit_tests = require("unit-tests")
local reset = require("scripts.reset")
local gui = require("scripts.gui")
local expire_statuses = gui.expire_statuses
gui.expire_statuses = function()
  local had_status = gui.has_status()
  local pending = expire_statuses()
  if had_status and not pending then storage.feedback_expired_at = game.tick end
  return pending
end

local spawn_handler = script.get_event_handler(defines.events.on_entity_spawned)
script.on_event(defines.events.on_entity_spawned, function(event)
  if event.spawner.valid and event.spawner.surface.name == "native-nauvis-enemies" then
    storage.native_spawns = storage.native_spawns or {}
    storage.native_spawns[event.entity.unit_number] = {
      entity = event.entity, source = event.spawner.position
    }
  end
  if spawn_handler then spawn_handler(event) end
end)

remote.add_interface("regenerate-chunk-tests", {
  unit_tests = unit_tests,
  legacy_preservation = function(index, entities, tiles, chunks)
    local options = storage.preferences[index].options
    options.protect = chunks
    options.preserve = entities
    options.preserve_tiles = tiles
    options.preserve_creep = nil
    options.refill = nil
    options.preserve_scorch = nil
  end,
  options = function(index)
    return storage.preferences[index].options
  end,
  feedback = function(index)
    local preferences = storage.preferences[index]
    return { message = preferences.status, expires = preferences.status_expires,
      expired_at = storage.feedback_expired_at, worker = script.get_event_handler(defines.events.on_tick) ~= nil }
  end,
  preview_busy = function(busy)
    assert(not storage.job or storage.job.preview_fixture, "A real regeneration job is active")
    storage.job = busy and { preview_fixture = true } or nil
  end,
  dispatch = function(event)
    local handler = assert(script.get_event_handler(event.name), "Missing production event handler")
    handler(event)
  end,
  pending = function(index)
    local pending = storage.preferences[index].pending
    if pending then return { count = #pending.chunks, skipped = pending.skipped } end
  end,
  job = function()
    if storage.job then
      return { completed = storage.job.completed, index = storage.job.index, phase = storage.job.phase,
        reference = storage.job.reference and storage.job.reference.valid and storage.job.reference.index,
        cliff_reference = storage.job.cliff_reference and storage.job.cliff_reference.valid and storage.job.cliff_reference.index }
    end
  end,
  candidates = function(surface_index)
    return reset.catalog(game.surfaces[surface_index])
  end,
  spawn_counts = function(area)
    local result = { selected_origin = 0, neighbor_origin = 0 }
    for _, entry in pairs(storage.native_spawns or {}) do
      if entry.entity.valid then
        if entry.source.x >= area.left_top.x and entry.source.x < area.right_bottom.x
          and entry.source.y >= area.left_top.y and entry.source.y < area.right_bottom.y then
          result.selected_origin = result.selected_origin + 1
        else
          result.neighbor_origin = result.neighbor_origin + 1
        end
      end
    end
    return result
  end
})
