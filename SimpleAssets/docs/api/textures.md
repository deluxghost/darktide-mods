# Textures

## `load_texture`

```lua
local promise = SimpleAssets.load_texture(asset_path)
```

`load_texture` supports PNG, JPEG, and DDS files identified by their file signatures. For compiled `.texture` engine resources, use [Custom Assets](https://www.nexusmods.com/warhammer40kdarktide/mods/1200) instead.

Success resolves with:

```lua
{
	is_ok = true,
	url = string,
	texture = userdata,
	width = number,
	height = number,
}
```

An image failure rejects with:

```lua
{
	is_ok = false,
	url = string,
}
```

File-header inspection, file-read, and unsupported-format failures reject with a table containing `is_ok = false` and `error`.

```lua
SimpleAssets.load_texture("ui/icon.png"):next(function(result)
	mod.icon_texture = result.texture
end)
```

## `load_textures`

```lua
local promise = SimpleAssets.load_textures(asset_paths)
```

`asset_paths` must be a dense array. Inputs that normalize to the same virtual asset path are duplicates and cause an error before any loading starts.

The outer Promise resolves after every item settles. The result is keyed by each original input path, and each value is the exact success or failure table from the corresponding `load_texture` call:

```lua
SimpleAssets.load_textures({
	"ui/icon.png",
	"ui/frame.png",
}):next(function(results)
	local icon = results["ui/icon.png"]

	if icon.is_ok then
		mod.icon_texture = icon.texture
	end
end)
```

An item failure does not reject the outer Promise.

## `load_textures_from_dir`

```lua
local promise = SimpleAssets.load_textures_from_dir(asset_dir_path, recursive)
```

An empty directory path selects the calling mod's `assets` directory. Subdirectories are included only when `recursive` is `true`.

The directory scan includes files with a PNG, JPEG, or DDS signature. Files in unsupported formats are not included.

The result is keyed by paths relative to `asset_dir_path`, and each value is the corresponding item result table. Item failures are stored in the result map. A directory enumeration or candidate-file inspection failure rejects the outer Promise.
