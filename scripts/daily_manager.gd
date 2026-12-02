extends Node

const Plan=preload("res://scripts/daily_plan.gd")
const Courier=preload("res://scripts/courier.gd")
const BANTER={
	"fisher/daughter":["别踩湿石头，站近些看。","知道啦。爹，你看那只水鸟！"],
	"carpenter/fisher":["你看看这根缆绳，该换头了。","我收好它，待会儿再仔细看看。"],
	"shop/daughter":["阿菱，你往河边跑慢一点。","我刚看见水里闪了一下，像条银鱼。"]
}
const PAIRS=["fisher/daughter","carpenter/fisher","shop/daughter","shop/fisher","carpenter/shop","carpenter/daughter"]
const ZONES=["farm","market","marsh"]
var game
var courier=Courier.new()
var ambient_enabled:=true
var speech:Label
var pair:Array=[]
var lines:Array=[]
var speech_time:=0.0
var cooldown:=2.0
var generation:=0
var day_seen:=-1
var heard:={}
var player_job:Dictionary={}
var expected_target:=""
var running_plan:=false

func _ready() -> void:
	courier.profiles=game.ai.profiles
	courier.timeout_seconds=5
	add_child(courier)
	speech=game.lab("",14,game.CREAM)
	speech.add_theme_stylebox_override("normal",game.plate(Color("#294236ed"),Color("#b7bd90"),4,10))
	speech.hide()
	game.hud.add_child(speech)

func tick(dt:float) -> void:
	if not player_job.is_empty() and (game.map.target!=expected_target or game.map.paused):
		stop_player("日程已暂停，可从日程簿继续。")
	if not ambient_enabled: return
	if game.map.paused or game.farm.s.zone!="market":
		if not pair.is_empty(): stop_exchange()
		return
	var day:int=game.farm.s.day
	if day_seen!=day:
		day_seen=day
		heard.clear()
	if not pair.is_empty():
		if not pair_in_range(pair,126.0):
			stop_exchange()
			return
		if lines.is_empty(): return
		speech_time+=dt
		var index:=int(speech_time/3.2)
		if index>=lines.size():
			stop_exchange()
			return
		var speaker:String=pair[index]
		speech.text=game.farm.PEOPLE[speaker]+"　"+lines[index]
		speech.reset_size()
		var feet:Vector2=game.map.positions[speaker]
		speech.position=Vector2(clampf(feet.x-speech.size.x*0.5,10,950-speech.size.x),feet.y-game.map.actor_art.height_of(speaker)-40)
		speech.show()
		return
	cooldown-=dt
	if cooldown>0 or courier.busy: return
	cooldown=1
	generate_residents(day)
	if courier.busy: return
	for key in PAIRS:
		var people:Array=Array(key.split("/"))
		if key not in heard and pair_in_range(people,104.0):
			start_exchange(key,people)
			return

func pair_in_range(people:Array,listen_range:float) -> bool:
	var map=game.map
	for id in people:
		if not map.positions.has(id) or map.actor_moving.get(id,false) or not game.farm.meeting_for(id).is_empty(): return false
	var a:Vector2=map.positions[people[0]]
	var b:Vector2=map.positions[people[1]]
	return a.distance_to(b)<=74 and map.hero.distance_to((a+b)*0.5)<=listen_range

func start_exchange(key:String,people:Array) -> void:
	pair=people
	lines=[]
	speech_time=0
	generation+=1
	var ticket:=generation
	var activities:Array=[]
	for id in pair: activities.append(Plan.NPC_JOBS[id][game.map.resident_job(id)])
	var result:=await courier.overheard(game.farm,pair[0],pair[1],activities)
	if ticket!=generation: return
	var first=result.get("opening")
	var second=result.get("reply")
	if first is String and second is String and not first.strip_edges().is_empty() and not second.strip_edges().is_empty():
		lines=[first.strip_edges().left(26),second.strip_edges().left(26)]
	else: lines=BANTER.get(key,["今天河上风小，路好走。","是啊，忙完手上的事，也能沿河走一段。"])
	heard[key]=true
	game.map.talking=pair.duplicate()

func stop_exchange() -> void:
	generation+=1
	pair=[]
	lines=[]
	game.map.talking.clear()
	speech.hide()
	cooldown=9

func generate_residents(day:int) -> void:
	var plan:Dictionary=game.farm.today_plan()
	if plan.get("residents_requested",false): return
	plan.residents_requested=true
	var result:=await courier.plan_day(game.farm,"按今天的天气、船和店铺状况，为各位居民安排工作与休息。",false)
	if day!=game.farm.s.day or not result.get("plans") is Array: return
	for proposed in result.plans:
		if not proposed is Dictionary or proposed.get("actor","") not in Plan.NPC_JOBS: continue
		var id:String=proposed.actor
		var jobs:=Plan.normalize(proposed.get("jobs"),Plan.NPC_JOBS[id])
		if not jobs.is_empty() and jobs[0].minute==420: plan.residents[id]=jobs
	game.persist()

