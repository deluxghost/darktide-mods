local Rng = {}

local FNV1A_OFFSET = 2166136261
local bit_bxor = bit.bxor
local bit_band = bit.band
local bit_rshift = bit.rshift
local bit_lshift = bit.lshift
local string_byte = string.byte

local active_base_seed = nil
local base_seed_prefix_hash = nil
local streams = {}

-- Nested frame stack: stream frame sets stack_stream[i], one-shot sets stack_state[i].
local stack_stream = {}
local stack_state = {}
local stack_depth = 0
local current_stream_key = nil
local current_one_shot_state = nil

local orig_random = nil
local orig_random_range = nil
local orig_random_array_entry = nil

local function fnv1a_step(h, text)
	for i = 1, #text do
		h = bit_bxor(h, string_byte(text, i))
		local lo = bit_band(h, 0xFFFF)
		local hi = bit_rshift(h, 16)
		h = bit_band(lo * 16777619 + bit_lshift(bit_band(hi * 16777619, 0xFFFF), 16), 0xFFFFFFFF)
	end
	return h
end

local function fnv1a_byte(h, byte)
	h = bit_bxor(h, byte)
	local lo = bit_band(h, 0xFFFF)
	local hi = bit_rshift(h, 16)
	return bit_band(lo * 16777619 + bit_lshift(bit_band(hi * 16777619, 0xFFFF), 16), 0xFFFFFFFF)
end

local function finalize_seed(h)
	local seed = bit_band(h, 0x7FFFFFFF)
	return seed == 0 and 1 or seed
end

function Rng.hash(text)
	return finalize_seed(fnv1a_step(FNV1A_OFFSET, text))
end

function Rng.seed_for(key)
	return finalize_seed(fnv1a_step(base_seed_prefix_hash, key))
end

function Rng.seed_for_pair(prefix, suffix)
	local h = fnv1a_step(base_seed_prefix_hash, prefix)
	h = fnv1a_byte(h, 58) -- ':'
	return finalize_seed(fnv1a_step(h, suffix))
end

local function get_stream_state(key)
	local state = streams[key]
	if not state then
		state = finalize_seed(fnv1a_step(base_seed_prefix_hash, key))
		streams[key] = state
	end
	return state
end

local function draw(a, b)
	local stream_key = current_stream_key
	local state = stream_key and get_stream_state(stream_key) or current_one_shot_state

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
		current_one_shot_state = next_state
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
	if stack_depth > 0 and not current_stream_key then
		stack_state[stack_depth] = current_one_shot_state
	end
	stack_depth = stack_depth + 1
	stack_stream[stack_depth] = stream_key
	stack_state[stack_depth] = one_shot_state
	current_stream_key = stream_key
	current_one_shot_state = one_shot_state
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
	if stack_depth <= 0 then
		return
	end
	stack_stream[stack_depth] = nil
	stack_state[stack_depth] = nil
	stack_depth = stack_depth - 1
	if stack_depth > 0 then
		current_stream_key = stack_stream[stack_depth]
		current_one_shot_state = stack_state[stack_depth]
	else
		current_stream_key = nil
		current_one_shot_state = nil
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
	base_seed_prefix_hash = seed ~= nil and fnv1a_step(FNV1A_OFFSET, string.format("%d:", seed)) or nil
end

function Rng.is_active()
	return active_base_seed ~= nil
end

function Rng.reset()
	active_base_seed = nil
	base_seed_prefix_hash = nil
	table.clear(streams)
	table.clear(stack_stream)
	table.clear(stack_state)
	stack_depth = 0
	current_stream_key = nil
	current_one_shot_state = nil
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
	push_frame(nil, finalize_seed(fnv1a_step(base_seed_prefix_hash, key)))
	return finish_call(pcall(func, ...))
end

function Rng.run_once_seed(seed, func, ...)
	if not active_base_seed then
		return func(...)
	end
	push_frame(nil, seed)
	return finish_call(pcall(func, ...))
end

function Rng.next_seed(key)
	local next_state = math.next_random(get_stream_state(key))
	streams[key] = next_state
	return next_state
end

return Rng
