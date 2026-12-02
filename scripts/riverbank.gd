extends Node2D

const PixelActor=preload("res://scripts/pixel_actor.gd")
const DailyPlan=preload("res://scripts/daily_plan.gd")
signal arrived(key: String)
signal day_ended
const ZONE_NAMES={"farm":"祖宅小院","market":"柳汊镇街","marsh":"芦湾浅滩","house":"祖宅正屋","storage":"祖宅杂物间"}
const LOCATIONS={
	"farm":{"home":Vector2(235,210),"box":Vector2(325,220),"well":Vector2(515,224),"wood":Vector2(826,222),"east":Vector2(911,265)},
	"market":{"west":Vector2(50,270),"east":Vector2(911,274),"dock":Vector2(778,379),"board":Vector2(325,282)},
	"marsh":{"west":Vector2(50,270),"greens_a":Vector2(282,262),"greens_b":Vector2(542,305),"angler":Vector2(696,347)},
	"house":{"outside":Vector2(478,428),"storage_door":Vector2(484,222),"mother_phone":Vector2(550,271)},
	"storage":{"storage_exit":Vector2(476,442)}
}
const WALKWAYS={
	"farm":[Rect2(29,219,901,212),Rect2(190,194,128,58),Rect2(475,199,87,53)],
	"market":[Rect2(40,242,884,139),Rect2(155,199,115,60),Rect2(473,183,138,81),Rect2(752,201,147,64)],
	"marsh":[Rect2(38,232,595,94),Rect2(214,202,316,70),Rect2(510,262,218,74),Rect2(651,288,85,72),Rect2(85,308,533,41)],
	"house":[Rect2(219,218,528,189),Rect2(447,392,63,53)],
	"storage":[Rect2(195,211,565,216),Rect2(445,417,62,37)]
}
const FIXTURES={
	"farm":[Rect2(493,186,40,28)],
	"market":[Rect2(211,265,79,19),Rect2(311,271,29,12),Rect2(831,255,47,14),Rect2(586,235,28,12)],
	"marsh":[Rect2(322,205,28,16)],
	"house":[Rect2(349,215,58,28),Rect2(216,337,68,49),Rect2(284,353,31,26)],
	"storage":[Rect2(191,200,84,28)]
}
# World-space furniture ground contact and visible top, authored against the room art.
const HOUSE_PROPS={
	"bed":{"floor":Rect2(246,222,82,43),"top":185},
	"stove":{"floor":Rect2(613,211,104,39),"top":174},
	"pantry":{"floor":Rect2(716,285,44,73),"top":228}
}
const NAMES = {"home":"回屋歇息","box":"出货箱","shop":"阿禾的小铺","wood":"拾木料","dock":"旧渡口","carpenter":"陆木匠","fisher":"周叔","well":"井边汲水","angler":"抛竿","greens_a":"采马兰头","greens_b":"采马兰头"}
const RESIDENTS=["carpenter","shop","fisher","daughter"]
const MEETING_SPOTS={"dock":Vector2(724,353),"square":Vector2(387,306),"shed":Vector2(841,242)}
const PLAY_SPOTS=[Vector2(789,337),Vector2(729,321),Vector2(696,341),Vector2(706,366)]
var farm
var hero:=Vector2(280,252)
var dest:=hero
var target:=""
var heading:=1
var look_direction:=Vector2.DOWN
var walking:=false
var paused:=false
var anim:=0.0
var clock:=0.0
var spots: Dictionary={}
var closest:=""
var positions: Dictionary={}
var actor_art:=PixelActor.new()
var actor_headings:Dictionary={}
var actor_steps:Dictionary={}
var actor_moving:Dictionary={}
var actor_routes:Dictionary={}
var actor_goals:Dictionary={}
var talking:Array=[]
var font: Font
var placing:=""
var backdrop:=Sprite2D.new()
var nav:=AStarGrid2D.new()
var route:=PackedVector2Array()
var goal:=Vector2.INF
var barriers:Array=[]
var nearby:Array[String]=[]
var casting:=false
var bite:=false
var swing:=0.0
var swing_tool:=""

func flourish(tool:String) -> void:
	swing=0.35
	swing_tool=tool

func travel(zone:String,spawn:Vector2) -> void:
	farm.s.zone=zone
	var files:Dictionary={"farm":"res://assets/art_v2/homestead.png","market":"res://assets/art_v2/village.png","marsh":"res://assets/art_v2/reedbank.png","house":"res://assets/art_v2/farmhouse_room.png","storage":"res://assets/art_v2/storage.png"}
	backdrop.texture=load(files[zone])
	backdrop.scale=Vector2(960,540)/backdrop.texture.get_size()
	nav.region=Rect2i(0,0,96,54)
	nav.cell_size=Vector2(10,10)
	nav.offset=Vector2(5,5)
	nav.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.update()
	refresh_navigation()
	hero=area(spawn)
	positions.clear()
	actor_headings.clear()
	actor_steps.clear()
	actor_moving.clear()
	actor_routes.clear()
	actor_goals.clear()
	talking.clear()
	if zone=="market":
		for id in RESIDENTS:
			positions[id]=routine_destination(id) if farm.story.override_for(id)!=Vector2.INF else npc_dest(id)
	set_placement("")

