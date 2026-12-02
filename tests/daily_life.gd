extends SceneTree

const Town=preload("res://scripts/town.gd")
const Farm=preload("res://scripts/farm.gd")
const Plan=preload("res://scripts/daily_plan.gd")

class TestCourier extends "res://scripts/courier.gd":
	func plan_day(farm, _goal:String, player:bool) -> Dictionary:
		if player:
			return {"plans":[{"actor":"player","jobs":[{"minute":farm.s.minutes,"skill":"fill"},{"minute":farm.s.minutes,"skill":"water"},{"minute":farm.s.minutes,"skill":"forage"}]}]}
		return {"plans":[
			{"actor":"carpenter","jobs":[{"minute":420,"skill":"plane"},{"minute":480,"skill":"inspect"}]},
			{"actor":"shop","jobs":[{"minute":420,"skill":"harvest"}]}
		]}
	func overheard(_farm,_first:String,_second:String,_activities:Array) -> Dictionary:
		return {"opening":"小心湿滑的石阶。","reply":"我在等水鸟落下。"}

var failures:=0
func _initialize() -> void: call_deferred("run")

func check(ok:bool,what:String) -> void:
	if ok: print("PASS ",what)
	else:
		failures+=1
		printerr("FAIL ",what)

func press(t,caption:String) -> void:
	for button in t.content.find_children("*","Button",true,false):
		if button.text.begins_with(caption):
			button.pressed.emit()
			return
	check(false,"missing button "+caption)

func settle(t) -> void:
	for i in 1500:
		await process_frame
		if t.daily.player_job.is_empty(): return
	check(false,"daily task did not settle")

func capture(name_:String) -> void:
	if "--capture" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join(name_+".png"))

func run() -> void:
	var t=Town.new()
	var slot:="user://qa-daily-%d.json"%Time.get_ticks_usec()
	t.save_path=slot
	var real=t.ai
	real.free()
	t.ai=TestCourier.new()
	t.daily.courier.free()
	t.daily.courier=TestCourier.new()
	root.add_child(t)
	await process_frame
	var farm=t.farm
	farm.s.plots=[{"site":5,"item":"bean","wet":false,"age":0}]
	farm.s.water=0
	t.daily.page()
	await t.daily.draft_player("装水、浇田，再去芦湾采菜。")
	check(t.page=="daily_preview" and farm.today_plan().player.is_empty(),"AI output stays a draft until confirmed")
	press(t,"记入日程簿")
	check(farm.today_plan().player.size()==3 and farm.s.water==0,"saved plan does not move or spend by itself")
	press(t,"执行：到院井")
	var cancel:=InputEventKey.new()
	cancel.keycode=KEY_ESCAPE
	cancel.pressed=true
	root.push_input(cancel,true)
	check(t.daily.player_job.is_empty() and farm.s.water==0 and farm.today_plan().player[0].get("state","待办")=="待办","player can interrupt an activity before arrival")
	t.daily.page()
	press(t,"执行：到院井")
	await settle(t)
	check(farm.s.water==farm.capacity() and farm.today_plan().player[0].state=="完成","player walks and refills at the actual well")
	t.daily.page()
	press(t,"执行：给一块")
	await settle(t)
	check(farm.s.plots[0].wet and farm.s.water==farm.capacity()-1,"skill applies real crop and water state")
	t.daily.page()
	press(t,"执行：在芦湾")
	await settle(t)
	check(farm.s.zone=="marsh" and farm.s.bag.herb==2 and farm.today_plan().player[2].state=="完成","player activity finds its destination across scenes")
	farm.s.plots[0].wet=false
	farm.s.water=0
	farm.today_plan().player=[{"minute":farm.s.minutes,"skill":"fill"},{"minute":farm.s.minutes,"skill":"water"}]
	t.daily.page()
	press(t,"连续执行到时的事项")
	await settle(t)
	check(farm.s.zone=="farm" and farm.s.plots[0].wet and farm.today_plan().player.all(func(job):return job.state=="完成"),"one confirmation runs the due activities in order")

	farm.s.minutes=420
	t.map.travel("market",Vector2(650,320))
	await t.daily.generate_residents(farm.s.day)
	check(farm.today_plan().residents.has("carpenter") and not farm.today_plan().residents.has("shop"),"only skills assigned to the intended resident are accepted")
	check(t.map.resident_activity("carpenter")=="plane" and t.map.resident_activity("shop")=="stock","residents perform visible jobs at their stations")
	await capture("liucha-residents-at-work")
	t.map.hero=Vector2(725,345)
	t.map.dest=t.map.hero
	await t.daily.start_exchange("fisher/daughter",["fisher","daughter"])
	t.daily.tick(0.1)
	check(t.daily.speech.visible and t.daily.speech.text.contains("周叔"),"first NPC speaks in the world")
	t.toast.hide()
	await capture("liucha-residents-talk")
	t.daily.tick(3.3)
	check(t.daily.speech.text.contains("阿菱"),"second NPC answers in the world")
	t.map.hero=Vector2(300,280)
	t.daily.tick(0.1)
	check(not t.daily.speech.visible and t.map.talking.is_empty(),"conversation fades when the listener leaves")
	farm.s.minutes=500
	check(t.map.npc_dest("carpenter")==Vector2(811,347),"the next scheduled skill changes the destination")
	var restored=Farm.new()
	check(restored.restore(slot) and restored.today_plan().player[1].state=="完成","plan progress survives reload")
	farm.night()
	check(farm.today_plan().player.is_empty(),"tomorrow begins with a fresh schedule")
	if "--live" in OS.get_cmdline_user_args():
		var courier=preload("res://scripts/courier.gd").new()
		courier.timeout_seconds=12
		t.add_child(courier)
		var draft:Dictionary=await courier.plan_day(farm,"当天7点先到院井把水壶装满，然后7点10分在木棚拾一趟木料。",true)
		var valid:=false
		for row in draft.get("plans",[]):
			if row.get("actor")=="player":
				var jobs:=Plan.normalize(row.get("jobs"),Plan.PLAYER_JOBS)
				valid=jobs.size()==2 and jobs[0].skill=="fill" and jobs[1].skill=="wood"
		check(valid,"real model maps natural language to available player skills")
		var residents:Dictionary=await courier.plan_day(farm,"为木匠、周叔、阿禾和阿菱安排今天的日常。",false)
		var schedules:=0
		for row in residents.get("plans",[]):
			if row.get("actor") in Plan.NPC_JOBS and not Plan.normalize(row.get("jobs"),Plan.NPC_JOBS[row.actor]).is_empty():
				schedules+=1
		check(schedules>=1,"real model chooses valid daily skills for residents")
		var chat:Dictionary=await courier.overheard(farm,"fisher","daughter",["整理缆绳","沿河玩耍"])
		check(chat.get("opening") is String and chat.get("reply") is String,"real model writes both sides of a resident exchange")
	t.sfx.stop()
	t.sfx.stream=null
	await create_timer(0.5).timeout
	for ext in ["",".tmp",".bak"]:
		if FileAccess.file_exists(slot+ext): DirAccess.remove_absolute(slot+ext)
	quit(1 if failures else 0)
