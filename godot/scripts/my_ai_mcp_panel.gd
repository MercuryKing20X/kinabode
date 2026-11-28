extends "res://scripts/world_door_panel.gd"

const PREFS:="my-ai-mcp.cfg"
const CLIENTS:={"codex":"Codex","claude":"Claude Code","other":"MCP"}
var selection:="codex"
var instructions:Button
var configure_client:Button
var choose_status:Label

func setup(host:Node)->void:
	game=host
	door=host.get("world_door") if host.get("island_ai")!=null else null
	name="MoveInPanel";z_index=135
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT);anchor_bottom=1
	offset_left=-594;offset_right=-16;offset_top=76;offset_bottom=-82
	set_meta("watch_menu",true)
	var backdrop:=StyleBoxFlat.new()
	backdrop.bg_color=Color("30463d");backdrop.border_color=Color("ad8053")
	backdrop.set_border_width_all(1);backdrop.set_content_margin_all(10)
	add_theme_stylebox_override("panel",backdrop)
	var frame:=VBoxContainer.new();frame.add_theme_constant_override("separation",8);add_child(frame)
	var header:=HBoxContainer.new();frame.add_child(header)
	var heading:=label(header,title_text());heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	bind_text(heading,"我的 AI","My AI")
	runtime_summary=label(header,"")
	var close:=button(header,"",hide);close.name="MyAIClose";bind_text(close,"关闭","Close")
	var scroll:=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;frame.add_child(scroll)
	body=VBoxContainer.new();body.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(body)
	var cfg:=ConfigFile.new()
	cfg.load(game.data_dir.path_join(PREFS))
	selection=str(cfg.get_value("mcp","client","codex"))
	if not CLIENTS.has(selection):selection="codex"
	var selected_id:String=str(cfg.get_value("mcp","resident","codex"))
	if not Brain.IDS.has(selected_id):selected_id="codex"
	var clients:=HBoxContainer.new();body.add_child(clients)
	var client_group:=ButtonGroup.new()
	for id in CLIENTS:
		var item:=button(clients,CLIENTS[id],func():selection=id;update_mcp())
		item.name="MyAIMcp_"+id;item.toggle_mode=true;item.button_group=client_group
		item.set_pressed_no_signal(id==selection);item.clip_text=true;item.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		source_buttons[id]=item
	bind_text(label(body,""),"选择居民","Choose a resident")
	var grid:=GridContainer.new();grid.columns=2;body.add_child(grid)
	var resident_group:=ButtonGroup.new()
	for id in Brain.IDS:
		if door!=null and not game.world.director.brains.has(id):continue
		var cell:=HBoxContainer.new();cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL;grid.add_child(cell)
		var portrait:=TextureRect.new();portrait.texture=resident_portrait(id);portrait.custom_minimum_size=Vector2(26,26)
		portrait.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;portrait.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST;cell.add_child(portrait)
		var pick:=CheckBox.new();pick.name="MyAI_"+id;pick.button_group=resident_group
		pick.clip_text=true;pick.size_flags_horizontal=Control.SIZE_EXPAND_FILL;cell.add_child(pick)
		pick.set_pressed_no_signal(id==selected_id);pick.pressed.connect(update_mcp);picks[id]=pick
		resident_states[id]=label(cell,"")
	choose_status=label(body,"")
	summary=label(body,"")
	feedback=summary
	if door!=null:
		var rotate:=button(body,"",confirm_rotation)
		bind_text(rotate,"换钥匙","Rotate key")
	var actions:=HBoxContainer.new();frame.add_child(actions)
	move_in=button(actions,"",open_or_save);move_in.name="MyAIMoveIn"
	configure_client=button(actions,"",copy_client);configure_client.name="MyAIMcpConfigure"
	bind_text(configure_client,"复制配置","Copy setup")
	instructions=button(actions,"",copy_agent);instructions.name="MyAIMcpInstructions"
	bind_text(instructions,"复制给 Agent","Copy for agent")
	toggle=button(actions,"",close_door);toggle.name="DoorToggle"
	bind_text(toggle,"关门","Close door")
	for item in actions.get_children():
		item.size_flags_horizontal=Control.SIZE_EXPAND_FILL;item.clip_text=true
	if door!=null:door.changed.connect(update_mcp)
	Text.events.changed.connect(update_language)
	visibility_changed.connect(update_mcp)
	update_language()
	hide()

func _process(_delta:float)->void:pass

func select_resident(id:String)->void:
	if not picks.has(id):return
	picks[id].button_pressed=true
	update_mcp()

func chosen_resident()->String:
	for id in picks:
		if picks[id].button_pressed:return id
	return str(picks.keys()[0]) if not picks.is_empty() else ""

