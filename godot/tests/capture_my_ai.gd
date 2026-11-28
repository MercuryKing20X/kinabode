extends "res://tests/capture_world_placement.gd"

const Locale=preload("res://scripts/localization.gd")
var frames_dir:=""

func shot(label:String)->void:
	if frames_dir.is_empty():return
	await process_frame
	root.get_texture().get_image().save_png(frames_dir.path_join(label+".png"))

func wait_wall(test:Callable,seconds:float)->bool:
	var deadline:=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<deadline:
		if test.call():return true
		await process_frame
	return test.call()

func run()->void:
	var data:=OS.get_environment("HABITAT_DATA_DIR")
	if not (data.begins_with("/tmp/kinabode-r9.") or data.begins_with("/tmp/kinabode-r10.")) or OS.get_environment("HABITAT_THINKER_FAKE_DIR").is_empty():quit(2);return
	frames_dir=OS.get_environment("MY_AI_FRAMES")
	root.size=Vector2i(1280,800)
	Pool.obtain(self,data).factory=func(_id):return Stub.new()
	var opening:=OS.get_environment("MY_AI_OPENING")
	if opening.is_empty():opening="standard"
	if OS.get_environment("MY_AI_ENTRY")=="title":
		var title:Node=load("res://scenes/title.tscn").instantiate()
		root.add_child(title);current_scene=title
		await hold(8)
		await shot("title")
		verify(await UI.click(self,title.menu.get_node("connections")),"opened My AI from title")
		await hold(8)
		await shot("title-panel")
		verify(await UI.click(self,title.connection_panel.move_in),"saved title selection via input")
		verify(await UI.click(self,title.menu.get_node("new")),"entered opening")
		await wait_wall(func():return is_instance_valid(current_scene) and current_scene.get("island_ai")!=null,12)
		game=current_scene
		if OS.get_environment("MY_AI_LAYOUT")=="1":
			await connection_layout()
			quit(1 if failures else 0)
			return
	else:
		await start_game(opening)
		await hold(12)
		if game.island_change_panel.visible:
			verify(await UI.click(self,game.island_change_panel.get_ok_button()),"dismissed the return summary")
			await hold(10)
		if OS.get_environment("MY_AI_MOON_PLAYER")=="1":await walk_to_moon()
		await shot("island")
		if OS.get_environment("MY_AI_REOPEN")!="1" and OS.get_environment("MY_AI_SCREEN_ONLY")!="1":
			await choose_from_hud()
	if OS.get_environment("MY_AI_HUD_MATRIX")=="1":
		for resolution in [Vector2i(960,640),Vector2i(1280,800)]:
			root.size=resolution
			for language in ["zh","en"]:
				Locale.select(data,language)
				await key(KEY_SPACE)
				await hold(10)
				if game.island_change_panel.visible:
					await UI.click(self,game.island_change_panel.get_ok_button())
					await hold(10)
				await shot("%s-%s-%d"%[opening,language,resolution.x])
				var visible_text:String=game.day_label.text
				verify(not preload("res://tests/visible_locale_audit.gd").raw_key(visible_text) and str(world().days.day()) in visible_text,"localized visible date: "+visible_text)
	if OS.get_environment("MY_AI_SCREEN_ONLY")=="1":
		quit(0)
		return
	var duration:=OS.get_environment("MY_AI_SECONDS").to_int()
	if OS.get_environment("MY_AI_RECOVERY")=="1":
		await recovery()
		quit(1 if failures else 0)
		return
	if duration>0:
		if OS.get_environment("MY_AI_BOXES")=="1":
			if not verify(await wait_wall(func():return game.island_ai.rows.get("codex",{}).get("last",-1)>=0,120),"resident is living here before recording"):quit(1);return
			await capture_hud_boxes(60)
		await observe_life(duration)
		quit(1 if failures else 0)
		return
	verify(game.island_ai.rows.has("codex"),"restored selected resident")
	verify(await wait_wall(func():
		var row:Dictionary=game.island_ai.rows.get("codex",{})
		return int(row.get("last",-1))>=0 or int(row.get("failures",0))>0,60),"received CLI result")
	print("MY_AI_RESULT ",game.island_ai.status_text(true)," / ",game.island_ai.rows.get("codex",{}).get("error",""))
	verify(game.island_ai.rows.get("codex",{}).get("last",-1)>=0,"valid plan accepted")
	await wait_wall(func():return not game.world.director.brains.codex.intention.basic.result.is_empty(),15)
	print("MY_AI_ACTION ",game.world.director.brains.codex.intention.basic.result)
	if OS.get_environment("MY_AI_PRIVATE")=="1":
		await private_round_trip()
	await shot("connected")
	quit(1 if failures else 0)

