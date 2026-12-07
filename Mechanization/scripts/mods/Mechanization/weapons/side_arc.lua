local SideArc = {}
local TAU = math.pi * 2

local function angle_delta (target, value)
	return (target - value + math.pi) % TAU - math.pi
end

-- Horizontal-only firing gate for side weapons:
-- Returns true if desired_yaw is inside [min_yaw, max_yaw] or within `margin` radians of either edge.
-- Pitch / vertical elevation is intentionally ignored.
SideArc.can_fire = function (desired_yaw, min_yaw, max_yaw, margin)
	local yaw = angle_delta(desired_yaw, 0)
	if yaw >= min_yaw and yaw <= max_yaw then
		return true
	end
	local dist_min = math.abs(angle_delta(yaw, min_yaw))
	local dist_max = math.abs(angle_delta(yaw, max_yaw))
	return math.min(dist_min, dist_max) <= (margin or 0)
end

return SideArc
