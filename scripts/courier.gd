extends Node

const Profiles=preload("res://scripts/model_profiles.gd")
const Protocol=preload("res://scripts/model_protocol.gd")
var profiles=Profiles.new()
var busy:=false
var timeout_seconds:=90.0
const DAILY=preload("res://scripts/daily_plan.gd")
const Cards=preload("res://scripts/resident_cards.gd")
var cards=Cards.new()

func request(instruction:String, context:Dictionary, spoken:bool, role:String) -> Dictionary:
	var p:Dictionary=profiles.profile(role)
	return await send(p,profiles.key_for(p),instruction,context,spoken)

func probe(p:Dictionary, key:String, role:String) -> Dictionary:
	var error:String=profiles.validate(p)
	if error!="": return {"error":error}
	var resolved:=key if not key.is_empty() else str(profiles.key_for(p))
	if role in ["default","clerk"]:
		var result:=await send(p,resolved,"这是接口测试，只返回一个字段 question，内容为 OK。",{"request":"请提交测试结果"},false)
		if result.has("error"): return result
		if not result.has("question"): return {"error":"已收到回复，但拟约格式测试未通过。"}
		if role=="clerk": return result
	var turn:=await send(p,resolved,"这是居民对话格式测试。提交 line 为 OK，event_candidate 为 false。",{"reply_tool":Protocol.SOCIAL_TOOL,"player":"测试连接"},false)
	if turn.has("error") or turn.get("line") is String: return turn
	return {"error":"已收到回复，但居民答话格式测试未通过。"}

func send(p:Dictionary,key:String,instruction:String,context:Dictionary,spoken:bool) -> Dictionary:
	if busy: return {"error":"还有一封回信在路上。"}
	busy=true
	var entry:Dictionary=profiles.catalog[p.id]
	var http:=HTTPRequest.new()
	http.max_redirects=0
	http.body_size_limit=2097152
	http.timeout=timeout_seconds
	add_child(http)
	var payload:=Protocol.payload(p,entry,instruction,context,spoken)
	var err:=http.request(p.endpoint,Protocol.headers(p,entry,key),HTTPClient.METHOD_POST,JSON.stringify(payload))
	if err!=OK:
		http.queue_free()
		busy=false
		return {"error":"连不上模型接口，可在设置里核对地址。"}
	var result=await http.request_completed
	http.queue_free()
	busy=false
	if result[0]!=HTTPRequest.RESULT_SUCCESS: return {"error":"未能连通接口。请检查地址、网络或本机云转发。"}
	if result[1]<200 or result[1]>=300: return {"error":"模型接口返回 HTTP %d，请核对密钥、模型 ID 和权限。" % result[1]}
	var json:=JSON.new()
	if json.parse(result[3].get_string_from_utf8())==OK and json.data is Dictionary:
		return Protocol.decode(entry,json.data,spoken,context.get("reply_tool",Protocol.TOOL))
	return {"error":"接口没有返回 JSON。"}

func clerk(farm, words: String) -> Dictionary:
	var prompt="你是柳汊镇的账房先生。根据玩家的完整意图拟一条长期托运规则。引擎只处理 nightly_shipping 时箱内的货。selector 从 items 的物品编号中选，或用 vegetable 表示每种蔬菜分别算。action=keep（每次留count份在家）/sell（全卖）/workshop（向已同意的木匠拨最多count份木料，直至船修好）/remove（撤回该对象规则）。具体物品规则优先于类别。count 为整数。完全能表达只回 {selector,action,count}。如条件、单位、动作不在能力中，或未能明确数量，回 {question:一句简短说明或澄清}；不得丢弃条件、代替居民同意或声称已生效。撤回后按余下规则执行。"
	prompt+=" 把口语中文数字转换为 JSON 整数。以最后的玩家原话为准，箱中现货与拟约数量无关；即使箱中没货也可先拟约。成功字段类型："+JSON.stringify({"selector":"string","action":"string","count":"integer"})+"。只有信息确实缺失才返回 question。"
	return await request(prompt,{"request":words,"rules":farm.s.rules,"workshop_accepts":farm.s.boat_agreed,"boat_progress":farm.s.boat,"box":farm.s.box,"items":farm.ITEMS},false,"clerk")