func refresh_navigation() -> void:
	barriers=FIXTURES[farm.s.zone].duplicate()
	if farm.s.zone=="house":
		for prop in HOUSE_PROPS.values(): barriers.append(prop.floor)
	if farm.s.zone=="farm":
		for site in farm.s.chests: barriers.append(Rect2(site_position(site)-Vector2(14,7),Vector2(28,10)))
		if farm.s.legacy_box: barriers.append(Rect2(311,213,28,10))
	for y in 54:
		for x in 96:
			var cell:=Vector2i(x,y)
			nav.set_point_solid(cell,not walkable(nav.get_point_position(cell)))
	goal=Vector2.INF
	route.clear()

func walkable(p:Vector2) -> bool:
	for fixture:Rect2 in barriers:
		if fixture.has_point(p): return false
	for rect_:Rect2 in WALKWAYS[farm.s.zone]:
		if rect_.has_point(p): return true
	return false

func site_position(site:int) -> Vector2:
	return farm.tile_center(site)

func bed(i: int) -> Vector2:
	return site_position(farm.s.plots[i].site)

func set_placement(kind:String) -> void:
	placing=kind
	target=""
	closest=""
	manual_focus=false
	nearby.clear()
	dest=hero
	route.clear()
	goal=Vector2.INF
	update_spots()

func update_spots() -> void:
	spots.clear()
	if placing in ["field","chest"] or (placing=="" and farm.s.tool=="hoe" and farm.s.zone=="farm"):
		for site in farm.YARD_COLS*farm.YARD_ROWS:
			if farm.free_site(site): spots["site"+str(site)]=site_position(site)
		if placing!="": return
	if placing!="reclaim":
		spots.merge(LOCATIONS[farm.s.zone])
		spots.merge(positions,true)
		spots.merge(farm.story.spots(farm.s.zone))
		if not farm.story.knows("player","note"): spots.erase("mother_phone")
		if farm.s.zone=="house":
			for id in HOUSE_PROPS: spots[id]=HOUSE_PROPS[id].floor.get_center()
		if farm.s.zone=="marsh" and farm.s.tool=="rod": spots["bank"]=Vector2(351,347)
	if farm.s.zone!="farm": return
	if farm.s.legacy_box: spots["box"]=LOCATIONS.farm.box
	else: spots.erase("box")
	for i in farm.s.plots.size(): spots["plot"+str(i)]=bed(i)
	for site in farm.s.chests: spots["chest"+str(site)]=site_position(site)

func _ready() -> void:
	font=ThemeDB.fallback_font
	backdrop.centered=false
	backdrop.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	backdrop.show_behind_parent=true
	add_child(backdrop)
	var zone:String=farm.s.zone if farm.s.zone in ZONE_NAMES else "farm"
	var spawn:=Vector2(280,252) if zone=="farm" else Vector2(95,275)
	var saved=farm.s.get("location",[])
	if saved is Array and saved.size()==2: spawn=Vector2(saved[0],saved[1])
	travel(zone,spawn)
	set_process(true)

func area(p: Vector2) -> Vector2:
	if walkable(p): return p
	var best:=Vector2.INF
	for rect_:Rect2 in WALKWAYS[farm.s.zone]:
		var near:=p.clamp(rect_.position+Vector2.ONE,rect_.end-Vector2.ONE)
		if near.distance_squared_to(p)<best.distance_squared_to(p): best=near
	if not walkable(best):
		var cell:=grid_cell(best)
		if not nav.is_point_solid(cell): return nav.get_point_position(cell)
		for radius in range(2,10):
			for dy in range(-radius,radius+1):
				for dx in range(-radius,radius+1):
					var other:=cell+Vector2i(dx,dy)
					if nav.is_in_boundsv(other) and not nav.is_point_solid(other): return nav.get_point_position(other)
	return best

func grid_cell(p:Vector2) -> Vector2i:
	var cell:=Vector2i(p/10)
	if not nav.is_point_solid(cell): return cell
	for dy in [-1,0,1]:
		for dx in [-1,0,1]:
			var neighbor:=cell+Vector2i(dx,dy)
			if nav.is_in_boundsv(neighbor) and not nav.is_point_solid(neighbor): return neighbor
	return cell

# Rectangle edges partition a line into spans with constant walkability.
func segment_clear(a:Vector2,b:Vector2) -> bool:
	if not walkable(a) or not walkable(b): return false
	var delta:=b-a
	var cuts: Array[float]=[0.0,1.0]
	for rect_:Rect2 in WALKWAYS[farm.s.zone]+barriers:
		for axis in 2:
			if is_zero_approx(delta[axis]): continue
			for edge in [rect_.position[axis],rect_.end[axis]]:
				var t:float=(edge-a[axis])/delta[axis]
				if t>0 and t<1: cuts.append(t)
	cuts.sort()
	for i in range(1,cuts.size()):
		if not walkable(a.lerp(b,(cuts[i-1]+cuts[i])*0.5)): return false
	return true

