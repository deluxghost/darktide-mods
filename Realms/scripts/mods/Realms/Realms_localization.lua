local localization = {
	mod_name = {
		en = "Realms Server",
		["zh-cn"] = "领域服务器",
	},
	mod_description = {
		en = "Adds LAN and P2P multiplayer to Darktide. Host your own modded local server.",
		["zh-cn"] = "为暗潮添加局域网和 P2P 联机。主持你自己的本地模组服务器。",
	},
	join_steam_password_title = {
		en = "Server password",
		["zh-cn"] = "服务器密码",
	},
	join_steam_host = {
		en = "Host: %s",
		["zh-cn"] = "房主：%s",
	},
	join_password_required = {
		en = "Enter the server password",
		["zh-cn"] = "请输入服务器密码",
	},
	steam_unavailable = {
		en = "Steam connection is unavailable.",
		["zh-cn"] = "Steam 连接不可用。",
	},
	eos_disabled = {
		en = "Cross-platform play is not enabled.",
		["zh-cn"] = "未启用跨平台联机。",
	},
	eos_not_ready = {
		en = "Cross-platform play is still signing in.",
		["zh-cn"] = "跨平台联机正在登录。",
	},
	eos_code_invalid = {
		en = "The invite code is invalid.",
		["zh-cn"] = "邀请码无效。",
	},
	eos_code_lookup_failed = {
		en = "The invite code lookup failed.",
		["zh-cn"] = "邀请码查询失败。",
	},
	eos_code_not_found = {
		en = "The invite code does not exist.",
		["zh-cn"] = "邀请码不存在。",
	},
	steam_join_self = {
		en = "You cannot join your own server.",
		["zh-cn"] = "无法加入自己主持的服务器。",
	},
	join_server = {
		en = "Join a Realm",
		["zh-cn"] = "加入领域",
	},
	join_server_description = {
		en = "Open the Realm browser.",
		["zh-cn"] = "打开领域房间列表。",
	},
	join_server_button = {
		en = "Open",
		["zh-cn"] = "打开",
	},
	hide_join_server_address = {
		en = "Hide server address",
		["zh-cn"] = "隐藏服务器地址",
	},
	hide_join_server_address_description = {
		en = "Mask the server address in the Join Server view. This only changes its on-screen appearance.",
		["zh-cn"] = "在加入服务器界面中隐藏服务器地址。这只会改变屏幕上的显示。",
	},
	show_room_names = {
		en = "Show room names",
		["zh-cn"] = "显示房间名称",
	},
	show_room_names_description = {
		en = "Replace map zones in the room list with room names.",
		["zh-cn"] = "用房间名称替换列表中的地图区域。",
	},
	server_settings = {
		en = "Server settings",
		["zh-cn"] = "服务器设置",
	},
	enable_server = {
		en = "Enable Realms server",
		["zh-cn"] = "启用领域服务器",
	},
	enable_server_description = {
		en = "Turn newly started local games into Realms listen servers. When disabled, local games retain their original single-player behavior.",
		["zh-cn"] = "将新启动的本地游戏作为领域监听服务器运行。禁用后，本地游戏保持原有的单人行为。",
	},
	enable_hub_server = {
		en = "Host local Mourningstar in Realms",
		["zh-cn"] = "领域主持本地哀星号",
	},
	enable_hub_server_description = {
		en = "Run newly started local Mourningstar sessions as Realms servers. When disabled, they remain single-player.",
		["zh-cn"] = "将新启动的本地哀星号作为领域服务器运行。关闭后保持单人模式。",
	},
	enable_shooting_range_server = {
		en = "Host local Psykhanium in Realms",
		["zh-cn"] = "领域主持本地灵能室",
	},
	enable_shooting_range_server_description = {
		en = "Run newly started local Psykhanium sessions as Realms servers. When disabled, they remain single-player.",
		["zh-cn"] = "将新启动的本地灵能室作为领域服务器运行。关闭后保持单人模式。",
	},
	mission_preparation = {
		en = "Mission preparation",
		["zh-cn"] = "任务准备",
	},
	mission_preparation_description = {
		en = "Require all players to ready up before the host loads a mission. The Mourningstar and the Psykhanium always load immediately.",
		["zh-cn"] = "主机加载任务前要求所有玩家完成准备。哀星号和灵能室始终直接加载。",
	},
	allow_in_mission_loadout_changes = {
		en = "Allow in-mission loadout changes",
		["zh-cn"] = "允许任务中切换战斗配备",
	},
	allow_in_mission_loadout_changes_description = {
		en = "Allow every player to change their loadout while a Realms mission is in progress.",
		["zh-cn"] = "允许所有玩家在领域任务进行期间切换战斗配备。",
	},
	room_name = {
		en = "Room name",
		["zh-cn"] = "房间名称",
	},
	room_name_description = {
		en = "Up to 24 characters. Leave empty for no name.",
		["zh-cn"] = "最多 24 个字符，留空则不命名。",
	},
	room_visibility = {
		en = "Room mode",
		["zh-cn"] = "房间模式",
	},
	room_visibility_description = {
		en = "Public: anyone can join.\nPrivate: only Steam friends or players connecting directly can join. With cross-platform play enabled, players with an invite code can also join.\nLocked: reject new connections. Players already connected are not affected.",
		["zh-cn"] = "公开：所有人都可以加入。\n私密：仅允许 Steam 好友或直连玩家加入。启用跨平台联机后，也可通过邀请码加入。\n锁定：拒绝新的连接。已经连接的玩家不受影响。",
	},
	room_visibility_public = {
		en = "Public",
		["zh-cn"] = "公开",
	},
	room_visibility_private = {
		en = "Private",
		["zh-cn"] = "私密",
	},
	room_visibility_locked = {
		en = "Locked",
		["zh-cn"] = "锁定",
	},
	max_players = {
		en = "Maximum players",
		["zh-cn"] = "最大玩家数",
	},
	max_players_description = {
		en = "Reject new connections after reaching this limit. Lowering it does not disconnect existing players.\n\nMore than 4 players in total may affect performance.",
		["zh-cn"] = "达到此人数上限后拒绝新的连接。降低上限不会断开现有玩家。\n\n总玩家数超过 4 名可能会影响性能。",
	},
	bot_fill_target = {
		en = "Bot fill target",
		["zh-cn"] = "机器人补位目标人数",
	},
	bot_fill_target_description = {
		en = "Use up to 7 bots to bring the total number of players and bots as close to this target as possible. Bots are not added while the number of players is at or above the target.\n\nMore than 4 players in total may affect performance.",
		["zh-cn"] = "使用最多 7 个机器人尽可能补位，使玩家和机器人的总数接近目标人数。玩家数达到或超过目标时不会添加机器人。\n\n总玩家数超过 4 名可能会影响性能。",
	},
	listen_port = {
		en = "Listening port (UDP)",
		["zh-cn"] = "监听端口（UDP）",
	},
	listen_port_description = {
		en = "Use a fixed UDP port between 1 and 65535 for new Realms servers. Leave empty to use the random port selected by the game.",
		["zh-cn"] = "为新启动的领域服务器指定 1 到 65535 之间的固定 UDP 端口。留空时使用游戏随机选择的端口。",
	},
	server_password = {
		en = "Server password",
		["zh-cn"] = "服务器密码",
	},
	server_password_description = {
		en = "Require this password for new connections. Leave empty to disable password protection. Changing it does not affect connected players.",
		["zh-cn"] = "新的连接必须提供此密码。留空表示不启用密码保护。修改密码不会影响已经连接的玩家。",
	},
	shooting_range_settings = {
		en = "Realms Psykhanium",
		["zh-cn"] = "领域灵能室",
	},
	shooting_range_sync_invulnerability = {
		en = "Sync invulnerability to clients",
		["zh-cn"] = "同步无敌状态到客机",
	},
	shooting_range_sync_invulnerability_description = {
		en = "Make clients follow the host's invulnerability state in the Psykhanium.",
		["zh-cn"] = "使客机跟随主机在灵能室中的无敌状态。",
	},
	shooting_range_sync_invisibility = {
		en = "Sync invisibility to clients",
		["zh-cn"] = "同步隐身状态到客机",
	},
	shooting_range_sync_invisibility_description = {
		en = "Make clients follow the host's invisibility state in the Psykhanium.",
		["zh-cn"] = "使客机跟随主机在灵能室中的隐身状态。",
	},
	shooting_range_sync_sound_muffling = {
		en = "Sync sound muffling to clients",
		["zh-cn"] = "同步消音状态到客机",
	},
	shooting_range_sync_sound_muffling_description = {
		en = "Make clients follow the host's sound-muffling state in the Psykhanium.",
		["zh-cn"] = "使客机跟随主机在灵能室中的消音状态。",
	},
	voice_chat_settings = {
		en = "Voice chat",
		["zh-cn"] = "语音聊天",
	},
	voice_echo_cancellation = {
		en = "Echo cancellation",
		["zh-cn"] = "回声消除",
	},
	voice_echo_cancellation_description = {
		en = "Remove speaker audio picked up by your microphone in Realms voice chat. This only affects your microphone.",
		["zh-cn"] = "消除领域语音中麦克风拾取的扬声器回声。只影响自己的麦克风。",
	},
	voice_noise_suppression = {
		en = "Noise suppression",
		["zh-cn"] = "降噪",
	},
	voice_noise_suppression_description = {
		en = "Reduce background noise from your microphone in Realms voice chat. This only affects your microphone.",
		["zh-cn"] = "减少领域语音中麦克风的背景噪声。只影响自己的麦克风。",
	},
	join_server_address = {
		en = "Server address or invite code",
		["zh-cn"] = "服务器地址或邀请码",
	},
	join_server_address_placeholder = {
		en = "address:port, [IPv6]:port or invite code",
		["zh-cn"] = "地址:端口、[IPv6]:端口 或邀请码",
	},
	join_server_address_direct = {
		en = "Server address",
		["zh-cn"] = "服务器地址",
	},
	join_server_address_placeholder_direct = {
		en = "address:port or [IPv6]:port",
		["zh-cn"] = "地址:端口 或 [IPv6]:端口",
	},
	enable_crossplay = {
		en = "Enable PC cross-platform play",
		["zh-cn"] = "启用 PC 跨平台联机",
	},
	enable_crossplay_description = {
		en = "Play across Steam and the Xbox app for PC through Epic Online Services. When enabled, you can browse public Realms or join with an invite code.",
		["zh-cn"] = "通过 Epic Online Services 在 Steam 版与 Xbox PC 版之间联机。启用后可搜索公开领域，或使用邀请码加入。",
	},
	invite_code = {
		en = "Invite code",
		["zh-cn"] = "邀请码",
	},
	invite_code_copied = {
		en = "Invite code copied",
		["zh-cn"] = "邀请码已复制",
	},
	invite_code_show = {
		en = "Show",
		["zh-cn"] = "显示",
	},
	invite_code_hide = {
		en = "Hide",
		["zh-cn"] = "隐藏",
	},
	invite_code_copy = {
		en = "Copy",
		["zh-cn"] = "复制",
	},
	join_server_password = {
		en = "Password",
		["zh-cn"] = "密码",
	},
	join_server_connect = {
		en = "Connect",
		["zh-cn"] = "连接",
	},
	lobby_title = {
		en = "Join a Realm",
		["zh-cn"] = "加入领域",
	},
	lobby_manual_join = {
		en = "Join by address or invite code",
		["zh-cn"] = "通过地址或邀请码加入",
	},
	lobby_manual_join_direct = {
		en = "Join by address",
		["zh-cn"] = "通过地址加入",
	},
	lobby_join = {
		en = "Join",
		["zh-cn"] = "加入",
	},
	lobby_search = {
		en = "Search",
		["zh-cn"] = "搜索",
	},
	lobby_mission = {
		en = "Mission",
		["zh-cn"] = "任务",
	},
	lobby_difficulty = {
		en = "Difficulty",
		["zh-cn"] = "难度",
	},
	lobby_region = {
		en = "Region",
		["zh-cn"] = "区域",
	},
	lobby_region_unknown = {
		en = "Unknown",
		["zh-cn"] = "未知",
	},
	lobby_any = {
		en = "Any",
		["zh-cn"] = "不限",
	},
	lobby_selected_count = {
		en = "%d selected",
		["zh-cn"] = "已选 %d 项",
	},
	lobby_other_missions = {
		en = "Other",
		["zh-cn"] = "其他",
	},
	lobby_no_password = {
		en = "No Password",
		["zh-cn"] = "无密码",
	},
	lobby_has_password = {
		en = "Password",
		["zh-cn"] = "有密码",
	},
	lobby_found_count = {
		en = "Found %d",
		["zh-cn"] = "找到 %d",
	},
	lobby_more_count = {
		en = "%d more",
		["zh-cn"] = "另有 %d 项",
	},
	lobby_compat_tags = {
		en = "Compatibility Tags",
		["zh-cn"] = "兼容标签",
	},
	lobby_not_accepting_joins = {
		en = "This room is not currently accepting joins.",
		["zh-cn"] = "此房间当前不接受加入。",
	},
	lobby_search_failed = {
		en = "Room search failed.",
		["zh-cn"] = "公开房间搜索失败。",
	},
	lobby_crossplay_disabled = {
		en = "Browsing public Realms requires cross-platform play.\nWhen cross-platform play is disabled, you can still join by server address.",
		["zh-cn"] = "浏览公开领域需要启用跨平台联机。\n未启用时，也可通过服务器地址直接加入。",
	},
	lobby_difficulty_nonstandard = {
		en = "Nonstandard",
		["zh-cn"] = "非标准难度",
	},
	lobby_difficulty_havoc_1_29 = {
		en = "Havoc 1-29",
		["zh-cn"] = "浩劫 1-29",
	},
	lobby_difficulty_havoc_30_34 = {
		en = "Havoc 30-34",
		["zh-cn"] = "浩劫 30-34",
	},
	lobby_difficulty_havoc_35_39 = {
		en = "Havoc 35-39",
		["zh-cn"] = "浩劫 35-39",
	},
	lobby_difficulty_havoc_40_plus = {
		en = "Havoc 40",
		["zh-cn"] = "浩劫 40",
	},
	preparation_skills_header = {
		en = "Skills",
		["zh-cn"] = "技能",
	},
	preparation_weapons_header = {
		en = "Weapon",
		["zh-cn"] = "武器",
	},
	preparation_status_header = {
		en = "Status",
		["zh-cn"] = "状态",
	},
	preparation_ready = {
		en = "Ready",
		["zh-cn"] = "准备",
	},
	preparation_cancel_ready = {
		en = "Cancel Ready",
		["zh-cn"] = "取消准备",
	},
	social_kick_confirmation_title = {
		en = "Kick {#color(239,193,82)}%s{#reset()} from Realm",
		["zh-cn"] = "将{#color(239,193,82)}%s{#reset()}踢出领域",
	},
	social_kick_confirmation_description = {
		en = "Do you want to kick %s from the Realm?",
		["zh-cn"] = "确定要将%s从领域中踢出吗？",
	},
	command_status_description = {
		en = "Show the current Realms session status.",
		["zh-cn"] = "显示当前领域会话状态。",
	},
	host_listening = {
		en = "Realms server is listening on UDP port %d.",
		["zh-cn"] = "领域服务器正在监听 UDP 端口 %d。",
	},
	host_disabled = {
		en = "The Realms server is not enabled. Other players cannot join.",
		["zh-cn"] = "当前未启用领域服务器，其他玩家无法加入。",
	},
	settings_apply_failed = {
		en = "Failed to apply server settings.",
		["zh-cn"] = "应用服务器设置失败。",
	},
	client_boot_failed = {
		en = "Failed to join the server.",
		["zh-cn"] = "加入服务器失败。",
	},
	official_session_transition_failed = {
		en = "Failed to join the official game session. The current Realms session is still active.",
		["zh-cn"] = "加入官方游戏会话失败，当前领域会话仍然有效。",
	},
	error_server_address_required = {
		en = "No server address was entered.",
		["zh-cn"] = "未填写服务器地址。",
	},
	error_join_target_required = {
		en = "No server address or invite code was entered.",
		["zh-cn"] = "未填写服务器地址或邀请码。",
	},
	error_server_address_format = {
		en = "The server address is invalid.",
		["zh-cn"] = "服务器地址无效。",
	},
	error_join_target_format = {
		en = "The server address or invite code is invalid.",
		["zh-cn"] = "服务器地址或邀请码无效。",
	},
	error_server_address_unresolved = {
		en = "The server address could not be resolved.",
		["zh-cn"] = "无法解析服务器地址。",
	},
	error_server_port_invalid = {
		en = "The server port must be an integer between 1 and 65535.",
		["zh-cn"] = "服务器端口必须是 1 到 65535 之间的整数。",
	},
	error_password_type = {
		en = "The server password must be text.",
		["zh-cn"] = "服务器密码必须是文本。",
	},
	error_password_too_long = {
		en = "The server password must not exceed 1024 bytes.",
		["zh-cn"] = "服务器密码不得超过 1024 字节。",
	},
	error_password_whitespace = {
		en = "The server password must not contain whitespace.",
		["zh-cn"] = "服务器密码不能包含空白字符。",
	},
	error_multiplayer_unavailable = {
		en = "Multiplayer services are unavailable.",
		["zh-cn"] = "多人游戏服务不可用。",
	},
	error_join_already_pending = {
		en = "A server join is already in progress.",
		["zh-cn"] = "已经在加入服务器。",
	},
	error_connection_client_unavailable = {
		en = "The network client is unavailable.",
		["zh-cn"] = "网络客户端不可用。",
	},
	preparation_control_failed = {
		en = "The preparation session received invalid network data.",
		["zh-cn"] = "准备会话收到了无效的网络数据。",
	},
	expedition_soloplay_unavailable = {
		en = "Unavailable",
		["zh-cn"] = "不可用",
	},
	chat_message_invalid = {
		en = "Chat messages must contain between 1 and 200 characters.",
		["zh-cn"] = "聊天消息必须包含 1 到 200 个字符。",
	},
	chat_queue_full = {
		en = "The chat message queue is full. Please try again after the connection is ready.",
		["zh-cn"] = "聊天消息队列已满，请在连接就绪后重试。",
	},
	chat_sender_unavailable = {
		en = "The chat message could not be sent because the player is not available.",
		["zh-cn"] = "玩家当前不可用，无法发送聊天消息。",
	},
}

