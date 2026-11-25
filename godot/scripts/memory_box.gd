extends RefCounted
## Version-one portable projection of the notebook's retained entries.

const VERSION:=1
const ROW_BYTES:=131072
const SELF_CHARS:=480
const CONFIG="res://content/memory-box.json"
var root:=""
var rows:Dictionary={}
var sizes:Dictionary={}
var photo_sizes:Dictionary={}
var config:Dictionary={}

func setup(base:String)->void:
	root=base.path_join("memory-box")
	config=JSON.parse_string(FileAccess.get_file_as_string(CONFIG))

func box(id:String)->String:
	if id.is_empty() or id=="human" or id in [".",".."] or id.length()>96:return ""
	for c in id:
		if c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-":return ""
	if DirAccess.open(root.get_base_dir())!=null and DirAccess.open(root.get_base_dir()).is_link("memory-box"):return ""
	var dir:=DirAccess.open(root)
	if dir!=null and dir.is_link(id):return ""
	return root.path_join(id)

func kind(entry:Dictionary)->String:
	return str(entry.params.get("legacy",{}).get("kind",entry.params.get("kind","first_fish" if entry.event_id.begins_with("journal:") else entry.layer)))

func importance(entry:Dictionary)->int:
	return int(config.importance.get(kind(entry),1))

func episode(entry:Dictionary)->String:
	var raw:Dictionary=entry.params.get("legacy",{})
	var facts:Dictionary=raw.get("facts",raw)
	var event:String=str(facts.get("fish_id",facts.get("activity_id","")))
	return (entry.world_id+"|"+event).sha256_text() if not event.is_empty() else entry.id

func fish_receipt(entry:Dictionary)->String:
	var raw:Dictionary=entry.params.get("legacy",{})
	if raw.get("kind","") not in ["fishing_catch","fishing_together"]:return ""
	return str(raw.get("facts",raw).get("fish_id",""))

func describe(entry:Dictionary)->Dictionary:
	var legacy:Dictionary=entry.params.get("legacy",{})
	var stamp:float=float(entry.params.get("memory_box_real_time",entry.at))
	var date:=Time.get_date_string_from_unix_time(int(stamp))
	var place:=str(legacy.get("region_id",entry.params.get("photo",{}).get("place","")))
	var heard:bool=bool(entry.params.get("human_quote",false))
	return {"version":VERSION,"id":entry.id,"resident_id":entry.resident_id,
		"source":"game","source_world_id":entry.world_id,"occurred_at":stamp,"date":date,
		"game_day":entry.day,"game_time":entry.at,"place":place,"participants":entry.participants,
		"activity":kind(entry),"mood":entry.params.get("memory_box_mood",null),
		"importance":importance(entry),"photo":entry.photo_id,
		"credibility":"heard" if heard else ("firsthand" if entry.source=="game" else "reflection"),
		"entry":entry.duplicate(true)}

func encoded(row:Dictionary)->String:
	return JSON.stringify(row)+"\n"

func atomic_text(path:String,contents:String)->bool:
	return atomic_bytes(path,contents.to_utf8_buffer())

func atomic_bytes(path:String,contents:PackedByteArray)->bool:
	if not safe_path(path) or not safe_path(path+".tmp"):return false
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir())!=OK:return false
	var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null:return false
	file.store_buffer(contents);file.flush()
	var ok:bool=file.get_error()==OK
	file.close()
	if ok and DirAccess.rename_absolute(path+".tmp",path)==OK:return true
	DirAccess.remove_absolute(path+".tmp")
	return false

func safe_path(path:String)->bool:
	var current:=root.get_base_dir()
	for part in path.trim_prefix(current+"/").split("/",false):
		var dir:=DirAccess.open(current)
		if dir!=null and dir.is_link(part):return false
		current=current.path_join(part)
	return true