func path_to(a:Vector2,b:Vector2) -> PackedVector2Array:
	if segment_clear(a,b): return PackedVector2Array([b])
	var nodes:=nav.get_point_path(grid_cell(a),grid_cell(b))
	if nodes.is_empty(): return PackedVector2Array()
	nodes.append(b)
	var result:=PackedVector2Array()
	var origin:=a
	var i:=0
	while i<nodes.size():
		var next:=nodes.size()-1
		while next>=i and not segment_clear(origin,nodes[next]): next-=1
		if next<i: return PackedVector2Array()
		origin=nodes[next]
		result.append(origin)
		i=next+1
	return result

func footprint(id:String) -> Rect2:
	if farm.s.zone=="house" and id in HOUSE_PROPS: return HOUSE_PROPS[id].floor
	var half:=Vector2(11,7)
	match id:
		"bank": return Rect2(85,345,532,4)
		"home": half=Vector2(48,9)
		"well": half=Vector2(27,11)
		"wood": half=Vector2(52,15)
		"board": return Rect2(211,269,131,17)
		"dock": half=Vector2(42,12)
		"east","west","outside": half=Vector2(9,12)
	if id.begins_with("plot") or id.begins_with("site"): half=farm.TILE*0.5-Vector2(4,5)
	return Rect2(Vector2(spots[id])-half,2*half)

func contact(id:String,from:Vector2) -> Vector2:
	var rect_:=footprint(id)
	return from.clamp(rect_.position,rect_.end)

func in_reach(id:String) -> bool:
	var near:=contact(id,hero)
	var radius:=32.0 if id.begins_with("plot") or id.begins_with("site") else 43.0
	if hero.distance_to(near)>radius: return false
	# Some parts of the sprite itself may be solid; stop just outside the contact edge.
	var stop:=near.move_toward(hero,2)
	return segment_clear(hero,stop) if walkable(stop) else segment_clear(hero,area(near))

func update_focus() -> void:
	nearby.clear()
	for id in spots:
		if in_reach(id): nearby.append(id)
	nearby.sort_custom(func(a,b): return focus_cost(a)<focus_cost(b))
	if nearby.is_empty(): closest=""
	elif closest not in nearby or not manual_focus: closest=nearby[0]

var manual_focus:=false

func focus_cost(id:String) -> float:
	var d:Vector2=Vector2(spots[id])-hero
	return hero.distance_to(contact(id,hero))+0.05*d.length()-look_direction.dot(d.normalized())*2

func cycle_focus() -> void:
	if nearby.size()<2: return
	closest=nearby[(nearby.find(closest)+1)%nearby.size()]
	manual_focus=true

func npc_dest(id: String) -> Vector2:
	var visit:Dictionary=farm.meeting_for(id)
	if not visit.is_empty(): return MEETING_SPOTS[visit.venue]+(Vector2(42,7) if id!=visit.host else Vector2.ZERO)
	var errand:Vector2=farm.story.override_for(id)
	if errand!=Vector2.INF: return errand
	return routine_destination(id)

func routine_destination(id:String) -> Vector2:
	match resident_job(id):
		"play": return PLAY_SPOTS[(int(farm.s.minutes)/10)%PLAY_SPOTS.size()]
		"visit_shop": return Vector2(526,247)
		"inspect": return Vector2(811,347)
		"plane": return Vector2(813,251)
		"rope": return Vector2(753,360)
		"market": return Vector2(638,313)
		"stock": return Vector2(567,232)
	return Vector2(562,240)

func resident_job(id:String) -> String:
	var jobs:Array=farm.today_plan().residents.get(id,DailyPlan.DEFAULT_JOBS[id])
	return DailyPlan.active(jobs,int(farm.s.minutes))

func resident_activity(id:String) -> String:
	if actor_moving.get(id,false) or id in talking or not farm.meeting_for(id).is_empty() or farm.story.override_for(id)!=Vector2.INF:
		return ""
	if positions[id].distance_to(npc_dest(id))>2: return ""
	var skill:=resident_job(id)
	return skill if skill in ["plane","inspect","rope","play","stock"] else ""

func tick_resident(id:String,dt:float) -> void:
	var before:Vector2=positions[id]
	var goal_point:=area(npc_dest(id))
	if actor_goals.get(id)!=goal_point:
		actor_goals[id]=goal_point
		actor_routes[id]=path_to(before,goal_point)
	var path:PackedVector2Array=actor_routes.get(id,PackedVector2Array())
	if not paused and not path.is_empty() and (id not in talking or not farm.meeting_for(id).is_empty()):
		positions[id]=before.move_toward(path[0],dt*42)
		if positions[id].distance_squared_to(path[0])<0.01:
			path.remove_at(0)
			actor_routes[id]=path
	actor_moving[id]=positions[id].distance_squared_to(before)>0.0001
	update_actor_motion(id,positions[id]-before,5.0)

