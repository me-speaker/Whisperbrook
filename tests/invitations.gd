extends SceneTree
const Town=preload("res://scripts/town.gd")
const Farm=preload("res://scripts/farm.gd")
const Protocol=preload("res://scripts/model_protocol.gd")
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
	var path:="user://qa-meeting-%d.json"%Time.get_ticks_usec()
	t.save_path=path
	root.add_child(t)
	await process_frame
	var f=t.farm
	var spec={"day":2,"minute":450,"kind":"meal","venue":"dock","title":"吃一碗热面","family":true}
	var reply:=Protocol.decode({"protocol":"openai"},{"choices":[{"message":{"content":JSON.stringify({"line":"明早来吃面。","invite":spec})}}]},false,Protocol.SOCIAL_TOOL)
	check(reply.line=="明早来吃面。" and reply.invite.family==true,"speech and invitation metadata")
	check(f.propose_visit("fisher",reply.invite)=="","create pending proposal")
	t.npc_page("fisher")
	check(button(t,"应下这场约"),"accept from conversation")
	t.close_sheet()
	f.save_to(path)
	var loaded=Farm.new()
	check(loaded.restore(path) and loaded.pending_visit("fisher").state=="已约","appointment survives reload")
	f.night()
	f.later(30)
	t.map.travel("market",Vector2(722,345))
	await process_frame
	await process_frame
	check(f.meeting_for("daughter").title==spec.title and t.map.positions.has("daughter"),"daughter joins at scheduled venue")
	if "--capture" in OS.get_cmdline_user_args():
		t.toast.hide()
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join("liucha-family.png"))
	t.npc_page("fisher")
	check(button(t,"坐下一起吃") and t.page=="meeting","attend family meal at dock")
	check(f.s.visits[0].state=="赴约" and f.s.friendship.daughter==1 and not f.attend_visit(f.s.visits[0]),"attendance settles once")
	t.close_sheet()
	spec.day=3
	check(f.propose_visit("shop",spec)=="" and not f.s.visits.back().family,"other NPCs can invite independently")
	f.answer_visit(f.s.visits.back(),true)
	f.night()
	f.later(100)
	check(f.s.visits.back().state=="错过","expired meeting leaves the schedule")
	if "--live" in OS.get_cmdline_user_args():
		f.s.talk.fisher=[{"player":"好呀，那我来。","reply":"明早和我、阿菱一起到渡口吃碗面吧。"}]
		t.npc_page("fisher")
		await t.chat("fisher","我们先前说好一起吃面，请再告诉我，是哪天几点、在哪里和你们碰面？")
		var offer:Dictionary=f.pending_visit("fisher")
		print("LIVE ",offer, " / ",f.s.talk.fisher.back().reply)
		check(not offer.is_empty() and offer.family and offer.kind=="meal","real model converts old conversation to playable invitation")
	for ext in ["",".tmp",".bak"]:
		if FileAccess.file_exists(path+ext): DirAccess.remove_absolute(path+ext)
	quit(1 if failures else 0)
