extends SceneTree

const UI=preload("res://tests/barbecue_ui_fixture.gd")
const Pool=preload("res://scripts/connection_session_pool.gd")
const L=preload("res://scripts/localization.gd")
var failures:=0
func _initialize()->void:run.call_deferred()
func check(ok:bool,what:String)->void:
	print("AI_TABS ", "PASS " if ok else "FAIL ",what)
	if not ok:failures+=1
func shot(name:String)->void:
	await process_frame
	await RenderingServer.frame_post_draw
	var out:=OS.get_environment("MY_AI_TABS_FRAMES")
	if not out.is_empty():root.get_texture().get_image().save_png(out.path_join(name+".png"))
func click_edge(item:Control)->void:
	var p:=item.get_global_rect().position+Vector2(item.size.x-7,item.size.y-6)
	for down in [true,false]:
		var event:=InputEventMouseButton.new()
		event.position=p;event.global_position=p;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=down
		root.push_input(event,true)
		await process_frame
func run()->void:
	var data:=OS.get_environment("HABITAT_DATA_DIR")
	if not data.contains("youqi-") or OS.get_environment("HABITAT_THINKER_FAKE_DIR").is_empty():quit(2);return
	root.size=Vector2i(960,640)
	var entry:Node=load("res://scenes/title.tscn").instantiate()
	root.add_child(entry);current_scene=entry
	await create_timer(.45).timeout
	check(await UI.click(self,entry.menu.get_node("connections")),"title opens My AI through mouse input")
	var panel:Control=entry.connection_panel
	check(panel.visible and panel.shade.visible and panel.source_buttons.keys()==["mcp","api","other"],"exactly three top-level tabs")
	check(panel.mcp_options.visible and panel.client_buttons.keys()==["codex","claude","other"],"Codex and Claude appear only inside MCP")
	await shot("title-mcp-960")
	await click_edge(panel.source_buttons.api)
	check(panel.mode=="api" and panel.api_options.visible and not panel.mcp_options.visible,"API tab edge changes the form")
	await shot("title-api-960")
	await click_edge(panel.source_buttons.other)
	check(panel.mode=="other" and panel.other_options.visible and panel.local_model.is_visible_in_tree(),"Other tab edge shows Ollama")
	await shot("title-other-960")
	await click_edge(panel.source_buttons.mcp)
	await click_edge(panel.client_buttons.claude)
	await click_edge(panel.picks["companion-2"])
	check(panel.selection=="claude" and panel.chosen_resident()=="companion-2","client and resident edges select the correct cards")
	check(await UI.click(self,panel.move_in) and panel.summary.text.contains("进岛"),"title saves without opening a door")
	# The title scene is changed by the real New Game button.
	check(await UI.click(self,panel.find_child("MyAIClose",true,false)),"close stays clickable over the backdrop")
	check(await UI.click(self,entry.menu.get_node("new")),"title starts a real island")
	var deadline:=Time.get_ticks_msec()+15000
	while (not is_instance_valid(current_scene) or current_scene.get("island_ai")==null) and Time.get_ticks_msec()<deadline:
		await process_frame
	if not is_instance_valid(current_scene) or current_scene.get("island_ai")==null:quit(1);return
	var game:Node=current_scene
	game.save_enabled=false
	await process_frame
	check(await UI.click(self,game.island_hud.my_ai_button),"island status opens My AI")
	panel=game.world_door_dialog
	check(panel.selection=="claude" and panel.chosen_resident()=="companion-2" and not game.world_door.server.is_listening(),"saved choices arrive without a connection")
	check(await UI.click(self,panel.move_in) and game.world_door.server.is_listening(),"open button enables MCP")
	check(panel.runtime_summary.text.contains("等待") and not panel.configure_client.disabled,"open door waits for Agent and enables copy")
	check(await UI.click(self,panel.configure_client) and DisplayServer.clipboard_get().contains("claude mcp add"),"Claude copy is wired to the client setup")
	check(await UI.click(self,panel.instructions) and DisplayServer.clipboard_get().contains("companion-2"),"copy uses selected resident")
	await shot("island-mcp-waiting-960")
	check(await UI.click(self,panel.toggle) and not game.world_door.server.is_listening(),"close door works")
	root.size=Vector2i(1440,900)
	await process_frame
	await click_edge(panel.source_buttons.api)
	check(panel.mode=="api" and panel.api_base.is_visible_in_tree(),"island API tab is actionable")
	await shot("island-api-1440")
	check(await UI.click(self,panel.move_in) and game.island_ai.provider=="api" and game.island_ai.rows.has("companion-2"),"API button selects the direct backend for the checked resident")
	check(await UI.click(self,panel.toggle) and game.island_ai.rows.is_empty(),"API disconnect clears the direct link")
	await click_edge(panel.source_buttons.other)
	check(panel.mode=="other" and panel.local_model.is_visible_in_tree(),"island Other tab is actionable")
	await shot("island-other-1440")
	check(await UI.click(self,panel.move_in) and game.island_ai.provider=="local","Other selects Ollama")
	check(await UI.click(self,panel.toggle) and game.island_ai.rows.is_empty(),"disconnect clears Ollama")
	var human:Array=game.world.actors.human.position.duplicate()
	var event:=InputEventMouseButton.new()
	event.position=Vector2(90,440);event.global_position=event.position;event.button_index=MOUSE_BUTTON_LEFT
	for down in [true,false]:
		event.pressed=down;root.push_input(event,true);await process_frame
	check(not panel.visible and not game.world._routes.has("human") and game.world.actors.human.position==human,"outside click closes without sending the player to the map")
	quit(1 if failures else 0)