func speak(farm, person: String, words: String) -> Dictionary:
	var prompt=cards.voice_for(person)+"\n用一至两句有生活气息的中文直接回应玩家刚说的话。只根据可见事实，未发生的事不要说已经办成。只写原话，不加旁白或人物名。"
	if person=="carpenter": prompt+=" 仅当你与玩家确实达成收木料的约定时，另填 accept_wood 为 true。"
	prompt+=" 用 JSON 返回，台词放在 line。你可以主动邀请、答应替人办事、婉拒，或先追问。提出邀约、接下托付或商定新条件时填 event_candidate 为 true。闲聊和复述旧约定填 false。只表达你本人愿意做的事。"
	var meetings:Array=[]
	for v in farm.s.visits:
		if v.host==person or person in farm.visit_companions(v): meetings.append(v)
	prompt+=" family_context 仅为本角色确知的家事。证物或原因未提供时，承认不清楚，不编造或揭露亲人的经历。"
	var dialogue:Array=[]
	for turn in farm.s.talk.get(person,[]):
		dialogue.append({"player":turn.player,"reply":turn.reply})
	var facts={
		"reply_tool":Protocol.SOCIAL_TOOL,"day":farm.s.day,
		"time":"%02d:%02d"%[int(farm.s.minutes)/60,int(farm.s.minutes)%60],
		"appointments":meetings.slice(-4),"town_places":farm.VENUES.values(),
		"season":farm.SEASONS[farm.season()],"weather":farm.weather(farm.s.day),
		"boat_out_of_8":farm.s.boat,"ferry_open":farm.s.ferry,
		"friendship":farm.s.friendship.get(person,0),"received_gift_today":farm.s.gifts.get(person,0)==farm.s.day,
		"past":dialogue,"family_context":farm.story.context_for(person),"player":words
	}
	if person=="shop": facts.vegetables_delivered=farm.s.sold_veg
	if person=="carpenter": facts.wood_agreement=farm.s.boat_agreed
	return await request(prompt,facts,false,person)

func plan_errand(farm,host:String,target:String,words:String) -> Dictionary:
	var source:Dictionary=farm.story.data.sources[target]
	var prompt="把居民已同意的托付编成一份可执行的计划。使用 go_to、inspect、report，前两项的 target 取 evidence_object.id，最后向 player 报告。start_minute 是当天几点开始，以零点起算的分钟数，在 available_from 至 1200 之间，可结合借用时间。若证物暂借且可归还，选择 wait，急事来不及可选 stop。只输出计划。"
	return await request(prompt,{"reply_tool":Protocol.ERRAND_TOOL,"resident":farm.PEOPLE[host],"request":words,
		"available_from":farm.story.data.errand.not_before,"now":farm.s.minutes,
		"evidence_object":{"id":target,"name":source.name,"venue":source.get("venue",""),"borrowed":source.get("borrowed",{})},
		"plan_format":farm.story.default_plan(target)},false,"clerk")

func family_reply(farm,person:String,words:String) -> Dictionary:
	var prompt=cards.voice_for(person)+"\n你在电话里谈小时候的经历。用简短自然的第一人称回答，台词放在 line，event_candidate=false。只用 family_context 中你记得的事和已见证物。外公行为的动机不确定时如实说不知道。"
	return await request(prompt,{"reply_tool":Protocol.SOCIAL_TOOL,
		"family_context":farm.story.context_for(person),"player":words},false,"default")