func _process(dt: float) -> void:
	if farm==null: return
	anim+=dt
	swing=maxf(0,swing-dt)
	for id in positions:
		tick_resident(id,dt)
	update_spots()
	walking=false
	if not paused:
		clock+=dt
		if clock>4:
			clock=0
			farm.later(5)
		if farm.s.minutes>=1320:
			day_ended.emit()
			return
		var dir:=Vector2(Input.get_axis("ui_left","ui_right"),Input.get_axis("ui_up","ui_down"))
		dir+=Vector2(int(Input.is_physical_key_pressed(KEY_D))-int(Input.is_physical_key_pressed(KEY_A)),int(Input.is_physical_key_pressed(KEY_S))-int(Input.is_physical_key_pressed(KEY_W)))
		var last:=hero
		if dir.length_squared()>0:
			target=""
			var motion:=dir.normalized()*dt*152
			if walkable(hero+Vector2(motion.x,0)): hero.x+=motion.x
			if walkable(hero+Vector2(0,motion.y)): hero.y+=motion.y
			for gate in ["west","east","outside"]:
				if gate not in LOCATIONS[farm.s.zone] or placing!="": continue
				var entrance:Vector2=LOCATIONS[farm.s.zone][gate]
				var crossing:bool=(gate=="west" and dir.x<0 and hero.x<=entrance.x) or (gate=="east" and dir.x>0 and hero.x>=entrance.x) or (gate=="outside" and dir.y>0 and hero.y>=entrance.y)
				if crossing and hero.distance_to(entrance)<26:
					arrived.emit(gate)
					return
			dest=hero
			goal=Vector2.INF
			route.clear()
		else:
			if target!="" and not spots.has(target): set_placement(placing)
			if spots.has(target):
				if in_reach(target):
					dest=hero
					route.clear()
				else: dest=area(contact(target,hero))
			if hero.distance_to(dest)>1 and dest.distance_to(goal)>2:
				goal=dest
				route=path_to(hero,dest)
				if route.is_empty():
					target=""
					dest=hero
			if not route.is_empty():
				hero=hero.move_toward(route[0],dt*165)
				if hero.distance_to(route[0])<0.2: route.remove_at(0)
		walking=last.distance_to(hero)>0.05
		update_actor_motion("hero",hero-last,15.0)
		if walking:
			look_direction=(hero-last).normalized()
			if absf(last.x-hero.x)>0.1: heading=1 if hero.x>last.x else -1
		if not target.is_empty() and spots.has(target) and in_reach(target):
			var done:=target
			target=""
			dest=hero
			route.clear()
			arrived.emit(done)
	if walking: manual_focus=false
	update_focus()
	queue_redraw()

func point(at: Vector2) -> void:
	if paused: return
	var pick:=""
	var score:=1000.0
	for id in spots:
		var ground:bool=id.begins_with("plot") or id.begins_with("site")
		var offset:=Vector2.ZERO if ground else Vector2(0,-11)
		var d=at.distance_to(spots[id]+offset)
		var height:float=actor_art.height_of(id) if id in RESIDENTS else 32.0
		var hit:=Rect2(Vector2(spots[id])-farm.TILE/2,farm.TILE).has_point(at) if ground else Rect2(Vector2(spots[id])-Vector2(19,height),Vector2(38,height+7)).has_point(at)
		if hit and d<score:
			pick=id
			score=d
	if pick=="" and placing=="":
		if farm.s.zone=="house":
			for id in HOUSE_PROPS:
				var prop:Dictionary=HOUSE_PROPS[id]
				var bounds:Rect2=prop.floor
				var silhouette:=Rect2(bounds.position.x,prop.top,bounds.size.x,bounds.end.y-prop.top)
				if silhouette.has_point(at):
					pick=id
					break
		if farm.s.zone=="farm" and Rect2(142,106,126,94).has_point(at): pick="home"
		if farm.s.zone=="farm" and Rect2(772,102,118,98).has_point(at): pick="wood"
		if farm.s.zone=="farm" and Rect2(483,168,62,58).has_point(at): pick="well"
		if farm.s.zone=="marsh":
			if Rect2(655,307,93,101).has_point(at): pick="angler"
			elif spots.has("bank") and Rect2(85,336,533,125).has_point(at): pick="bank"
		if farm.s.zone=="market":
			if Rect2(206,232,138,54).has_point(at): pick="board"
			if Rect2(460,92,153,100).has_point(at): pick="shop"
			elif Rect2(725,382,116,66).has_point(at): pick="dock"
	target=pick
	dest=area(at) if pick.is_empty() else area(contact(pick,hero))
	goal=Vector2.INF
	route.clear()

