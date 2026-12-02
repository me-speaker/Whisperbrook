extends SceneTree

const Farm=preload("res://scripts/farm.gd")

class RecordingCourier extends "res://scripts/courier.gd":
	var calls:Array=[]

	func request(instruction:String,context:Dictionary,spoken:bool,role:String) -> Dictionary:
		calls.append({"role":role,"context":context.duplicate(true),"prompt":instruction,"spoken":spoken})
		if context.has("heard"): return {"line":"我刚也看见了。"}
		return {"line":"你看那圈水纹。"}

var failures:=0

func _initialize() -> void: call_deferred("run")

func check(ok:bool,what:String) -> void:
	if ok: print("PASS ",what)
	else:
		printerr("FAIL ",what)
		failures+=1

func run() -> void:
	var f=Farm.new()
	var ai=RecordingCourier.new()
	root.add_child(ai)
	for id in f.PEOPLE:
		var card:Dictionary=ai.cards.entries.get(id,{})
		check(card.get("name")==f.PEOPLE[id] and card.has_all(["identity","concerns","voice","voice_sample"]),"resident identity and voice · "+id)
	f.s.talk.fisher=[{"player":"一段私下的对话","reply":"属于你我的秘密","runtime_metadata":"draft"}]
	f.s.talk.shop=[{"player":"菜铺账目","reply":"只有掌柜知道"}]
	await ai.speak(f,"fisher","岸上风大吗？")
	var personal:Dictionary=ai.calls.back().context
	check(personal.past.size()==1 and personal.past[0].player=="一段私下的对话" and not personal.past[0].has("runtime_metadata"),"personal conversation contains only spoken history")
	check(not personal.has("vegetables_delivered") and not personal.has("wood_agreement"),"other residents' transactions stay private")
	ai.calls.clear()
	var hearsay:Dictionary=await ai.overheard(f,"daughter","fisher",["沿河玩耍","整理缆绳"])
	check(ai.calls.size()==2 and ai.calls[0].role=="daughter" and ai.calls[1].role=="fisher","each speaker uses their own model profile")
	check(ai.calls[0].prompt.contains(ai.cards.entries.daughter.voice) and not ai.calls[0].prompt.contains(ai.cards.entries.fisher.voice),"opening uses the child's role card")
	check(ai.calls[1].prompt.contains(ai.cards.entries.fisher.voice) and not ai.calls[1].prompt.contains(ai.cards.entries.daughter.voice),"response uses the father's role card")
	check(ai.calls[1].context.heard==hearsay.opening and not ai.calls[0].context.has("heard"),"second resident hears exactly the rendered opening")
	for turn in ai.calls:
		check(not turn.context.has("past") and not turn.context.has("family_context") and not JSON.stringify(turn.context).contains("秘密"),"street chat receives only shared information")
	ai.free()
	quit(1 if failures else 0)
