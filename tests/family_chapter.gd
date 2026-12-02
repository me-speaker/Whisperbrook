extends SceneTree

const Farm=preload("res://scripts/farm.gd")
const Town=preload("res://scripts/town.gd")

class FixtureCourier extends "res://scripts/courier.gd":
	func plan_errand(farm,_host:String,target:String,_words:String) -> Dictionary:
		return farm.story.default_plan(target)

var failures:=0

func _initialize() -> void: call_deferred("run")

func check(ok:bool,what:String) -> void:
	if ok: print("PASS ",what)
	else:
		failures+=1
		printerr("FAIL ",what)

func button(town,caption:String) -> void:
	for b in town.content.find_children("*","Button",true,false):
		if b.text.begins_with(caption):
			b.pressed.emit()
			return
	check(false,"missing button "+caption)

func click_spot(town,id:String) -> void:
	await process_frame
	if not town.map.spots.has(id):
		check(false,"missing map spot "+id)
		return
	var click:=InputEventMouseButton.new()
	click.position=town.map.spots[id]
	click.button_index=MOUSE_BUTTON_LEFT
	click.pressed=true
	root.push_input(click,true)
	for i in 450:
		await process_frame
		if town.map.target=="": break

func capture(name_:String) -> void:
	if "--capture" not in OS.get_cmdline_user_args(): return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("TEMP").path_join(name_+".png"))

func run() -> void:
	var town=Town.new()
	var slot:="user://qa-family-%d.json"%Time.get_ticks_usec()
	town.save_path=slot
	town.family_opening=true
	town.ai.free()
	town.ai=FixtureCourier.new()
	town.daily.ambient_enabled=false
	root.add_child(town)
	await process_frame
	var farm=town.farm
	var story=farm.story
	check(farm.s.zone=="house" and farm.season()==3 and town.clock_label.text.contains("腊月廿八"),"opening starts at the family home before New Year")
	await click_spot(town,"storage_door")
	check(town.page=="chapter_intro","walk through the house to the storage room")
	button(town,"从旧竹筐开始")
	check(not town.map.spots.has("story_round_table"),"basket blocks access to the table")
	await capture("liucha-family-storage")
	await click_spot(town,"story_bamboo_basket")
	await click_spot(town,"story_round_table")
	check(town.page=="evidence" and story.knows("player","note"),"cleaning reveals the actual note")
	await capture("liucha-family-note")
	town.close_sheet()
	await click_spot(town,"storage_exit")
	await click_spot(town,"mother_phone")
	button(town,"把外婆的便签给妈妈看")
	check(story.knows("mother","note") and not story.context_for("mother").evidence.has("crossing"),"mother recalls only what she knows before seeing the ledger")
	town.close_sheet()
	town.map.travel("market",Vector2(740,325))
	await click_spot(town,"fisher")
	button(town,"把外婆的便签给周叔看")
	button(town,"请周叔有空时帮查船簿")
	button(town,"确认托付")
	check(story.state().errand.status=="scheduled","delegation enters the timed schedule")
	town.close_sheet()
	farm.s.minutes=735
	for i in 400:
		await process_frame
		if story.state().errand.status=="waiting": break
	check(story.state().errand.status=="waiting" and story.state().errand.minute==900 and not story.knows("player","crossing"),"borrowed ledger yields a retry, not fabricated evidence")
	var restore=Farm.new()
	check(restore.restore(slot) and restore.story.state().errand.status=="waiting","wait and evidence survive reload")
	# Preserve a copy for the other valid order of discovery.
	var self_route=Farm.new()
	self_route.s=farm.s.duplicate(true)
	self_route.s.minutes=900
	var read:Dictionary=self_route.story.read_source("player","ferry_ledger","market",Vector2(840,358))
	check(read.status=="found" and self_route.story.tick("market",{}).length()>0 and self_route.story.state().errand.status=="covered","self-reading satisfies the outstanding errand")
	farm.s.minutes=900
	for i in 500:
		await process_frame
		if story.state().errand.status=="done": break
	check(story.state().errand.status=="done" and story.state().knowledge.player.crossing.from=="fisher","delegated route reports the real record and its source")
	town.map.travel("house",Vector2(540,275))
	await click_spot(town,"mother_phone")
	button(town,"给妈妈看旧船簿记录")
	check(story.knows("mother","crossing") and story.context_for("mother").evidence.has("crossing"),"actual disclosure changes what mother can use")
	button(town,"翻开家事手记")
	await capture("liucha-family-journal")
	var sample=Farm.new()
	sample.story.data.sources.market_receipt={"name":"旧货单","zone":"market","point":[840,358],"kind":"inspect","clue":"sample"}
	sample.story.data.clues.sample={"title":"示例货单","source":"测试现场","text":"样本"}
	var generic:Dictionary=sample.story.read_source("player","market_receipt","market",Vector2(840,358))
	check(generic.status=="found" and sample.story.knows("player","sample"),"the same inspect skill reads an added receipt without story logic")
	if "--live" in OS.get_cmdline_user_args():
		var live=preload("res://scripts/courier.gd").new()
		live.timeout_seconds=12
		town.add_child(live)
		var plan:Dictionary=await live.plan_errand(farm,"fisher","ferry_ledger",story.data.errand.request)
		if not story.validate_plan(plan,"fisher","ferry_ledger"): print("Live plan: ",plan)
		check(story.validate_plan(plan,"fisher","ferry_ledger"),"live clerk produces an executable errand")
		var reply:Dictionary=await live.family_reply(farm,"mother","看过船簿以后，你还觉得爸爸那天没过河吗？")
		check(reply.get("line","")!="" and not reply.has("error"),"live witness dialogue uses shared evidence")
	for ext in ["",".tmp",".bak"]:
		if FileAccess.file_exists(slot+ext): DirAccess.remove_absolute(slot+ext)
	quit(1 if failures else 0)
