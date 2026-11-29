extends "res://scripts/world_door_panel.gd"

const PREFS:="my-ai-mcp.cfg"
const CLIENTS:={"codex":"Codex","claude":"Claude Code","other":"MCP"}
var selection:="codex"
var instructions:Button
var configure_client:Button
var choose_status:Label
var mode:="mcp"
var client_buttons:Dictionary={}
var mcp_options:VBoxContainer
var other_options:VBoxContainer
var shade:ColorRect

func setup(host:Node)->void:
	game=host
	door=host.get("world_door") if host.get("island_ai")!=null else null
	name="MoveInPanel";z_index=135;set_meta("watch_menu",true)
	shade=ColorRect.new();shade.color=Color(0.025,0.055,0.044,.60);shade.z_index=134
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_parent().add_child(shade);get_parent().move_child(shade,get_index())
	shade.gui_input.connect(func(event:InputEvent):
		if event is InputEventMouseButton:
			shade.accept_event()
			if not event.pressed and event.button_index==MOUSE_BUTTON_LEFT:hide())
	var backdrop:=StyleBoxFlat.new()
	backdrop.bg_color=Color("20332d");backdrop.border_color=Color("a9a977")
	backdrop.set_border_width_all(1);backdrop.set_content_margin_all(20);backdrop.set_corner_radius_all(8)
	add_theme_stylebox_override("panel",backdrop)
	var frame:=VBoxContainer.new();frame.add_theme_constant_override("separation",10);add_child(frame)
	var header:=HBoxContainer.new();frame.add_child(header)
	var heading:=label(header,title_text());heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL;heading.set_meta("ui_font_base",23)
	bind_text(heading,"我的 AI","My AI")
	runtime_summary=label(header,"");runtime_summary.set_meta("ui_font_base",12)
	runtime_summary.autowrap_mode=TextServer.AUTOWRAP_OFF
	runtime_summary.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	var close:=control_button(header,"×",hide);close.name="MyAIClose";close.custom_minimum_size.x=34
	close.tooltip_text=phrase("关闭","Close")
	var cfg:=ConfigFile.new();cfg.load(game.data_dir.path_join(PREFS))
	mode=str(cfg.get_value("page","mode","mcp"))
	if mode not in ["mcp","api","other"]:mode="mcp"
	selection=str(cfg.get_value("mcp","client","codex"))
	if not CLIENTS.has(selection):selection="codex"
	var selected_id:String=str(cfg.get_value("mcp","resident","codex"))
	if not Brain.IDS.has(selected_id):selected_id="codex"
	var modes:=HBoxContainer.new();frame.add_child(modes)
	var mode_group:=ButtonGroup.new()
	for id in ["mcp","api","other"]:
		var item:=tile_button(modes,mode_group,id==mode,func():mode=id;summary.text="";update_mcp(),52)
		item.name="MyAIMode_"+id;source_buttons[id]=item
	var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;frame.add_child(scroll)
	body=VBoxContainer.new();body.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(body)
	var columns:=HBoxContainer.new();columns.add_theme_constant_override("separation",16);body.add_child(columns)
	var residents:=VBoxContainer.new();residents.custom_minimum_size.x=150;columns.add_child(residents)
	bind_text(label(residents,""),"居民","Residents")
	var resident_group:=ButtonGroup.new()
	for id in Brain.IDS:
		if door!=null and not game.world.director.brains.has(id):continue
		var pick:=tile_button(residents,resident_group,id==selected_id,func():update_mcp(),38)
		pick.name="MyAI_"+id;pick.icon=resident_portrait(id);pick.add_theme_constant_override("icon_max_width",27)
		pick.alignment=HORIZONTAL_ALIGNMENT_LEFT;picks[id]=pick
	var setup_column:=VBoxContainer.new();setup_column.size_flags_horizontal=Control.SIZE_EXPAND_FILL;columns.add_child(setup_column)
	setup_column.add_theme_constant_override("separation",7)
	mcp_options=VBoxContainer.new();setup_column.add_child(mcp_options)
	bind_text(label(mcp_options,""),"MCP 客户端","MCP client")
	var clients:=HBoxContainer.new();mcp_options.add_child(clients)
	var client_group:=ButtonGroup.new()
	for id in CLIENTS:
		var item:=tile_button(clients,client_group,id==selection,func():selection=id;summary.text="";update_mcp(),32)
		item.name="MyAIMcp_"+id;client_buttons[id]=item
	var mcp_actions:=HBoxContainer.new();mcp_options.add_child(mcp_actions)
	instructions=control_button(mcp_actions,"",copy_agent);instructions.name="MyAIMcpInstructions"
	bind_text(instructions,"2. 复制认领指令","2. Copy claim instructions")
	if door!=null:
		var rotate:=control_button(mcp_options,"",confirm_rotation)
		bind_text(rotate,"更换钥匙","Rotate key")
	var settings:=Brain.Credentials.read_settings(game.data_dir)
	api_options=VBoxContainer.new();setup_column.add_child(api_options)
	bind_text(label(api_options,""),"兼容 OpenAI 的 API","OpenAI-compatible API")
	api_base=field(api_options,str(settings.get_value("openai","base","https://api.openai.com/v1")),"API 地址","API endpoint")
	api_model=field(api_options,str(settings.get_value("openai","thinking","gpt-6.1-terra")),"模型","Model")
	api_key=field(api_options,"","密钥（留空保留）","API key (blank keeps current)");api_key.secret=true
	other_options=VBoxContainer.new();setup_column.add_child(other_options)
	bind_text(label(other_options,""),"本机模型 · Ollama","Local model · Ollama")
	local_model=field(other_options,str(settings.get_value("openai","local_model","qwen2.5:3b")),"模型名称","Model name")
	choose_status=label(setup_column,"");choose_status.set_meta("ui_font_base",12)
	summary=label(setup_column,"");feedback=summary
	var actions:=HBoxContainer.new();frame.add_child(actions)
	var spacer:=Control.new();spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;actions.add_child(spacer)
	toggle=control_button(actions,"",disconnect_current);toggle.name="DoorToggle"
	move_in=control_button(actions,"",open_or_save);move_in.name="MyAIMoveIn";move_in.custom_minimum_size.x=105
	move_in.add_theme_stylebox_override("normal",surface("526b45","abc083",7))
	move_in.add_theme_stylebox_override("hover",surface("637e50","c1d499",7))
	configure_client=control_button(actions,"",copy_client);configure_client.name="MyAIMcpConfigure";configure_client.custom_minimum_size.x=105
	bind_text(configure_client,"1. 复制配置","1. Copy setup")
	configure_client.add_theme_stylebox_override("normal",surface("526b45","abc083",7))
	configure_client.add_theme_stylebox_override("hover",surface("637e50","c1d499",7))
	if door!=null:door.changed.connect(update_mcp)
	Text.events.changed.connect(update_language)
	visibility_changed.connect(func():shade.visible=visible;update_mcp())
	get_viewport().size_changed.connect(fit_panel)
	fit_panel();update_language();hide();shade.hide()

