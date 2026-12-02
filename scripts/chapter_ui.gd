extends RefCounted

var town:WeakRef
var game:
	get: return town.get_ref()

func _init(game_) -> void:
	town=weakref(game_)

func journal() -> void:
	var story=game.farm.story
	game.sheet(story.data.title,"chapter")
	if not story.knows("player","note"):
		game.para("爸妈托你年前把祖宅的杂物间腾出来。",18)
		game.para("从小院进正屋，走到后墙的小门进杂物间。")
	else:
		if story.knows("mother","crossing"):
			game.para("这一章已收录。外公那天到了渡口，却没有走进家门。",18)
			game.para("妈妈还记得灶边那碗面。要知道外公当时怎么想，还得找他自己留下的东西。")
		else:
			game.para("那天外公有没有过河？",18)
			game.para("给妈妈打电话，拿旧渡票问周叔，或去柳下渡口东侧翻旧船簿。")
		for id in story.state().knowledge.get("player",{}):
			if not story.data.clues.has(id): continue
			var fact:Dictionary=story.data.clues[id]
			var entry:Dictionary=story.state().knowledge.player[id]
			var origin:String=story.data.people[entry.from]+"代查" if story.data.people.has(entry.from) else "实物查阅"
			game.para(fact.title+" · "+origin+" · 第 %d 日"%entry.day,16)
			game.para(fact.source+"\n"+fact.text,14)
		for person in story.data.witnesses:
			var lines:PackedStringArray=story.heard_lines(person)
			if not lines.is_empty():
				game.para(story.data.people[person]+"告诉你的话\n"+"\n".join(lines),14)
	var status:Dictionary=story.state().errand
	if not status.is_empty(): game.para(errand_status(status),14)

func use_source(id:String) -> void:
	var story=game.farm.story
	var result:Dictionary=story.read_source("player",id,game.farm.s.zone,game.map.hero)
	match result.status:
		"cleared":
			game.notify(result.message)
		"found","known":
			if result.has("clue"):
				var fact:Dictionary=story.data.clues[result.clue]
				game.sheet(fact.title,"evidence")
				game.para(fact.text,19)
				game.para(fact.source,13)
				game.action("翻开家事手记",journal)
		_:
			game.notify(result.reason)
			return
	game.persist()

func witness(person:String) -> void:
	var story=game.farm.story
	for clue_id in story.data.clues:
		var fact:Dictionary=story.data.clues[clue_id]
		if not story.knows("player",clue_id) or not fact.has("show_label"): continue
		var label:String=fact.show_label.format({"person":story.data.people[person]})
		game.action(label,func():
			if story.show_to(person,clue_id): game.persist()
			show_witness(person))
	errand_choice(person)

func show_witness(person:String) -> void:
	var story=game.farm.story
	game.sheet(story.data.people[person]+" · 说起那年","witness")
	for line in story.heard_lines(person): game.para(line)
	witness_followups(person)

func errand_choice(person:String) -> void:
	var story=game.farm.story
	var offer:Dictionary=story.data.errand
	if person!=offer.host or story.knows("player",story.data.sources[offer.target].clue): return
	for clue_id in offer.get("requires_knowledge",[]):
		if not story.knows(person,clue_id): return
	var status:Dictionary=story.state().errand
	if status.get("status","") in ["scheduled","working","waiting"]: game.para(errand_status(status),14)
	else: game.action("请周叔有空时帮查船簿",draft_errand)

func witness_followups(person:String) -> void:
	var story=game.farm.story
	if person=="mother":
		var field:LineEdit=game.line_input("还想问妈妈什么？")
		var send=func(): ask_mother(field.text.strip_edges())
		field.text_submitted.connect(func(_value):send.call())
		game.action("接着问妈妈",send)
	else: errand_choice(person)
	game.action("翻开家事手记",journal)

func ask_mother(words:String) -> void:
	if words.is_empty() or game.ai.busy: return
	var epoch:int=game.epoch
	var answer:Label=game.para("等妈妈回话……")
	var result:Dictionary=await game.ai.family_reply(game.farm,"mother",words)
	if game.epoch!=epoch: return
	var line=result.get("line")
	if not line is String or line.strip_edges().is_empty():
		answer.text="电话另一头暂时没有回话。先前的话还在家事手记里。"
		return
	answer.text=line.strip_edges().left(260)

func mother() -> void:
	game.sheet("给妈妈打电话","witness")
	witness("mother")
	for line in game.farm.story.heard_lines("mother"): game.para(line)
	game.action("翻开家事手记",journal)

func errand_status(job:Dictionary) -> String:
	var actor:String=game.farm.story.data.people[job.host]
	match job.status:
		"scheduled": return "%s会在第 %d 日 %02d:%02d 之后动身。"%[actor,job.day,int(job.minute)/60,int(job.minute)%60]
		"working": return actor+"正在查阅。"
		"waiting": return actor+"到过渡口，等 %02d:%02d 再查。"%[int(job.minute)/60,int(job.minute)%60]
		"covered": return "你已经找到记录，这份托付已收尾。"
		"done": return actor+"已经把查到的记录捎回来了。"
	return "这趟暂时没查到，可以自己去看或再托付一次。"

func draft_errand() -> void:
	var story=game.farm.story
	var request:Dictionary=story.data.errand
	game.sheet("托付 · 旧船簿","errand")
	game.para("「成，等我收完缆绳就去。查到了，给你捎个信。」")
	var draft:Dictionary=story.default_plan(request.target)
	if game.ai.busy:
		present_errand(draft)
		return
	var label:Label=game.para("账房在核对这份安排……",14)
	var epoch:int=game.epoch
	# The player can confirm the ordinary plan while an optional model draft is pending.
	game.action("按常规安排确认",func():confirm_errand(draft))
	var response:Dictionary=await game.ai.plan_errand(game.farm,request.host,request.target,request.request)
	if epoch!=game.epoch: return
	label.queue_free()
	if story.validate_plan(response,request.host,request.target):
		game.sheet("托付 · 核对安排","errand")
		present_errand(response)
	else:
		game.para("账房没有拟出新的安排，仍可使用常规步骤。",14)
		present_errand(draft,false)

func present_errand(plan:Dictionary,offer_confirm:=true) -> void:
	game.para("有空去渡口 → 查阅旧船簿 → 捎回查到的记录。")
	var start:int=plan.get("start_minute",game.farm.story.data.errand.not_before)
	game.para("从 %02d:%02d 起安排。"%[start/60,start%60],14)
	game.para("借走了就等归还再查。" if plan.on_unavailable=="wait" else "借走了就结束这趟，等你决定要不要再问。",14)
	if offer_confirm: game.action("确认托付",func():confirm_errand(plan),true)

func confirm_errand(plan:Dictionary) -> void:
	if game.farm.story.assign(plan):
		game.persist()
		journal()
	else: game.para("这件事已经有人在做，或你已拿到了记录。",14)
