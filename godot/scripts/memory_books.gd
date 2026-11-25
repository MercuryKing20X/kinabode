extends RefCounted
signal entry_deleted(entry:Dictionary)
const Text=preload("res://scripts/localization.gd")
var life_archive_ref:WeakRef
var directory:=""
var entries:Dictionary={}
var deleted:Dictionary={}
var card_limit:=2200
var error:=""
var dirty_daily:Dictionary={}
var latest_ai:Dictionary={}
var quote_limit:=64
var memory_box=preload("res://scripts/memory_box.gd").new()
var box_write_failed:=false
var interests:Dictionary={}
var interest_sources:Dictionary={}
var self_pages:Dictionary={}
var visit_preferences:Dictionary={}
var forgotten_notice:Dictionary={}
func setup(base:String)->bool:
	memory_box.setup(base)
	var config:Variant=decode(FileAccess.get_file_as_string("res://content/memory-books.json"))
	if config is Dictionary:
		card_limit=clampi(int(config.get("card_chars",2200)),256,4000)
		quote_limit=clampi(int(config.get("ai_quote_limit",64)),1,256)
	directory=base.path_join("memories")
	if DirAccess.make_dir_recursive_absolute(directory)!=OK:return false
	var dirty:Variant=read_json(directory.path_join("dirty-daily.json"))
	if dirty is Dictionary:dirty_daily=dirty
	var tomb:Variant=read_json(directory.path_join("deleted.json"))
	if tomb is Dictionary:deleted=tomb
	for name in DirAccess.get_files_at(directory):
		if not name.ends_with(".entry.json"):continue
		var value:Variant=read_json(directory.path_join(name))
		if not valid(value) and FileAccess.file_exists(directory.path_join(name)+".bak"):value=decode(FileAccess.get_file_as_string(directory.path_join(name)+".bak"))
		if valid(value):
			if deleted.has(value.id):
				memory_box.erase(value)
			else:
				entries[value.id]=value
				if not memory_box.append(value, false):box_write_failed=true
				if not str(value.photo_id).is_empty():mirror_photo(value)
	for restored in memory_box.recoverable_entries():
		if not valid(restored) or restored.id!=(str(restored.resident_id)+"|"+str(restored.world_id)+"|"+str(restored.event_id)+"|"+str(restored.layer)).sha256_text():continue
		if deleted.has(restored.id):
			if not memory_box.erase(restored):box_write_failed=true
		elif not entries.has(restored.id):
			entries[restored.id]=restored
	# Complete dependency cleanup if the last session ended after recording a tombstone.
	for key in entries.keys():
		if not entries.has(key):continue
		var entry:Dictionary=entries[key]
		for source_id in entry.params.get("source_ids",[]):
			if deleted.has(source_id) and not entry.params.get("archive_summary",false):
				invalidate_dependent(key,source_id)
				if not entries.has(key):break
	for entry in entries.values():
		if entry.params.has("visit_preference"):update_visit_preference(entry.resident_id)
	for id in memory_box.rows:
		var folder:String=memory_box.box(id)
		var self_path:String=folder.path_join("self.md")
		var proof_path:String=folder.path_join("self-proof.json")
		if not memory_box.safe_path(proof_path) or not memory_box.safe_path(self_path):continue
		var proof:Variant=read_json(proof_path)
		if proof is Dictionary and proof.get("source_ids") is Array:
			if proof.source_ids.all(func(source_id):return entries.has(source_id) and entries[source_id].resident_id==id):
				if memory_box.file_size(self_path)<=memory_box.SELF_CHARS*4+1:
					var text:=FileAccess.get_file_as_string(self_path).left(memory_box.SELF_CHARS) if FileAccess.file_exists(self_path) else ""
					self_pages[id]={"text":text.strip_edges(),"source_ids":proof.source_ids,"public":proof.get("public",false)==true}
			elif FileAccess.file_exists(self_path):
				memory_box.atomic_text(self_path,"")
	return true
func decode(text:String)->Variant:
	var parser:=JSON.new()
	return parser.data if parser.parse(text)==OK else null
