# Crosshair Genius Plugin Guide

Crosshair Genius lets other mods register custom crosshair components and read-only crosshair presets. Players can use your components in the editor and duplicate your presets.

Your plugin source name is detected automatically from your script path (`/mods/<YourModName>/scripts/`), so call the registration methods directly from your own mod files.

## Registering a Component

```lua
local ok = CrosshairGenius:register_component(definition)
```

A component definition table takes these fields:

- `id` (required): unique non-empty string within your mod. Combined with your mod folder name to form `<ModFolderName>:<id>`.
- `display_name` (required): name shown in the editor and component picker.
- `pass_template` (required): array of Darktide `UIWidget` passes. Give a unique `style_id` to every pass that changes color or geometry.
- `property_definitions` (optional): array of editable properties shown in the editor. Defaults to `{}`.
- `default_base_properties` (optional): table overriding default values for shared base properties such as `color`, `hide_on_special`, `hit_display_mode`, or `hit_match_types`. Cannot set `name`.
- `update(instance, widget, properties, context)` (optional): called every frame to update size, offset, UV, or visibility.
- `set_color(instance, widget, color)` (optional): called to apply the component's initial color or a rule color override. `color` is `{ a, r, g, b }` with values from `0` to `255`. If omitted, Crosshair Genius tints every pass that has a `style_id` and a `color` or `text_color` style field. Original pass colors from `pass_template` are restored before each color update.
- `packages` (optional): array of Darktide package names needed by your textures. Crosshair Genius loads them and hides the component until they are ready.

### Writing `pass_template` and `update`

- Crosshair Genius prefixes every `style_id` per component instance so copies do not collide. Always access pass styles through `widget.style[instance.style_ids.<your_style_id>]`.
- `properties` holds the current values for your `property_definitions`.
- Crosshair Genius already manages category visibility and hitmarker fade opacity for you, so most components only read `context.spread` or `context.charge_level`.
- `context` provides live HUD state in missions and simulated preview values in the editor:
  - `context.spread`: current weapon spread table. `yaw` and `pitch` are the scaled horizontal and vertical spread angles in degrees. `raw_yaw` and `raw_pitch` are the raw spread angles before weapon multipliers. `scalar`, `scalar_horizontal`, and `scalar_vertical` are the weapon crosshair spread multipliers (usually `1`). When the category has `enable_spread = false`, `yaw`, `pitch`, `raw_yaw`, and `raw_pitch` are zeroed automatically.
  - `context.charge_level`: normalized progress from `0` to `1`. Defaults to weapon charge or melee heavy attack progress, and can be redirected by rules (for example to peril, heat, special charges, etc.).
  - `context.special_indicator`: weapon special state table. `weapon_special_active` is `true` while the weapon special is active and not suppressed (for example by a flashlight). `active` reflects the active state in HUD and preview. `draw` is `true` when the HUD is allowed to draw the special indicator.
  - `context.hit_indicator`: latest hitmarker state table. `progress` fades from `1` on hit down to `0` as the hitmarker disappears. `draw` is `true` when hit indicators are enabled. `weakspot`, `critical`, `backstab`, and `did_damage` are booleans describing the hit. `attack_result` and `damage_efficiency` are Darktide `AttackSettings` strings such as `"damaged"`, `"died"`, `"blocked"`, `"full"`, or `"reduced"`.

### Property Types

Each entry in `property_definitions` requires `id`, `display_name`, `type`, and `default_value`. You can also add an optional `visibility_function(values)` that returns `true` or `false` based on other property values on the same component.

| `type`           | Extra fields                                                 | `default_value` format          |
| ---------------- | ------------------------------------------------------------ | ------------------------------- |
| `"number"`       | `range = { min, max }`, `step_size_value`, `decimals_number` | number inside `range`           |
| `"boolean"`      | none                                                         | `true` or `false`               |
| `"string"`       | none                                                         | string                          |
| `"color"`        | optional `has_alpha` (default `true`)                        | `{ a, r, g, b }` (`0` to `255`) |
| `"option"`       | `options = { { id = "...", display_name = "..." }, ... }`    | one option `id`                 |
| `"multi_option"` | same `options`, optional `empty_text`                        | array of option `id`s           |

## Registering a Preset Crosshair

