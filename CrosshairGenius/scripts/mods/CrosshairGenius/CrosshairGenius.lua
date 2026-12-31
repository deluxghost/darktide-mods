local mod = get_mod("CrosshairGenius")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local WwiseGameSyncSettings = require("scripts/settings/wwise_game_sync/wwise_game_sync_settings")

local INTERNAL_SOURCE = "CrosshairGenius"
local PACKAGE_REFERENCE = "CrosshairGenius"
local HUD_CROSSHAIR_PACKAGE = "packages/ui/hud/crosshair/crosshair"
local MAIN_MENU_PACKAGE = "packages/ui/views/main_menu_view/main_menu_view"
local MISSION_BOARD_PACKAGE = "packages/ui/views/mission_board_view/mission_board_view"
local OPTIONS_VIEW_PACKAGE = "packages/ui/views/options_view/options_view"

local loaded_modules = {}

mod.load_module = function (relative_path)
	local module = loaded_modules[relative_path]

	if module == nil then
		module = mod:io_dofile("CrosshairGenius/scripts/mods/CrosshairGenius/" .. relative_path)
		loaded_modules[relative_path] = module
	end

	return module
end

mod.utils = mod.load_module("common/utils")
mod.metrics = mod.load_module("model/metrics")
mod.component_categories = mod.load_module("model/component_categories")
mod.component_properties = mod.load_module("model/component_properties")

local Migrations = mod.load_module("common/migrations")
local ComponentRegistry = mod.load_module("model/component_registry")
local CrosshairValidator = mod.load_module("model/crosshair_validator")
local CrosshairDocument = mod.load_module("model/crosshair_document")
local CrosshairCatalog = mod.load_module("model/crosshair_catalog")
local RuleStore = mod.load_module("rules/rule_store")
local RuleEvaluator = mod.load_module("rules/rule_evaluator")

mod.component_registry = ComponentRegistry:new()
mod.crosshair_catalog = CrosshairCatalog:new(CrosshairDocument, mod.component_registry, CrosshairValidator)
mod.hit_indicator_presentation = mod.load_module("render/hit_indicator_presentation")
mod.crosshair_decision_class = mod.load_module("render/crosshair_decision")
mod.crosshair_renderer_class = mod.load_module("render/crosshair_renderer")
mod.runtime_context = mod.load_module("runtime/runtime_context")
mod.game_catalog = mod.load_module("runtime/game_catalog")
mod.rule_conditions = mod.load_module("rules/rule_conditions")
mod.rule_actions = mod.load_module("rules/rule_actions")
mod.builtin_rules = mod.load_module("rules/builtin_rules")
mod.rule_store = RuleStore:new(mod.rule_conditions, mod.rule_actions)
mod.rule_evaluator = RuleEvaluator:new(mod.crosshair_catalog, mod.rule_conditions, mod.rule_actions, mod.builtin_rules, mod.rule_store)

local requested_packages = {}
local loaded_package_ids = {}

local function load_package_if_ready(package_name)
	local package_manager = Managers and Managers.package

	if not package_manager or loaded_package_ids[package_name] ~= nil then
		return
	end

	loaded_package_ids[package_name] = package_manager:load(package_name, PACKAGE_REFERENCE, nil, true)
end

local function release_all_loaded_packages()
	local package_manager = Managers and Managers.package

	for package_name, load_id in pairs(loaded_package_ids) do
		if package_manager and load_id ~= nil then
			pcall(package_manager.release, package_manager, load_id)
		end

		loaded_package_ids[package_name] = nil
	end
end

mod.are_packages_loaded = function (packages)
	if type(packages) ~= "table" or #packages == 0 then
		return true
	end

	local package_manager = Managers and Managers.package

	if not package_manager then
		return false
	end

	for i = 1, #packages do
		if not package_manager:has_loaded(packages[i]) then
			return false
		end
	end

	return true
end