func read_json(path:String)->Variant:
	var value:Variant=decode(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if value==null and FileAccess.file_exists(path+".bak"):value=decode(FileAccess.get_file_as_string(path+".bak"))
	return value
func atomic(path:String,value:Variant)->bool:
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null:return false
	file.store_string(JSON.stringify(value));file.flush();file.close()
	if FileAccess.file_exists(path):
		var old:Variant=decode(FileAccess.get_file_as_string(path))
		if old!=null:DirAccess.copy_absolute(path,path+".bak")
	return DirAccess.rename_absolute(path+".tmp",path)==OK
func valid(value:Variant)->bool:
	if not value is Dictionary or JSON.stringify(value).to_utf8_buffer().size()>65536:return false
	for field in ["resident_id","world_id","event_id","text","source"]:
		if not value.get(field) is String:return false
	if not value.get("id") is String or value.id.length()!=64 or not value.id.is_valid_hex_number(false):return false
	if not value.get("photo_id","") is String:return false
	if value.get("layer") not in ["facts","about_you","feelings","letters","daily"] or not value.get("participants") is Array or not value.get("params") is Dictionary:return false
	for field in ["day","at"]:
		if not (value.get(field) is int or value.get(field) is float) or not is_finite(value[field]) or value[field]<0:return false
	return value.day==floor(value.day) and value.text.length()<=12000 and value.participants.all(func(id):return id is String)
func add(resident:String,world_id:String,event_id:String,layer:String,text:String,params:Dictionary={},day:int=1,source:String="game",participants:Array=[],at:float=0.0)->bool:
	var id:String=(resident+"|"+world_id+"|"+event_id+"|"+layer).sha256_text()
	if entries.has(id) or deleted.has(id):return false
	var entry:Dictionary={"id":id,"resident_id":resident,"world_id":world_id,"event_id":event_id,"layer":layer,"text":text,"params":params.duplicate(true),"day":day,"at":Time.get_unix_time_from_system() if at<=0 else at,"source":source,"participants":participants.duplicate(),"photo_id":""}
	if directory.is_empty() or not valid(entry) or not atomic(directory.path_join(id+".entry.json"),entry):return false
	entries[id]=entry
	if not memory_box.append(entry):box_write_failed=true
	return true
func remove(id:String)->bool:
	if not entries.has(id):
		var changed:=false
		for key in entries.keys():
			if not entries.has(key):continue
			var entry:Dictionary=entries[key]
			if entry.params.get("archive_summary",false) and entry.params.quotes.has(id):
				var next_entry:Dictionary=entry.duplicate(true);next_entry.params.quotes.erase(id);next_entry.params.source_ids=next_entry.params.quotes.keys()
				if next_entry.params.quotes.is_empty():remove(key)
				elif atomic(directory.path_join(key+".entry.json"),next_entry):entries[key]=next_entry
				changed=true
		return changed
	var next:Dictionary=deleted.duplicate();next[id]=true
	var origin:Dictionary=entries[id]
	var fish_id:String=memory_box.fish_receipt(origin)
	var aliases:Array=[]
	if not fish_id.is_empty():
		for e in entries.values():
			if e.id!=id and not deleted.has(e.id) and e.resident_id==origin.resident_id and e.world_id==origin.world_id and memory_box.fish_receipt(e)==fish_id:
				aliases.append(e.id)
				next[e.id]=true
	if not atomic(directory.path_join("deleted.json"),next):return false
	var erased:Dictionary=entries[id].duplicate(true)
	if erased.layer=="daily":
		dirty_daily[erased.resident_id+":"+erased.world_id+":"+str(erased.day)]={"resident_id":erased.resident_id,"world_id":erased.world_id,"day":erased.day}
		atomic(directory.path_join("dirty-daily.json"),dirty_daily)
	deleted=next;entries.erase(id)
	if erased.params.has("visit_preference"):update_visit_preference(erased.resident_id)
	if erased.layer=="facts" and not erased.params.get("human_quote",false):
		forgotten_notice[erased.resident_id]=true
	if not memory_box.erase(erased):box_write_failed=true
	if id in interest_sources.get(erased.resident_id,[]):
		interests.erase(erased.resident_id)
		interest_sources.erase(erased.resident_id)
		var box_folder:String=memory_box.box(erased.resident_id)
		if not box_folder.is_empty() and not memory_box.atomic_text(box_folder.path_join("likes.json"),"{}\n"):box_write_failed=true
	if id in self_pages.get(erased.resident_id,{}).get("source_ids",[]):
		self_pages.erase(erased.resident_id)
		var folder:String=memory_box.box(erased.resident_id)
		if not folder.is_empty() and not memory_box.atomic_text(folder.path_join("self.md"),""):box_write_failed=true
	entry_deleted.emit(erased)
	# Derived summaries are invalidated, never used after a source is removed.
	for key in entries.keys():
		if entries.has(key) and id in entries[key].params.get("source_ids",[]):invalidate_dependent(key,id)
	if erased.layer=="about_you" and erased.params.get("kind","")!="portrait":
		for source_id in erased.params.get("source_ids",[]):remove(source_id)
	for alias in aliases:
		if entries.has(alias):remove(alias)
	return true

func invalidate_dependent(id:String,source_id:String)->void:
	var entry:Dictionary=entries[id]
	if entry.layer=="daily" and entry.params.get("writing_template","")=="diary":
		var clipped:Dictionary=entry.duplicate(true)
		var p:Dictionary=clipped.params
		var prior:Array=p.get("source_ids",[])
		if source_id not in prior:return
		p.source_ids=prior.filter(func(key):return key!=source_id)
		var interest:Array=p.get("interest_sources",[])
		if source_id in interest or source_id in p.get("interest_proof",[]):
			p.source_ids=p.source_ids.filter(func(key):return key not in interest)
			p.erase("interest_sources")
			p.erase("interest_proof")
			if p.has("interest_line"):p.erase("interest_line")
			elif not p.get("missed_wishes",[]).is_empty():p.missed_wishes.pop_back()
		p.human_quote=p.source_ids.any(func(key):return entries.has(key) and entries[key].params.get("human_quote",false))
		if not p.source_ids.is_empty() or not p.get("missed_wishes",[]).is_empty():
			if save_diary(clipped):return
	# Free-form writing has no per-sentence proof; hiding all of it is safe.
	remove(id)

func save_diary(entry:Dictionary)->bool:
	if not valid(entry):return false
	if not memory_box.append(entry,true):box_write_failed=true;return false
	if not atomic(directory.path_join(entry.id+".entry.json"),entry):return false
	entries[entry.id]=entry
	return true
func list_for(resident:String,layer:String="")->Array:
	var result:Array=entries.values().filter(func(e):return e.resident_id==resident and (layer.is_empty() or e.layer==layer))
	result.sort_custom(func(a,b):return a.at<b.at if a.at!=b.at else a.id<b.id)
	return result.duplicate(true)

func scene_card(resident:String,scene:Dictionary,channel:String="")->Dictionary:
	var candidates:Array=list_for(resident)
	if channel=="group:all":
		candidates=candidates.filter(func(e):return e.params.get("channel","")=="group:all" or (e.layer=="facts" and not e.params.get("human_quote",false)))
	var context:Dictionary=scene.duplicate()
	var page:Dictionary=self_pages.get(resident,{})
	if channel!="group:all" or page.get("public",false):context["self_text"]=page.get("text","")
	return memory_box.card(candidates,render,context,Time.get_unix_time_from_system(),interests.get(resident,{}))

func reflect_self(id:String,text:String,sources:Array,public:bool=false)->void:
	var folder:String=memory_box.box(id)
	if folder.is_empty() or not FileAccess.file_exists(folder.path_join("identity.json")):return
	if not sources.all(func(source_id):return entries.has(source_id) and entries[source_id].resident_id==id):return
	var clipped:String=text.left(memory_box.SELF_CHARS)
	# Write proof before content so a crash cannot reattach old text to new proof.
	if not memory_box.atomic_text(folder.path_join("self.md"),""):box_write_failed=true;return
	if not memory_box.atomic_text(folder.path_join("self-proof.json"),JSON.stringify({"source_ids":sources,"public":public})+"\n"):box_write_failed=true;return
	if not memory_box.atomic_text(folder.path_join("self.md"),clipped+"\n"):box_write_failed=true;return
	self_pages[id]={"text":clipped,"source_ids":sources.duplicate(),"public":public}

func reflect_interest(id:String,world_id:String,day:int)->Dictionary:
	var days:Dictionary={}
	var proof:Array=[]
	for entry in list_for(id,"facts"):
		if entry.world_id!=world_id or entry.day<=0 or entry.day>day or entry.source!="game":continue
		if memory_box.kind(entry)!="fishing_catch":continue
		if entry.params.get("legacy",{}).get("facts",{}).get("catcher_id","")!=id:continue
		if entry.params.get("memory_box_mood","")!="joy":continue
		days[int(entry.day)]=true
		proof.append(entry.id)
	var result:Dictionary={}
	if not days.is_empty():
		var newest:int=days.keys().max()
		result.fishing={"strength":minf(1.0,days.size()*float(memory_box.config.interest_per_day)),
			"state":"missing" if day-newest>=int(memory_box.config.interest_missing_days) else "growing"}
	interests[id]=result
	interest_sources[id]=proof
	var folder:String=memory_box.box(id)
	if not folder.is_empty() and FileAccess.file_exists(folder.path_join("identity.json")) and not memory_box.atomic_text(folder.path_join("likes.json"),JSON.stringify(result)+"\n"):box_write_failed=true
	return result

func fishing_bias(id:String)->float:
	var value:Dictionary=interests.get(id,{}).get("fishing",{})
	return clampf(float(value.get("strength",0)),0.0,1.0)*float(memory_box.config.get("fish_weight_cap",0))
func diary_sources(entry:Dictionary)->Array:
	var result:Array=[]
	if entry.params.get("writing_template","")!="diary":return result
	for id in entry.params.get("source_ids",[]):
		if entries.has(id) and not deleted.has(id) and id not in entry.params.get("interest_sources",[]):
			result.append(entries[id].duplicate(true))
	return result

func render(entry:Dictionary,show_diary_sources:=true)->String:
	if entry.params.get("writing_template","") in ["diary","letter"]:
		var english:bool=Text.revision().begins_with("en")
		var snippets:Array=[]
		for id in entry.params.get("source_ids",[]):
			if id in entry.params.get("interest_sources",[]):continue
			if entries.has(id) and not deleted.has(id):snippets.append(render(entries[id]).left(180))
		var events:String=" / ".join(snippets)
		if entry.params.writing_template=="letter":return ("Dear you, I wanted to keep this little moment with you: " if english else "给你：想把今天这件小事留给你：")+events+(". From, "+display_name(entry.resident_id) if english else "。——"+display_name(entry.resident_id))
		var result:String=("Day "+str(int(entry.day))+" · Tonight" if english else "第 "+str(int(entry.day))+" 天 · 今夜")
		if show_diary_sources or events.is_empty():
			result+="\n"+(("Today I want to remember: " if english else "今天想记下：")+events if not events.is_empty() else ("No new shared moments were recorded today. I leave this page quiet." if english else "今天没有记下新的共同经历，就留一页安静。"))
		for pair in entry.params.get("missed_wishes",[]):
			if pair is Array and pair.size()==2 and pair.all(func(item):return item is String):result+="\n"+pair[1 if english else 0]
		var interest:Array=entry.params.get("interest_line",[])
		if interest.size()==2:result+="\n"+str(interest[1 if english else 0])
		return result
	if entry.text=="memory.localized_fact":return str(entry.params.localized.get("en" if Text.revision().begins_with("en") else "zh",""))
	if entry.params.get("archive_summary",false):
		var quotes:Array=entry.params.quotes.values().map(func(value):return str(value))
		return Text.text("memory.daily_chat").replace("{count}",str(quotes.size()))+" · "+" / ".join(quotes)
	var line:String=Text.text(entry.text) if Text.entries.has(entry.text) else entry.text
	for key in entry.params:line=line.replace("{"+str(key)+"}",str(entry.params[key]))
	return line
func card(resident:String,query:String="",channel:String="",level:String="")->Dictionary:
	var life:bool=level=="lifeblood"
	var limit:int=10000 if life else card_limit
	var all:Array=list_for(resident)
	if channel=="group:all":
		all=all.filter(func(e):return e.params.get("channel","")=="group:all" or (e.layer=="facts" and not e.params.get("human_quote",false)))
	var summaries:Array=all.filter(func(e):return e.layer=="daily")
	var latest_days:Array=[]
	for e in summaries:
		var day_key:String=e.world_id+":"+str(e.day)
		if day_key in latest_days:latest_days.erase(day_key)
		latest_days.append(day_key)
	latest_days=latest_days.slice(-30 if life else -3)
	var days:Array=summaries.filter(func(e):return e.world_id+":"+str(e.day) in latest_days)
	var about:Array=all.filter(func(e):return e.layer=="about_you")
	if not life:about=about.slice(-10)
	var facts:Array=all.filter(func(e):return e.layer=="facts")
	var relevant:Array=facts.duplicate()
	if query.is_empty():relevant.reverse()
	else:
		var scores:Dictionary={}
		for fact in facts:scores[fact.id]=relevance(fact,query)
		relevant.sort_custom(func(a,b):
			var sa:float=scores[a.id];var sb:float=scores[b.id]
			return a.at>b.at if sa==sb else sa>sb)
	var result:Dictionary={"daily":[],"about_you":[],"facts":[]};
	if life:result.important=[]
	var used:=0
	for pair in [["daily",days],["about_you",about],["facts",relevant.slice(0,20 if life else 5)],["important",all.filter(func(e):return life and (e.layer=="letters" or e.params.get("kind","")=="weekly" or e.event_id.begins_with("anniversary:") or e.text=="memory.first_fish")).slice(-12)]]:
		var section_used:=0
		var quota:int={"daily":3000,"about_you":2200,"facts":3000,"important":1800}.get(pair[0],0) if life else limit
		for e in pair[1]:
			var text:String=render(e)
			if life:text=text.left(96 if pair[0]=="about_you" else 36 if pair[0]=="daily" else 86 if pair[0]=="facts" else 180)
			var cost:int=text.length()+64
			if used+cost>limit or section_used+cost>quota or not result.has(pair[0]):continue
			result[pair[0]].append({"id":e.id,"text":text});used+=cost;section_used+=cost
	return result
func relevance(entry:Dictionary,query:String)->float:
	var text:String=(render(entry)+" "+JSON.stringify(entry.params)+" "+" ".join(entry.participants)).to_lower()
	var q:String=query.to_lower()
	for group_text in Text.source("life.synonyms").split(";"):
		var group:Array=Array(group_text.split("|"))
		if group.any(func(w):return q.contains(w)):
			for word in group:q+=" "+word
	var score:=0.0
	var seen:Dictionary={}
	for i in range(q.length()):
		var word:String=q.substr(i,2)
		if word.strip_edges().length()<2 or seen.has(word):continue
		seen[word]=true
		if text.contains(word):score+=8.0 if query.to_lower().contains(word) else 2.0
	for person in entry.participants:
		if q.contains(person):score+=8.0
	if q.contains(str(entry.day)):score+=1.0
	return score

func migrate(world:RefCounted)->Dictionary:
	var counts:Dictionary={};world.memories.sync()
	for raw in world.memories.records:
		var count:int=ingest(world,raw)
		if count>0:counts[raw.kind]=int(counts.get(raw.kind,0))+count
	for actor in world.journal.discoveries:
		for key in world.journal.discoveries[actor]:
			if actor=="human":continue
			var fact:Dictionary=world.journal.discoveries[actor][key]
			if add(actor,world.world_id,"journal:"+key,"facts","memory.first_fish",{"fish":key,"legacy":fact},world.days.day(),"game",[actor],float(fact.caught_at)):counts.journal=int(counts.get("journal",0))+1
	return counts
func ingest(world:RefCounted,raw:Dictionary,legacy:bool=true)->int:
	var count:=0
	var described:Dictionary=world.memories._describe(raw)
	var params:Dictionary={"legacy":raw.duplicate(true)}
	if raw.kind=="story_chapter":params["source_ids"]=raw.facts.source_ids.duplicate()
	if not legacy:params["localized"]={"zh":world.memories._describe(raw,"zh").summary,"en":world.memories._describe(raw,"en").summary}
	for actor in raw.participants:
		if actor=="human":continue
		var personal:Dictionary=params.duplicate(true)
		if not legacy and world.get("hearts")!=null:
			personal["memory_box_mood"]=world.hearts.dominant(actor)
			personal["memory_box_real_time"]=Time.get_unix_time_from_system()
		if add(actor,raw.world_id,raw.id,"facts",str(described.summary) if legacy else "memory.localized_fact",personal,0 if legacy else world.days.day(),"game",raw.participants,raw.occurred_at):count+=1
	return count
func remember_chat(resident:String,world_id:String,event_id:String,text:String,day:int,channel:String="")->void:
	add(resident,world_id,event_id,"facts",text,{"human_quote":true,"channel":channel},day,"local",["human",resident])
	var normalized:=text.strip_edges().to_lower().rstrip("。！.!？?")
	var preference:int=-1 if normalized in [Text.source("memory.box_visit_less"),Text.source("memory.box_visit_less_alt"),"please visit me less","don't visit me so often"] else (1 if normalized in [Text.source("memory.box_visit_more"),Text.source("memory.box_visit_more_alt"),"please visit me more","spend more time with me"] else 0)
	if preference!=0 and channel=="direct:"+resident:
		if add(resident,world_id,event_id,"about_you",text,{"human_quote":true,"channel":channel,"visit_preference":preference,"source_ids":[(resident+"|"+world_id+"|"+event_id+"|facts").sha256_text()]},day,"local",["human",resident]):
			update_visit_preference(resident)
	if text.begins_with(Text.source("memory.like_prefix")) or text.to_lower().begins_with("i like "):
		add(resident,world_id,event_id,"about_you",text,{"human_quote":true,"channel":channel,"source_ids":[(resident+"|"+world_id+"|"+event_id+"|facts").sha256_text()]},day,"local",["human",resident])
	var quotes:Array=list_for(resident).filter(func(e):return e.params.get("human_quote",false))
	while quotes.size()>2000:
		var old:Dictionary=quotes.pop_front()
		if not archive_quote(old):break

func update_visit_preference(id:String)->void:
	var notes:Array=list_for(id,"about_you").filter(func(entry):
		var setting:Variant=entry.params.get("visit_preference")
		return (setting is int or setting is float) and absf(float(setting))==1.0 and entry.params.get("channel")=="direct:"+id)
	visit_preferences[id]=int(notes[-1].params.visit_preference) if not notes.is_empty() else 0
func archive_quote(old:Dictionary)->bool:
	var candidates:Array=list_for(old.resident_id,"daily").filter(func(e):return e.world_id==old.world_id and e.day==old.day and e.params.get("channel","")==old.params.get("channel","") and e.params.get("archive_summary",false) and e.params.quotes.size()<32)
	var summary:Dictionary
	if candidates.is_empty():
		var event_id:String="chat-summary:"+Crypto.new().generate_random_bytes(12).hex_encode()
		if not add(old.resident_id,old.world_id,event_id,"daily","memory.daily_chat",{"archive_summary":true,"quotes":{},"source_ids":[],"channel":old.params.get("channel","")},int(old.day),"local",old.participants,old.at):return false
		summary=entries[(old.resident_id+"|"+old.world_id+"|"+event_id+"|daily").sha256_text()].duplicate(true)
	else:summary=candidates[-1].duplicate(true)
	summary.params.quotes[old.id]=str(old.text).left(80)+("…" if str(old.text).length()>80 else "")
	summary.params.source_ids=summary.params.quotes.keys()
	if not atomic(directory.path_join(summary.id+".entry.json"),summary):return false
	entries[summary.id]=summary
	# Retention is not a player deletion: keep independently retained preferences.
	var next:Dictionary=deleted.duplicate();next[old.id]=true
	if not atomic(directory.path_join("deleted.json"),next):return false
	deleted=next;entries.erase(old.id)
	DirAccess.remove_absolute(directory.path_join(old.id+".entry.json"))
	return true

func export_html(path:String,include_quotes:bool=true)->bool:
	var html:="<!doctype html><meta charset='utf-8'><title>"+Text.text("memory.album").xml_escape()+"</title><style>body{max-width:900px;margin:3em auto;background:#fff6e5;color:#352b30;font:18px sans-serif}article{padding:1em;border-bottom:1px solid #ccb}nav{position:sticky;top:0;background:#fff6e5}</style>"
	var residents:Array=[]
	for e in entries.values():
		if e.resident_id not in residents:residents.append(e.resident_id)
	var day_values:Array=entries.values().map(func(e):return int(e.day))
	html+="<style>.cover,.page{min-height:80vh;padding:3em;box-shadow:0 4px 18px #4323;background:#fffdf5;margin:2em 0}.letter{border:1px dashed #a98;padding:2em}img{max-width:100%;image-rendering:pixelated}h2{break-before:page}</style><section class=cover><h1>"+Text.text("life.cover").xml_escape()+"</h1><p>"+str(day_values.min() if not day_values.is_empty() else 0)+" — "+str(day_values.max() if not day_values.is_empty() else 0)+"</p><p>"+Text.text("life.friends").xml_escape()+"</p></section><nav>"
	for resident in residents:html+="<a href='#"+str(resident).xml_escape()+"'>"+display_name(str(resident)).xml_escape()+"</a> · "
	html+="</nav>"
	for resident in residents:
		html+="<h1 id='"+str(resident).xml_escape()+"'>"+display_name(str(resident)).xml_escape()+"</h1>"
		var notes:Array=list_for(resident,"about_you")
		html+="<h2>"+Text.text("memory.portrait").xml_escape()+"</h2><p>"+" / ".join(notes.filter(func(e):return include_quotes or not e.params.get("human_quote",false)).map(func(e):return render(e).xml_escape()))+"</p>"
		var page_day:=-1
		for e in list_for(resident):
			if int(e.day)!=page_day:
				if page_day>=0:html+="</section>"
				page_day=int(e.day);html+="<section class=page><h2>Day "+str(page_day)+"</h2>"
			if not include_quotes and (e.params.get("human_quote",false) or e.params.get("archive_summary",false) or e.text=="memory.chat_summary"):continue
			html+="<article class='"+("letter" if e.layer=="letters" else "entry")+"'><small>"+("* " if e.event_id.begins_with("anniversary:") else "")+Time.get_datetime_string_from_unix_time(int(e.at))+" · "+str(e.layer).xml_escape()+"</small><p>"+render(e).xml_escape()+"</p>"+photo_html(str(e.get("photo_id","")))+photo_html(str(e.params.get("attachment","")))+"</article>"
		if page_day>=0:html+="</section>"
	return atomic_text(path,html)
func atomic_text(path:String,text:String)->bool:
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null:return false
	file.store_string(text);file.close();return DirAccess.rename_absolute(path+".tmp",path)==OK
func export_data(path:String)->bool:
	var crypto:=Crypto.new();var key:=CryptoKey.new();var key_path:String=directory.path_join("signing.key")
	if FileAccess.file_exists(key_path):
		if key.load(key_path)!=OK:return false
	else:
		key=crypto.generate_rsa(2048)
		if key==null or key.save(key_path)!=OK:return false
	var photos:Dictionary={}
	for e in entries.values():
		for relative in [str(e.get("photo_id","")),str(e.params.get("attachment",""))]:
			var photo:String=photo_path(relative)
			if not photo.is_empty() and FileAccess.file_exists(photo) and FileAccess.get_file_as_bytes(photo).size()<=1048576:photos[relative]=Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(photo))
	var payload:String=JSON.stringify({"entries":entries.values(),"deleted":deleted,"photos":photos,"life":life_archive_ref.get_ref().export_bundle() if life_archive_ref!=null and is_instance_valid(life_archive_ref.get_ref()) else {}})
	var digest:PackedByteArray=payload.sha256_buffer()
	return atomic(path,{"version":1,"payload":payload,"sha256":digest.hex_encode(),"public_key":key.save_to_string(true),"signature":Marshalls.raw_to_base64(crypto.sign(HashingContext.HASH_SHA256,digest,key))})