func caption(id: String) -> String:
	if id.begins_with("story_"): return farm.story.data.sources[id.trim_prefix("story_")].name
	match id:
		"storage_door": return "进杂物间"
		"storage_exit": return "回正屋"
		"mother_phone": return "给妈妈打电话"
	if id in farm.PEOPLE: return farm.PEOPLE[id]
	if id=="bank": return "岸边抛竿"
	if placing=="reclaim": return "平整空畦" if id.begins_with("plot") else "拆收箱板"
	match id:
		"board": return "街坊托单"
		"bed": return "歇息"
		"stove": return "起灶煮汤"
		"pantry": return "灶边竹篮"
		"outside": return "出门"
	if id=="west": return "回小院" if farm.s.zone=="market" else "回镇街"
	if id=="east": return "去镇街" if farm.s.zone=="farm" else "去芦湾"
	if id.begins_with("site") and placing!="": return "建"+farm.BUILD[placing].name
	if id.begins_with("site"): return "清理枯枝" if farm.has_brush(int(id.trim_prefix("site"))) else "挥锄开畦"
	if id.begins_with("chest"): return "田头出货箱"
	if id.begins_with("plot"):
		var p:Dictionary=farm.s.plots[int(id.trim_prefix("plot"))]
		if p.item=="": return "空畦 · "+("湿" if p.wet else "干")
		if p.age>=farm.GROWTH[p.item]: return "可收 · "+farm.ITEMS[p.item].name
		return farm.ITEMS[p.item].name+(" · 湿" if p.wet else " · 待浇")
	return NAMES.get(id,"")

func rect(p: Vector2, size_: Vector2, color: String) -> void:
	draw_rect(Rect2(p.round(),size_),Color(color))
func block(x: float,y: float,w: float,h: float,c: String) -> void:
	rect(Vector2(x,y),Vector2(w,h),c)

func update_actor_motion(id:String,movement:Vector2,stride:float) -> void:
	if movement.length_squared()<0.0001:
		actor_steps[id]=0.0
		return
	actor_headings[id]=movement.normalized()
	actor_steps[id]=fmod(float(actor_steps.get(id,0.0))+movement.length()/stride,4.0)

func draw_actor(id:String,p:Vector2) -> void:
	var feet:=p.round()
	var child_:bool=id=="daughter"
	draw_set_transform(feet,0,Vector2(1,0.28))
	draw_circle(Vector2.ZERO,13 if child_ else 16,Color("#42534366"))
	draw_set_transform(Vector2.ZERO)
	var step:=0 if paused else int(actor_steps.get(id,0.0))
	var direction:Vector2=actor_headings.get(id,Vector2.DOWN)
	var activity:="" if id=="hero" or paused else resident_activity(id)
	var gesture:=int(anim*5+id.length())%4 if activity!="" else 0
	if activity in ["plane","inspect","rope","stock"]: direction=Vector2.RIGHT
	if activity=="play": feet.y-=4 if gesture in [1,2] else 0
	if id in talking:
		var other:String=talking[1] if id==talking[0] else talking[0]
		direction=positions[other]-p
	var pose:Dictionary=actor_art.frame(id,direction,step,activity,gesture)
	var flip:float=-1.0 if pose.flip else 1.0
	draw_set_transform(feet,0,Vector2(flip,1))
	draw_texture_rect(pose.texture,Rect2(-PixelActor.ANCHOR*PixelActor.PIXEL,Vector2(PixelActor.CELL)*PixelActor.PIXEL),false)
	draw_set_transform(Vector2.ZERO)
	draw_activity(p.round(),activity,gesture)

func draw_activity(p:Vector2,activity:String,gesture:int) -> void:
	var grip:=p+Vector2(22,-12-gesture*4)
	match activity:
		"plane":
			draw_line(grip,Vector2(p.x+32+gesture*5,p.y),Color("#bf9461"),3)
			for chip in 3:
				block(p.x+30+gesture*6+chip*3,p.y-4-chip*3,3,2,"eed19a")
		"inspect":
			draw_line(grip,p+Vector2(42,3),Color("#d2a77a"),3)
			draw_line(p+Vector2(24,3),p+Vector2(53,4),Color("#9f7750"),4)
		"rope":
			draw_line(grip, p+Vector2(26+gesture*3,21),Color("#c7aa76"),2)
			for ring in 3:
				draw_set_transform(p+Vector2(27+gesture*3,22),0,Vector2(1,0.55))
				draw_arc(Vector2.ZERO,4+ring*3,0,TAU,14,Color("#d2b179"),1.7)
				draw_set_transform(Vector2.ZERO)
		"stock":
			block(grip.x-2,grip.y-1,6,4,"dfad74")
		"play":
			if gesture==2: block(p.x+13,p.y+2,4,3,"e9d49e")

func draw_workbench() -> void:
	block(830,253,49,8,"354354")
	block(834,260,6,10,"354354")
	block(869,260,6,10,"354354")
	block(835,260,3,8,"b27757")
	block(870,260,3,8,"b27757")
	block(832,252,45,5,"d99b5e")
	block(832,251,45,2,"ffe0a0")
	block(839,248,22,4,"9a6370")
	block(841,247,18,2,"edbd80")
	block(865,248,7,3,"a5bdc3")