local native_localization = {
	loc_realms_invite_code = localization.invite_code,
	loc_realms_scroll_details = {
		en = "Scroll Details",
		["zh-cn"] = "滚动详情",
	},
	loc_realms_chat_channel = {
		en = "Realm",
		["zh-cn"] = "领域",
	},
	loc_realms_social_kick_player = {
		en = "Kick from Realm",
		["zh-cn"] = "从领域中踢出",
	},
	loc_realms_host_boot_failed = {
		en = "Failed to start the Realms listen server.",
		["zh-cn"] = "无法启动领域监听服务器。",
	},
	loc_realms_listen_port_unavailable = {
		en = "The configured UDP listening port is unavailable.",
		["zh-cn"] = "配置的 UDP 监听端口不可用。",
	},
	loc_realms_listen_endpoint_failed = {
		en = "The Realms UDP listening endpoint stopped working. Connected players will be disconnected.",
		["zh-cn"] = "领域 UDP 监听端点已停止工作，已连接的玩家将断开连接。",
	},
	loc_realms_connection_error_title = {
		en = "Realms connection error",
		["zh-cn"] = "领域连接错误",
	},
	loc_realms_steam_connection_failed = {
		en = "Could not connect to this Realm through Steam.",
		["zh-cn"] = "无法通过 Steam 连接到此领域。",
	},
	loc_realms_eos_connection_failed = {
		en = "Could not connect to this Realm through cross-platform play.",
		["zh-cn"] = "无法通过跨平台联机连接到此领域。",
	},
	loc_realms_connection_failed = {
		en = "Failed to connect to the Realms server. Check that the server address is correct.",
		["zh-cn"] = "无法连接到领域服务器。请检查服务器地址是否正确。",
	},
	loc_realms_server_locked = {
		en = "The Realms server is locked and is not accepting new connections.",
		["zh-cn"] = "领域服务器已锁定，当前不接受新的连接。",
	},
	loc_realms_friend_required = {
		en = "This private Realm only accepts Steam connections from the host's friends.",
		["zh-cn"] = "此私密领域仅接受房主 Steam 好友的 Steam 连接。",
	},
	loc_realms_invite_required = {
		en = "A valid invite code is required to join this private Realm through cross-platform play.",
		["zh-cn"] = "通过跨平台联机加入此私密领域需要有效的邀请码。",
	},
	loc_realms_server_full = {
		en = "The Realms server is full.",
		["zh-cn"] = "领域服务器人数已满。",
	},
	loc_realms_password_incorrect = {
		en = "The server password is incorrect.",
		["zh-cn"] = "服务器密码错误。",
	},
	loc_realms_protocol_mismatch = {
		en = "The Realms protocol versions do not match.",
		["zh-cn"] = "双方的领域协议版本不一致。",
	},
	loc_realms_soloplay_version_mismatch = {
		en = "SoloPlay version is incompatible with the host.\nHost SoloPlay: {host_version}\nYour SoloPlay: {local_version}\nPlease use a SoloPlay version compatible with the host.",
		["zh-cn"] = "SoloPlay 版本与房主不兼容。\n房主 SoloPlay：{host_version}\n当前 SoloPlay：{local_version}\n请使用与房主兼容的 SoloPlay 版本。",
	},
	loc_realms_soloplay_version_mismatch_no_details = {
		en = "SoloPlay version is incompatible with the host. Please use a SoloPlay version compatible with the host.",
		["zh-cn"] = "SoloPlay 版本与房主不兼容，请使用与房主兼容的 SoloPlay 版本。",
	},
	loc_realms_compat_tags_missing = {
		en = "Missing compatibility tags required by the host:\n{missing_compat_tags}",
		["zh-cn"] = "缺少房主要求的兼容标签：\n{missing_compat_tags}",
	},
	loc_realms_compat_tags_missing_no_details = {
		en = "Missing compatibility tags required by the host.",
		["zh-cn"] = "缺少房主要求的兼容标签。",
	},
	loc_realms_compat_tags_omitted = {
		en = "... and {count} more",
		["zh-cn"] = "……另有 {count} 项",
	},
	loc_realms_game_version_mismatch = {
		en = "The game versions do not match.",
		["zh-cn"] = "双方的游戏版本不一致。",
	},
	loc_realms_server_context_invalid = {
		en = "The server returned invalid Realms session information.",
		["zh-cn"] = "服务器返回的领域会话信息无效。",
	},
	loc_realms_client_data_rejected = {
		en = "The server rejected the client session data.",
		["zh-cn"] = "服务器拒绝了客户端会话数据。",
	},
	loc_realms_server_error = {
		en = "The Realms server could not complete the connection.",
		["zh-cn"] = "领域服务器无法完成本次连接。",
	},
	loc_realms_connection_lost = {
		en = "The connection to the Realms server was lost.",
		["zh-cn"] = "与领域服务器的连接已中断。",
	},
	loc_realms_server_closed = {
		en = "The Realms server was closed by the host.",
		["zh-cn"] = "主机已关闭领域服务器。",
	},
	loc_realms_kicked_by_host = {
		en = "You were removed from the Realm by the host.",
		["zh-cn"] = "你已被主机移出领域。",
	},
}

local localization_manager = Managers.localization
local language = localization_manager:language()
local backend_localizations = {}

for key, translations in pairs(native_localization) do
	backend_localizations[key] = translations[language] or translations.en
end

localization_manager:append_backend_localizations(backend_localizations)
localization_manager:reset_cache()

return localization