func import_data(path:String)->Dictionary:
	var selected:=FileAccess.open(path,FileAccess.READ)
	if selected==null or selected.get_length()>268435456:return {"ok":false,"error":"file"}
	var bundle:Variant=decode(selected.get_as_text());selected.close()
	if not bundle is Dictionary or bundle.get("version")!=1 or not bundle.get("payload") is String:return {"ok":false,"error":"format"}
	var digest:PackedByteArray=bundle.payload.sha256_buffer();var key:=CryptoKey.new()
	if digest.hex_encode()!=bundle.get("sha256") or key.load_from_string(str(bundle.get("public_key","")),true)!=OK or not Crypto.new().verify(HashingContext.HASH_SHA256,digest,Marshalls.base64_to_raw(str(bundle.get("signature",""))),key):return {"ok":false,"error":"signature"}
	var data:Variant=decode(bundle.payload)
	if not data is Dictionary or not data.get("entries") is Array or not data.get("deleted") is Dictionary or not data.entries.all(valid):return {"ok":false,"error":"entries"}
	var life_data:Variant=data.get("life",{})
	var archive:Variant=life_archive_ref.get_ref() if life_archive_ref!=null else null
	if not life_data is Dictionary or (not life_data.is_empty() and (not is_instance_valid(archive) or not archive.valid_bundle(life_data))):return {"ok":false,"error":"life"}
	for id in data.deleted:
		if not id is String or id.length()!=64 or not id.is_valid_hex_number(false) or data.deleted[id]!=true:return {"ok":false,"error":"deletions"}
	var imported_photos:Variant=data.get("photos",{})
	if not imported_photos is Dictionary or imported_photos.size()>10000:return {"ok":false,"error":"photos"}
	for relative in imported_photos:
		if not relative is String or photo_path(relative).is_empty() or not imported_photos[relative] is String or imported_photos[relative].length()>1398104:return {"ok":false,"error":"photos"}
		var bytes:PackedByteArray=Marshalls.base64_to_raw(imported_photos[relative]);var image:=Image.new()
		if image.load_png_from_buffer(bytes)!=OK or image.get_width()!=320 or image.get_height()!=200:return {"ok":false,"error":"photos"}
	for relative in imported_photos:
		var photo:String=photo_path(relative)
		DirAccess.make_dir_recursive_absolute(photo.get_base_dir())
		var image:=Image.new();image.load_png_from_buffer(Marshalls.base64_to_raw(imported_photos[relative]))
		if image.save_png(photo+".tmp")!=OK or DirAccess.rename_absolute(photo+".tmp",photo)!=OK:return {"ok":false,"error":"write"}
	var tombstones:Dictionary=deleted.duplicate()
	tombstones.merge(data.deleted,true)
	if not atomic(directory.path_join("deleted.json"),tombstones):return {"ok":false,"error":"write"}
	deleted=tombstones
	for id in data.deleted:
		if entries.has(id):
			if not remove(id):return {"ok":false,"error":"write"}
	var count:=0
	for e in data.entries:
		if entries.has(e.id) or deleted.has(e.id) or data.deleted.has(e.id):continue
		if e.params.get("source_ids",[]).any(func(id):return deleted.has(id)):continue
		if not atomic(directory.path_join(e.id+".entry.json"),e):return {"ok":false,"error":"write","count":count}
		entries[e.id]=e;count+=1
		if not memory_box.append(e):box_write_failed=true
	if is_instance_valid(archive) and not archive.import_bundle(life_data):return {"ok":false,"error":"life_write","count":count}
	return {"ok":true,"count":count}