func append(entry:Dictionary,replace_derived:=false)->bool:
	if entry.params.get("human_quote",false) or entry.params.get("archive_summary",false):return true
	var folder:=box(entry.resident_id)
	if folder.is_empty():return false
	var row:=describe(entry)
	var month:String=str(row.date).left(7)
	var path:String=folder.path_join("experiences").path_join(month+".jsonl")
	if not safe_path(path):return false
	var resident_rows:Dictionary=rows.get(entry.resident_id,{})
	if not sizes.has(entry.resident_id):
		var size:=0
		var existing:=DirAccess.open(path.get_base_dir())
		if existing!=null:
			for name in existing.get_files():
				var candidate:=path.get_base_dir().path_join(name)
				if name.ends_with(".jsonl") and safe_path(candidate):size+=file_size(candidate)
		sizes[entry.resident_id]=size
	if not load_month(path,resident_rows):return false
	rows[entry.resident_id]=resident_rows
	var existing_row:Dictionary=resident_rows.get(entry.id,{})
	if not existing_row.is_empty() and not replace_derived:return true
	var line:=encoded(row)
	var bytes:=line.to_utf8_buffer().size()
	var previous_bytes:=0
	if not existing_row.is_empty():previous_bytes=encoded(existing_row).to_utf8_buffer().size()
	if bytes>ROW_BYTES or int(sizes[entry.resident_id])+bytes-previous_bytes>int(config.max_box_bytes):return false
	if not FileAccess.file_exists(folder.path_join("identity.json")) and not atomic_text(folder.path_join("identity.json"),JSON.stringify({"version":VERSION,"resident_id":entry.resident_id})+"\n"):return false
	var previous:=FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	if not existing_row.is_empty():
		var kept:=PackedStringArray()
		for raw in previous.split("\n",false):
			var saved:Variant=JSON.parse_string(raw)
			if not saved is Dictionary:return false
			kept.append(line if saved.get("id")==entry.id else raw+"\n")
		previous="".join(kept)
	else:previous+=line
	if not atomic_text(path,previous):return false
	sizes[entry.resident_id]+=bytes-previous_bytes
	resident_rows[entry.id]=row
	return true

var loaded:Dictionary={}
func recoverable_entries()->Array:
	var result:Array=[]
	var home:=DirAccess.open(root)
	if home==null or not safe_path(root):return result
	for resident in home.get_directories():
		var folder:=box(resident)
		if folder.is_empty():continue
		var identity_path:=folder.path_join("identity.json")
		if not safe_path(identity_path) or not FileAccess.file_exists(identity_path) or file_size(identity_path)>1024:continue
		var identity:Variant=JSON.parse_string(FileAccess.get_file_as_string(identity_path))
		if not identity is Dictionary or identity.get("version")!=VERSION or identity.get("resident_id")!=resident:continue
		var experiences:=folder.path_join("experiences")
		if not safe_path(experiences):continue
		var months:=DirAccess.open(experiences)
		if months==null:continue
		var resident_rows:Dictionary=rows.get(resident,{})
		var total:=0
		for name in months.get_files():
			var path:=experiences.path_join(name)
			if not name.ends_with(".jsonl") or not safe_path(path):continue
			total+=file_size(path)
			if total>int(config.max_box_bytes):break
			load_month(path,resident_rows)
		rows[resident]=resident_rows
		for row in resident_rows.values():
			var entry:Variant=row.get("entry")
			if entry is Dictionary and entry.get("resident_id")==resident and entry.get("id")==row.id:
				result.append(entry.duplicate(true))
	return result

func file_size(path:String)->int:
	var file:=FileAccess.open(path,FileAccess.READ)
	return file.get_length() if file!=null else 0

func load_month(path:String,resident_rows:Dictionary)->bool:
	if loaded.has(path):return true
	if FileAccess.file_exists(path):
		if file_size(path)>int(config.max_box_bytes):return false
		var staged:Dictionary={}
		for line in FileAccess.get_file_as_string(path).split("\n",false):
			var row:Variant=JSON.parse_string(line)
			if not row is Dictionary or row.get("version")!=VERSION or not row.get("id") is String:return false
			staged[row.id]=row
		resident_rows.merge(staged)
	loaded[path]=true
	return true

func erase(entry:Dictionary)->bool:
	var folder:=box(entry.resident_id)
	if folder.is_empty():return false
	var month:String=str(describe(entry).date).left(7)
	var path:String=folder.path_join("experiences").path_join(month+".jsonl")
	if not safe_path(path):return false
	var resident_rows:Dictionary=rows.get(entry.resident_id,{})
	if not load_month(path,resident_rows):return false
	rows[entry.resident_id]=resident_rows
	if not erase_photo(entry.resident_id,entry.id):return false
	var row:Dictionary=resident_rows.get(entry.id,{})
	if row.is_empty():return true
	var retained:=PackedStringArray()
	for line in FileAccess.get_file_as_string(path).split("\n",false):
		var saved:Variant=JSON.parse_string(line)
		if not saved is Dictionary:return false
		if saved.get("id")!=entry.id:retained.append(line+"\n")
	if not atomic_text(path,"".join(retained)):return false
	resident_rows.erase(entry.id)
	if sizes.has(entry.resident_id):sizes[entry.resident_id]-=encoded(row).to_utf8_buffer().size()
	var log:=folder.path_join("forgotten.jsonl")
	if not safe_path(log):return false
	var old:=FileAccess.get_file_as_string(log) if FileAccess.file_exists(log) else ""
	if old.length()>2097152:return true
	return atomic_text(log,old+encoded({"forgotten_at":Time.get_unix_time_from_system(),"date":row.date}))