local function ensure_component_packages(definition)
	local packages = type(definition) == "table" and definition.packages

	if type(packages) ~= "table" then
		return
	end

	for i = 1, #packages do
		local package_name = packages[i]

		requested_packages[package_name] = true
		load_package_if_ready(package_name)
	end
end

local function load_all_requested_packages()
	for package_name in pairs(requested_packages) do
		load_package_if_ready(package_name)
	end
end

local function register_component(source, definition)
	local registered, error_message = mod.component_registry:register(source, definition)

	if registered then
		ensure_component_packages(definition)
		mod.crosshair_catalog:refresh_after_component_registration()
	end

	return registered, error_message
end

local function register_crosshair(source, definition)
	return mod.crosshair_catalog:register(source, definition)
end

mod.register_component = function (self, definition)
	local registered, error_message = register_component(mod.utils.registration_source(), definition)

	if not registered then
		self:error("%s", tostring(error_message))
	end

	return registered
end

mod.register_crosshair = function (self, definition)
	local document, error_message = register_crosshair(mod.utils.registration_source(), definition)

	if not document then
		self:error("%s", tostring(error_message))
	end

	return document
end

local builtin_components = {
	mod.load_module("components/dot"),
	mod.load_module("components/chevron"),
	mod.load_module("components/cross"),
	mod.load_module("components/x_cross"),
	mod.load_module("components/assault"),
	mod.load_module("components/spray_n_pray"),
	mod.load_module("components/shotgun"),
	mod.load_module("components/x_shotgun"),
	mod.load_module("components/shotgun_wide"),
	mod.load_module("components/flamer"),
	mod.load_module("components/bfg"),
	mod.load_module("components/projectile_drop"),
	mod.load_module("components/charge_up"),
	mod.load_module("components/weapon_special"),
	mod.load_module("components/hitmarker"),
	mod.load_module("components/hitmarker_weakspot"),
}

for i = 1, #builtin_components do
	local registered, error_message = register_component(INTERNAL_SOURCE, builtin_components[i])

	if not registered then
		error(error_message)
	end
end

local builtin_crosshairs = {
	mod.load_module("crosshairs/none"),
	mod.load_module("crosshairs/ironsight"),
	mod.load_module("crosshairs/dot"),
	mod.load_module("crosshairs/larger_dot"),
	mod.load_module("crosshairs/chevron"),
	mod.load_module("crosshairs/circle"),
	mod.load_module("crosshairs/cross"),
	mod.load_module("crosshairs/small_cross_no_spread"),
	mod.load_module("crosshairs/t_shape"),
	mod.load_module("crosshairs/assault"),
	mod.load_module("crosshairs/spray_n_pray"),
	mod.load_module("crosshairs/shotgun"),
	mod.load_module("crosshairs/shotgun_wide"),
	mod.load_module("crosshairs/flamer"),
	mod.load_module("crosshairs/bfg"),
	mod.load_module("crosshairs/projectile_drop"),
	mod.load_module("crosshairs/charge_up"),
	mod.load_module("crosshairs/charge_up_ads"),
}
local default_crosshair_document

for i = 1, #builtin_crosshairs do
	local crosshair = builtin_crosshairs[i]
	local document, error_message = register_crosshair(INTERNAL_SOURCE, crosshair)

	if not document then
		error(error_message)
	end
	if not document:is_valid() then
		error(string.format("Built-in crosshair `%s` is invalid: %s", crosshair.id, table.concat(document:validation().errors, " ")))
	end
	if crosshair.id == "cross" then
		default_crosshair_document = document
	end
end

mod.default_crosshair_document = default_crosshair_document
Migrations.run()
mod.crosshair_catalog:collect_users()
mod.rule_store:load()

local crosshair_template = mod.load_module("render/crosshair_template")
local CROSSHAIR_GENIUS_START_VIEW_NAME = "crosshair_genius_start_view"
local CROSSHAIR_GENIUS_EDITOR_VIEW_NAME = "crosshair_genius_editor_view"
local CROSSHAIR_GENIUS_RULES_VIEW_NAME = "crosshair_genius_rules_view"
local MOD_VIEW_NAMES = {
	CROSSHAIR_GENIUS_EDITOR_VIEW_NAME,
	CROSSHAIR_GENIUS_RULES_VIEW_NAME,
	CROSSHAIR_GENIUS_START_VIEW_NAME,
}