func display_name(resident:String)->String:
	return Text.text({"codex":"resident.snow","companion-2":"resident.skye","npc.mira":"resident.clem","npc.nora":"resident.raven"}.get(resident,"resident.unknown"))

func import_box(path:String,resident:String,world_id:String)->Dictionary:
	var files:Dictionary=memory_box.read_zip(path)
	var identity:Variant=decode(files.get("identity.json",""))
	if not identity is Dictionary or identity.get("version")!=1 or identity.get("resident_id")!=resident or memory_box.box(resident).is_empty():
		return {"ok":false,"count":0}
	var incoming:Dictionary={}
	for name in files:
		if not name.begins_with("experiences/"):continue
		for line in files[name].split("\n",false):
			if line.to_utf8_buffer().size()>memory_box.ROW_BYTES:return {"ok":false,"count":0}
			var row:Variant=decode(line)
			if not row is Dictionary or row.get("version")!=1 or not valid(row.get("entry")):return {"ok":false,"count":0}
			var e:Dictionary=row.entry
			if e.resident_id!=resident or row.get("resident_id")!=resident or row.get("id")!=e.id or incoming.has(e.id):
				return {"ok":false,"count":0}
			if e.id!=(resident+"|"+e.world_id+"|"+e.event_id+"|"+e.layer).sha256_text() or row.get("source_world_id")!=e.world_id:
				return {"ok":false,"count":0}
			# Only import passive text and whitelisted metadata from unsigned boxes.
			# Legacy signed imports remain available for active notebook metadata.
			var params:Dictionary={}
			var rendered:String=e.text
			if rendered=="memory.localized_fact":
				var localized:Variant=e.params.get("localized")
				if not localized is Dictionary or not localized.get("en") is String or not localized.get("zh") is String:return {"ok":false,"count":0}
				params.localized={"en":localized.en.left(12000),"zh":localized.zh.left(12000)}
			if e.world_id!=world_id:params["imported_world"]=e.world_id
			incoming[e.id]={"resident_id":resident,"world_id":e.world_id,"event_id":e.event_id,"layer":e.layer,"text":rendered,
				"params":params,"day":e.day,"participants":e.participants,"at":e.at}
	var count:=0
	for key in incoming:
		if entries.has(key) or deleted.has(key):continue
		var e:Dictionary=incoming[key]
		if not add(resident,e.world_id,e.event_id,e.layer,e.text,e.params,int(e.day),"imported",e.participants,float(e.at)):
			return {"ok":false,"count":count}
		count+=1
	return {"ok":true,"count":count}

