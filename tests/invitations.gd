extends SceneTree
const Town=preload("res://scripts/town.gd")
const Farm=preload("res://scripts/farm.gd")
const Protocol=preload("res://scripts/model_protocol.gd")

class TestCourier extends "res://scripts/courier.gd":
	var calls:Array=[]
	var next_status:="schedule"

	func request(_instruction:String,context:Dictionary,_spoken:bool,role:String) -> Dictionary:
		var tool:String=context.reply_tool
		calls.append([role,tool])
		if tool==Protocol.SOCIAL_TOOL:
			# NPC has no engine fields even when proposing an event.
			return {"line":"明早七点半，我和阿菱在渡口等你吃面。","event_candidate":true}
		if next_status=="clarify": return {"status":"clarify","question":"几点见？"}
		if context.conversation.back().reply.contains("吃面"):
			return {"status":"schedule","invite":{"after_days":1,"hour":7,"minute":30,"title":"吃一碗热面","kind":"meal","venue":"dock","companions":["daughter"]}}
		return {"status":"schedule","invite":{"after_days":1,"hour":8,"minute":15,"title":"看看新做的船桨","kind":"visit","venue":"shed","companions":[]}}

var failures:=0
func _initialize() -> void: call_deferred("run")
func check(ok:bool,msg:String) -> void:
	if ok: print("PASS ",msg)
	else:
		printerr("FAIL ",msg)
		failures+=1

func button(t,caption:String) -> bool:
	for b in t.content.find_children("*","Button",true,false):
		if b.text==caption:
			b.pressed.emit()
			return true
	return false

func run() -> void:
	var t=Town.new()
	t.daily.ambient_enabled=false
	var path:="user://qa-meeting-%d.json"%Time.get_ticks_usec()
	t.save_path=path
	root.add_child(t)
	await process_frame
	var f=t.farm
	var live_provider=t.ai
	t.ai=TestCourier.new()
	t.add_child(t.ai)
	var spec={"day":2,"minute":450,"kind":"meal","venue":"dock","title":"吃一碗热面","companions":["daughter"]}
	t.npc_page("fisher")
	await t.chat("fisher","今早打到鱼了吗？")
	check(t.ai.calls==[["fisher",Protocol.SOCIAL_TOOL],["clerk",Protocol.EVENT_TOOL]],"NPC suggestion goes through independent engine role")
	check(f.pending_visit("fisher").title==spec.title and f.pending_visit("fisher").state=="待答","plain speech becomes an unaccepted engine proposal")
	check(button(t,"应下这场约"),"accept from conversation")
	check(is_instance_valid(t.agreement_notice),"accepted invitation shows a confirmation popup")
	if "--capture" in OS.get_cmdline_user_args():
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join("liucha-agreement.png"))
	var escape:=InputEventKey.new()
	escape.keycode=KEY_ESCAPE
	escape.pressed=true
	root.push_input(escape,true)
	check(not is_instance_valid(t.agreement_notice) and t.page=="npc","Escape dismisses only the confirmation")
	t.close_sheet()
	f.save_to(path)
	var loaded=Farm.new()
	check(loaded.restore(path) and loaded.pending_visit("fisher").state=="已约","appointment survives reload")
	f.night()
	f.later(30)
	t.map.travel("market",Vector2(684,353))
	await process_frame
	await process_frame
	check(f.meeting_for("daughter").title==spec.title and t.map.positions.has("daughter"),"daughter joins at scheduled venue")
	if "--capture" in OS.get_cmdline_user_args():
		t.toast.hide()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join("liucha-family.png"))
		t.map.travel("house",Vector2(350,275))
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join("liucha-room-scale.png"))
		t.map.travel("market",Vector2(684,353))
		await process_frame
		await process_frame
	t.npc_page("fisher")
	check(button(t,"坐下一起吃") and t.page=="meeting","attend family meal at dock")
	check(f.s.visits[0].state=="赴约" and f.s.friendship.daughter==1 and not f.attend_visit(f.s.visits[0]),"attendance settles once")
	t.close_sheet()
	t.ai.next_status="clarify"
	f.s.talk.carpenter=[{"player":"什么时候有空？","reply":"改天来木工棚看看新做的船桨。"}]
	t.npc_page("carpenter")
	await t.review_invitation("carpenter")
	check(f.pending_visit("carpenter").is_empty(),"unresolved timing does not schedule")
	t.ai.next_status="schedule"
	f.s.talk.carpenter.append({"player":"那明天八点一刻？","reply":"好，来木工棚看新做的船桨。"})
	await t.review_invitation("carpenter")
	var visit:Dictionary=f.pending_visit("carpenter")
	check(visit.title=="看看新做的船桨" and visit.minute==495 and visit.companions.is_empty(),"engine interprets a different resident, venue and reason")
	check(f.propose_visit("shop",spec)!="","engine rejects companions outside the host's authority")
	t.close_sheet()
	f.answer_visit(f.s.visits.back(),true)
	f.night()
	f.later(135)
	check(f.s.visits.back().state=="错过","expired meeting leaves the schedule")
	if "--live" in OS.get_cmdline_user_args():
		t.ai=live_provider
		f.s.talk.fisher=[{"player":"今天忙什么呢？","reply":"明早七点半来柳下渡口吧，我带阿菱和你一起吃碗热面。","day":f.s.day,"minute":f.s.minutes}]
		t.npc_page("fisher")
		await t.review_invitation("fisher")
		var offer:Dictionary=f.pending_visit("fisher")
		print("LIVE ",offer)
		check(not offer.is_empty() and offer.companions==["daughter"] and offer.kind=="meal","real engine model converts conversation to playable invitation")
	for ext in ["",".tmp",".bak"]:
		if FileAccess.file_exists(path+ext): DirAccess.remove_absolute(path+ext)
	quit(1 if failures else 0)
