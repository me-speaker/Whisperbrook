extends RefCounted

const PATH="res://content/family_chapter.json"
const SKILLS=["go_to","inspect","report"]
var data:Dictionary
var world:WeakRef
var farm:
	get: return world.get_ref()

func _init(farm_) -> void:
	world=weakref(farm_)
	data=JSON.parse_string(FileAccess.get_file_as_string(PATH))

func state() -> Dictionary:
	return farm.s.chapter

func knows(actor:String,id:String) -> bool:
	return state().knowledge.get(actor,{}).has(id)

func record(actor:String,id:String,from:String) -> bool:
	if not data.people.has(actor) or not data.clues.has(id): return false
	if data.people.has(from):
		if not knows(from,id): return false
	else:
		var source:Dictionary=data.sources.get(from,{})
		if source.get("clue","")!=id or actor not in source.get("actors",["player"]): return false
	var knowledge:Dictionary=state().knowledge
	if not knowledge.has(actor): knowledge[actor]={}
	if knowledge[actor].has(id): return false
	knowledge[actor][id]={"day":farm.s.day,"minute":farm.s.minutes,"from":from}
	return true

func show_to(actor:String,id:String) -> bool:
	if not data.witnesses.has(actor) or not data.clues.has(id) or not knows("player",id): return false
	var heard:=testimonies()
	var changed:=record(actor,id,"player")
	var reactions:=reactions_for(actor)
	for line_id in reactions:
		if reactions[line_id].clue!=id: continue
		if heard.get(actor,{}).has(line_id): continue
		if not heard.has(actor): heard[actor]={}
		heard[actor][line_id]={"day":farm.s.day,"minute":farm.s.minutes}
		changed=true
	return changed

func reactions_for(actor:String) -> Dictionary:
	return data.witnesses.get(actor,{}).get("reactions",{})

func testimonies() -> Dictionary:
	var chapter:=state()
	if not chapter.has("testimonies"):
		# In earlier saves a player's disclosure immediately showed the authored response.
		var heard:Dictionary={}
		for actor in data.witnesses:
			var reactions:=reactions_for(actor)
			for line_id in reactions:
				var clue:String=reactions[line_id].clue
				var receipt:Dictionary=chapter.knowledge.get(actor,{}).get(clue,{})
				if receipt.get("from","")!="player" or not knows("player",clue): continue
				if not heard.has(actor): heard[actor]={}
				heard[actor][line_id]={"day":receipt.day,"minute":receipt.minute}
		chapter.testimonies=heard
	return chapter.testimonies

func heard_lines(actor:String) -> PackedStringArray:
	var lines:=PackedStringArray()
	var reactions:=reactions_for(actor)
	for line_id in testimonies().get(actor,{}):
		if reactions.has(line_id): lines.append(reactions[line_id].text)
	return lines

func source_available_to(actor:String,source:Dictionary) -> bool:
	if actor not in source.get("actors",["player"]): return false
	for clue in source.get("requires_knowledge",[]):
		if not knows(actor,clue): return false
	return true

func spots(zone:String) -> Dictionary:
	var result:Dictionary={}
	for id in data.sources:
		var source:Dictionary=data.sources[id]
		if source.zone!=zone or (source.kind=="clear" and id in state().cleared): continue
		if source.get("after","")!="" and source.after not in state().cleared: continue
		if not source_available_to("player",source): continue
		result["story_"+id]=Vector2(source.point[0],source.point[1])
	return result

func read_source(actor:String,id:String,zone:String,at:Vector2) -> Dictionary:
	var source:Dictionary=data.sources.get(id,{})
	if source.is_empty() or not source_available_to(actor,source):
		return {"status":"denied","reason":"没有权限查阅。"}
	if zone!=source.zone or at.distance_to(Vector2(source.point[0],source.point[1]))>60:
		return {"status":"unreachable","reason":"还没到现场。"}
	if source.get("after","")!="" and source.after not in state().cleared:
		return {"status":"unreachable","reason":"先搬走挡在前面的旧物。"}
	if source.kind=="clear":
		if id in state().cleared: return {"status":"known"}
		state().cleared.append(id)
		farm.later(5)
		return {"status":"cleared","message":source.get("result_text","已经挪开了。")}
	if source.kind!="inspect" or not data.clues.has(source.get("clue","")):
		return {"status":"denied","reason":"这里没有可查阅的记录。"}
	if knows(actor,source.clue): return {"status":"known","clue":source.clue}
	var window:Dictionary=source.get("borrowed",{})
	if not window.is_empty() and farm.s.minutes>=window.start and farm.s.minutes<window.end:
		return {"status":"unavailable","reason":"这会儿有人借走了，%02d:%02d 归还。"%[int(window.end)/60,int(window.end)%60],"resume":window.end}
	record(actor,source.clue,id)
	return {"status":"found","clue":source.clue}