func page() -> void:
	game.sheet("今日日程","daily")
	var plan:Dictionary=game.farm.today_plan()
	for id in Plan.DEFAULT_JOBS:
		var jobs:Array=plan.residents.get(id,Plan.DEFAULT_JOBS[id])
		var summary:=PackedStringArray()
		for job in jobs: summary.append(Plan.clock_label(job.minute)+" "+Plan.NPC_JOBS[id][job.skill])
		game.para(game.farm.PEOPLE[id]+"　"+"　".join(summary),13)
	game.para("我的日程",18)
	for job in plan.player:
		if job.get("state","待办")=="待办":
			game.action("连续执行到时的事项",func():start_player(job,true),true)
			break
	for job in plan.player:
		var state:String=job.get("state","待办")
		game.para("%s　%s　%s"%[Plan.clock_label(job.minute),Plan.PLAYER_JOBS[job.skill].label,state],14)
		if state=="待办":
			game.action("执行："+Plan.PLAYER_JOBS[job.skill].label,func():start_player(job))
	var field:LineEdit=game.line_input("例如：先给水壶装水，再浇两块田。")
	var submit=func(): draft_player(field.text.strip_edges())
	field.text_submitted.connect(func(_value):submit.call())
	game.action("请账房排日程",submit,true)

func draft_player(goal:String) -> void:
	if goal.is_empty(): return
	if game.ai.busy:
		game.para("账房还有一封回信在路上。")
		return
	var sheet_epoch:int=game.epoch
	var status:Label=game.para("正在排日程……")
	var result:Dictionary=await game.ai.plan_day(game.farm,goal,true)
	if sheet_epoch!=game.epoch: return
	var jobs:Array=[]
	if result.get("plans") is Array:
		for proposed in result.plans:
			if proposed is Dictionary and proposed.get("actor")=="player":
				jobs=Plan.normalize(proposed.get("jobs"),Plan.PLAYER_JOBS)
				break
	if jobs.is_empty() or jobs[0].minute<int(game.farm.s.minutes):
		status.text=str(result.get("error",result.get("question","还没有排出可执行的日程，请核对时间和要做的事。"))).left(160)
		return
	game.sheet("核对我的日程","daily_preview")
	for job in jobs: game.para(Plan.clock_label(job.minute)+"　"+Plan.PLAYER_JOBS[job.skill].label)
	game.action("记入日程簿",func():
		game.farm.today_plan().player=jobs
		game.persist()
		page(),true)
	game.action("返回",page)

func start_player(job:Dictionary,continuous:=false) -> void:
	if int(game.farm.s.minutes)<job.minute:
		game.para("这一步从 "+Plan.clock_label(job.minute)+" 开始。")
		return
	game.close_sheet()
	running_plan=continuous
	player_job=job
	queue_player_step()

func queue_player_step() -> void:
	var zone:String=game.farm.s.zone
	var destination:String=Plan.PLAYER_JOBS[player_job.skill].zone
	if zone=="storage": expected_target="storage_exit"
	elif zone=="house": expected_target="outside"
	elif zone!=destination: expected_target="east" if ZONES.find(zone)<ZONES.find(destination) else "west"
	else: expected_target=local_target(player_job.skill)
	game.map.update_spots()
	if expected_target.is_empty() or not game.map.spots.has(expected_target):
		stop_player("眼下没有可执行这项日程的目标。")
		return
	game.map.target=expected_target
	game.map.goal=Vector2.INF
	game.map.route.clear()

func local_target(skill:String) -> String:
	var farm=game.farm
	match skill:
		"fill": return "well"
		"wood": return "wood" if farm.s.wood_day!=farm.s.day and farm.s.energy>=2 else ""
		"forage":
			if farm.s.energy<2: return ""
			for id in ["greens_a","greens_b"]:
				if id not in farm.s.foraged: return id
		"ship":
			if farm.inventory(farm.s.bag)=="空": return ""
			if farm.s.legacy_box: return "box"
			if not farm.s.chests.is_empty(): return "chest"+str(farm.s.chests[0])
		"water","harvest":
			for i in farm.s.plots.size():
				var plot:Dictionary=farm.s.plots[i]
				if plot.item=="": continue
				if skill=="water" and not plot.wet and farm.weather(farm.s.day)!="细雨" and farm.s.water>0 and farm.s.energy>0: return "plot"+str(i)
				if skill=="harvest" and plot.age>=farm.GROWTH[plot.item]: return "plot"+str(i)
	return ""

func arrived(id:String) -> bool:
	if player_job.is_empty() or id!=expected_target: return false
	if id in ["east","west","outside","storage_exit"]:
		game.interact(id)
		queue_player_step()
		return true
	var skill:String=player_job.skill
	if local_target(skill)!=id:
		stop_player("情况变了，这项日程还未完成。")
		return true
	player_job.state="完成"
	player_job={}
	expected_target=""
	var farm=game.farm
	match skill:
		"ship":
			game.notify(farm.deposit())
			game.persist()
		"water","harvest":
			var previous:String=farm.s.tool
			farm.s.tool="can" if skill=="water" else "hand"
			game.interact(id)
			farm.s.tool=previous
			game.persist()
		_: game.interact(id)
	if running_plan:
		running_plan=false
		for job in farm.today_plan().player:
			if job.get("state","待办")!="待办": continue
			if int(farm.s.minutes)>=job.minute:
				running_plan=true
				player_job=job
				queue_player_step()
			else: game.notify("已做完到时的事项。下一项从 "+Plan.clock_label(job.minute)+" 开始。")
			break
	return true

func stop_player(message:String) -> void:
	running_plan=false
	if player_job.is_empty(): return
	player_job={}
	expected_target=""
	game.map.target=""
	game.map.route.clear()
	game.map.dest=game.map.hero
	if not message.is_empty(): game.notify(message)
