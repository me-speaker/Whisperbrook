extends SceneTree

const Town=preload("res://scripts/town.gd")
const Farm=preload("res://scripts/farm.gd")
const Protocol=preload("res://scripts/model_protocol.gd")

class ClerkFixture extends "res://scripts/courier.gd":
	var roles:Array=[]
	var result:Dictionary={}
	func request(_prompt:String,context:Dictionary,_spoken:bool,role:String) -> Dictionary:
		roles.append(role)
		if context.reply_tool==Protocol.SOCIAL_TOOL: return {"line":"好，我下午去查了再告诉你。","event_candidate":true}
		return result

var failed:=0

func check(ok:bool,label:String) -> void:
	if ok: print("PASS ",label)
	else:
		printerr("FAIL ",label)
		failed+=1

func _initialize() -> void: call_deferred("run")

func run() -> void:
	var town=Town.new()
	var path:="user://qa-dialogue-errand-%d.json"%Time.get_ticks_usec()
	town.save_path=path
	town.daily.ambient_enabled=false
	var live=town.ai
	town.ai=ClerkFixture.new()
	root.add_child(town)
	town.add_child(live)
	var farm=town.farm
	var story=farm.story
	var target:String=story.data.errand.target
	var clerk=town.ai
	clerk.result={"status":"errand","target":target,"plan":story.default_plan(target),"agreement_quote":"我下午去查了再告诉你"}
	town.npc_page("fisher")
	await town.chat("fisher","能帮我查查吗？")
	var turn:Dictionary=farm.s.talk.fisher.back()
	check(not turn.has("errand_plan") and story.state().errand.is_empty(),"ineligible target refused even if the engine model proposes it")
	story.record("player","note","round_table")
	story.show_to("fisher","note")
	clerk.roles.clear()
	clerk.result={"error":"temporary failure"}
	await town.chat("fisher","有空帮我看看旧船簿，查完跟我说一声。")
	turn=farm.s.talk.fisher.back()
	var count:int=farm.s.talk.fisher.size()
	check(clerk.roles==["fisher","clerk"] and not turn.has("errand_plan"),"NPC line retained when the engine request fails")
	clerk.result={"status":"errand","target":target,"plan":story.default_plan(target),"agreement_quote":"我答应你明天查"}
	await town.review_invitation("fisher")
	check(not turn.has("errand_plan"),"invented NPC quotation cannot register an errand")
	clerk.result.agreement_quote="我下午去查了再告诉你"
	await town.review_invitation("fisher")
	check(turn.has("errand_plan") and story.state().errand.is_empty() and farm.s.talk.fisher.size()==count and clerk.roles.count("fisher")==1,"retry prepares a draft without rerolling the NPC line")
	var restored=Farm.new()
	check(restored.restore(path) and restored.s.talk.fisher.back().has("errand_plan"),"unconfirmed draft and the original words survive reload")
	for b in town.content.find_children("*","Button",true,false):
		if b.text=="确认这份托付":
			b.pressed.emit()
			break
	check(story.state().errand.get("agreement_quote")==clerk.result.agreement_quote and turn.get("registered_errand",false),"normal confirmation records the source and starts one task")
	var job:Dictionary=story.state().errand.duplicate(true)
	await town.review_invitation("fisher")
	check(story.state().errand==job,"registered exchange is idempotent")
	if "--live" in OS.get_cmdline_user_args():
		var probe:=Farm.new()
		probe.story.record("player","note","round_table")
		probe.story.show_to("fisher","note")
		probe.s.talk.fisher=[{"player":"今天午后能代我查旧船簿吗？","reply":"好，我午后去渡口翻旧船簿。有人借走我就等还了再查，查到再告诉你。","day":1,"minute":430}]
		var interpreted:Dictionary=await live.interpret_event(probe,"fisher")
		var ok:bool=interpreted.get("status")=="errand" and interpreted.get("target")==target and interpreted.get("plan") is Dictionary and probe.story.validate_plan(interpreted.plan,"fisher",target)
		check(ok and not str(interpreted.get("agreement_quote","")).is_empty() and str(interpreted.get("agreement_quote","")) in probe.s.talk.fisher[0].reply,"live clerk translates a resident's consent and preserves their words")
		if not ok: print("Live review result: ",interpreted)
	town.sfx.stop()
	town.sfx.stream=null
	await create_timer(0.35).timeout
	for ext in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+ext): DirAccess.remove_absolute(path+ext)
	quit(1 if failed else 0)