func private_round_trip()->void:
	var ai:Node=game.island_ai
	if ai.rows.codex.receipt.is_empty():
		var brain:RefCounted=game.world.director.brains.codex
		print("MY_AI_ACTION_WAIT ",[ai.rows.codex.pending,ai.rows.codex.get("running_action",""),brain.current,brain.eligible(true),brain.busy(),game.world.activities.opening_party,game.world.director.time])
	verify(ai.rows.codex.receipt.get("status")=="completed","world action produced its real completion receipt")
	game.world_door_dialog.show()
	await wait_wall(func():return game.world_door_dialog.summary.text.contains("Last action completed") or game.world_door_dialog.summary.text.contains("上一项行动已完成"),3)
	verify(game.world_door_dialog.summary.text.contains("Last action completed") or game.world_door_dialog.summary.text.contains("上一项行动已完成"),"same panel displays the action receipt")
	await shot("action-receipt")
	game.world_door_dialog.hide()
	game._record_chat("group:all","human","GROUP_MARKER")
	game._select_chat("codex");game.chat.show()
	game.chat_input.text="PRIVATE_HELLO"
	verify(await UI.click(self,game.chat_send_button),"player sends a real private chat input")
	game._select_chat("companion-2")
	var received:bool=await wait_wall(func():return game.dialogue.histories.get("direct:codex",[]).any(func(entry):return entry.text=="Private hello from the island."),12)
	verify(received,"reply returns to the original private channel after switching")
	verify(not game.dialogue.histories.get("direct:companion-2",[]).any(func(entry):return entry.text=="Private hello from the island."),"reply never enters the selected unrelated channel")
	var rows:Array=game.dialogue.histories.get("direct:codex",[])
	var sent:Array=rows.filter(func(entry):return entry.text=="PRIVATE_HELLO")
	var answers:Array=rows.filter(func(entry):return entry.text=="Private hello from the island.")
	verify(sent.size()==1 and answers.size()==1 and answers[0].get("request_id")==sent[0].message_id,"one reply is linked to the exact player message")
	game._select_chat("codex")
	await shot("private-reply")
	var canceled:Dictionary=game._record_chat("direct:codex","human","PRIVATE_HELLO")
	ai.queue_direct("codex",canceled)
	ai.send_prompt("codex",ai.rows.codex,Time.get_ticks_msec())
	verify(ai.rows.codex.has("direct_turn"),"second private request is in flight before stop")
	game._cancel_resident_turn("codex")
	verify(not ai.rows.codex.has("direct_turn") and not ai.rows.codex.has("direct_queue"),"stop removes the request binding")
	await wait_wall(func():return false,1)
	verify(not game.dialogue.histories.get("direct:codex",[]).any(func(entry):return entry.sender_id=="codex" and entry.get("request_id")==canceled.message_id),"stopped turn does not publish a late reply")

