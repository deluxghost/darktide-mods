local mod = get_mod("CrosshairGenius")

mod:add_global_localize_strings({
	loc_cg_legend_add_component = {
		en = "Add Component",
		["zh-cn"] = "添加组件",
	},
	loc_cg_legend_delete_component = {
		en = "Delete Component",
		["zh-cn"] = "删除组件",
	},
	loc_cg_legend_cycle_preview_bg = {
		en = "Preview Background",
		["zh-cn"] = "切换预览背景",
	},
	loc_cg_legend_filter = {
		en = "Filter",
		["zh-cn"] = "筛选",
	},
	loc_cg_legend_new_rule = {
		en = "New Rule",
		["zh-cn"] = "新建规则",
	},
	loc_cg_legend_add_condition = {
		en = "Add Condition",
		["zh-cn"] = "添加条件",
	},
	loc_cg_legend_delete_condition = {
		en = "Delete Condition",
		["zh-cn"] = "删除条件",
	},
	loc_cg_legend_add_action = {
		en = "Add Action",
		["zh-cn"] = "添加动作",
	},
	loc_cg_legend_delete_action = {
		en = "Delete Action",
		["zh-cn"] = "删除动作",
	},
	loc_cg_legend_enable_rule = {
		en = "Enable",
		["zh-cn"] = "启用",
	},
	loc_cg_legend_disable_rule = {
		en = "Disable",
		["zh-cn"] = "禁用",
	},
	loc_cg_legend_move_up = {
		en = "Move Up",
		["zh-cn"] = "上移",
	},
	loc_cg_legend_move_down = {
		en = "Move Down",
		["zh-cn"] = "下移",
	},
	loc_cg_legend_delete_rule = {
		en = "Delete",
		["zh-cn"] = "删除",
	},
	loc_cg_legend_show_builtin_rules = {
		en = "Show Built-in Rules",
		["zh-cn"] = "显示内置规则",
	},
	loc_cg_legend_hide_builtin_rules = {
		en = "Hide Built-in Rules",
		["zh-cn"] = "隐藏内置规则",
	},
})

