extends RefCounted

const NPC_JOBS={
	"carpenter":{"plane":"在木工棚刨木料","inspect":"到渡口查看船板"},
	"fisher":{"rope":"在渡口整理缆绳","market":"到菜市附近歇脚"},
	"daughter":{"play":"沿河玩耍","visit_shop":"到菜铺附近看看"},
	"shop":{"stock":"在菜铺整理货篮","rest":"收摊后歇一会儿"}
}
const DEFAULT_JOBS={
	"carpenter":[{"minute":420,"skill":"plane"},{"minute":720,"skill":"inspect"},{"minute":960,"skill":"plane"}],
	"fisher":[{"minute":420,"skill":"rope"},{"minute":720,"skill":"market"},{"minute":960,"skill":"rope"}],
	"daughter":[{"minute":420,"skill":"play"},{"minute":720,"skill":"visit_shop"},{"minute":960,"skill":"play"}],
	"shop":[{"minute":420,"skill":"stock"},{"minute":1080,"skill":"rest"}]
}
const PLAYER_JOBS={
	"fill":{"label":"到院井给水壶加满水","zone":"farm"},
	"water":{"label":"给一块未湿的在种菜畦浇水","zone":"farm"},
	"harvest":{"label":"收获一块成熟菜畦","zone":"farm"},
	"wood":{"label":"在木棚拾一趟木料","zone":"farm"},
	"forage":{"label":"在芦湾采一丛马兰头","zone":"marsh"},
	"ship":{"label":"把背篓全部货物装进出货箱","zone":"farm"}
}

static func normalize(raw:Variant,allowed:Dictionary) -> Array:
	if not raw is Array or raw.is_empty() or raw.size()>6: return []
	var plan:Array=[]
	var previous:=420
	for entry in raw:
		if not entry is Dictionary: return []
		var skill=entry.get("skill")
		var minute=entry.get("minute")
		if not skill is String or skill not in allowed: return []
		if not (minute is int or minute is float) or minute!=int(minute) or minute<previous or minute>1199: return []
		plan.append({"minute":int(minute),"skill":skill})
		previous=int(minute)
	return plan

static func active(jobs:Array,minute:int) -> String:
	var skill:String=jobs[0].skill
	for job in jobs:
		if job.minute>minute: break
		skill=job.skill
	return skill

static func clock_label(minute:int) -> String:
	return "%02d:%02d"%[minute/60,minute%60]