func draw_produce_crate() -> void:
	block(585,234,30,14,"354354")
	block(587,236,26,10,"bb7e58")
	block(587,235,26,2,"ffda8f")
	block(588,241,24,1,"eab779")
	for x in [588,599,610]: block(x,237,2,9,"ebba7c")
	for leaf in 5:
		block(588+leaf*5,232+(leaf%2)*2,4,4,"3f8b71")
		block(589+leaf*5,232+(leaf%2)*2,3,2,"c3e587")

func plant(i: int) -> void:
	var p:=bed(i)
	var cell:Dictionary=farm.s.plots[i]
	var damp:bool=cell.wet or farm.weather(farm.s.day)=="细雨"
	var soil:="#68594b" if damp else "#ab8564"
	var ridge:="#84705a" if damp else "#c19670"
	var shadow:="#584e43" if damp else "#896c51"
	for row in 4:
		var inset:=2 if row==0 or row==3 else 0
		var edge:=int((row+i)%3)
		block(p.x-28+inset+edge,p.y-8+row*5,55-2*inset,5,shadow)
		block(p.x-29+inset+edge,p.y-9+row*5,56-2*inset,5,soil)
		for speck in 8:
			var off: int=(speck*17+row*5+i*7)%49
			var high:int=(speck*7+row)%4
			block(p.x-24+off,p.y-8+row*5+high,2+(speck%3),1,ridge if speck%3 else shadow)
	for j in 4:
		var x:=p.x-19+(j%2)*30+floori(j/2.0)*4
		var y:=p.y-4+floori(j/2.0)*10
		if cell.item=="": continue
		var h:=5+mini(3,int(cell.age))*4
		block(x,y-h,2,h,"425737")
		block(x-4,y-h+1,5,3,"537956")
		block(x+1,y-h-2,6,3,"81a470")
		block(x+3,y-h-3,3,2,"acb765")
		if cell.age>=farm.GROWTH[cell.item]:
			block(x-6,y-h-2,5,4,"799858")
			block(x-4,y-h-3,4,2,"aec780")
			block(x+1,y-h+3,7,3,"557f42")
			if cell.item=="bean":
				block(x-4,y-h+2,3,6,"a7ae65")
				block(x-3,y-h+3,1,4,"e0d08a")
				block(x+3,y-h,3,5,"d5c37a")
				block(x+3,y-h+4,2,2,"a8a361")
				block(x-1,y-h-4,2,3,"e9dbaa")
			elif cell.item=="turnip":
				block(x-3,y-3,7,4,"ddd0b6")
				block(x-1,y+1,3,2,"baae93")
			else:
				block(x-5,y-h,8,5,"79a776" if cell.item=="taro" else "83afa0")
				block(x+1,y-4,5,3,"957060" if cell.item=="taro" else "ae7b62")

func boat() -> void:
	var y:=424+roundf(sin(anim*1.6))
	var x:=825.0
	if farm.s.ferry and farm.s.day%2==0: x+=sin(anim*0.22)*14
	draw_line(Vector2(x-27,y+9),Vector2(x+29,y+9),Color("#396b6566"),2)
	draw_colored_polygon(PackedVector2Array([Vector2(x-39,y-2),Vector2(x-29,y+7),Vector2(x+26,y+7),Vector2(x+42,y-5),Vector2(x+24,y),Vector2(x-24,y)]),Color("#644d35"))
	draw_line(Vector2(x-30,y+3),Vector2(x+27,y+3),Color("#a3835a"),2)
	draw_line(Vector2(x+27,y+3),Vector2(x+39,y-4),Color("#b19770"),2)
	for i in range(0,3+int(farm.s.boat)):
		block(x-27+i*5,y-2,4,4,"b48a55")
	if farm.s.boat>=8:
		block(x-12,y-15,2,15,"654d36")
		block(x+14,y-15,2,15,"654d36")
		block(x-14,y-17,31,4,"cfb27d")
		block(x+18,y-10,3,3,"efc462")

func chest(p:Vector2) -> void:
	block(p.x-15,p.y-18,32,20,"354354")
	block(p.x-13,p.y-16,28,5,"efbc7f")
	block(p.x-12,p.y-10,26,10,"bb7d59")
	block(p.x-12,p.y-16,25,2,"ffe1a0")
	block(p.x-12,p.y-5,26,1,"e4a66c")
	block(p.x-8,p.y-16,3,16,"627b8c")
	block(p.x+9,p.y-16,3,16,"627b8c")
	block(p.x-7,p.y-15,1,14,"b6d8d6")
	block(p.x+10,p.y-15,1,14,"b6d8d6")
	block(p.x-1,p.y-11,6,6,"354354")
	block(p.x,p.y-10,4,4,"ffdc83")
	block(p.x+1,p.y-9,1,2,"b27e60")