func remember_choice()->bool:
	var cfg:=ConfigFile.new()
	cfg.set_value("mcp","client",selection);cfg.set_value("mcp","resident",chosen_resident())
	return cfg.save(game.data_dir.path_join(PREFS))==OK

func open_or_save()->void:
	if not remember_choice():
		summary.text=phrase("无法保存选择。","Could not save selection.")
		return
	if door==null:
		summary.text=phrase("选择已保存。进岛后开门。","Selection saved. Open the door on the island.")
		return
	if not door.set_enabled(true):
		summary.text=phrase("无法开启世界门。","Could not open the world door.")
	update_mcp()

func close_door()->void:
	if door!=null:door.set_enabled(false)

func copy_client()->void:
	if door==null or not door.server.is_listening():return
	if not remember_choice():return
	match selection:
		"codex":DisplayServer.clipboard_set(codex_command())
		"claude":DisplayServer.clipboard_set(claude_command())
		_:DisplayServer.clipboard_set("http://127.0.0.1:%d/mcp\nBearer key file: %s"%[door.PORT,door.directory.path_join("world-door-token")])
	summary.text=phrase("已复制配置。","Setup copied.")

func copy_agent()->void:
	if door==null or not door.server.is_listening():return
	var id:=chosen_resident()
	var client:String=CLIENTS[selection]
	DisplayServer.clipboard_set(phrase(
		"通过有栖 MCP 的 claim 认领居民 %s，client 填 %s。用 events 读取消息，并用 reply 携带 message_id 回复私聊。用 look 观察，act 执行动作，等 action_finished 确认完成。结束时 release。",
		"Use Kinabode MCP claim for resident %s with client %s. Read messages with events and reply to private messages with reply and their message_id. Use look to observe, act to act, and wait for action_finished. Release when done.")%[id,client])
	summary.text=phrase("已复制 Agent 指令。","Agent instructions copied.")

static func door_label(value:String)->String:
	match value:
		"connected":return phrase("已认领","Claimed")
		"connecting":return phrase("等待 Agent","Waiting for agent")
		"disconnected":return phrase("已离开","Agent left")
		_:return phrase("未开门","Door closed")

func update_language()->void:
	for item in static_words:item.text=phrase(static_words[item][0],static_words[item][1])
	var catalog:=preload("res://scripts/resident_catalog.gd").new()
	for id in picks:
		var names:Dictionary={"codex":"Xiaobai","companion-2":"Xiaolan","npc.mira":"Mira","npc.nora":"Nora"}
		picks[id].text=Text.resident(game.world,id) if door!=null else phrase(str(catalog.definitions.get(id,{}).get("name",id)),names.get(id,id))
	source_buttons.other.text=phrase("其他 MCP","Other MCP")
	update_mcp()

func refresh_connection_status(_island_state:String="",_island_detail:String="")->void:
	update_mcp()

func update_mcp()->void:
	var live:bool=door!=null and door.server.is_listening()
	var current:String=door.connection_state() if door!=null else "offline"
	runtime_summary.text="●  "+door_label(current)
	runtime_summary.add_theme_color_override("font_color",Brain.connection_color(current))
	move_in.text=phrase("保存选择","Save selection") if door==null else phrase("开门","Open door")
	move_in.disabled=live or chosen_resident().is_empty()
	configure_client.disabled=not live;instructions.disabled=not live;toggle.disabled=not live
	var details:=PackedStringArray()
	for id in resident_states:
		var claimed:bool=door!=null and door.owners.has(id)
		var left:bool=door!=null and door.departed.has(id)
		var status:Label=resident_states[id]
		status.text=phrase("已认领","Claimed") if claimed else phrase("已离开","Left") if left else phrase("本地","Local")
		status.add_theme_color_override("font_color",Brain.connection_color("connected" if claimed else "offline"))
		if not claimed:continue
		var lease:Dictionary=door.leases[door.owners[id]]
		var line:String=picks[id].text+" · "+str(game.world.actors[id].get("world_door_client",""))
		if lease.has("plan"):line+=" · "+phrase("行动中","Action in progress")
		elif lease.has("last_action"):
			line+=" · "+(phrase("行动已完成","Action completed") if lease.last_action.get("status")=="completed" else phrase("行动未完成","Action did not complete"))
		var pending:Dictionary=lease.get("private",{})
		if not pending.is_empty():line+=" · "+(phrase("等回复","Waiting for reply") if pending.read else phrase("等待 Agent 读取","Waiting for agent to read"))
		details.append(line)
	choose_status.text="\n".join(details)
	choose_status.visible=not details.is_empty()