return {
	mod_name = {
		en = "Crosshair Genius",
		["zh-cn"] = "准星专家",
	},
	mod_description = {
		en = "A custom crosshair manager with a visual editor and automatic rule-based switching.",
		["zh-cn"] = "自定义准星管理器，支持可视化编辑准星并按规则自动切换。",
	},
	open_workbench = {
		en = "Crosshair Workbench",
		["zh-cn"] = "准星工作台",
	},
	open = {
		en = "Open",
		["zh-cn"] = "打开",
	},
	open_workbench_keybind = {
		en = "Crosshair Workbench Keybind",
		["zh-cn"] = "准星工作台快捷键",
	},
	open_workbench_keybind_description = {
		en = "Crosshair Workbench can also be opened with the \"/crosshairgenius\" command.",
		["zh-cn"] = "准星工作台也可以通过“/crosshairgenius”命令打开。",
	},
	cmd_open_workbench = {
		en = "Open the Crosshair Genius workbench.",
		["zh-cn"] = "打开准星专家工作台。",
	},
	crosshair_genius_incompatible_crosshair_remap = {
		en = "Crosshair Genius is incompatible with Crosshair Remap. Please uninstall Crosshair Remap.",
		["zh-cn"] = "Crosshair Genius 不兼容 Crosshair Remap，请卸载 Crosshair Remap。",
	},

	crosshair_genius_create_crosshair = {
		en = "Create New Crosshair",
		["zh-cn"] = "创建新准星",
	},
	crosshair_genius_manage_crosshairs = {
		en = "Manage Crosshairs",
		["zh-cn"] = "管理准星",
	},
	crosshair_genius_component_library = {
		en = "Component Library",
		["zh-cn"] = "组件库",
	},
	crosshair_genius_crosshair_rules = {
		en = "Crosshair Rules",
		["zh-cn"] = "准星规则",
	},
	crosshair_genius_picker_add_component = {
		en = "Add Component",
		["zh-cn"] = "添加组件",
	},
	crosshair_genius_picker_select_crosshair = {
		en = "Select Crosshair",
		["zh-cn"] = "选择准星",
	},

	crosshair_genius_confirm = {
		en = "Confirm",
		["zh-cn"] = "确认",
	},
	crosshair_genius_cancel = {
		en = "Cancel",
		["zh-cn"] = "取消",
	},
	crosshair_genius_back = {
		en = "Back",
		["zh-cn"] = "返回",
	},
	crosshair_genius_add = {
		en = "Add",
		["zh-cn"] = "添加",
	},
	crosshair_genius_select = {
		en = "Select",
		["zh-cn"] = "选择",
	},
	crosshair_genius_edit = {
		en = "Edit",
		["zh-cn"] = "编辑",
	},
	crosshair_genius_clone = {
		en = "Duplicate",
		["zh-cn"] = "创建副本",
	},
	crosshair_genius_delete = {
		en = "Delete",
		["zh-cn"] = "删除",
	},
	crosshair_genius_col_name = {
		en = "Name",
		["zh-cn"] = "名称",
	},
	crosshair_genius_col_source = {
		en = "Source",
		["zh-cn"] = "来源",
	},
	crosshair_genius_source_builtin = {
		en = "Built-in",
		["zh-cn"] = "内置",
	},
	crosshair_genius_source_user = {
		en = "User",
		["zh-cn"] = "用户",
	},
	crosshair_genius_status_invalid = {
		en = "Invalid",
		["zh-cn"] = "失效",
	},
	crosshair_genius_status_damaged = {
		en = "Damaged",
		["zh-cn"] = "损坏",
	},

	crosshair_genius_multi_all = {
		en = "All",
		["zh-cn"] = "全部",
	},
	crosshair_genius_multi_any = {
		en = "Any",
		["zh-cn"] = "任意",
	},
	crosshair_genius_multi_none_selected = {
		en = "None",
		["zh-cn"] = "未选择",
	},
	crosshair_genius_multi_selected_count = {
		en = "%d selected",
		["zh-cn"] = "已选 %d 项",
	},

	crosshair_genius_save_failed = {
		en = "Failed to save the crosshair.",
		["zh-cn"] = "准星保存失败。",
	},
	crosshair_genius_delete_failed = {
		en = "Failed to delete the crosshair.",
		["zh-cn"] = "删除准星失败。",
	},
	crosshair_genius_rules_damaged = {
		en = "The rules file is damaged, incompatible, or unreadable. Rule editing is disabled.",
		["zh-cn"] = "规则文件损坏、版本不兼容或无法读取，已禁用规则编辑。",
	},
	crosshair_genius_rules_save_failed = {
		en = "Failed to save rules.",
		["zh-cn"] = "规则保存失败。",
	},

	crosshair_genius_confirm_delete_component_title = {
		en = "Delete Component",
		["zh-cn"] = "删除组件",
	},
	crosshair_genius_confirm_delete_component_desc = {
		en = "Delete component \"%s\"?",
		["zh-cn"] = "确定删除组件「%s」吗？",
	},
	crosshair_genius_confirm_delete_rule_title = {
		en = "Delete Rule",
		["zh-cn"] = "删除规则",
	},
	crosshair_genius_confirm_delete_rule_desc = {
		en = "Delete this crosshair rule?",
		["zh-cn"] = "确定删除这条准星规则吗？",
	},
	crosshair_genius_confirm_delete_condition_title = {
		en = "Delete Condition",
		["zh-cn"] = "删除条件",
	},
	crosshair_genius_confirm_delete_condition_desc = {
		en = "Delete condition \"%s\"?",
		["zh-cn"] = "确定删除条件「%s」吗？",
	},
	crosshair_genius_confirm_delete_action_title = {
		en = "Delete Action",
		["zh-cn"] = "删除动作",
	},
	crosshair_genius_confirm_delete_action_desc = {
		en = "Delete action \"%s\"?",
		["zh-cn"] = "确定删除动作「%s」吗？",
	},

	crosshair_genius_crosshair_name = {
		en = "Crosshair Name",
		["zh-cn"] = "准星名称",
	},
	crosshair_genius_crosshair_name_placeholder = {
		en = "Enter a crosshair name",
		["zh-cn"] = "输入准星名称",
	},
	crosshair_genius_default_crosshair_name = {
		en = "New Crosshair",
		["zh-cn"] = "新准星",
	},
	crosshair_genius_copy_name_format = {
		en = "%s - Copy",
		["zh-cn"] = "%s - 副本",
	},

	crosshair_genius_crosshair_dot = {
		en = Localize("loc_setting_crosshair_type_override_dot"),
	},
	crosshair_genius_crosshair_cross = {
		en = "Cross",
		["zh-cn"] = "十字",
	},
	crosshair_genius_crosshair_assault = {
		en = Localize("loc_setting_crosshair_type_override_assault"),
	},
	crosshair_genius_crosshair_flamer = {
		en = "Flamer",
		["zh-cn"] = "喷火",
	},
	crosshair_genius_crosshair_shotgun = {
		en = Localize("loc_setting_crosshair_type_override_shotgun"),
	},
	crosshair_genius_crosshair_shotgun_wide = {
		en = "Wider " .. Localize("loc_setting_crosshair_type_override_shotgun"),
		["zh-cn"] = "宽" .. Localize("loc_setting_crosshair_type_override_shotgun"),
	},
	crosshair_genius_crosshair_ironsight = {
		en = "Ironsight",
		["zh-cn"] = "机瞄",
	},
	crosshair_genius_crosshair_spray_n_pray = {
		en = Localize("loc_setting_crosshair_type_override_spray_n_pray"),
	},
	crosshair_genius_crosshair_projectile_drop = {
		en = "Projectile Drop",
		["zh-cn"] = "弹道下坠",
	},
	crosshair_genius_crosshair_bfg = {
		en = Localize("loc_setting_crosshair_type_override_bfg"),
	},
	crosshair_genius_crosshair_charge_up = {
		en = "Charge Up",
		["zh-cn"] = "充能",
	},
	crosshair_genius_crosshair_charge_up_ads = {
		en = "Wider Charge Up ADS",
		["zh-cn"] = "宽充能机瞄",
	},
	crosshair_genius_crosshair_none = {
		en = "None (No Hitmarkers)",
		["zh-cn"] = "无准星（无命中提示）",
	},

	crosshair_genius_crosshair_circle = {
		en = "Circle",
		["zh-cn"] = "圆圈",
	},
	crosshair_genius_crosshair_chevron = {
		en = "Chevron",
		["zh-cn"] = "倒 V 形",
	},
	crosshair_genius_crosshair_larger_dot = {
		en = "Larger Dot",
		["zh-cn"] = "更大的点准星",
	},
	crosshair_genius_crosshair_t_shape = {
		en = "T Shape",
		["zh-cn"] = "T 形",
	},
	crosshair_genius_crosshair_small_cross_no_spread = {
		en = "Small Cross (No Spread)",
		["zh-cn"] = "小十字（无扩散）",
	},

	crosshair_genius_crosshair_root = {
		en = "Main Crosshair",
		["zh-cn"] = "准星主体",
	},
	crosshair_genius_special_indicator_root = {
		en = "Special Indicator",
		["zh-cn"] = "特殊指示器",
	},
	crosshair_genius_hit_indicator_root = {
		en = "Hit Indicator",
		["zh-cn"] = "命中指示器",
	},

	crosshair_genius_component_dot = {
		en = "Center Dot",
		["zh-cn"] = "中心点",
	},
	crosshair_genius_component_cross = {
		en = "Cross",
		["zh-cn"] = "十字",
	},
	crosshair_genius_component_x_cross = {
		en = "X-Cross",
		["zh-cn"] = "X 形",
	},
	crosshair_genius_component_assault = {
		en = Localize("loc_setting_crosshair_type_override_assault"),
	},
	crosshair_genius_component_flamer = {
		en = "Flamer",
		["zh-cn"] = "喷火",
	},
	crosshair_genius_component_shotgun = {
		en = Localize("loc_setting_crosshair_type_override_shotgun"),
	},
	crosshair_genius_component_x_shotgun = {
		en = "Diagonal " .. Localize("loc_setting_crosshair_type_override_shotgun"),
		["zh-cn"] = "斜向" .. Localize("loc_setting_crosshair_type_override_shotgun"),
	},
	crosshair_genius_component_shotgun_wide = {
		en = "Wider " .. Localize("loc_setting_crosshair_type_override_shotgun"),
		["zh-cn"] = "宽" .. Localize("loc_setting_crosshair_type_override_shotgun"),
	},
	crosshair_genius_component_spray_n_pray = {
		en = Localize("loc_setting_crosshair_type_override_spray_n_pray"),
	},
	crosshair_genius_component_projectile_drop = {
		en = "Projectile Drop",
		["zh-cn"] = "弹道下坠",
	},
	crosshair_genius_component_bfg = {
		en = Localize("loc_setting_crosshair_type_override_bfg"),
	},
	crosshair_genius_component_charge_up = {
		en = "Charge Up",
		["zh-cn"] = "充能",
	},
	crosshair_genius_component_chevron = {
		en = "Chevron",
		["zh-cn"] = "V 形",
	},

	crosshair_genius_component_weapon_special = {
		en = "Vanilla Special Indicator",
		["zh-cn"] = "原生特殊状态指示",
	},
	crosshair_genius_component_hitmarker = {
		en = "Vanilla Hit Indicator",
		["zh-cn"] = "原生命中指示",
	},
	crosshair_genius_component_hitmarker_weakspot = {
		en = "Vanilla Weakspot Hit Indicator",
		["zh-cn"] = "原生弱点命中指示",
	},

	crosshair_genius_components = {
		en = "Components",
		["zh-cn"] = "组件",
	},
	crosshair_genius_properties = {
		en = "Properties",
		["zh-cn"] = "属性",
	},
	crosshair_genius_state = {
		en = "Preview State",
		["zh-cn"] = "预览状态",
	},
	crosshair_genius_invalid_component = {
		en = "Invalid Component",
		["zh-cn"] = "失效组件",
	},

	crosshair_genius_property_instance_name = {
		en = "Name",
		["zh-cn"] = "名称",
	},
	crosshair_genius_property_initial_color = {
		en = "Initial Color",
		["zh-cn"] = "初始颜色",
	},
	crosshair_genius_property_unnamed_placeholder = {
		en = "(Unnamed)",
		["zh-cn"] = "(无名称)",
	},
	crosshair_genius_color_alpha = {
		en = "Alpha",
		["zh-cn"] = "透明度",
	},
	crosshair_genius_property_size = {
		en = "Size",
		["zh-cn"] = "尺寸",
	},
	crosshair_genius_property_element_width = {
		en = "Element Width",
		["zh-cn"] = "元素宽度",
	},
	crosshair_genius_property_element_length = {
		en = "Element Length",
		["zh-cn"] = "元素长度",
	},
	crosshair_genius_property_horizontal_distance = {
		en = "Horizontal Distance",
		["zh-cn"] = "水平距离",
	},
	crosshair_genius_property_vertical_distance = {
		en = "Vertical Distance",
		["zh-cn"] = "垂直距离",
	},
	crosshair_genius_property_center_distance = {
		en = "Center Distance",
		["zh-cn"] = "中心距离",
	},
	crosshair_genius_property_enable_spread = {
		en = "Enable Spread",
		["zh-cn"] = "启用扩散",
	},
	crosshair_genius_property_min_spread_distance = {
		en = "Min Spread Distance",
		["zh-cn"] = "最小扩散距离",
	},
	crosshair_genius_property_show_top = {
		en = "Show Top",
		["zh-cn"] = "显示顶部",
	},
	crosshair_genius_property_show_bottom = {
		en = "Show Bottom",
		["zh-cn"] = "显示底部",
	},
	crosshair_genius_property_show_left = {
		en = "Show Left",
		["zh-cn"] = "显示左侧",
	},
	crosshair_genius_property_show_right = {
		en = "Show Right",
		["zh-cn"] = "显示右侧",
	},
	crosshair_genius_property_show_top_left = {
		en = "Show Top-Left",
		["zh-cn"] = "显示左上",
	},
	crosshair_genius_property_show_top_right = {
		en = "Show Top-Right",
		["zh-cn"] = "显示右上",
	},
	crosshair_genius_property_show_bottom_left = {
		en = "Show Bottom-Left",
		["zh-cn"] = "显示左下",
	},
	crosshair_genius_property_show_bottom_right = {
		en = "Show Bottom-Right",
		["zh-cn"] = "显示右下",
	},
	crosshair_genius_property_direction = {
		en = "Direction",
		["zh-cn"] = "朝向",
	},
	crosshair_genius_direction_up = {
		en = "Up",
		["zh-cn"] = "向上",
	},
	crosshair_genius_direction_down = {
		en = "Down",
		["zh-cn"] = "向下",
	},
	crosshair_genius_property_show_center = {
		en = "Show Center",
		["zh-cn"] = "显示中央",
	},
	crosshair_genius_property_metric = {
		en = "Metric",
		["zh-cn"] = "绑定指标",
	},
	crosshair_genius_metric_unbound = {
		en = "Unbound",
		["zh-cn"] = "未绑定",
	},
	crosshair_genius_metric_override_none = {
		en = "No Data",
		["zh-cn"] = "无数据",
	},
	crosshair_genius_metric_display_as = {
		en = "Display As: %s",
		["zh-cn"] = "显示为：%s",
	},
	crosshair_genius_property_hide_on_special = {
		en = "Hide on Weapon Special",
		["zh-cn"] = "武器特殊状态时隐藏",
	},
	crosshair_genius_property_hit_display_mode = {
		en = "Hit Display Mode",
		["zh-cn"] = "命中显示模式",
	},
	crosshair_genius_property_hit_match_types = {
		en = "Matching Hit Types",
		["zh-cn"] = "匹配命中类型",
	},

	crosshair_genius_hit_display_mode_any = {
		en = "Any Hit",
		["zh-cn"] = "任意命中",
	},
	crosshair_genius_hit_display_mode_show_matching = {
		en = "Show When Matching",
		["zh-cn"] = "仅匹配时显示",
	},
	crosshair_genius_hit_display_mode_hide_matching = {
		en = "Hide When Matching",
		["zh-cn"] = "仅匹配时隐藏",
	},
	crosshair_genius_hit_type_normal = {
		en = "Normal",
		["zh-cn"] = "普通",
	},
	crosshair_genius_hit_type_reduced = {
		en = "Reduced",
		["zh-cn"] = "减伤",
	},
	crosshair_genius_hit_type_blocked = {
		en = "Negated",
		["zh-cn"] = "无效",
	},
	crosshair_genius_hit_type_weakspot = {
		en = "Weakspot",
		["zh-cn"] = "弱点",
	},
	crosshair_genius_hit_type_critical = {
		en = "Critical",
		["zh-cn"] = "暴击",
	},
	crosshair_genius_hit_type_backstab = {
		en = "Backstab",
		["zh-cn"] = "背刺",
	},
	crosshair_genius_hit_type_kill = {
		en = "Kill",
		["zh-cn"] = "击杀",
	},

	crosshair_genius_state_spread_yaw = {
		en = "Horizontal Spread",
		["zh-cn"] = "水平扩散",
	},
	crosshair_genius_state_spread_pitch = {
		en = "Vertical Spread",
		["zh-cn"] = "垂直扩散",
	},
	crosshair_genius_state_lock_spread = {
		en = "Lock Spread Axes",
		["zh-cn"] = "锁定水平与垂直扩散",
	},
	crosshair_genius_state_metric_value = {
		en = "Metric Value",
		["zh-cn"] = "指标值",
	},
	crosshair_genius_state_special_active = {
		en = "Weapon Special Active",
		["zh-cn"] = "武器特殊状态激活",
	},
	crosshair_genius_state_hit_active = {
		en = "Show Hit Indicator",
		["zh-cn"] = "显示命中指示器",
	},
	crosshair_genius_state_hit_result = {
		en = "Hit Result",
		["zh-cn"] = "命中结果",
	},
	crosshair_genius_state_hit_part = {
		en = "Hit Part",
		["zh-cn"] = "命中部位",
	},

	crosshair_genius_filter_no_matches = {
		en = "No Matching Rules",
		["zh-cn"] = "没有匹配的规则",
	},
	crosshair_genius_filter_clear_all = {
		en = "Clear All Filters",
		["zh-cn"] = "清除全部筛选",
	},
	crosshair_genius_filter_clear = {
		en = "Clear Selection",
		["zh-cn"] = "清除选择",
	},
	crosshair_genius_filter_unset = {
		en = "No Filter",
		["zh-cn"] = "未筛选",
	},
	crosshair_genius_filter_status = {
		en = "Rule Status",
		["zh-cn"] = "规则状态",
	},
	crosshair_genius_filter_enabled = {
		en = "Enabled",
		["zh-cn"] = "启用",
	},
	crosshair_genius_filter_disabled = {
		en = "Disabled",
		["zh-cn"] = "禁用",
	},
	crosshair_genius_filter_invalid = {
		en = "Invalid",
		["zh-cn"] = "无效",
	},
	crosshair_genius_filter_conditions = {
		en = "Condition Type",
		["zh-cn"] = "条件类型",
	},
	crosshair_genius_filter_actions = {
		en = "Action Type",
		["zh-cn"] = "动作类型",
	},
	crosshair_genius_filter_no_actions = {
		en = "No Actions",
		["zh-cn"] = "无动作",
	},
	crosshair_genius_filter_no_conditions = {
		en = "No Conditions",
		["zh-cn"] = "无条件",
	},
	crosshair_genius_filter_condition_group = {
		en = "Conditions Include",
		["zh-cn"] = "条件中包含",
	},
	crosshair_genius_filter_action_group = {
		en = "Actions Include",
		["zh-cn"] = "动作中包含",
	},
	crosshair_genius_filter_hit = {
		en = "Hit Type",
		["zh-cn"] = "命中类型",
	},
	crosshair_genius_filter_crosshair = {
		en = "Target Crosshair",
		["zh-cn"] = "目标准星",
	},
	crosshair_genius_filter_category = {
		en = "Component Category",
		["zh-cn"] = "组件类别",
	},

	crosshair_genius_rule_section_user = {
		en = "User Rules",
		["zh-cn"] = "用户规则",
	},
	crosshair_genius_rule_section_builtin = {
		en = "Built-in Rules",
		["zh-cn"] = "内置规则",
	},
	crosshair_genius_rule_conditions_header = {
		en = "Conditions",
		["zh-cn"] = "条件",
	},
	crosshair_genius_rule_conditions_all_match = {
		en = "All conditions must be met",
		["zh-cn"] = "所有条件需要全部满足",
	},
	crosshair_genius_rule_actions_header = {
		en = "Actions",
		["zh-cn"] = "动作",
	},
	crosshair_genius_rule_no_selection = {
		en = "No rule selected",
		["zh-cn"] = "未选择规则",
	},
	crosshair_genius_rule_always = {
		en = "Always",
		["zh-cn"] = "总是",
	},
	crosshair_genius_rule_no_actions = {
		en = "No actions",
		["zh-cn"] = "无动作",
	},

	crosshair_genius_cond_equipment = {
		en = "Current Equipment",
		["zh-cn"] = "当前装备",
	},
	crosshair_genius_cond_equipment_capability = {
		en = "Equipment Capability",
		["zh-cn"] = "当前装备功能",
	},
	crosshair_genius_cond_archetype = {
		en = "Current Class",
		["zh-cn"] = "当前职业",
	},
	crosshair_genius_cond_action = {
		en = "Current Action",
		["zh-cn"] = "当前动作",
	},
	crosshair_genius_cond_weapon_special = {
		en = "Weapon Special",
		["zh-cn"] = "武器特殊状态",
	},
	crosshair_genius_cond_target = {
		en = "Current Target",
		["zh-cn"] = "当前目标",
	},
	crosshair_genius_cond_aim_part = {
		en = "Aim Part",
		["zh-cn"] = "瞄准部位",
	},
	crosshair_genius_cond_hit = {
		en = "Hit",
		["zh-cn"] = "命中",
	},
	crosshair_genius_cond_charge = {
		en = "Charge / Heavy",
		["zh-cn"] = "充能 / 重击",
	},
	crosshair_genius_cond_peril = {
		en = "Peril",
		["zh-cn"] = "危机",
	},
	crosshair_genius_cond_overheat = {
		en = "Heat",
		["zh-cn"] = "热量",
	},
	crosshair_genius_cond_special_charges = {
		en = "Special Charges",
		["zh-cn"] = "特殊充能",
	},
	crosshair_genius_cond_ammo_clip = {
		en = "Current Clip",
		["zh-cn"] = "当前弹匣",
	},
	crosshair_genius_cond_ammo_total = {
		en = "Total Ammo",
		["zh-cn"] = "总弹药量",
	},
	crosshair_genius_cond_vanilla_crosshair = {
		en = "Vanilla Crosshair",
		["zh-cn"] = "原版准星",
	},

	crosshair_genius_equip_melee = {
		en = "Melee Weapon",
		["zh-cn"] = "近战武器",
	},
	crosshair_genius_equip_ranged = {
		en = "Ranged Weapon",
		["zh-cn"] = "远程武器",
	},
	crosshair_genius_equip_throwable = {
		en = "Throwable",
		["zh-cn"] = "投掷物",
	},
	crosshair_genius_equip_special_blitz = {
		en = "Special Blitz",
		["zh-cn"] = "特殊闪击",
	},
	crosshair_genius_equip_pocketable = {
		en = "Pocketable",
		["zh-cn"] = "携带物",
	},
	crosshair_genius_equip_luggable = {
		en = "Luggable",
		["zh-cn"] = "搬运物",
	},
	crosshair_genius_equip_device = {
		en = "Device",
		["zh-cn"] = "设备",
	},

	crosshair_genius_cap_supported = {
		en = "Supports",
		["zh-cn"] = "支持",
	},
	crosshair_genius_cap_unsupported = {
		en = "Does Not Support",
		["zh-cn"] = "不支持",
	},
	crosshair_genius_cap_charge = {
		en = "Charge",
		["zh-cn"] = "充能",
	},
	crosshair_genius_cap_special_state = {
		en = "Special State",
		["zh-cn"] = "特殊状态",
	},

	crosshair_genius_action_primary = {
		en = "Normal / Primary",
		["zh-cn"] = "常规 / 主要",
	},
	crosshair_genius_action_secondary = {
		en = "Secondary",
		["zh-cn"] = "次要",
	},
	crosshair_genius_action_special = {
		en = "Special Action",
		["zh-cn"] = "特殊动作",
	},
	crosshair_genius_action_reload_vent = {
		en = "Reload / Vent",
		["zh-cn"] = "换弹 / 散热",
	},
	crosshair_genius_action_combat_ability = {
		en = "Active Ability",
		["zh-cn"] = "主动技能",
	},

	crosshair_genius_weapon_special_active = {
		en = "Active",
		["zh-cn"] = "已激活",
	},
	crosshair_genius_weapon_special_inactive = {
		en = "Inactive",
		["zh-cn"] = "未激活",
	},

	crosshair_genius_target_none = {
		en = "None",
		["zh-cn"] = "无目标",
	},
	crosshair_genius_target_ally = {
		en = "Ally",
		["zh-cn"] = "友军",
	},
	crosshair_genius_target_enemy = {
		en = "Enemy",
		["zh-cn"] = "敌人",
	},
	crosshair_genius_target_explosive = {
		en = "Explosive",
		["zh-cn"] = "爆炸物",
	},
	crosshair_genius_enemy_type_minion = {
		en = "Lesser",
		["zh-cn"] = "杂兵",
	},
	crosshair_genius_enemy_type_elite = {
		en = "Elite",
		["zh-cn"] = "精英",
	},
	crosshair_genius_enemy_type_special = {
		en = "Specialist",
		["zh-cn"] = "专家",
	},
	crosshair_genius_enemy_type_monster = {
		en = "Monster / Boss",
		["zh-cn"] = "怪物与首领",
	},
	crosshair_genius_explosive_explosion = {
		en = "Explosion",
		["zh-cn"] = "爆炸",
	},
	crosshair_genius_explosive_fire = {
		en = "Fire",
		["zh-cn"] = "火焰",
	},

	crosshair_genius_field_family = {
		en = "Family",
		["zh-cn"] = "家族",
	},
	crosshair_genius_field_mark = {
		en = "Mark",
		["zh-cn"] = "型号",
	},
	crosshair_genius_field_item = {
		en = "Item",
		["zh-cn"] = "项目",
	},
	crosshair_genius_field_archetype = {
		en = "Class",
		["zh-cn"] = "职业",
	},
	crosshair_genius_field_action = {
		en = "Action",
		["zh-cn"] = "动作",
	},
	crosshair_genius_field_enemy_type = {
		en = "Enemy Type",
		["zh-cn"] = "敌人类型",
	},
	crosshair_genius_field_enemy = {
		en = "Enemy",
		["zh-cn"] = "具体敌人",
	},
	crosshair_genius_field_explosive_content = {
		en = "Content",
		["zh-cn"] = "内容物",
	},
	crosshair_genius_field_part = {
		en = "Part",
		["zh-cn"] = "部位",
	},
	crosshair_genius_field_component_types = {
		en = "Component Types",
		["zh-cn"] = "组件类型",
	},

	crosshair_genius_rule_action_set_crosshair = {
		en = "Set Crosshair",
		["zh-cn"] = "设置准星",
	},
	crosshair_genius_rule_action_set_color = {
		en = "Set Color",
		["zh-cn"] = "设置颜色",
	},
	crosshair_genius_rule_action_set_metric_color = {
		en = "Set Metric Color",
		["zh-cn"] = "设置指标颜色",
	},
	crosshair_genius_rule_action_show = {
		en = "Show",
		["zh-cn"] = "显示",
	},
	crosshair_genius_rule_action_hide = {
		en = "Hide",
		["zh-cn"] = "隐藏",
	},
	crosshair_genius_rule_action_override_metric = {
		en = "Override Metric",
		["zh-cn"] = "覆盖指标",
	},
}
