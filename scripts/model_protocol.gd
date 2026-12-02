extends RefCounted

const TOOL="draft_shipping_rule"
const SOCIAL_TOOL="resident_reply"
const SOCIAL_SCHEMA={"type":"object","properties":{
	"line":{"type":"string"},"accept_wood":{"type":"boolean"},"event_candidate":{"type":"boolean"}
},"required":["line","event_candidate"]}
const EVENT_TOOL="interpret_resident_event"
const DAILY_TOOL="plan_daily_activities"
const ERRAND_TOOL="plan_world_errand"
const ERRAND_SCHEMA={"type":"object","properties":{
	"steps":{"type":"array","items":{"type":"object","properties":{
		"skill":{"type":"string","enum":["go_to","inspect","report"]},"target":{"type":"string"}
	},"required":["skill","target"]}},
	"start_minute":{"type":"integer"},
	"on_unavailable":{"type":"string","enum":["wait","stop"]}
},"required":["steps","on_unavailable"]}
const DAILY_SCHEMA={"type":"object","properties":{
	"plans":{"type":"array","items":{"type":"object","properties":{
		"actor":{"type":"string"},"jobs":{"type":"array","items":{"type":"object","properties":{
			"minute":{"type":"integer"},"skill":{"type":"string"}
		},"required":["minute","skill"]}}
	},"required":["actor","jobs"]}},
	"question":{"type":"string"}
}}
const EVENT_SCHEMA={"type":"object","properties":{
	"status":{"type":"string","enum":["schedule","errand","clarify","no_event"]},
	"target":{"type":"string"},"agreement_quote":{"type":"string"},"plan":ERRAND_SCHEMA,
	"question":{"type":"string"},
	"invite":{"type":"object","properties":{
		"title":{"type":"string"},"after_days":{"type":"integer"},
		"hour":{"type":"integer"},"minute":{"type":"integer"},"venue":{"type":"string"},
		"kind":{"type":"string","enum":["meal","visit"]},"companions":{"type":"array","items":{"type":"string"}}
	},"required":["title","after_days","hour","minute","venue","kind","companions"]}
},"required":["status"]}
const SCHEMA={"type":"object","properties":{
	"selector":{"type":"string","enum":["vegetable","bean","turnip","lotus","taro","wood","fish","herb"]},
	"action":{"type":"string","enum":["keep","sell","workshop","remove"]},
	"count":{"type":"integer"},"question":{"type":"string"}
},"additionalProperties":false}

static func headers(p:Dictionary, entry:Dictionary, key:String) -> PackedStringArray:
	var out:=PackedStringArray(["Content-Type: application/json"])
	if entry.protocol=="anthropic": out.append("anthropic-version: 2023-06-01")
	if not key.is_empty():
		if p.auth=="bearer": out.append("Authorization: Bearer "+key)
		if p.auth=="x-api-key": out.append("x-api-key: "+key)
	return out

static func payload(p:Dictionary, entry:Dictionary, system:String, context:Dictionary, spoken:bool) -> Dictionary:
	var facts:=context.duplicate()
	var tool_name:=str(facts.get("reply_tool",TOOL))
	facts.erase("reply_tool")
	var schema:=SCHEMA
	var description:="提交拟定的托运规则，或填写需要澄清的问题。"
	match tool_name:
		SOCIAL_TOOL:
			schema=SOCIAL_SCHEMA
			description="提交居民答话，并标明这轮是否有新的行动意向。"
		EVENT_TOOL:
			schema=EVENT_SCHEMA
			description="提交引擎可执行的邀约，或说明还需核对什么。"
		DAILY_TOOL:
			schema=DAILY_SCHEMA
			description="用已有技能规划角色日程。"
		ERRAND_TOOL:
			schema=ERRAND_SCHEMA
			description="为已同意的托付整理可执行步骤。"
	var words:String=facts.get("request",facts.get("player",""))
	facts.erase("request")
	facts.erase("player")
	var briefing:="只用于判断的游戏事实："+JSON.stringify(facts)
	var listed:bool=p.endpoint==entry.endpoint and p.model in entry.models
	var tools:bool=not spoken and p.output=="tools" and not (listed and p.model in entry.get("json_only_models",[]))
	var user:={"role":"user","content":words}
	var body:={"model":p.model}
	body[entry.token_parameter]=1536
	if not spoken:
		system+=" 返回合法 JSON，对象键名和字符串值都用英文双引号。" if not tools else description
	if entry.protocol=="anthropic":
		body.system=system+"\n"+briefing
		body.messages=[user]
		if tools:
			body.tools=[{"name":tool_name,"description":description,"input_schema":schema}]
			body.tool_choice={"type":"auto"}
	else:
		var role:String=entry.get("system_role","system")
		body.messages=[{"role":role,"content":system},{"role":role,"content":briefing},user]
		if listed: body.merge(entry.get("request_options",{}),true)
		if p.id in ["riverbend_cloud_small","riverbend_cloud_large"]: body.temperature=0.15
		if listed and p.id=="minimax_browser":
			if p.model=="MiniMax-M3.1-Flash": body.reasoning_effort="low"
			elif p.model=="MiniMax-M3":
				body.thinking={"type":"disabled"}
				body.reasoning_split=true
		if tools:
			body.tools=[{"type":"function","function":{"name":tool_name,"description":description,"parameters":schema}}]
			body.tool_choice="auto"
	return body

static func decode(entry:Dictionary, data:Dictionary, spoken:bool, tool_name:=TOOL) -> Dictionary:
	var content
	if entry.protocol=="anthropic":
		if data.get("stop_reason")=="max_tokens": return {"error":"模型回复达到输出上限。"}
		content=data.get("content",[])
	else:
		var choices=data.get("choices",[])
		if not choices is Array or choices.is_empty() or not choices[0] is Dictionary: return {"error":"模型接口未返回答复。"}
		if choices[0].get("finish_reason")=="length": return {"error":"模型回复达到输出上限。"}
		var m=choices[0].get("message",{})
		if not m is Dictionary: return {"error":"模型接口未返回消息。"}
		content=m.get("content","")
		if not spoken and m.get("tool_calls") is Array:
			for call in m.tool_calls:
				if not call is Dictionary: continue
				var fn=call.get("function",{})
				if fn is Dictionary and fn.get("name")==tool_name:
					content=fn.get("arguments","")
					break
	if content is Array:
		var text:=""
		for part in content:
			if not part is Dictionary: continue
			if not spoken and part.get("type")=="tool_use" and part.get("name")==tool_name and part.get("input") is Dictionary:
				return part.input
			if part.get("type")=="text" and part.get("text") is String: text+=part.text
		content=text
	if content is String:
		var text:String=content.strip_edges()
		while "<think>" in text:
			var start:=text.find("<think>")
			var end:=text.find("</think>",start)
			text=text.left(start)+(text.substr(end+8) if end>=0 else "")
		text=text.strip_edges()
		if spoken and not text.is_empty():
			var agreed:=text.ends_with("@accept_wood")
			text=text.trim_suffix("@accept_wood").strip_edges()
			if not text.is_empty(): return {"line":text,"accept_wood":agreed}
		elif not spoken:
			var start:=text.find("{")
			var end:=text.rfind("}")
			var parsed:=JSON.new()
			if start>=0 and end>=start and parsed.parse(text.substr(start,end-start+1))==OK and parsed.data is Dictionary:
				return parsed.data
	return {"error":"模型回复格式未能识别，可在设置中切换账房回复方式。"}