func survey(site:int) -> void:
	var p:=site_position(site)
	var hover:=Rect2(p-Vector2(32,18),Vector2(64,36)).has_point(get_local_mouse_position())
	var ink:=Color("#36594ede") if hover else Color("#466c60b8")
	draw_rect(Rect2(p-Vector2(29,12),Vector2(58,24)),Color("#c9e3c159") if hover else Color("#c5dabe28"))
	for dx in [-1,1]:
		for dy in [-1,1]:
			var corner:=p+Vector2(dx*29,dy*12)
			draw_line(corner,corner-Vector2(dx*8,0),ink,2)
			draw_line(corner,corner-Vector2(0,dy*5),ink,2)
	if hover:
		if placing=="chest": chest(p)
		else: draw_line(p-Vector2(12,0),p+Vector2(12,0),ink,3)

func signpost(id:String) -> void:
	var point:Vector2=LOCATIONS[farm.s.zone][id]
	var side:=1 if id=="east" else -1
	var c:=point-Vector2(0,18)
	block(c.x-2,c.y,4,19,"79694b")
	draw_colored_polygon(PackedVector2Array([c+Vector2(-28*side,-8),c+Vector2(18*side,-8),c+Vector2(28*side,0),c+Vector2(18*side,8),c+Vector2(-28*side,8)]),Color("#635c45"))
	draw_string(font,c+Vector2(-21,-1+5),caption(id),HORIZONTAL_ALIGNMENT_CENTER,41,11,Color("#fff0c9"))

func draw_marsh() -> void:
	var ring:=fmod(anim*0.6,1)
	draw_set_transform(LOCATIONS.marsh.angler+Vector2(27,34),0,Vector2(1,0.35))
	draw_arc(Vector2.ZERO,3+14*ring,0,TAU,16,Color(0.82,0.93,0.85,0.65*(1-ring)),1.5)
	draw_set_transform(Vector2.ZERO)
	for id in ["greens_a","greens_b"]:
		if id in farm.s.foraged: continue
		var p:Vector2=LOCATIONS.marsh[id]
		for i in 7:
			var sprig:=p+Vector2((i*11)%29-14,(i*7)%9-4)
			block(sprig.x,sprig.y-7,2,7,"567651")
			block(sprig.x-3,sprig.y-6,4,3,"97b675")
			block(sprig.x+1,sprig.y-9,3,3,"c2c892")
	if casting:
		var bob:=Vector2(hero.x+28,maxf(hero.y+36,374)+sin(anim*4.0)*2)
		draw_line(hero+Vector2(8,-15),hero+Vector2(26,-35),Color("#a58e63"),2)
		draw_line(hero+Vector2(26,-35),bob,Color("#e9e3ccaa"),1)
		draw_circle(bob,3,Color("#bb5d4e"))
		if bite:
			draw_arc(bob,7+fmod(anim*12,8),0,TAU,18,Color("#f5edc6"),1)

func market_stall() -> void:
	block(210,268,81,16,"84694c")
	for x in [212,284]:
		block(x,236,4,51,"66573e")
	block(206,232,89,6,"9c6154")
	for x in range(206,295,12):
		block(x,237,10,5,"ba8470")
	for x in [217,238,259]:
		block(x,264,19,8,"ba9266")
		for j in 5: block(x+2+j*3,262+j%2,3,4,"a3aa69")
	block(311,271,3,11,"786648")
	block(336,271,3,11,"786648")
	block(308,245,34,28,"655944")
	block(311,248,28,22,"ba9c71")
	block(317,250,14,16,"eee2bd")
	block(320,254,8,1,"807b61")
	block(320,257,7,1,"807b61")

func draw_story_props() -> void:
	var chapter=farm.story
	match farm.s.zone:
		"storage":
			if "bamboo_basket" not in chapter.state().cleared:
				draw_set_transform(Vector2(353,291),0,Vector2(1,0.27))
				draw_circle(Vector2.ZERO,23,Color("#402f315e"))
				draw_set_transform(Vector2.ZERO)
				block(336,263,35,28,"8b633e")
				block(332,260,43,8,"d0a66b")
				block(337,261,33,3,"5d4736")
				for y in range(271,289,4): block(336,y,35,2,"c29457")
				for x in range(340,370,6): block(x,269,2,17,"d6ac71")
			var table:=Vector2(508,308) if not chapter.knows("player","note") else Vector2(655,269)
			draw_set_transform(table,0,Vector2(1,0.29))
			draw_circle(Vector2.ZERO,32,Color("#402f3150"))
			draw_set_transform(Vector2.ZERO)
			for x in [-21,19]: block(table.x+x,table.y-14,6,16,"654c41")
			draw_set_transform(table+Vector2(0,-22),0,Vector2(1,0.45))
			draw_circle(Vector2.ZERO,31,Color("#695044"))
			draw_circle(Vector2(0,-3),28,Color("#b58760"))
			draw_arc(Vector2(0,-3),26,PI,TAU,22,Color("#d0a07a"),2)
			draw_set_transform(Vector2.ZERO)
		"house":
			block(473,212,25,11,"6b5442")
			block(473,210,25,4,"d0a56b")
			block(493,214,2,3,"e4c878")
			if chapter.knows("player","note"):
				block(540,262,19,9,"47646a")
				block(543,258,12,6,"709189")
				block(548,261,5,5,"aec8a9")
		"market":
			if chapter.knows("player","note"):
				block(829,348,25,11,"6a5345")
				block(829,345,25,5,"c39961")
				block(834,343,15,7,"6f7985")
				block(834,347,15,3,"ede1b5")

