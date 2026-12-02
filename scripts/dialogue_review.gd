extends RefCounted

# A saved utterance is the unit of retry. Only the engine can accept the resulting draft.
var town:WeakRef
var game:
	get: return town.get_ref()

func _init(owner) -> void:
	town=weakref(owner)

func controls(id:String,turn:Dictionary) -> void:
	if turn.get("registered_visit",false) or turn.get("registered_errand",false): return
	if turn.has("errand_plan") and turn.get("draft_day")==game.farm.s.day and offers(id,turn):
		game.para("待确认的托付 · "+game.farm.story.data.sources[turn.errand_target].name,17)
		game.para("「"+str(turn.agreement_quote)+"」",14)
		var plan:Dictionary=turn.errand_plan
		var start:int=plan.get("start_minute",game.farm.story.data.errand.not_before)
		var wait_text:="等归还再查" if plan.on_unavailable=="wait" else "先停下来"
		game.para("最早 %02d:%02d 动身；遇到借用就%s，查到后捎信。"%[start/60,start%60,wait_text])
		game.action("确认这份托付",func():confirm_errand(id,turn),true)
	else:
		game.action("核对这段对话里的约定",func():review(id))

func offers(id:String,turn:Dictionary) -> bool:
	var story=game.farm.story
	var target=turn.get("errand_target")
	var plan=turn.get("errand_plan")
	var quote=turn.get("agreement_quote")
	if not target is String or not plan is Dictionary or not quote is String: return false
	if quote.strip_edges().is_empty() or quote not in turn.reply: return false
	return target in story.offered_errands(id) and story.validate_plan(plan,id,target)

func confirm_errand(id:String,turn:Dictionary) -> void:
	if game.farm.s.talk[id].back()!=turn or turn.get("registered_errand",false) or turn.get("draft_day")!=game.farm.s.day: return
	if offers(id,turn) and game.farm.story.assign(turn.errand_plan):
		turn.registered_errand=true
		var job:Dictionary=game.farm.story.state().errand
		job.agreement_quote=turn.agreement_quote
		job.agreed_day=turn.get("day",game.farm.s.day)
		game.persist()
		game.npc_page(id)
		game.show_agreement_notice("托付已登记",game.chapter.errand_status(job))
	else: game.para("情况已经有变，可从家事手记核对进展。")

func review(id:String,manual:=true) -> void:
	if game.ai.busy:
		if manual: game.para("还有回信在路上，稍后再核对。")
		return
	var history:Array=game.farm.s.talk.get(id,[])
	if history.is_empty(): return
	var turn:Dictionary=history.back()
	if turn.get("registered_visit",false) or turn.get("registered_errand",false): return
	if turn.has("errand_plan"):
		if turn.get("draft_day")==game.farm.s.day and offers(id,turn): return
		turn.erase("errand_plan")
		turn.erase("errand_target")
		turn.erase("draft_day")
		turn.erase("agreement_quote")
		game.persist()
	var day:int=game.farm.s.day
	var version:int=game.epoch
	var feedback:Label=game.para("账房在核对双方的原话……")
	var result:Dictionary=await game.ai.interpret_event(game.farm,id)
	var notice:=""
	if history.is_empty() or history.back()!=turn or game.farm.s.day!=day:
		notice="对话或日期有变，请重新核对。"
	else:
		match result.get("status",""):
			"schedule":
				if result.get("invite") is Dictionary:
					notice=game.farm.propose_visit(id,result.invite)
					if notice=="": turn.registered_visit=true
				else: notice="邀约的时间或地点还不清楚。"
			"errand":
				var quote=result.get("agreement_quote")
				var target=result.get("target")
				var plan=result.get("plan")
				if not quote is String or quote.strip_edges().is_empty() or quote not in turn.reply:
					notice="没能对上居民答应这件事的原话。"
				elif not target is String or target not in game.farm.story.offered_errands(id) or not plan is Dictionary or not game.farm.story.validate_plan(plan,id,target):
					notice="这份托付的对象或办理条件还不能落实。"
				else:
					turn.merge({"agreement_quote":quote,"errand_target":target,"errand_plan":plan,"draft_day":day},true)
			"clarify": notice="还需核对："+str(result.get("question","请再商量办理条件。")).left(160)
			"no_event":
				if manual: notice="这轮还没有说定新的事项。"
			_: notice="这次未能核对，可从对话页重试。"
	if turn.has("errand_plan") or turn.get("registered_visit",false):
		game.persist()
		if game.epoch==version: game.npc_page(id)
		else: game.notify("约定已整理好，等你答复。")
	elif game.epoch==version:
		if notice=="": feedback.queue_free()
		else: feedback.text=notice
