local RoomName = {
	MAX_CHARACTERS = 24,
	MAX_BYTES = 96,
}

function RoomName.valid(value)
	if type(value) ~= "string" or #value > RoomName.MAX_BYTES
		or string.find(value, "[%z\1-\31\127]") or string.find(value, "\194[\128-\159]")
		or string.find(value, "\226\128[\168\169]") or string.find(value, "{#", 1, true)
	then
		return false
	end

	local i, characters = 1, 0
	while i <= #value do
		local first, second = string.byte(value, i, i + 1)
		local size = 1
		if first >= 128 then
			size = first < 224 and 2 or first < 240 and 3 or 4
			if first < 194 or first > 244 or not second
				or second < (first == 224 and 160 or first == 240 and 144 or 128)
				or second > (first == 237 and 159 or first == 244 and 143 or 191)
			then
				return false
			end
			for j = i + 2, i + size - 1 do
				local byte = string.byte(value, j)
				if not byte or byte < 128 or byte > 191 then
					return false
				end
			end
		end
		characters = characters + 1
		if characters > RoomName.MAX_CHARACTERS then
			return false
		end
		i = i + size
	end

	return true
end

function RoomName.normalize(value)
	if not RoomName.valid(value) then
		return nil
	end
	local name = string.match(value, "^ *(.-) *$")
	-- Unicode White_Space; line/control characters are rejected by valid().
	local non_space = name:gsub(" ", ""):gsub("\194\160", ""):gsub("\225\154\128", "")
		:gsub("\226\128[\128-\138\175]", ""):gsub("\226\129\159", ""):gsub("\227\128\128", "")
	return non_space ~= "" and name or nil
end

return RoomName