func _draw() -> void:
	if farm==null: return
	draw_story_props()
	if farm.s.zone=="market" and farm.s.sold_veg>=8:
		for x in [483,497,512]:
			block(x,191,13,9,"855f40")
			block(x+1,190,11,3,"adc16c")
	if farm.s.zone=="farm":
		if not paused and (closest.begins_with("plot") or closest.begins_with("site")) and spots.has(closest):
			draw_rect(footprint(closest),Color("#f4dfa69a"),false,1.5)
		for site in farm.BRUSH:
			if farm.has_brush(site):
				var p:=site_position(site)
				for j in 5:
					var pos:=p+Vector2(j*5-12,(j*3)%5)
					draw_line(pos,pos+Vector2(6,-5-j%3),Color("#866f4b"),2)
					block(pos.x+4,pos.y-6,5,2,"91a168")
		for i in farm.s.plots.size(): plant(i)
		if placing in ["field","chest"] or farm.s.tool=="hoe":
			var site:int=farm.tile_at(get_local_mouse_position())
			if farm.free_site(site): survey(site)
	elif farm.s.zone=="market": boat()
	elif farm.s.zone=="marsh": draw_marsh()
	for exit_id in ["west","east"]:
		if LOCATIONS[farm.s.zone].has(exit_id): signpost(exit_id)
	var actors:Array=[{"id":"hero","p":hero}]
	for id in positions: actors.append({"id":id,"p":positions[id]})
	if farm.s.zone=="farm":
		if farm.s.legacy_box: actors.append({"id":"chest","p":LOCATIONS.farm.box})
		for site in farm.s.chests: actors.append({"id":"chest","p":site_position(site)})
	if farm.s.zone=="market":
		actors.append({"id":"stall","p":LOCATIONS.market.board})
		actors.append({"id":"workbench","p":Vector2(855,269)})
		actors.append({"id":"produce_crate","p":Vector2(601,247)})
	actors.sort_custom(func(a,b): return a.p.y<b.p.y)
	for a in actors:
		match a.id:
			"chest": chest(a.p)
			"stall": market_stall()
			"workbench": draw_workbench()
			"produce_crate": draw_produce_crate()
			_: draw_actor(a.id,a.p)
	if swing>0:
		var tip:=hero+Vector2(heading*(11+sin(swing*10)*6),-swing*65)
		if swing_tool=="can":
			draw_rect(Rect2(tip,Vector2(8,6)),Color("#748e91"))
			for i in 4: draw_line(tip+Vector2(i*3,6),tip+Vector2(i*3+1,10),Color("#abd9d7"),1)
		else:
			draw_line(hero+Vector2(heading*5,-12),tip,Color("#a08960"),2)
			draw_circle(tip,2,Color("#b8ac85"))
	if farm.season()==2: draw_rect(Rect2(0,0,960,540),Color("#e5a15021"))
	if farm.season()==3: draw_rect(Rect2(0,0,960,540),Color("#ccdae333"))
	if walking and target!="": draw_arc(dest,7,0,TAU,12,Color("#fbefad"),1)
	if farm.s.minutes>960:
		var dusk:=clampf((float(farm.s.minutes)-960)/300,0,1)
		draw_rect(Rect2(0,0,960,540),Color(0.14,0.19,0.31,dusk*0.53))
		var lamps:Dictionary={"farm":[Vector2(228,177)],"market":[Vector2(550,163),Vector2(851,162)],"house":[Vector2(660,233)],"marsh":[],"storage":[Vector2(477,162)]}
		for light:Vector2 in lamps[farm.s.zone]:
			draw_circle(light,12,Color(0.97,0.72,0.33,dusk*0.13))
			draw_circle(light,6,Color(0.99,0.79,0.44,dusk*0.26))
	if farm.weather(farm.s.day)=="细雨" and farm.s.zone!="house":
		draw_rect(Rect2(0,0,960,540),Color("#7f9d9c33"))
		for i in 18:
			var ripple:=fmod(anim*0.7+i*0.39,1.0)
			var water:=Vector2(16+(i*137)%920,433+(i*23)%100)
			draw_set_transform(water,0,Vector2(1,0.28))
			draw_arc(Vector2.ZERO,2.0+8.0*ripple,0,TAU,16,Color(0.81,0.91,0.85,0.55*(1.0-ripple)),1)
		draw_set_transform(Vector2.ZERO)
		for i in 55:
			var p:=Vector2(fmod(i*113+anim*35,960),fmod(i*79+anim*145,540))
			draw_line(p,p+Vector2(-2,5),Color("#dceceb80"),1)
