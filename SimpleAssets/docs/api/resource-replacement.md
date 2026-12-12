# Resource Replacement

Replacement functions load a source asset and then replace future engine lookups of a target resource:

```lua
SimpleAssets.replace_font(target_resource_path, source_asset_path)
SimpleAssets.replace_mouse_cursor(target_resource_path, source_asset_path, hotspot_x, hotspot_y)
SimpleAssets.replace_slug_album(target_resource_path, source_asset_path)
SimpleAssets.replace_video(target_resource_path, source_asset_path)
```

For replacing compiled engine resources such as `.texture`, `.material`, `.particles`, `.unit`, and `.animation`, use [Custom Assets](https://www.nexusmods.com/warhammer40kdarktide/mods/1200) instead.

The target and source must represent the same resource type. Target paths use that type's compiled engine resource extension, while source paths use the corresponding loading format. For `replace_video`, both paths must end in `.ivf` or both must end in `.bk2`. For `replace_mouse_cursor`, the target ends in `.mouse_cursor` and the source ends in `.png`. `replace_font` replaces a Slug font resource; it does not accept or register a `font_type` UI alias.

Success resolves with:

```lua
{
	is_ok = true,
	target_resource_name = string,
	source_resource_name = string,
}
```

Failure rejects with:

```lua
{
	is_ok = false,
	target_resource_name = string,
	source_resource_name = string,
	error = any,
}
```

The replacement may be registered after the target resource has already loaded. Once the Promise resolves, later resource lookups use the source resource. Calling the same replacement function again for the same target updates later lookups to the new source.

Objects that already acquired the target resource are not rebuilt. For example, `replace_video` affects video players created after its Promise resolves, it does not change a player that is already active.

```lua
SimpleAssets.replace_video(
	"content/videos/example_target.ivf",
	"videos/example_source.ivf"
):next(function(result)
	UIRenderer.create_video_player(ui_renderer, "example", nil, result.target_resource_name, true)
end)
```