func connection_layout()->void:
	var hud:Node=game.island_hud
	var panel:Control=game.world_door_dialog
	for dimensions in [Vector2i(960,640),Vector2i(1280,800),Vector2i(1920,900)]:
		root.size=dimensions
		hud.residents_collapsed=false
		hud.layout_residents()
		await hold(6)
		verify(hud.residents_panel.size.x<=root.size.x*.58,"expanded residents stay within the width cap at "+str(dimensions))
		await shot("residents-"+str(dimensions.x))
		verify(await UI.click(self,hud.my_ai_button),"HUD opens the shared page at "+str(dimensions))
		await hold(5)
		var scroll:ScrollContainer=panel.body.get_parent()
		var visible_area:=scroll.get_global_rect()
		for tile in panel.source_buttons.values()+panel.picks.values():
			verify(visible_area.grow(1).encloses(tile.get_global_rect()),"visible card "+str(tile.name)+" at "+str(dimensions))
		verify(panel.get_global_rect().encloses(panel.move_in.get_global_rect()) and not hud.residents_panel.visible,"primary action fits and resident panel stays hidden")
		verify(hud.my_ai_caption.text.contains(panel.runtime_summary.text.trim_prefix("●  ")),"HUD and panel agree on connection")
		if dimensions.x==960:
			verify(await UI.click(self,panel.source_buttons.claude) and panel.selected_source_id=="claude","Claude source is selectable as a card")
			verify(await UI.click(self,panel.source_buttons.codex) and panel.selected_source_id=="codex","Codex source is selectable as a card")
		await shot("my-ai-"+str(dimensions.x))
		verify(await UI.click(self,panel.find_child("MyAIClose",true,false)),"close panel via its fixed header")

func choose_from_hud()->void:
	await key(KEY_SPACE)
	await hold(4)
	if OS.get_environment("MY_AI_WARDROBE")=="1":
		if game.island_hud.residents_collapsed:await UI.click(self,game.island_hud.collapse_residents)
		verify(await change_appearance(),"picked non-default wardrobe work")
		await hold(8)
	verify(await UI.click(self,game.island_hud.my_ai_button),"opened My AI from HUD")
	await hold(8)
	var panel:Control=game.world_door_dialog
	if OS.get_environment("MY_AI_PROVIDER")=="claude":
		verify(await UI.click(self,panel.source_buttons.claude) and panel.selected_source_id=="claude","selected Claude Code from its card")
	await shot("island-panel")
	verify(await UI.click(self,panel.move_in),"moved in via input")
	var close:Button=panel.find_child("MyAIClose",true,false)
	await UI.click(self,close)

func walk_to_moon()->void:
	var anchor:Array=world().map_anchor("moon.lookout")
	if not verify(anchor.size()==2,"found authored Crescent Island destination"):return
	var point:=Vector2(anchor[0],anchor[1])
	for i in 3:
		if in_view(point):break
		await pan_to(point)
	if not verify(in_view(point),"brought Crescent Island into view using mouse"):return
	for offset in [Vector2(0,2),Vector2(2,0),Vector2(-2,0),Vector2(1,3),Vector2(0,-3)]:
		var at:Vector2=point+offset
		if not world().walkable("home",at) or not in_view(at) or not game.view.hit(game.view.screen(at)).is_empty():continue
		await mouse(game.view.screen(at))
		if await wait_wall(func():return world().point(world().actors.human).distance_to(at)<3,22):
			verify(true,"player walked across the bridge");return
	verify(false,"player walked across the bridge")

