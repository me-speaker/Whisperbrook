extends RefCounted

const PATH = "res://content/character_cards.json"
var entries: Dictionary

func _init() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if parsed is Dictionary:
		entries = parsed
	else:
		push_error("人物卡目录无法读取：" + PATH)

func voice_for(actor: String) -> String:
	var card: Dictionary = entries.get(actor, {})
	if card.is_empty(): return ""
	return "你是%s，%s\n你在意：%s\n说话习惯：%s\n语气示例（仅参考口吻，例句不是发生过的事）：%s" % [
		card.name, card.identity, card.concerns, card.voice, card.voice_sample
	]
