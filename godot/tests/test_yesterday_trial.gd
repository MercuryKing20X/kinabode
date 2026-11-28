extends SceneTree
const Save=preload("res://scripts/save_store.gd")
const Fishing=preload("res://tests/fishing_fixture.gd")
const WHITE="codex"
const BLUE="companion-2"
var game:Node
var w:RefCounted
var dir:String
var failures:=0
var checks:=0

func _initialize()->void:run.call_deferred()

func check(ok:bool,label:String)->void:
	checks+=1
	print("YESTERDAY ",label,": ",ok)
	if not ok:failures+=1

func advance(delta:=.1)->void:
	w.advance(delta)
	game.autonomy.tick(delta)
	game.autonomy.meetings.deliver()

func facts()->Array:
	return game.memory_books.list_for(WHITE,"facts").filter(func(e):
		var f:Dictionary=e.params.get("legacy",{})
		return f.get("kind")=="fishing_together" and BLUE in e.participants)

func run()->void:
	dir=OS.get_environment("HABITAT_DATA_DIR")
	var mode:=OS.get_environment("HABITAT_YESTERDAY_TEST")
	if not dir.contains("youqi-test-") or mode not in ["prepare","recall","forgotten","busy","play"]:quit(2);return
	OS.set_environment("HABITAT_OPENING","showcase")
	game=load("res://scenes/main_v3.tscn").instantiate()
	root.add_child(game)
	game.save_enabled=false
	game.set_process(false)
	await process_frame
	w=game.world
	if mode=="play":
		game.company.return_scene.clear()
		w.activities.set_followers([],[],false)
		w.director.set_all_enabled(false)
		advance()
		w.director.routines[WHITE].set_enabled(true)
		w.director.routines[BLUE].set_enabled(true)
		w.director.brains[BLUE].next_decision=w.director.time+1
		game.view.follow_actor=WHITE
		game.view.follow_player=true
		game.save_enabled=true
		game.set_process(true)
		return
	game.memory_life.set_process(false)
	game.life_archive.set_process(false)
	w.director.set_all_enabled(false)
	game.autonomy.refresh_support()
	if mode=="prepare":
		prepare()
	else:
		await compare(mode)
	print("Yesterday trial: ",checks," checks, ",failures," failed")
	quit(1 if failures else 0)

func prepare()->void:
	var started:=false
	for spot in w.fishing.nearby_shores("human",32):
		if not Fishing.walk(w,"human",spot.position):continue
		var offer:Dictionary=w.fishing.invite_host([WHITE,BLUE])
		if offer.get("accepted",[]).size()==2:started=true;break
		for id in offer.get("accepted",[]):w.work.stop(id)
	check(started,"host invited both through the fishing system")
	if not started:return
	for i in range(2500):
		advance()
		if not w.work.jobs.has(WHITE) and not w.work.jobs.has(BLUE):break
	check(not facts().is_empty(),"actual overlapping fishing produced a game fact")
	if facts().is_empty():return
	for id in [WHITE,BLUE]:
		var fish:Dictionary=w.fishing.held(id)
		check(not fish.is_empty() and w.fishing.host_stock_nearest(fish.id).ok,"host places the actual catch of "+id)
	check(w.days.day()==1,"catch landed yesterday")
	for i in range(16000):
		if w.days.day()>1:break
		w.advance(.1)
	w.activities.set_followers([],[],true)
	var camp:RefCounted=w.barbecues["home.barbecue"]
	var p:Vector2=w.nearest_walkable("home",w.point(camp.station)+Vector2(0,3))
	var reached:=Fishing.walk(w,"human",[p.x,p.y])
	check(reached and camp.fireside.light_host().ok,"host lights a real fire on day two")
	if not reached or not camp.fireside.burning():return
	check(camp.fireside.invite([WHITE,BLUE]).ok,"host invites both to a real meal")
	check(camp.fireside.roast_host("single:mushroom").ok,"host starts roasting")
	for i in range(2200):
		w.advance(.1)
		if [WHITE,BLUE].all(func(id):return int(w.hunger.states[id].meals)>0) and camp.fireside.jobs.is_empty():break
	check([WHITE,BLUE].all(func(id):return w.hunger.rank(id)<2 and int(w.hunger.states[id].meals)>0),"both really ate and are free for a leisure outing")
	check(Save.save_world(w,dir),"day two was written by normal save code")

func compare(mode:String)->void:
	var rows:=facts()
	check(w.days.day()==2 and not rows.is_empty(),"reload retained the actual prior day and memory")
	if rows.is_empty():return
	var old:Dictionary=rows[-1].params.legacy
	var destination:=Vector2(old.position[0],old.position[1])
	if mode=="forgotten":
		for e in rows:check(game.memory_books.remove(e.id),"forget original source")
	w.activities.set_followers([],[],true)
	advance()
	var busy_route:Variant=null
	if mode=="busy":
		var point:Vector2=w.point(w.actors[BLUE])
		for offset in [Vector2(18,0),Vector2(-18,0),Vector2(0,18),Vector2(0,-18)]:
			if w.route_to(BLUE,point+offset):
				busy_route=w._routes.get(BLUE)
				break
		check(busy_route!=null,"blue already has an independent World route")
	w.director.routines[WHITE].set_enabled(true)
	w.director.routines[BLUE].set_enabled(true)
	var human:Array=w.actors.human.position.duplicate()
	var stock:Dictionary=w.storage.saved()
	var fish:Dictionary=w.fishing.fish.duplicate(true)
	var meet:RefCounted=game.autonomy.meetings
	var filming:=mode=="recall" and DisplayServer.get_name()!="headless"
	var seen_together:=-1
	if filming:
		game.view.follow_actor=WHITE
		game.view.follow_player=true
	for i in range((2850 if filming else 950) if mode=="recall" else 15):
		advance(1.0/30 if filming else .1)
		if filming:
			await process_frame
		if mode=="busy" and meet.records.any(func(e):return e.get("decision")=="declined"):break
		if mode=="recall" and meet.records.any(func(e):return e.event=="heart_peer_together"):
			if not filming:break
			if seen_together<0:
				seen_together=i
				await RenderingServer.frame_post_draw
				var image:=root.get_texture().get_image()
				check(image.save_png(dir.path_join("yesterday-shore.png"))==OK,"real viewport at the reunion")
			if i-seen_together>=120:break
	var invitations:Array=meet.records.filter(func(e):return not e.get("recall_id","").is_empty())
	if invitations.is_empty() and mode!="forgotten":
		var brain:RefCounted=w.director.brains[WHITE]
		print("RECALL STATE ",[w.days.day(),brain.current,brain.active(),brain.eligible(),brain.busy(),meet.gate(WHITE),w.activities.following,w.actors[WHITE].region_id,w.director.model_controlled(WHITE),w.director.model_controlled(BLUE),brain.intention.outings.yesterday_trial,brain.intention.outings.meetings!=null,w.walkable("home",destination),old,meet.records])
	check(invitations.size()==(0 if mode=="forgotten" else 1),"recall invitation matches the chosen condition")
	if mode=="recall":
		check(meet.records.any(func(e):return e.event=="heart_peer_together"),"both residents actually arrived together")
		check(w.point(w.actors[WHITE]).distance_to(destination)<=1,"returned to the recorded shore")
	if mode=="busy":
		check(meet.records.any(func(e):return e.get("decision")=="declined"),"blue declined")
		check(is_same(w._routes.get(BLUE),busy_route),"blue kept her own route")
	check(w.actors.human.position==human and w.storage.saved()==stock and w.fishing.fish==fish,"no human movement, stock change or new fish")