func capture_hud_boxes(seconds:int)->void:
	var hud:Control=game.island_hud
	var watched:Array=[hud.my_ai_button,hud.residents_panel]
	watched.append_array(hud.resident_rows.values())
	var baseline:Array=watched.map(func(control):return control.get_global_rect())
	var maximum:=0.0
	var offsets:Dictionary={}
	var hidden:=0
	var frames:=0
	var started:=Time.get_ticks_msec()
	var next_shot:=started
	while Time.get_ticks_msec()-started<seconds*1000:
		await RenderingServer.frame_post_draw
		frames+=1
		for i in watched.size():
			var rect:Rect2=watched[i].get_global_rect()
			var offset:=maxf(rect.position.distance_to(baseline[i].position),rect.end.distance_to(baseline[i].end))
			maximum=maxf(maximum,offset)
			offsets[i]=maxf(offsets.get(i,0.0),offset)
			if not watched[i].is_visible_in_tree():hidden+=1
		if Time.get_ticks_msec()>=next_shot and not frames_dir.is_empty():
			root.get_texture().get_image().save_jpg(frames_dir.path_join("hud-%07d.jpg"%(Time.get_ticks_msec()-started)),.8)
			next_shot=Time.get_ticks_msec()+100
	print("MY_AI_HUD_BOXES ",JSON.stringify({"frames":frames,"duration_ms":Time.get_ticks_msec()-started,"max_offset_px":maximum,"hidden_control_frames":hidden,"controls":watched.size(),"offsets":offsets}))
	verify(maximum==0 and hidden==0,"right-side HUD and resident rows stayed visible and fixed")

func observe_life(seconds:int)->void:
	var started_at:=Time.get_ticks_msec()
	var next_sample:=started_at
	var previous:Dictionary={}
	var quiet:=0
	var max_quiet:=0
	var previous_position:Vector2=world().point(world().actors.codex)
	var number:=0
	while Time.get_ticks_msec()-started_at<seconds*1000:
		await process_frame
		var now:=Time.get_ticks_msec()
		if now<next_sample:continue
		next_sample=now+1000
		var actor:Dictionary=world().actors.codex
		var position:Vector2=world().point(actor)
		var brain:RefCounted=world().director.brains.codex
		var row:Dictionary=game.island_ai.rows.get("codex",{})
		var state:={"plan":row.get("reason",""),"failure":row.get("error",""),"failures":row.get("failures",0),"result":row.get("receipt",{}).duplicate(true)}
		if previous!=state:
			print("MY_AI_OBSERVED ",now-started_at," ",JSON.stringify(state))
			previous=state
		if game.playground.kind=="shuttlecock" and game.playground.assembly_ready and not game.playground.members.is_empty() and game.playground.beat>=1 and not has_meta("group_play_seen"):
			set_meta("group_play_seen",true)
			print("MY_AI_GROUP_PLAY ",game.playground.members)
		if position.distance_to(previous_position)<.05 and brain.current.is_empty() and not world().work.jobs.has("codex"):quiet+=1
		else:quiet=0
		max_quiet=maxi(quiet,max_quiet)
		previous_position=position
		number+=1
		if number%15==1:print("MY_AI_SAMPLE ",number," position=",position," activity=",brain.current.get("action","")," thinking=",not row.get("flight",{}).is_empty())
		if not frames_dir.is_empty():
			var image:=root.get_texture().get_image()
			if image!=null and not image.is_empty():image.save_jpg(frames_dir.path_join("frame-%04d.jpg"%number),.78)
	print("MY_AI_IDLE_MAX_SECONDS ",max_quiet)

func recovery()->void:
	var row:Dictionary=game.island_ai.rows.codex
	verify(await wait_wall(func():return row.failures>=1,45),"first failure received")
	print("MY_AI_FIRST ",game.island_ai.status_text(true))
	verify(not game.island_ai.disconnected(),"first failure is not disconnected")
	await shot("first-failure")
	verify(await wait_wall(func():return row.failures>=3,115),"three consecutive failures")
	print("MY_AI_THIRD ",game.island_ai.status_text(true))
	verify(game.island_ai.disconnected(),"third failure is disconnected")
	await shot("disconnected")
	var fixture:=FileAccess.open(OS.get_environment("HABITAT_THINKER_FAKE_DIR").path_join("mode"),FileAccess.WRITE)
	fixture.store_string("gesture");fixture.close()
	verify(await UI.click(self,game.island_hud.my_ai_button),"status opens configuration")
	await hold(12)
	var button:Button=game.world_door_dialog.retry_button
	verify(await UI.click(self,button),"one-click reconnect")
	verify(await wait_wall(func():return row.last>=0 and row.failures==0,65),"valid reply restored living state")
	await shot("reconnected")
