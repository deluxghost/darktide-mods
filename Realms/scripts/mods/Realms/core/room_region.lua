local mod = get_mod("Realms")
local RoomRegion = mod:io_dofile("Realms/scripts/mods/Realms/protocol/room_region")
local Region = {}
local observed_promise
local current_region = RoomRegion.UNKNOWN
local current_latencies = {}

function Region.current ()
	local service = Managers.data_service and Managers.data_service.region_latency
	-- Main-menu startup already populates this cached promise. Observe it directly:
	-- calling get_region_latencies on a rejected cache would start another complete
	-- measurement and preferred-reef POST. Public advertisement must never do that.
	local promise = service and service._promise
	if promise ~= observed_promise then
		observed_promise = promise
		current_region = RoomRegion.UNKNOWN
		current_latencies = {}
		if promise then
			promise
				:next(function (result)
					if observed_promise == promise and service._promise == promise then
						local measurements = type(result) == "table" and result.region_latencies
						current_region =
							RoomRegion.normalize(type(result) == "table" and result.preferred_reef)
						for _, measurement in
							ipairs(type(measurements) == "table" and measurements or {})
						do
							local latency = type(measurement) == "table" and measurement.latency
							if
								type(latency) == "number"
								and latency >= 0
								and latency < math.huge
							then
								for _, id in
									ipairs(
										type(measurement.reefs) == "table" and measurement.reefs
											or {}
									)
								do
									current_latencies[id] =
										math.min(current_latencies[id] or math.huge, latency)
								end
							end
						end
					end
				end)
				:catch(function ()
					if observed_promise == promise then
						current_region = RoomRegion.UNKNOWN
						current_latencies = {}
					end
				end)
		end
	end
	return current_region
end

-- UI order follows the mission board's cached minimum latency, not protocol bits.
function Region.ordered_regions ()
	Region.current()
	local regions = {}
	for index, region in ipairs(RoomRegion.regions) do
		regions[index] = region
	end
	table.sort(regions, function (a, b)
		if a.id == RoomRegion.UNKNOWN then
			return false
		elseif b.id == RoomRegion.UNKNOWN then
			return true
		end
		local a_latency = current_latencies[a.id] or math.huge
		local b_latency = current_latencies[b.id] or math.huge
		return a_latency == b_latency and RoomRegion.index(a.id) < RoomRegion.index(b.id)
			or a_latency < b_latency
	end)
	return regions
end

return Region
