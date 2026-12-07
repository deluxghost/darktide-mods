local Rng = {}

local active_base_seed = nil
local streams = {}

-- Nested frame stack: stream frame sets stack_stream[i], one-shot sets stack_state[i].
local stack_stream = {}
local stack_state = {}
local stack_depth = 0

local orig_random = nil
local orig_random_range = nil
local orig_random_array_entry = nil

local function fnv1a_32(text)
	local h = 2166136261
	for i = 1, #text do
		h = bit.bxor(h, string.byte(text, i))
		local lo = bit.band(h, 0xFFFF)
		local hi = bit.rshift(h, 16)
		h = bit.band(lo * 16777619 + bit.lshift(bit.band(hi * 16777619, 0xFFFF), 16), 0xFFFFFFFF)
	end
	return h
end

function Rng.hash(text)
	local seed = bit.band(fnv1a_32(text), 0x7FFFFFFF)
	return seed == 0 and 1 or seed
end

function Rng.seed_for(key)
	return Rng.hash(string.format("%d:%s", active_base_seed, key))
end

local function get_stream_state(key)
	local state = streams[key]
	if not state then
		state = Rng.seed_for(key)
		streams[key] = state
	end
	return state
end

local function draw(a, b)
	local stream_key = stack_stream[stack_depth]
	local state = stream_key and get_stream_state(stream_key) or stack_state[stack_depth]

	local next_state, value
	if a == nil then
		next_state, value = math.next_random(state)
	elseif b == nil then
		next_state, value = math.next_random(state, 1, a)
	else
		next_state, value = math.next_random(state, a, b)
	end

	if stream_key then
		streams[stream_key] = next_state
	else
		stack_state[stack_depth] = next_state
	end
	return value
end

local function seeded_random_range(min_value, max_value)
	return min_value + draw() * (max_value - min_value)
end

-- Vanilla math.random_array_entry caches math.random and returns (value, optional_seed, index).
local function seeded_random_array_entry(array, optional_seed)
	if optional_seed then
		return orig_random_array_entry(array, optional_seed)
	end
	local count = #array
	if count == 0 then
		return nil, nil, nil
	end
	local index = draw(count)
	return array[index], nil, index
end

local function restore_globals()
	if not orig_random then
		return
	end
	math.random = orig_random
	math.random_range = orig_random_range
	math.random_array_entry = orig_random_array_entry
	orig_random = nil
	orig_random_range = nil
	orig_random_array_entry = nil
end

local function push_frame(stream_key, one_shot_state)
	stack_depth = stack_depth + 1
	stack_stream[stack_depth] = stream_key
	stack_state[stack_depth] = one_shot_state
	if stack_depth == 1 then
		orig_random = math.random
		orig_random_range = math.random_range
		orig_random_array_entry = math.random_array_entry

		math.random = draw
		math.random_range = seeded_random_range
		math.random_array_entry = seeded_random_array_entry
	end
end

local function pop_frame()
	stack_stream[stack_depth] = nil
	stack_state[stack_depth] = nil
	stack_depth = stack_depth - 1
	if stack_depth == 0 then
		restore_globals()
	end
end

local function finish_call(ok, ...)
	pop_frame()
	if not ok then
		error(..., 0)
	end
	return ...
end

function Rng.set_base_seed(seed)
	active_base_seed = seed
end

function Rng.is_active()
	return active_base_seed ~= nil
end

function Rng.reset()
	active_base_seed = nil
	table.clear(streams)
	table.clear(stack_stream)
	table.clear(stack_state)
	stack_depth = 0
	restore_globals()
end

function Rng.run_stream(key, func, ...)
	if not active_base_seed then
		return func(...)
	end
	push_frame(key, nil)
	return finish_call(pcall(func, ...))
end

function Rng.run_once(key, func, ...)
	if not active_base_seed then
		return func(...)
	end
	push_frame(nil, Rng.seed_for(key))
	return finish_call(pcall(func, ...))
end

function Rng.next_seed(key)
	local next_state = math.next_random(get_stream_state(key))
	streams[key] = next_state
	return next_state
end

return Rng