```lua
local document = CrosshairGenius:register_crosshair(data)
```

A preset only requires `id` and `display_name` (plus `categories` for its components). Every other field is optional and automatically filled with its default value, so future Crosshair Genius updates will not break existing plugins:

- `categories` (optional): table keyed by `crosshair`, `special_indicator`, and `hit_indicator`. Omit any category you do not use.
- `properties` (optional, per category): category settings such as `enable_spread` (default `true`).
- `components` (optional, per category): array of component instances (default `{}`). Each instance contains:
  - `component`: `{ id = "<component_id>" }` for your own mod's components, or `{ source = "<ModFolderName>", id = "<component_id>" }` to reference another mod (`source = "CrosshairGenius"` for built-in components).
  - `base_properties` (optional): only include keys you want to change from their defaults:
    - All categories: `name` (default `""`), `color` (`{ a, r, g, b }` from `0` to `255`, default `UIHudSettings.color_tint_main_1` or the component's `default_base_properties.color`)
    - `crosshair`: `hide_on_special` (default `false`)
    - `hit_indicator`: `hit_display_mode` (`"any"`, `"show_matching"`, or `"hide_matching"`, default `"any"`) and `hit_match_types` (array of hit tag ids, default `{}`)
  - `properties` (optional): only include component property keys you want to change from their `default_value`.

## Complete Minimal Example

This example registers a spread-reactive 4-tick component and a preset that uses it.

```lua
local mod = get_mod("MyCrosshairPlugin")

local function make_tick_pass(style_id, width, height)
	return {
		pass_type = "rect",
		style_id = style_id,
		style = {
			horizontal_alignment = "center",
			vertical_alignment = "center",
			offset = { 0, 0, 1 },
			size = { width, height },
			color = { 255, 255, 255, 255 },
		},
	}
end

local simple_cross_component = {
	id = "simple_cross",
	display_name = "Simple Cross",
	property_definitions = {
		{
			id = "length",
			display_name = "Length",
			type = "number",
			default_value = 8,
			range = { 2, 32 },
			step_size_value = 1,
			decimals_number = 0,
		},
		{
			id = "thickness",
			display_name = "Thickness",
			type = "number",
			default_value = 2,
			range = { 1, 8 },
			step_size_value = 1,
			decimals_number = 0,
		},
		{
			id = "gap",
			display_name = "Gap",
			type = "number",
			default_value = 6,
			range = { 0, 40 },
			step_size_value = 1,
			decimals_number = 0,
		},
	},
	pass_template = {
		make_tick_pass("top", 2, 8),
		make_tick_pass("bottom", 2, 8),
		make_tick_pass("left", 8, 2),
		make_tick_pass("right", 8, 2),
	},
	update = function (instance, widget, properties, context)
		local style = widget.style
		local ids = instance.style_ids
		local length = properties.length
		local thickness = properties.thickness
		local spread = context.spread
		local offset_x = properties.gap + length * 0.5 + (spread and spread.yaw or 0) * 10
		local offset_y = properties.gap + length * 0.5 + (spread and spread.pitch or 0) * 10

		local top = style[ids.top]
		local bottom = style[ids.bottom]
		local left = style[ids.left]
		local right = style[ids.right]

		top.size[1], top.size[2] = thickness, length
		top.offset[2] = -offset_y

		bottom.size[1], bottom.size[2] = thickness, length
		bottom.offset[2] = offset_y

		left.size[1], left.size[2] = length, thickness
		left.offset[1] = -offset_x

		right.size[1], right.size[2] = length, thickness
		right.offset[1] = offset_x
	end,
}

local simple_cross_preset = {
	id = "simple_cross_preset",
	display_name = "Simple Cross Preset",
	categories = {
		crosshair = {
			components = {
				{
					component = {
						id = "simple_cross",
					},
					base_properties = {
						hide_on_special = true,
					},
					properties = {
						length = 10,
						gap = 8,
					},
				},
			},
		},
	},
}

mod.on_all_mods_loaded = function ()
	local CrosshairGenius = get_mod("CrosshairGenius")

	if not CrosshairGenius then
		return
	end

	CrosshairGenius:register_component(simple_cross_component)
	CrosshairGenius:register_crosshair(simple_cross_preset)
end
```