func photo_index(folder:String)->Dictionary:
	var index_path:=folder.path_join("photos.jsonl")
	var data:Dictionary={}
	if not safe_path(index_path) or not FileAccess.file_exists(index_path) or file_size(index_path)>2097152:return data
	for line in FileAccess.get_file_as_string(index_path).split("\n",false):
		var item:Variant=JSON.parse_string(line)
		if item is Dictionary and item.get("id") is String:data[item.id]=item
	return data

func write_photo_index(folder:String,index:Dictionary)->bool:
	var content:=""
	for key in index:content+=encoded(index[key])
	return content.to_utf8_buffer().size()<=2097152 and atomic_text(folder.path_join("photos.jsonl"),content)

func add_photo(entry:Dictionary,original:String)->bool:
	var id:String=entry.resident_id
	var folder:=box(id)
	if folder.is_empty() or not FileAccess.file_exists(folder.path_join("identity.json")):return false
	var relative:="photos/"+str(entry.id)+".png"
	var path:=folder.path_join(relative)
	if not safe_path(path):return false
	var size:=file_size(original)
	if size<=0 or size>1048576:return false
	var index:=photo_index(folder)
	if index.has(entry.id) and FileAccess.file_exists(path):return true
	if not photo_sizes.has(id):
		photo_sizes[id]=0
		var photos:=DirAccess.open(path.get_base_dir())
		if photos!=null:
			for filename in photos.get_files():
				var existing:=path.get_base_dir().path_join(filename)
				if safe_path(existing):photo_sizes[id]+=file_size(existing)
	if int(sizes.get(id,0))+int(photo_sizes[id])+size>int(config.max_box_bytes):return false
	if not atomic_bytes(path,FileAccess.get_file_as_bytes(original)):return false
	photo_sizes[id]+=size
	index[entry.id]={"id":entry.id,"path":relative,"world_id":entry.world_id,"game_day":entry.day,"caption":str(entry.params.get("localized",{}).get("en",entry.text)).left(480)}
	if write_photo_index(folder,index):return true
	DirAccess.remove_absolute(path)
	photo_sizes[id]-=size
	return false

func erase_photo(id:String,entry_id:String)->bool:
	var folder:=box(id)
	if folder.is_empty():return false
	var path:=folder.path_join("photos/"+entry_id+".png")
	if not safe_path(path):return false
	if FileAccess.file_exists(path):
		var size:=file_size(path)
		if DirAccess.remove_absolute(path)!=OK:return false
		if photo_sizes.has(id):photo_sizes[id]-=size
	var index:=photo_index(folder)
	if index.erase(entry_id):return write_photo_index(folder,index)
	return true

func portable_files(id:String)->Dictionary:
	var folder:=box(id)
	if folder.is_empty():return {}
	var files:Dictionary={}
	var monthly:=DirAccess.open(folder.path_join("experiences"))
	if monthly==null:return {}
	var paths:Array=["identity.json","self.md","likes.json","forgotten.jsonl"]
	for name in monthly.get_files():
		if name.ends_with(".jsonl"):paths.append("experiences/"+name)
	var total:=0
	for relative in paths:
		var path:=folder.path_join(relative)
		if not safe_path(path):return {}
		if not FileAccess.file_exists(path):continue
		total+=file_size(path)
		if total>int(config.max_box_bytes):return {}
		files[relative]=FileAccess.get_file_as_bytes(path)
	return files

func export_zip(id:String,path:String)->bool:
	var files:=portable_files(id)
	if not files.has("identity.json"):return false
	var pack:=ZIPPacker.new()
	if pack.open(path+".tmp")!=OK:return false
	var ok:=true
	for relative in files:
		if pack.start_file(relative)!=OK or pack.write_file(files[relative])!=OK or pack.close_file()!=OK:
			ok=false
			break
	ok=pack.close()==OK and ok
	if ok and DirAccess.rename_absolute(path+".tmp",path)==OK:return true
	DirAccess.remove_absolute(path+".tmp")
	return false