func letter_has_system_words(text:String)->bool:
	var normalized:=text.to_lower().replace(" ", "").replace("\t", "")
	var words:Array=Array(Text.source("memory.letter_system_terms").split("|"))
	words.append_array(["source_id","sourceid","quoteid","citationid","system","notes"])
	for word in words:
		if normalized.contains(word):return true
	return false

# Only the bound host reply path calls this, with exactly the source IDs sent in that turn.
func accept_ai(resident:String,world_id:String,provider:String,writes:Variant,allowed:Array,day:int,request:Dictionary={}) -> Dictionary:
	var result:Dictionary={"accepted":0,"rejected":0}
	if provider.is_empty() or not writes is Array or writes.size()>6:return {"accepted":0,"rejected":1}
	for item in writes:
		if not item is Dictionary or item.keys().any(func(k):return k not in ["layer","text","source_ids","kind","target_id"]):result.rejected+=1;continue
		var layer:String=str(item.get("layer",""));var text:String=str(item.get("text","")).strip_edges();var ids:Variant=item.get("source_ids",[])
		if layer=="letters" and letter_has_system_words(text):result.rejected+=1;continue
		if layer not in ["about_you","feelings","letters","daily"] or text.is_empty() or text.length()>1200 or not ids is Array or ids.is_empty() or ids.size()>24:result.rejected+=1;continue
		var sources:Array=[]
		for id in ids:
			if id is String and id in allowed and entries.has(id) and entries[id].resident_id==resident and entries[id].world_id==world_id:sources.append(entries[id])
		if sources.size()!=ids.size():result.rejected+=1;continue
		if item.get("kind","")=="wish":
			var goals:Array=request.get("goals",[]).filter(func(g):return g.id==item.get("target_id"))
			if goals.is_empty() or list_for(resident,"facts").any(func(e):return e.world_id==world_id and e.params.get("goal_status","") in ["offered","accepted"] and e.params.get("expires",0)>=day):result.rejected+=1;continue
			var goal:Dictionary=goals[0]
			if add(resident,world_id,"goal-offer:"+str(day),"facts","memory.goal_offer",{"goal_status":"offered","farm_id":goal.id,"farm":goal.name,"expires":goal.expires,"source_ids":ids.duplicate(),"channel":"direct:"+resident},day,provider,["human",resident]):result.accepted+=1
			else:result.rejected+=1
			continue
		var weekly:bool=item.get("kind","")=="weekly"
		if weekly and (not request.get("weekly",false) or layer!="daily"):result.rejected+=1;continue
		var portrait:bool=item.get("kind","")=="portrait"
		if layer=="about_you" and not sources.all(func(e):return (e.layer=="facts" and e.params.get("human_quote",false)) or (portrait and e.layer=="about_you")):result.rejected+=1;continue
		if layer=="feelings" and not sources.all(func(e):return e.layer=="facts" and e.source=="game"):result.rejected+=1;continue
		var target_day:int=int(request.get("day",day))
		if layer=="daily":
			var days:Array=[]
			for e in sources:
				if e.layer=="facts" and e.day not in days:days.append(e.day)
			if days.size()==1 and int(days[0]) in request.get("rebuild_days",[]):target_day=int(days[0])
		if layer in ["letters","daily"]:
			if not request.has("day") or not sources.all(func(e):return ((e.day==target_day or (weekly and e.day>=maxi(1,target_day-6) and e.day<=target_day)) and e.layer=="facts") or e.layer=="about_you"):result.rejected+=1;continue
			if layer=="letters" and (text.length()<80 or text.length()>200):result.rejected+=1;continue
		if portrait and (not request.get("portrait",false) or layer!="about_you"):result.rejected+=1;continue
		if layer=="daily" and not weekly and not dirty_daily.has(resident+":"+world_id+":"+str(target_day)) and list_for(resident,"daily").any(func(e):return e.world_id==world_id and e.day==target_day and e.params.get("ai",false)):result.rejected+=1;continue
		var event_id:String=("weekly:"+str(target_day/7) if weekly else "portrait:"+str(int((day-1)/7)) if portrait else "letter:"+str(target_day) if layer=="letters" else "daily-ai:"+str(target_day)+":"+JSON.stringify(deleted).sha256_text() if layer=="daily" else "ai:"+layer+":"+JSON.stringify(ids).sha256_text())
		var params:Dictionary={"source_ids":ids.duplicate(),"channel":"direct:"+resident,"ai":true,"kind":"weekly" if weekly else "portrait" if portrait else "","provider":provider}
		if layer=="letters":
			var photos:Array=list_for(resident,"facts").filter(func(e):return e.world_id==world_id and e.day==target_day and not e.photo_id.is_empty())
			if not photos.is_empty():params["attachment"]=photos[0].photo_id
		if layer=="about_you" and not portrait:
			if list_for(resident,"about_you").any(func(e):return e.world_id==world_id and e.params.get("ai",false) and e.params.get("kind","")!="portrait" and e.params.get("source_ids",[])==ids):result.rejected+=1;continue
			var local_notes:Array=list_for(resident,"about_you").filter(func(e):return e.world_id==world_id and e.source=="local" and e.params.get("source_ids",[])==ids and not e.params.has("alias"))
			if not local_notes.is_empty():
				var merged:Dictionary=local_notes[0].duplicate(true);merged.text=text;merged.source=provider;merged.params=params
				if atomic(directory.path_join(merged.id+".entry.json"),merged):entries[merged.id]=merged;result.accepted+=1
				else:result.rejected+=1
				continue
		if add(resident,world_id,event_id,layer,text,params,day if portrait else target_day,provider,["human",resident]):
			result.accepted+=1
			if layer=="daily":
				dirty_daily.erase(resident+":"+world_id+":"+str(target_day));atomic(directory.path_join("dirty-daily.json"),dirty_daily)
				for old in list_for(resident,"daily"):
					if old.world_id==world_id and old.day==target_day and old.source=="local":retire_summary(old.id)
		else:result.rejected+=1
	return result
