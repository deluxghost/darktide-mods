local mod = get_mod("Mechanization")
local View = mod.load_module("camera")
local Templates = require("scripts/settings/equipment/smart_targeting_templates")
local LagCompensation = require("scripts/utilities/lag_compensation")
local Tagging = {}
local armed = false
local slots = {}
local debug_api = Mods and Mods.lua and Mods.lua.debug
local SOURCE = "scripts/extension_systems/smart_tag/smart_tag_system.lua"
local HOOK_SOURCE = "scripts/mods/dmf/modules/core/hooks.lua"

local function source_is (func, suffix)
	local info = debug_api.getinfo(func, "S")
	local source = info and info.source:gsub("\\", "/") or ""
	return source:sub(-#suffix) == suffix
end

local function upvalue (func, wanted)
	for index = 1, 32 do
		local name, value = debug_api.getupvalue(func, index)
		if not name then break end
		if name == wanted then return index, value end
	end
end

local function original_method (func)
	if source_is(func, SOURCE) then return func end
	-- Unwrap only a verified DMF dispatcher.
	if source_is(func, HOOK_SOURCE) then
		local _, self = upvalue(func, "fn")
		local _, original = upvalue(func, "orig")
		if self == func and type(original) == "function" and source_is(original, SOURCE) then
			return original
		end
	end
end

Tagging.uninstall = function ()
	armed = false
	for _, slot in ipairs(slots) do
		local _, current = debug_api.getupvalue(slot.func, slot.index)
		if current == slot.shim then debug_api.setupvalue(slot.func, slot.index, slot.original) end
	end
	slots = {}
end

Tagging.install = function (session)
	if armed then return end
	armed = true
	local caches = setmetatable({}, { __mode = "k" })
	local hooked = setmetatable({}, { __mode = "k" })
	local function camera (unit)
		local vehicle, occupant = session.for_unit(unit)
		if not armed or not session.network.enabled() or not vehicle or session.personal_weapons(occupant)
			or not vehicle.unit or not Unit.alive(vehicle.unit) or not ALIVE[unit] then return end
		if occupant.peer == session.network.local_peer() then
			local position, rotation = mod.camera_pose(vehicle, occupant)
			return position, rotation, vehicle, occupant
		end
		local yaw, pitch = session.occupants.view_angles(occupant, session.clock)
		if yaw then
			local position, rotation = View.pose(vehicle, yaw, pitch)
			return position, rotation, vehicle, occupant
		end
	end

	mod:hook_require("scripts/extension_systems/smart_targeting/precision_target_finder", function (Finder)
		if hooked[Finder] then return end
		hooked[Finder] = true
		mod:hook(Finder, "update_precision_target", function (func, self, unit, template, origin, forward, right, up, data, frame, visibility, checks, los)
			if template == Templates.smart_tag_target and self._is_local_unit and unit == self._unit then
				local position, rotation, vehicle = camera(unit)
				if position then
					local cache = caches[self]
					if not cache or cache.vehicle ~= vehicle then
						cache = { vehicle = vehicle, visibility = {}, checks = {} }
						caches[self] = cache
					end
					if not cache.pruned_at or frame - cache.pruned_at >= 20 then
						for unit, checked in pairs(cache.checks) do
							if frame - checked > 5 then cache.checks[unit], cache.visibility[unit] = nil, nil end
						end
						cache.pruned_at = frame
					end
					origin, forward, right, up = position, Quaternion.forward(rotation), Quaternion.right(rotation), Quaternion.up(rotation)
					visibility, checks, los = cache.visibility, cache.checks, nil
				else caches[self] = nil end
			end
			return func(self, unit, template, origin, forward, right, up, data, frame, visibility, checks, los)
		end)
	end)

	mod:hook_require(SOURCE:sub(1, -5), function (System)
		if hooked[System] then return end
		if not debug_api or not debug_api.getinfo or not debug_api.getupvalue or not debug_api.setupvalue then
			mod:warning("Vehicle tag validation unavailable: named Lua upvalues are inaccessible")
			return
		end
		local pending, vanilla = {}
		for _, name in ipairs({ "set_tag", "rpc_request_set_smart_tag" }) do
			local method = type(System[name]) == "function" and original_method(System[name])
			local index, predicate
			if method then index, predicate = upvalue(method, "_tagger_is_looking_at_target") end
			if not index or type(predicate) ~= "function" or not source_is(predicate, SOURCE) or vanilla and vanilla ~= predicate then
				mod:warning("Vehicle tag validation unavailable: unsupported %s closure; original validation retained", name)
				return
			end
			vanilla = predicate
			pending[#pending + 1] = { func = method, index = index, original = predicate }
		end
		local function shim (tagger, target, physics)
			if not armed or not session.network.is_host() or GameParameters.testify or not physics or not ALIVE[target]
				or Unit.get_data(target, "smart_tag_target_type") ~= "breed" then return vanilla(tagger, target, physics) end
			local eye, rotation, _, occupant = camera(tagger)
			local owner = eye and Managers.state.player_unit_spawn:owner(tagger)
			if not owner or owner ~= occupant.player then return vanilla(tagger, target, physics) end
			local position = Unit.world_position(target, 1)
			local forward = Quaternion.forward(rotation)
			local flat, direction = Vector3.flat(position - eye), Vector3.flat(forward)
			if Vector3.length(flat) >= 3 and Vector3.length(direction) >= 0.001
				and Vector3.dot(Vector3.normalize(flat), Vector3.normalize(direction)) < 0.75 then return false end
			local distance = Vector3.distance(eye, position)
			local radius = math.max(1, distance * 0.052)
			local rewind = LagCompensation.rewind_miliseconds(true, not owner.remote, owner)
			local hits = PhysicsWorld.linear_sphere_sweep(physics, eye, eye + forward * (distance + radius), radius, 128,
				"types", "both", "collision_filter", "filter_player_ping_target_validation", "rewind_ms", rewind, "report_initial_overlap", true)
			for _, hit in ipairs(hits or {}) do
				if Actor.unit(hit.actor) == target then
					-- The broad sweep still requires line of sight past walls and hulls.
					local delta = hit.position - eye
					local length = Vector3.length(delta)
					local blocked = false
					if length > 0.001 then
						local obstacles = PhysicsWorld.raycast(physics, eye, delta / length, length, "all",
							"collision_filter", "filter_player_ping_target_selection", "rewind_ms", rewind)
						for _, obstacle in ipairs(obstacles or {}) do
							local unit = Actor.unit(obstacle[4])
							if unit ~= target and obstacle[2] < length - 0.02
								and not ScriptUnit.has_extension(unit, "unit_data_system")
								and not Unit.get_data(unit, "ignored_by_interaction_raycast") then blocked = true; break end
						end
					end
					if not blocked then return true end
				end
			end
			return false
		end
		for _, slot in ipairs(pending) do
			slot.shim = shim
			local _, current = debug_api.getupvalue(slot.func, slot.index)
			if current == vanilla then debug_api.setupvalue(slot.func, slot.index, shim) end
			local _, result = debug_api.getupvalue(slot.func, slot.index)
			if result ~= shim then
				for _, changed in ipairs(pending) do
					local _, value = debug_api.getupvalue(changed.func, changed.index)
					if value == shim then debug_api.setupvalue(changed.func, changed.index, vanilla) end
				end
				mod:warning("Vehicle tag validation changed during registration; original validation retained")
				return
			end
		end
		for _, slot in ipairs(pending) do slots[#slots + 1] = slot end
		hooked[System] = true
	end)
end

return Tagging
