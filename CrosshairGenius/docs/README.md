# Crosshair Genius Plugin Guide

Crosshair Genius lets other mods register custom crosshair components and read-only crosshair presets. Players can use your components in the editor and duplicate your presets.

Your plugin source name is detected automatically from your script path (`/mods/<YourModName>/scripts/`), so call the registration methods directly from your own mod files.

## Registering a Component

```lua
local ok = CrosshairGenius:register_component(definition)
```

| Field | Required | Description |
| --- | --- | --- |
| `id` | Yes | Unique non-empty string within your mod. Combined with your mod folder name to form `<ModFolderName>:<id>`. |
| `display_name` | Yes | Name shown in the editor and component picker. |
| `pass_template` | Yes | Array of Darktide `UIWidget` passes. Give a unique `style_id` to every pass that changes color or geometry. |
| `property_definitions` | No | Array of editable properties shown in the editor. Defaults to `{}`. |
| `default_base_properties` | No | Overrides default values for shared [Base Properties](#base-properties). Cannot set `name`. |
| `update(instance, widget, properties, context)` | No | Called every frame to update size, offset, UV, or visibility. |
| `set_color(instance, widget, color)` | No | Applies the initial color or a rule color override (`{ a, r, g, b }`, `0` to `255`). If omitted, Crosshair Genius tints every pass with a `style_id` and a `color` or `text_color` style field. Original `pass_template` colors are restored before each color update. |
| `packages` | No | Array of Darktide package names needed by your textures. Loaded automatically. The component stays hidden until ready. |

### Writing `pass_template` and `update`

- Crosshair Genius prefixes every `style_id` per component instance so copies never collide. Always read and write pass styles through `widget.style[instance.style_ids.<your_style_id>]`.
- `properties` contains the current values defined in `property_definitions`.
- Category visibility and hitmarker fade opacity are managed automatically, so most components only read `context.spread` or `context.metric`.

### `context` Reference

`context` provides live HUD state in missions and simulated values in the editor.

#### `context.spread`

Current weapon spread. When the category has `enable_spread = false`, `yaw`, `pitch`, `raw_yaw`, and `raw_pitch` are automatically set to `0`.

| Field | Type | Description |
| --- | --- | --- |
| `yaw` | `number` | Scaled horizontal spread angle in degrees. |
| `pitch` | `number` | Scaled vertical spread angle in degrees. |
| `raw_yaw` | `number` | Unscaled horizontal spread angle before weapon multipliers. |
| `raw_pitch` | `number` | Unscaled vertical spread angle before weapon multipliers. |
| `scalar` | `number` | Weapon crosshair spread multiplier (usually `1`). |
| `scalar_horizontal` | `number` | Horizontal weapon spread multiplier (usually `1`). |
| `scalar_vertical` | `number` | Vertical weapon spread multiplier (usually `1`). |

#### `context.metric`

Per-instance bound metric table, or `nil` when the component is unbound (`"none"`) or the active equipment does not support the bound metric.

| Field | Type | Description |
| --- | --- | --- |
| `value` | `number` | Current metric value. |
| `min` | `number` | Minimum value of the metric range. |
| `max` | `number` | Maximum value of the metric range. |
| `interval` | `number \| nil` | Positive step size for discrete metrics, or `nil` for continuous metrics. |

#### `context.special_indicator`

Current weapon special state.

| Field | Type | Description |
| --- | --- | --- |
| `weapon_special_active` | `boolean` | `true` while the weapon special is active and not suppressed (for example by a flashlight). |
| `active` | `boolean` | Active state in both HUD and editor preview. |
| `draw` | `boolean` | `true` when the HUD is allowed to draw the special indicator. |

#### `context.hit_indicator`

Latest hitmarker state.

| Field | Type | Description |
| --- | --- | --- |
| `progress` | `number` | Fades from `1` on hit down to `0` as the hitmarker disappears. |
| `draw` | `boolean` | `true` when hit indicators are enabled. |
| `weakspot` | `boolean` | `true` if the hit struck a weakspot. |
| `critical` | `boolean` | `true` if the hit was a critical strike. |
| `backstab` | `boolean` | `true` if the hit was a backstab. |
| `did_damage` | `boolean` | `true` if the hit dealt damage. |
| `attack_result` | `string \| nil` | Darktide `AttackSettings.attack_results` value (e.g. `"damaged"`, `"died"`, `"blocked"`). |
| `damage_efficiency` | `string \| nil` | Darktide `AttackSettings.damage_efficiencies` value (e.g. `"full"`, `"reduced"`). |

### Property Definitions

Each entry in `property_definitions` uses these fields:

- `id` (required): unique key inside `properties`.
- `display_name` (required): label shown in the editor.
- `type` (required): one of the types below.
- `default_value` (required): initial value matching `type`.
- `visibility_function(values)` (optional): returns `true` or `false` based on other property values on the same component.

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

Only `id` and `display_name` (plus `categories` for its components) are required. Omitted fields automatically fall back to their defaults so future updates will not break existing plugins.

### Preset Structure

- `categories` (optional): table keyed by category ID. Omit unused categories.
  - `crosshair`
  - `special_indicator`
  - `hit_indicator`
- Per category:
  - `properties` (optional): category settings. Currently supports `enable_spread` (default `true`).
  - `components` (optional): array of component instances (default `{}`).
- Per component instance:
  - `component`: `{ id = "<component_id>" }` for your own mod, or `{ source = "<ModFolderName>", id = "<component_id>" }` for another mod (`source = "CrosshairGenius"` for built-in components).
  - `base_properties` (optional): overrides for [Base Properties](#base-properties). Only include keys you want to change.
  - `properties` (optional): overrides for the component's own `property_definitions`. Only include keys you want to change.

## Base Properties

Shared across component `default_base_properties` and preset `base_properties`. When omitted in a preset, each key resolves in order: component `default_base_properties`, then the framework default.

| Scope | Key | Type | Framework Default | Description |
| --- | --- | --- | --- | --- |
| All | `name` | `string` | `""` | Instance label. Cannot be set in `default_base_properties`. |
| All | `color` | `{ a, r, g, b }` | `UIHudSettings.color_tint_main_1` | Initial tint (`0` to `255` per channel). |
| `crosshair` | `metric` | `string` | `"none"` | Metric bound to `context.metric`. See [Metric IDs](#metric-ids). |
| `crosshair` | `hide_on_special` | `boolean` | `false` | Hide while the special indicator is active. |
| `hit_indicator` | `hit_display_mode` | `string` | `"any"` | Filter mode for hit events. See [Hit Display Modes](#hit-display-modes). |
| `hit_indicator` | `hit_match_types` | `string[]` | `{}` | Hit tag IDs matched by `hit_display_mode`. See [Hit Tag IDs](#hit-tag-ids). |

### Metric IDs

- `"none"`: unbound (`context.metric` is `nil`)
- `"charge"`: weapon charge / heavy attack windup
- `"peril"`: Psyker warp peril
- `"overheat"`: weapon heat
- `"special_charges"`: weapon special charges
- `"ammo_clip"`: current magazine ammo
- `"ammo_total"`: total ammo (clip + reserve)

### Hit Display Modes

- `"any"`: show on any hit
- `"show_matching"`: show only when the hit has a tag in `hit_match_types`
- `"hide_matching"`: hide when the hit has a tag in `hit_match_types`

### Hit Tag IDs

- `"normal"`
- `"reduced"`
- `"blocked"`
- `"weakspot"`
- `"critical"`
- `"backstab"`
- `"kill"`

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