func ai_sources(resident:String,world_id:String,day:int=0,channel:String="")->Array:
	return list_for(resident).filter(func(e):return e.world_id==world_id and (channel!="group:all" or e.params.get("channel","")=="group:all" or (e.layer=="facts" and not e.params.get("human_quote",false))) and (e.layer=="about_you" or (e.layer=="facts" and (day==0 or e.day==day)))).slice(-24).map(func(e):return {"id":e.id,"event_id":e.event_id,"layer":e.layer,"text":render(e),"day":e.day,"human_quote":e.params.get("human_quote",false)})
func learn(resident:String,world_id:String,message_id:String,text:String,day:int)->bool:
	var regex:=RegEx.new();regex.compile(Text.source("memory.teach_pattern") )
	var found:=regex.search(text)
	if found==null:return false
	var alias:String=found.get_string(1) if not found.get_string(1).is_empty() else found.get_string(3)
	var meaning:String=found.get_string(2) if not found.get_string(2).is_empty() else found.get_string(4)
	# This records a human-taught phrase; execution still goes through the original parser/UI.
	var quote:String=(resident+"|"+world_id+"|"+message_id+"|facts").sha256_text()
	return add(resident,world_id,"agreement:"+message_id,"about_you",text,{"alias":alias.strip_edges(),"meaning":meaning.strip_edges(),"source_ids":[quote],"human_quote":true,"channel":"direct:"+resident},day,"local",["human",resident])