local function register_view(view_name, path, class_name, packages)
	mod:add_require_path(path)
	mod:register_view({
		view_name = view_name,
		view_settings = {
			init_view_function = function ()
				return true
			end,
			state_bound = true,
			path = path,
			class = class_name,
			package = packages,
			disable_game_world = false,
			load_always = true,
			load_in_hub = true,
			game_world_blur = 1.1,
			enter_sound_events = {
				UISoundEvents.system_menu_enter,
			},
			exit_sound_events = {
				UISoundEvents.system_menu_exit,
			},
			wwise_states = {
				options = WwiseGameSyncSettings.state_groups.options.ingame_menu,
			},
		},
		view_transitions = {},
		view_options = {
			close_all = false,
			close_previous = false,
			close_transition_time = nil,
			transition_time = nil,
		},
	})
end

register_view(
	CROSSHAIR_GENIUS_START_VIEW_NAME,
	"CrosshairGenius/scripts/mods/CrosshairGenius/views/crosshair_genius_start_view/crosshair_genius_start_view",
	"CrosshairGeniusStartView",
	{
		HUD_CROSSHAIR_PACKAGE,
		MISSION_BOARD_PACKAGE,
	}
)
register_view(
	CROSSHAIR_GENIUS_EDITOR_VIEW_NAME,
	"CrosshairGenius/scripts/mods/CrosshairGenius/views/crosshair_genius_editor_view/crosshair_genius_editor_view",
	"CrosshairGeniusEditorView",
	{
		HUD_CROSSHAIR_PACKAGE,
		MISSION_BOARD_PACKAGE,
		MAIN_MENU_PACKAGE,
		OPTIONS_VIEW_PACKAGE,
	}
)
register_view(
	CROSSHAIR_GENIUS_RULES_VIEW_NAME,
	"CrosshairGenius/scripts/mods/CrosshairGenius/views/crosshair_genius_rules_view/crosshair_genius_rules_view",
	"CrosshairGeniusRulesView",
	{
		HUD_CROSSHAIR_PACKAGE,
		MISSION_BOARD_PACKAGE,
		MAIN_MENU_PACKAGE,
	}
)

local function open_crosshair_genius_start_view()
	load_all_requested_packages()

	if not Managers.ui:view_instance(CROSSHAIR_GENIUS_START_VIEW_NAME) then
		Managers.ui:open_view(
			CROSSHAIR_GENIUS_START_VIEW_NAME,
			nil,
			nil,
			nil,
			nil,
			{}
		)
	end
end

mod.open_start_view = open_crosshair_genius_start_view

mod.keybind_open_start_view = function ()
	local ui_manager = Managers and Managers.ui

	if not ui_manager or ui_manager:chat_using_input() or ui_manager:has_active_view() or ui_manager:handling_popups() then
		return
	end

	mod.open_start_view()
end

mod:command("crosshairgenius", mod:localize("cmd_open_workbench"), mod.open_start_view)

mod.on_all_mods_loaded = function ()
	load_all_requested_packages()

	if get_mod("crosshair_remap") then
		mod:error("%s", mod:localize("crosshair_genius_incompatible_crosshair_remap"))
	end
end

local active_hud_crosshairs = setmetatable({}, { __mode = "k" })

local function register_hud_crosshair_template(hud_element)
	if not hud_element or not hud_element._crosshair_templates or not hud_element._crosshair_widget_definitions then
		return
	end

	active_hud_crosshairs[hud_element] = true

	if hud_element._crosshair_templates[crosshair_template.name] ~= crosshair_template then
		-- Clear widgets cached by a previous mod instance after reload.
		crosshair_template.destroy_cached_widgets(hud_element, hud_element._crosshair_genius_ui_renderer)
		hud_element._crosshair_templates[crosshair_template.name] = crosshair_template
		hud_element._crosshair_widget_definitions[crosshair_template.name] = crosshair_template:create_widget_defintion("pivot")

		if hud_element._crosshair_type == crosshair_template.name then
			hud_element._crosshair_type = nil
			hud_element._widget = nil
			if hud_element._widgets_by_name then
				hud_element._widgets_by_name[crosshair_template.name] = nil
			end
		end
	end