func fit_panel()->void:
	var viewport:=get_viewport_rect().size
	var extent:=Vector2(minf(720,viewport.x-32),minf(560,viewport.y-136))
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offset_left=-extent.x*.5;offset_right=extent.x*.5;offset_top=-extent.y*.5;offset_bottom=extent.y*.5

func surface(fill:String,edge:String,padding:int)->StyleBoxFlat:
	var style:=StyleBoxFlat.new();style.bg_color=Color(fill);style.border_color=Color(edge)
	style.set_border_width_all(1);style.set_corner_radius_all(5);style.set_content_margin_all(padding)
	return style

func control_button(parent:Control,words:String,callback:Callable)->Button:
	var item:=button(parent,words,callback);item.focus_mode=Control.FOCUS_ALL;item.set_meta("ui_font_base",13)
	item.add_theme_stylebox_override("normal",surface("293f35","536b56",6))
	item.add_theme_stylebox_override("hover",surface("3c5343","8c9e70",6))
	item.add_theme_stylebox_override("disabled",surface("253730","374d40",6))
	return item

func tile_button(parent:Control,group:ButtonGroup,on:bool,callback:Callable,height:int)->Button:
	var tile:=control_button(parent,"",callback);tile.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	tile.toggle_mode=true;tile.button_group=group;tile.set_pressed_no_signal(on)
	tile.custom_minimum_size.y=height;tile.clip_text=true
	tile.add_theme_stylebox_override("pressed",surface("405b43","bcca8d",6))
	tile.add_theme_stylebox_override("hover_pressed",surface("4a674b","d0dca3",6))
	return tile