func resolve(resident:String,text:String)->String:
	var notes:Array=list_for(resident,"about_you").slice(-100);notes.reverse()
	for e in notes:
		if e.params.get("alias","")==text:return str(e.params.meaning)
	return text

func photo_path(relative:String)->String:
	var regex:=RegEx.new();regex.compile("^photos/[0-9]+/[a-f0-9]{64}\\.png$")
	return directory.path_join(relative) if regex.search(relative)!=null else ""

func entry_photo(entry:Dictionary)->String:
	var folder:String=memory_box.box(entry.resident_id)
	if not folder.is_empty() and not deleted.has(entry.id):
		var boxed:String=folder.path_join("photos/"+entry.id+".png")
		if memory_box.safe_path(boxed) and FileAccess.file_exists(boxed):return boxed
	return photo_path(str(entry.photo_id if not entry.photo_id.is_empty() else entry.params.get("attachment","")))

func mirror_photo(entry:Dictionary)->void:
	var path:String=photo_path(entry.photo_id)
	if not path.is_empty() and FileAccess.file_exists(path) and not memory_box.add_photo(entry,path):box_write_failed=true
func player_photo(world_id:String,shot:String,image:Image,day:int,at:float,metadata:Dictionary)->String:
	var photo_id:String=(world_id+"|photo|"+shot).sha256_text()
	var relative:String="photos/"+str(maxi(0,int((day-1)/30)))+"/"+photo_id+".png"
	var preview:Image=image.duplicate();preview.resize(320,200,Image.INTERPOLATE_LANCZOS)
	var album_path:String=photo_path(relative)
	var share_dir:String=directory.get_base_dir().path_join("photos")
	var export:String=share_dir.path_join(photo_id+".png")
	if DirAccess.make_dir_recursive_absolute(album_path.get_base_dir())!=OK or DirAccess.make_dir_recursive_absolute(share_dir)!=OK:return ""
	if image.save_png(export+".tmp")!=OK or preview.save_png(album_path+".tmp")!=OK:return ""
	if DirAccess.rename_absolute(album_path+".tmp",album_path)!=OK or DirAccess.rename_absolute(export+".tmp",export)!=OK:return ""
	var participants:Array=metadata.people
	var residents:Array=participants.filter(func(id):return id!="human")
	if residents.is_empty():residents=["codex"]
	Text.ensure()
	var title:Dictionary={}
	for locale in ["zh","en"]:
		var read:=func(value:String)->String:return str(Text.entries.get(Text.content_keys.get(value,""),{}).get(locale,value))
		var names:Array=metadata.get("names_"+locale,metadata.names)
		var pattern:String="岛上随手拍 · %s · 第 %d 天 %s\n%s" if locale=="zh" else "An island photograph · %s · Day %d, %s\n%s"
		title[locale]=pattern%[read.call(metadata.place),day,read.call(metadata.phase_label),", ".join(names)]
	var successes:=0
	for resident in residents:
		var event_id:String="player-photo:"+shot
		if not add(resident,world_id,event_id,"facts","memory.localized_fact",{"kind":"player_photo","localized":title,"photo":metadata.duplicate(true)},day,"game",participants,at):continue
		var key:String=(resident+"|"+world_id+"|"+event_id+"|facts").sha256_text()
		var entry:Dictionary=entries[key].duplicate(true);entry.photo_id=relative
		if atomic(directory.path_join(key+".entry.json"),entry):
			entries[key]=entry;mirror_photo(entry);successes+=1
	return export if successes>0 else ""

