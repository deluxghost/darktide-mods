local mod = get_mod("Realms")
local GameModeManager = require("scripts/managers/game_mode/game_mode_manager")
local WorldManager = require("scripts/foundation/managers/world/world_manager")

local LocalHostPhysics = {}
local SINGLE_THREADED_REASON = "RealmsLocalHost"

function LocalHostPhysics.install(Session)
	if GameModeManager.set_wants_single_threaded_physics then
		mod:hook(GameModeManager, "init", function (func, self, game_mode_context, ...)
			func(self, game_mode_context, ...)

			if game_mode_context.is_server and Session.is_active_host() then
				self:set_wants_single_threaded_physics(true, SINGLE_THREADED_REASON)
			end
		end)
	elseif WorldManager.start_physics_queries and WorldManager.finish_all_physics_queries then
		mod:hook(WorldManager, "start_physics_queries", function (func, self, ...)
			local has_pending = next(self._pending_physics_query_worlds) ~= nil

			func(self, ...)

			if has_pending and Session.is_active_host() then
				self:finish_all_physics_queries()
			end
		end)
	end
end

return LocalHostPhysics