# Inspect ZIP32 central-directory sizes before asking ZIPReader to inflate data.
func read_zip(path:String)->Dictionary:
	var limit:=int(config.max_box_bytes)
	var file:=FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()<22 or file.get_length()>limit:return {}
	var bytes:=file.get_buffer(file.get_length())
	var finish:=bytes.size()-22
	if bytes.decode_u32(finish)!=0x06054b50 or bytes.decode_u16(finish+20)!=0:return {}
	if bytes.decode_u16(finish+4)!=0 or bytes.decode_u16(finish+6)!=0:return {}
	var count:=bytes.decode_u16(finish+10)
	if count<1 or count>1024 or bytes.decode_u16(finish+8)!=count:return {}
	var pos:=bytes.decode_u32(finish+16)
	if pos+bytes.decode_u32(finish+12)!=finish:return {}
	var members:Dictionary={}
	var total:=0
	var month:=RegEx.new()
	month.compile("^experiences/[0-9]{4}-(0[1-9]|1[0-2])\\.jsonl$")
	for ignored in count:
		if pos+46>finish or bytes.decode_u32(pos)!=0x02014b50:return {}
		var length:=bytes.decode_u16(pos+28)
		var after:=pos+46+length+bytes.decode_u16(pos+30)+bytes.decode_u16(pos+32)
		if after>finish or length>64:return {}
		var name:=bytes.slice(pos+46,pos+46+length).get_string_from_utf8()
		if members.has(name) or (name not in ["identity.json","self.md","likes.json","forgotten.jsonl","experiences/"] and month.search(name)==null):return {}
		var size:=bytes.decode_u32(pos+24)
		if name=="experiences/" and size!=0:return {}
		total+=size
		if total>limit or (name!="forgotten.jsonl" and not name.begins_with("experiences/") and size>ROW_BYTES):return {}
		members[name]=size
		pos=after
	if pos!=finish or not members.has("identity.json"):return {}
	var zip:=ZIPReader.new()
	if zip.open(path)!=OK:return {}
	var result:Dictionary={}
	if zip.get_files().size()!=count:return {}
	for name in members:
		if name=="experiences/":continue
		if not zip.file_exists(name):return {}
		var content:=zip.read_file(name)
		if content.size()!=members[name]:return {}
		result[name]=content.get_string_from_utf8()
	zip.close()
	return result

func card(entries:Array,render:Callable,scene:Dictionary,now:float,likes:Dictionary={})->Dictionary:
	var result:Dictionary={"experiences":[]}
	if not likes.is_empty():result["likes"]=likes.duplicate(true)
	var self_text:String=str(scene.get("self_text","")).left(SELF_CHARS)
	if not self_text.is_empty():result["self"]=self_text
	var candidates:Array=[]
	var people:Array=scene.get("people",[])
	var words:String=(str(scene.get("activity",""))+" "+str(scene.get("query",""))).to_lower().strip_edges()
	var place:String=str(scene.get("place",""))
	for entry in entries:
		if entry.layer not in ["facts","about_you"] or entry.params.get("human_quote",false) and entry.layer=="facts":continue
		var raw:Dictionary=entry.params.get("legacy",{})
		var facts:Dictionary=raw.get("facts",raw)
		var same_world:bool=entry.world_id==scene.get("world_id")
		var same_region:bool=not place.is_empty() and place==raw.get("region_id","")
		var exact:=false
		if same_world and same_region:
			var station:String=str(scene.get("station_id",""))
			exact=not station.is_empty() and station==facts.get("station_id")
			var pos:Variant=raw.get("position",[])
			if scene.has("position") and pos is Array and pos.size()==2 and (pos[0] is int or pos[0] is float) and (pos[1] is int or pos[1] is float):
				exact=exact or Vector2(pos[0],pos[1]).distance_to(scene.position)<=8.0
		if scene.has("before_day"):
			if not exact or entry.day<=0 or entry.day>scene.before_day or "human" not in entry.participants:continue
			if raw.get("kind","") not in ["meal","shared_barbecue","fishing_together"]:continue
		if entry.id in scene.get("exclude",[]):continue
		var text:String=render.call(entry)
		if text.is_empty():continue
		var action:=kind(entry)
		var score:=float(importance(entry))+4.0/(1.0+maxf(0,now-float(entry.params.get("memory_box_real_time",entry.at)))/86400.0)
		if same_world and same_region:score+=4.0
		if exact:score+=9.0
		if action in ["fishing_together","shared_barbecue"]:score+=3.0
		for person in people:
			if person in entry.participants:score+=2.0
		var lower:=text.to_lower()+" "+action
		var matches:Dictionary={}
		for i in range(maxi(0,words.length()-1)):
			var pair:=words.substr(i,2)
			if pair.strip_edges().length()==2 and lower.contains(pair):matches[pair]=true
		score+=minf(8.0,float(matches.size()))
		var group:=episode(entry)
		if group in scene.get("exclude",[]):continue
		candidates.append({"id":entry.id,"text":text.left(240),"activity":action,"score":score,"group":group})
	candidates.sort_custom(func(a,b):return a.score>b.score if a.score!=b.score else a.id<b.id)
	var groups:Dictionary={}
	for item in candidates:
		if result.experiences.size()>=int(config.card_entries):break
		if groups.has(item.group):continue
		groups[item.group]=true
		item.erase("score")
		item.erase("group")
		result.experiences.append(item)
		if JSON.stringify(result).length()>int(config.card_chars):result.experiences.pop_back()
	return result