func photo_html(relative:String)->String:
	var path:String=photo_path(relative)
	if path.is_empty() or not FileAccess.file_exists(path):return ""
	var bytes:PackedByteArray=FileAccess.get_file_as_bytes(path)
	if bytes.size()>1048576:return ""
	return "<img width='320' height='200' alt='Photo' src='data:image/png;base64,"+Marshalls.raw_to_base64(bytes)+"'>"

func decide_goal(id:String,accept:bool)->bool:
	if not entries.has(id) or entries[id].params.get("goal_status","")!="offered":return false
	var e:Dictionary=entries[id].duplicate(true);e.params.goal_status="accepted" if accept else "declined"
	if not atomic(directory.path_join(id+".entry.json"),e):return false
	entries[id]=e;return true

func retire_summary(id:String)->bool:
	if not entries.has(id) or entries[id].layer!="daily" or entries[id].source!="local":return false
	var tombstones:Dictionary=deleted.duplicate();tombstones[id]=true
	if not atomic(directory.path_join("deleted.json"),tombstones):return false
	if not memory_box.erase(entries[id]):box_write_failed=true
	deleted=tombstones;entries.erase(id)
	return true

# Offered only after an exact bound, accepted AI reply. The player decides what
# matters. No model can create a quote by calling this through a game tool.
func offer_ai_quote(resident:String,world_id:String,turn:String,text:String,provider:String,day:int,channel:String)->void:
	if turn.is_empty() or provider.is_empty() or text.strip_edges().length()<8 or text.length()>1000:return
	latest_ai[resident]={"world":world_id,"turn":turn,"text":text,"provider":provider,"day":day,"channel":channel}
func keep_ai_quote(resident:String)->bool:
	if not latest_ai.has(resident):return false
	var q:Dictionary=latest_ai[resident]
	if not add(resident,q.world,"kept-ai:"+q.turn,"feelings",q.text,{"ai_quote":true,"provider":q.provider,"turn_key":q.turn,"channel":q.channel,"selected_by":"player"},q.day,q.provider,[resident,"human"]):return false
	latest_ai.erase(resident)
	var quotes:Array=list_for(resident).filter(func(e):return e.params.get("ai_quote",false))
	while quotes.size()>quote_limit:
		remove(quotes[0].id);quotes.pop_front()
	return true
func local_quotes(resident:String)->Array:
	# Daily/feelings generated by AI already passed exact real-source checks.
	return list_for(resident).filter(func(e):return (e.params.get("ai_quote",false) and e.params.get("selected_by")=="player" and not str(e.params.get("turn_key","")).is_empty()) or (e.params.get("ai",false) and e.layer=="feelings" and not e.params.get("source_ids",[]).is_empty() and e.params.source_ids.all(func(id):return entries.has(id) and entries[id].resident_id==resident))).slice(-quote_limit)
func quote_label(entry:Dictionary)->String:
	return ("AI 时期 · " if TranslationServer.get_locale().begins_with("zh") else "From our AI days · ")+str(entry.params.get("provider",entry.source))+" · "+render(entry)

# Creation writing stays beside the memory books; never in a world snapshot.
# A stable event ID also honours deletion across reloads without recreating a page.
func write_local_diary(resident:String,world_id:String,day:int,at:float=0.0,missed_wishes:Array=[],interest_line:Array=[])->bool:
	if resident.is_empty() or resident=="human" or world_id.is_empty() or day<1:return false
	for page in list_for(resident,"daily"):
		if page.world_id!=world_id or int(page.day)!=day or page.params.get("archive_summary",false):continue
		if not missed_wishes.is_empty() and page.params.get("writing_template")=="diary" and entries.has(page.id):
			page.params["missed_wishes"]=missed_wishes.duplicate(true)
			save_diary(page)
		return false
	var actual:Array=list_for(resident,"facts").filter(func(e):return e.world_id==world_id and int(e.day)==day and (e.source=="game" or e.params.get("human_quote",false))).slice(-5)
	var params:Dictionary={"writing_template":"diary","source_ids":actual.map(func(e):return e.id),"human_quote":actual.any(func(e):return e.params.get("human_quote",false)),"channel":"direct:"+resident,"missed_wishes":missed_wishes.duplicate(true)}
	if not interest_line.is_empty():
		params["interest_line"]=interest_line.duplicate()
		params["interest_proof"]=interest_sources.get(resident,[]).duplicate()
		var dependencies:Array=interest_sources.get(resident,[]).filter(func(id):return id not in params.source_ids)
		params.source_ids.append_array(dependencies)
		params["interest_sources"]=dependencies
	return add(resident,world_id,"diary-evening:"+str(day),"daily","",params,day,"local",[resident],at)

func write_local_letter(resident:String,world_id:String,day:int,at:float=0.0)->bool:
	if resident.is_empty() or resident=="human" or world_id.is_empty() or day<1:return false
	var actual:Array=list_for(resident,"facts").filter(func(e):return e.world_id==world_id and int(e.day)==day and (e.source=="game" or e.params.get("human_quote",false))).slice(-2)
	if actual.is_empty():return false
	return add(resident,world_id,"letter-local:"+str(day),"letters","",{"writing_template":"letter","source_ids":actual.map(func(e):return e.id),"human_quote":actual.any(func(e):return e.params.get("human_quote",false)),"channel":"direct:"+resident},day,"local",["human",resident],at)