func context_for(actor:String) -> Dictionary:
	var evidence:Dictionary={}
	var provenance:Dictionary={}
	var knowledge:Dictionary=state().knowledge.get(actor,{})
	for id in knowledge:
		if not data.clues.has(id): continue
		evidence[id]=data.clues[id].text
		var receipt:Dictionary=knowledge[id]
		provenance[id]={"source":data.clues[id].source,"learned_from":data.people.get(receipt.from,data.clues[id].source),"day":receipt.day,"minute":receipt.minute}
	var memory:=PackedStringArray()
	for line in reactions_for(actor).values():
		if knows(actor,line.clue): memory.append(line.text)
	return {"evidence":evidence,"provenance":provenance,"personal_memory":"\n".join(memory)}

func default_plan(target:String) -> Dictionary:
	return {"steps":[{"skill":"go_to","target":target},{"skill":"inspect","target":target},{"skill":"report","target":"player"}],"on_unavailable":"wait"}

# Describe the available errand without disclosing unread evidence.
func offered_errands(host:String) -> Dictionary:
	var request:Dictionary=data.errand
	if host!=request.host or state().errand.get("status","") in ["scheduled","working","waiting"]: return {}
	for prerequisite in request.get("requires_knowledge",[]):
		if not knows(host,prerequisite): return {}
	var source:Dictionary=data.sources[request.target]
	if host not in source.get("actors",[]) or knows("player",source.clue): return {}
	return {request.target:{"name":source.name,"venue":source.get("venue",""),"available_from":request.not_before,"borrowed":source.get("borrowed",{})}}

func validate_plan(raw:Dictionary,host:String,target:String) -> bool:
	if host!=data.errand.host or target!=data.errand.target: return false
	if not raw.get("steps") is Array or raw.steps.size()!=SKILLS.size() or raw.get("on_unavailable") not in ["wait","stop"]: return false
	var start=raw.get("start_minute",data.errand.not_before)
	if not (start is float or start is int) or int(start)!=start or start<data.errand.not_before or start>1200: return false
	for i in SKILLS.size():
		var step=raw.steps[i]
		if not step is Dictionary or step.get("skill")!=SKILLS[i]: return false
		var destination=step.get("target")
		if i==0 and destination!=target and destination!=data.sources[target].get("venue",target): return false
		if i==1 and destination!=target: return false
		if i==2 and destination!="player": return false
	return true

func assign(raw:Dictionary) -> bool:
	var request:Dictionary=data.errand
	if request.target not in offered_errands(request.host) or not validate_plan(raw,request.host,request.target): return false
	var start:int=maxi(farm.s.minutes,raw.get("start_minute",request.not_before))
	var day:int=farm.s.day
	if start>1200:
		day+=1
		start=int(raw.get("start_minute",request.not_before))
	state().errand={"host":request.host,"target":request.target,"plan":raw.duplicate(true),"step":0,
		"status":"scheduled","day":day,"minute":start}
	return true

func override_for(actor:String) -> Vector2:
	var job:Dictionary=state().errand
	if job.get("status")!="working" or actor!=job.host or int(job.step)>1: return Vector2.INF
	var point:Array=data.sources[job.target].point
	return Vector2(point[0],point[1])

func tick(zone:String,positions:Dictionary) -> String:
	var job:Dictionary=state().errand
	if job.get("status","") not in ["scheduled","working","waiting"]: return ""
	var source:Dictionary=data.sources[job.target]
	var name_:String=data.people[job.host]
	if knows("player",source.clue):
		job.status="covered"
		return "你已查到这条记录，"+name_+"的托付收尾了。"
	if int(farm.s.day)<int(job.day) or (farm.s.day==job.day and farm.s.minutes<job.minute): return ""
	if not farm.meeting_for(job.host).is_empty(): return ""
	if int(job.step)>=job.plan.steps.size(): return ""
	var step:Dictionary=job.plan.steps[int(job.step)]
	match step.skill:
		"go_to":
			if job.status!="working":
				job.status="working"
				job.arrival=int(farm.s.day)*1440+int(farm.s.minutes)+10
				return name_+"做完手头的活，出发去查记录。"
			if zone==source.zone:
				var at:Vector2=positions.get(job.host,Vector2.INF)
				if at.distance_to(override_for(job.host))>8: return ""
			elif farm.s.day*1440+farm.s.minutes<job.arrival:
				return ""
			job.step=1
			return name_+"到了存放记录的地方。"
		"inspect":
			var point:=override_for(job.host)
			var at:Vector2=positions.get(job.host,Vector2.INF) if zone==source.zone else point
			var result:=read_source(job.host,step.target,source.zone,at)
			if result.status in ["found","known"]:
				job.step=2
				return name_+"查到了记录。"
			if result.status=="unreachable": return ""
			if result.status=="unavailable" and job.plan.on_unavailable=="wait":
				job.status="waiting"
				job.minute=result.resume
				job.day=farm.s.day
				job.step=0
				return name_+"暂时没查到。"+result.reason
			job.status="blocked"
			return result.get("reason","周叔暂时没有查到。")
		"report":
			var id:String=source.clue
			if not knows(job.host,id): return ""
			record("player",id,job.host)
			job.status="done"
			job.step=3
			return name_+"托人捎回了「"+data.clues[id].title+"」。"
	return ""