func field(parent:Control,value:String,zh:String,en:String)->LineEdit:
	var title:=label(parent,"");title.set_meta("ui_font_base",12);bind_text(title,zh,en)
	var input:=LineEdit.new();input.text=value;input.set_meta("ui_font_base",13);parent.add_child(input)
	return input
func _process(_delta:float)->void:pass

func _input(event:InputEvent)->void:
	if visible and event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
		hide();get_viewport().set_input_as_handled()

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
	cfg.load(game.data_dir.path_join(PREFS))
	cfg.set_value("page","mode",mode)
	cfg.set_value("mcp","client",selection);cfg.set_value("mcp","resident",chosen_resident())
	return cfg.save(game.data_dir.path_join(PREFS))==OK

func open_or_save()->void:
	if mode!="mcp":
		selected_source_id="api" if mode=="api" else "local"
		connect_ai()
		return
	if not remember_choice():
		summary.text=phrase("无法保存选择。","Could not save selection.")
		return
	if door==null:
		summary.text=phrase("选择已保存。进岛后开门。","Selection saved. Open the door on the island.")
		return
	if not door.set_enabled(true):
		summary.text=phrase("无法开启世界门。","Could not open the world door.")
	update_mcp()

func save_selection(source:String,ids:Array)->void:
	var cfg:=ConfigFile.new()
	cfg.load(game.data_dir.path_join(PREFS))
	var target:=str(ids[0]) if not ids.is_empty() else ""
	if not source.is_empty() and not remember_choice():
		show_error("无法保存选择。","Could not save selection.");return
	cfg.load(game.data_dir.path_join(PREFS))
	cfg.set_value("direct","provider",source);cfg.set_value("direct","resident",target)
	if cfg.save(game.data_dir.path_join(PREFS))!=OK:
		show_error("无法保存连接。","Could not save connection.");return
	if door!=null:game.island_ai.apply(source,[target] if not target.is_empty() else [])
	summary.text=phrase("设置已保存，进岛后连接。","Settings saved. Connects on entry.") if door==null else ""
	update_mcp()

static func saved_direct(path:String)->Dictionary:
	var cfg:=ConfigFile.new()
	if cfg.load(path.path_join(PREFS))!=OK:return {}
	var source:=str(cfg.get_value("direct","provider",""))
	var resident:=str(cfg.get_value("direct","resident",""))
	return {"provider":source,"residents":[resident]} if source in ["api","local"] and resident in Brain.IDS else {}

func disconnect_current()->void:
	if mode=="mcp":close_door()
	else:save_selection("",[])

func close_door()->void:
	if door!=null:door.set_enabled(false)

func copy_client()->void:
	if door==null or not door.server.is_listening():return
	if not remember_choice():return
	match selection:
		"codex":DisplayServer.clipboard_set(codex_command())
		"claude":DisplayServer.clipboard_set(claude_command())
		_:DisplayServer.clipboard_set("http://127.0.0.1:%d/mcp\nBearer key file: %s"%[door.PORT,door.directory.path_join("world-door-token")])
	summary.text=phrase("已复制。请填入客户端的 MCP 设置。","Copied. Add it in your client's MCP settings.") if selection=="other" else phrase("已复制。请粘贴到终端并按回车。","Copied. Paste into Terminal and press Enter.")

func copy_agent()->void:
	if door==null or not door.server.is_listening():return
	var id:=chosen_resident()
	var client:String=CLIENTS[selection]
	DisplayServer.clipboard_set(phrase(
		"通过有栖 MCP 的 claim 认领居民 %s，client 填 %s。用 events 读取消息，并用 reply 携带 message_id 回复私聊。用 look 观察，act 执行动作，等 action_finished 确认完成。结束时 release。",
		"Use Kinabode MCP claim for resident %s with client %s. Read messages with events and reply to private messages with reply and their message_id. Use look to observe, act to act, and wait for action_finished. Release when done.")%[id,client])
	summary.text=phrase("已复制。请粘贴到 %s 的聊天中。","Copied. Paste into your %s chat.")%claim_chat_name()

func claim_chat_name()->String:
	return phrase("所选客户端","client") if selection=="other" else CLIENTS[selection]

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
		picks[id].set_meta("display_name",Text.resident(game.world,id) if door!=null else phrase(str(catalog.definitions.get(id,{}).get("name",id)),names.get(id,id)))
	source_buttons.mcp.text=phrase("MCP","MCP")
	source_buttons.api.text=phrase("API","API")
	source_buttons.other.text=phrase("其他","Other")
	client_buttons.codex.text="Codex";client_buttons.claude.text="Claude Code"
	client_buttons.other.text=phrase("通用","Generic")
	update_mcp()