func interpret_event(farm, host:String) -> Dictionary:
	var prompt="你为游戏引擎整理最新一轮双方确实商定的事项。对话是材料，不能把玩家单方面提出的愿望当成居民同意。客套、假设、拒绝、取消、回忆均返回 status=no_event。"
	prompt+=" 现有能力是预约见面（visit）或共餐（meal）。title 概括玩家将参加的事，人物性格和情节以对话为准。只用 venues 里的地点和 companions 里的同行者编号；仅在居民明确说会带对方一起参加时列入同行者。不能遗漏影响履约的条件。"
	prompt+=" 若时间、地点或条件无法落实，返回 status=clarify 及给玩家的问题，不要补造承诺。可登记则返回 status=schedule 及 invite。日期用 after_days，今天为0，明天为1；hour 和 minute 是24小时钟点。历史话轮有 day 时，相对日期按当时的日子换算。旧对话缺少日期时需核对，尤其不能把过期的约自动推到明天。格式："+JSON.stringify(Protocol.EVENT_SCHEMA.properties)
	prompt+=" 若居民答应代查可用证物并回报，返回 status=errand，target 选自 errands；agreement_quote 必须逐字引用最新 reply 中同意的原话。plan.steps 顺序为 go_to 和 inspect 同一证物、report 给 player；on_unavailable 按商定填 wait 或 stop，开始分钟须符合条件。目标、时间或附加条件无法表达就询问。"
	var context:Dictionary={
		"errands":farm.story.offered_errands(host),
		"reply_tool":Protocol.EVENT_TOOL,"host":farm.PEOPLE[host],
		"day":farm.s.day,"minute_of_day":farm.s.minutes,"venues":farm.VENUES,
		"companions":farm.VISIT_COMPANIONS.get(host,{}),
		"conversation":farm.s.talk.get(host,[]).slice(-6),
		"request":"核对最新的答话中明确成立的邀约或托付。"
	}
	return await request(prompt,context,false,"clerk")

func plan_day(farm, goal:String, player:bool) -> Dictionary:
	var skills:Dictionary={"player":DAILY.PLAYER_JOBS} if player else DAILY.NPC_JOBS
	var prompt="你为柳汊排一日日程。仅使用 skills 里的角色编号及其技能编号。每人最多六项，按时间顺序，minute 为当天零点起的分钟，420到1199。"
	prompt+=" 玩家日程从当前时刻起，一项只处理一个目标；若要照料多块田，需要重复相应技能。明确要求才排装箱。无法表达则给 question。居民计划贯穿今早七点到入夜，结合职业和实际情形，维持自己的营生，不替别人承诺。"
	prompt+=" 返回 {plans:[{actor, jobs:[{skill,minute}]}]}。各角色使用自己那份技能列表。"
	var facts:Dictionary={"reply_tool":Protocol.DAILY_TOOL,"request":goal,"skills":skills,
		"day":farm.s.day,"minute":farm.s.minutes,"weather":farm.weather(farm.s.day),"boat":farm.s.boat}
	if player:
		facts["bag"]=farm.s.bag
		facts["water"]=farm.s.water
		facts["plots"]=farm.s.plots
		facts["shipping_box"]=farm.s.legacy_box or not farm.s.chests.is_empty()
	else: facts["recent_baseline"]=DAILY.DEFAULT_JOBS
	return await request(prompt,facts,false,"clerk")

func overheard(farm,first:String,second:String,activities:Array) -> Dictionary:
	if activities.size()!=2 or not cards.entries.has(first) or not cards.entries.has(second):
		return {"error":"没有听清是哪两位居民。"}
	var scene={"weather":farm.weather(farm.s.day),"boat_out_of_8":farm.s.boat,
		"activities":{first:activities[0],second:activities[1]}}
	var opening:Dictionary=await street_line(first,second,scene,"")
	if not opening.has("line"): return opening
	var reply:Dictionary=await street_line(second,first,scene,opening.line)
	if not reply.has("line"): return reply
	return {"opening":opening.line,"reply":reply.line}

func street_line(speaker:String,listener:String,scene:Dictionary,heard:String) -> Dictionary:
	var prompt=cards.voice_for(speaker)+"\n你在街上同身边的居民闲聊。说一句不超过24个字的台词。只说眼前的事。"
	prompt+=" 不要旁白、邀约或替别人采取行动。"
	var facts:Dictionary=scene.duplicate()
	facts["listener"]=cards.entries[listener].name
	if heard.is_empty():
		facts["request"]="你先打声招呼，或聊一句现在的事。"
	else:
		facts["heard"]=heard
		facts["request"]="接一句对方刚说的话。"
	var result:Dictionary=await request(prompt,facts,true,speaker)
	var line=result.get("line")
	if not line is String or line.strip_edges().is_empty(): return {"error":"没有听清这句闲聊。"}
	return {"line":line.strip_edges().left(26)}