end

local function close_open_mod_views()
	local ui_manager = Managers and Managers.ui

	if not ui_manager then
		return
	end

	for i = 1, #MOD_VIEW_NAMES do
		local view_name = MOD_VIEW_NAMES[i]

		if ui_manager:view_active(view_name) then
			ui_manager:close_view(view_name)
		end
	end
end

local function cleanup_active_hud_crosshairs()
	for hud_element in pairs(active_hud_crosshairs) do
		crosshair_template.destroy_cached_widgets(hud_element, hud_element._crosshair_genius_ui_renderer)

		if hud_element._crosshair_type == crosshair_template.name then
			hud_element._crosshair_type = nil
			hud_element._widget = nil
			if hud_element._widgets_by_name then
				hud_element._widgets_by_name[crosshair_template.name] = nil
			end
		end
		if hud_element._crosshair_templates then
			hud_element._crosshair_templates[crosshair_template.name] = nil
		end
		if hud_element._crosshair_widget_definitions then
			hud_element._crosshair_widget_definitions[crosshair_template.name] = nil
		end

		hud_element._crosshair_genius_ui_renderer = nil
		active_hud_crosshairs[hud_element] = nil
	end
end

mod.on_enabled = function ()
	load_all_requested_packages()
end

mod.on_disabled = function ()
	close_open_mod_views()
	cleanup_active_hud_crosshairs()
end

mod.on_unload = function ()
	close_open_mod_views()
	cleanup_active_hud_crosshairs()
	release_all_loaded_packages()
end

mod:hook(
	"HudElementCrosshair",
	"_get_current_crosshair_type",
	function (func, self, crosshair_settings)
		register_hud_crosshair_template(self)

		local native_crosshair_type = func(self, crosshair_settings)
		local context = self._crosshair_genius_context
		local decision = self._crosshair_genius_decision

		if not context then
			context = mod.runtime_context.create()
			self._crosshair_genius_context = context
		end
		if not decision then
			decision = mod.crosshair_decision_class:new()
			self._crosshair_genius_decision = decision
		end

		mod.runtime_context.begin_decision_frame(context, self, crosshair_settings, native_crosshair_type)
		mod.rule_evaluator:evaluate(context, decision)

		if decision:passthrough() or not decision:document() then
			return native_crosshair_type
		end

		return crosshair_template.name
	end
)

mod:hook_safe("HudElementCrosshair", "init", function (self)
	register_hud_crosshair_template(self)
end)

mod:hook_safe("HudElementCrosshair", "destroy", function (self, ui_renderer)
	crosshair_template.destroy_cached_widgets(self, ui_renderer)
	self._crosshair_genius_ui_renderer = nil
	active_hud_crosshairs[self] = nil
end)

mod:hook_safe(
	"ActionSweep",
	"_do_damage_to_unit",
	function (self, damage_profile, hit_unit, _hit_actor, hit_position)
		if self._is_local_unit and self._unit_data_extension and not self._unit_data_extension.is_resimulating then
			mod.runtime_context.record_local_melee_hit(hit_unit, self._player_unit, hit_position, damage_profile)
		end
	end
)

mod:hook_safe(
	"AttackReportManager",
	"_process_attack_result",
	function (_self, buffer_data)
		if type(buffer_data) ~= "table" then
			return
		end

		local hit_pos = buffer_data.hit_world_position and buffer_data.hit_world_position:unbox()

		mod.runtime_context.on_attack_result(
			buffer_data.attacked_unit,
			buffer_data.attacking_unit,
			buffer_data.attack_type,
			buffer_data.damage_profile,
			hit_pos
		)
	end
)