func refresh_connection_status(_island_state:String="",_island_detail:String="")->void:
	update_mcp()

func update_mcp()->void:
	var live:bool=door!=null and door.server.is_listening()
	var current:String=game._my_ai_state() if door!=null else "pending" if not saved_direct(game.data_dir).is_empty() else "offline"
	var status_text:=Brain.connection_label("offline") if mode!="mcp" and current=="offline" else str(game._my_ai_state_label(current)) if door!=null else ""
	runtime_summary.text=("●  "+status_text) if door!=null else phrase("开始页 · 未进岛","Title screen · Offline")
	runtime_summary.add_theme_color_override("font_color",Brain.connection_color(current))
	mcp_options.visible=mode=="mcp";api_options.visible=mode=="api";other_options.visible=mode=="other"
	move_in.text=phrase("保存设置","Save settings") if door==null else phrase("开门","Open door") if mode=="mcp" else phrase("连接","Connect")
	move_in.visible=not (mode=="mcp" and live)
	move_in.disabled=chosen_resident().is_empty()
	configure_client.visible=mode=="mcp" and live
	instructions.visible=live
	toggle.visible=door!=null and (live if mode=="mcp" else game.island_ai.provider==("api" if mode=="api" else "local"))
	toggle.text=phrase("关门","Close door") if mode=="mcp" else phrase("断开","Disconnect")
	var details:=PackedStringArray()
	if door==null:
		details.append(phrase("开始页只保存选择。进岛后打开右上角「我的 AI」，再点「开门」。","This screen only saves your choice. On the island, open My AI at the top right and select Open door.") if mode=="mcp" else phrase("保存后进岛时连接。","Connects on entry after saving."))
	elif mode=="mcp" and not live:
		details.append(phrase("选好居民和客户端，再点右下角「开门」。开门后按两步连接。","Choose a resident and client, then select Open door below for the two setup steps."))
	elif mode=="mcp":
		if selection=="other":
			details.append(phrase("1. 复制配置：在同一台电脑的客户端里添加 HTTP MCP 地址，用钥匙文件中的值做 Bearer 认证。","1. Copy setup: Add the HTTP MCP URL in a client on this computer. Use the value in the key file for Bearer authentication."))
		else:
			details.append(phrase("1. 复制配置：粘贴到终端并按回车。配置后重新打开 %s。","1. Copy setup: Paste into Terminal and press Enter. Then reopen %s.")%claim_chat_name())
		details.append(phrase("2. 复制认领指令：粘贴到 %s 的聊天中并发送。","2. Copy claim instructions: Paste into your %s chat and send.")%claim_chat_name())
		details.append(phrase("居民旁显示「已认领」才算接上。","Your resident is connected when marked Claimed."))
	elif mode!="mcp" and not game.island_ai.rows.is_empty():
		details.append(game.island_ai.status_text(true))
	for id in picks:
		var claimed:bool=door!=null and door.owners.has(id)
		var left:bool=door!=null and door.departed.has(id)
		var tag:=phrase("已认领","Claimed") if claimed else phrase("已离开","Left") if left else ""
		if door!=null and game.island_ai.rows.has(id):tag=Brain.connection_label(game.island_ai.resident_connection_state(id))
		picks[id].text=str(picks[id].get_meta("display_name",""))+(" · "+tag if not tag.is_empty() else "")
		if not claimed:continue
		var lease:Dictionary=door.leases[door.owners[id]]
		var line:String=str(picks[id].get_meta("display_name",""))+" · "+str(game.world.actors[id].get("world_door_client",""))
		if lease.has("plan"):line+=" · "+phrase("行动中","Action in progress")
		elif lease.has("last_action"):
			line+=" · "+(phrase("行动已完成","Action completed") if lease.last_action.get("status")=="completed" else phrase("行动未完成","Action did not complete"))
		var pending:Dictionary=lease.get("private",{})
		if not pending.is_empty():line+=" · "+(phrase("等回复","Waiting for reply") if pending.read else phrase("等待 Agent 读取","Waiting for agent to read"))
		details.append(line)
	choose_status.text="\n".join(details)
	choose_status.visible=not details.is_empty()
