extends SceneTree

const Save=preload("res://scripts/save_store.gd")
const Pool=preload("res://scripts/connection_session_pool.gd")
const UI=preload("res://tests/barbecue_ui_fixture.gd")
class Stub extends "res://scripts/companion_link.gd":
	func _start()->bool:return false
	func _send(_payload:Dictionary)->bool:return false

var failures:=0
func _initialize()->void:run.call_deferred()
func check(ok:bool,what:String)->void:
	print("CRESCENT_PROJECT ","PASS " if ok else "FAIL ",what)
	if not ok:failures+=1

func island()->Node:
	set_meta("title_opening","standard")
	var game:Node=load("res://scenes/main_v3.tscn").instantiate()
	game.dialogue_adapter_factory=func(_id,_scope):return Stub.new()
	root.add_child(game)
	game.set_process(false)
	game.save_enabled=false
	return game

func shot(name:String)->void:
	if DisplayServer.get_name()=="headless":return
	await process_frame
	await RenderingServer.frame_post_draw
	var out:=OS.get_environment("CRESCENT_PROJECT_FRAMES")
	if not out.is_empty():root.get_texture().get_image().save_png(out.path_join(name+".png"))

func run()->void:
	var data:=OS.get_environment("HABITAT_DATA_DIR")
	if not data.contains("youqi-"):quit(2);return
	root.size=Vector2i(1280,800)
	root.gui_embed_subwindows=true
	TranslationServer.set_locale("zh")
	Pool.obtain(self,data).factory=func(_id):return Stub.new()
	var game:=island()
	var w:RefCounted=game.world
	var layer:RefCounted=w.flower_creation.creations
	var id:String=layer.SHORE_RESIDENT
	var partial_path:=data.path_join("partial")
	DirAccess.make_dir_recursive_absolute(partial_path)
	for resident in w.director.routines:
		w.director.routines[resident].enabled=false
	var initial_wood:int=w.storage.count("wood")
	check(w.gathering.start("human",{"intent":"gather_wood","tree_count":2}).ok,"test setup starts ordinary player logging")
	for i in 600:
		w.advance(.2)
		if not w.work.jobs.has("human") and not w._routes.has("human"):break
	check(w.storage.count("wood")>initial_wood,"test setup only uses real hauled wood")
	w.director.routines[id].enabled=true
	var human:Array=w.actors.human.position.duplicate()
	var before:int=-1
	var moved:=false
	var saw_placement:=false
	var pos_at_start:=Vector2.INF
	for i in 1350:
		w.advance(.2)
		var current:Dictionary=w.director.brains[id].current
		if current.get("shore_project",false):
			if before<0:
				before=w.storage.count("wood")
				pos_at_start=w.point(w.actors[id])
			moved=moved or w.point(w.actors[id]).distance_to(pos_at_start)>1.0
		if not layer.shore_project.is_empty():
			if layer.shore_project.named==0 and not saw_placement:
				saw_placement=true
				check(layer.shore_owns_bench() and w.storage.count("wood")==before-int(layer.Catalog.bench.material.wood),"first receipt is a real, charged bench before the name exists")
				check(Save.save_world(w,partial_path),"ordinary save captures only the completed placement")
			if layer.shore_project.named>0:break
	check(before>=12 and moved,"local resident chose the project and moved on the normal route (clock=%s, retry=%s, wood=%s, current=%s)"%[w.director.time,layer.shore_try_at,w.storage.count("wood"),w.director.brains[id].current] if not moved else "local resident chose the project and moved on the normal route")
	check(saw_placement and int(layer.shore_project.get("named",0))>0,"naming has a separate committed receipt")
	if layer.shore_project.is_empty():game.queue_free();await process_frame;quit(1);return
	var p:Vector2=w.point(layer.shore_project)
	check(not w.fishing.probe_position("home",p).is_empty(),"actual fishable coast")
	check(w.actors.human.position==human and not w._routes.has("human"),"no movement of the player")
	var placed:int=int(layer.shore_project.placed)
	var named:int=int(layer.shore_project.named)
	check(Save.save_world(w,data),"ordinary save succeeds")
	game.queue_free()
	await process_frame
	game=island()
	w=game.world
	layer=w.flower_creation.creations
	check(layer.shore_project.get("placed")==placed and layer.shore_project.get("named")==named and layer.shore_owns_bench(),"reentry restores the exact bench and receipts")
	check(not w.director.brains[id].current.get("shore_project",false) and layer.shore_plan(id,10000.0).is_empty(),"reentry does not resume or duplicate the project")
	await process_frame
	var panel:Window=game.island_change_panel
	check(panel.visible and panel.unseen(),"unseen project opens the returning player log")
	var go:Button=null
	var copy:=""
	for child in panel.rows.get_children():
		if child is Label:copy+=child.text+"\n"
		if go==null and child is Button:go=child
	check(copy.contains("小白 · 月牙岛钓鱼角") and copy.contains("等鱼来的地方"),"log credits the resident and displays the actual place name: "+copy)
	await shot("return-log")
	if go!=null:
		check(await UI.click(self,go),"real button press reaches Go see")
	check(panel.inspecting and not panel.visible and game.view.center.distance_to(p)<.01 and w.actors.human.position==human,"Go see focuses the bench without moving the player")
	game.view.queue_redraw()
	await shot("fishing-nook")
	var moved_to_bench:bool=w.route_to("human",p)
	for i in 600:
		if not w._routes.has("human"):break
		w.advance(.2)
	check(moved_to_bench and layer.commit("human","name_place",{"position":[p.x,p.y],"label":"海边长椅"},"")=="","player can rename it through normal placement rules")
	panel.open(false)
	var history:Array=panel.rows.get_children().filter(func(child):return child is Label)
	check(history.size()>=2 and "等鱼来的地方" in history[1].text and not "海边长椅" in history[1].text,"later edits never change the name attributed to Xiaobai")
	check(Save.load_world(w,partial_path).get("loaded",false),"save between the two receipts reloads")
	check(layer.shore_owns_bench() and layer.shore_project.named==0 and layer.shore_project.stop=="paused" and layer.shore_plan(id,10000.0).is_empty(),"partial project keeps the bench without restoring an active task")
	panel.open(true)
	var notes:Array=panel.rows.get_children().filter(func(child):return child is Label)
	check(notes.size()>=2 and "还没来得及起名" in notes[1].text,"partial return log says what stopped")
	await shot("partial-log")
	game.queue_free()
	await process_frame
	quit(1 if failures else 0)
