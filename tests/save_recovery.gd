extends SceneTree

const Farm = preload("res://scripts/farm.gd")

var failures := 0

func check(ok:bool,message:String) -> void:
	if ok:
		print("PASS ",message)
	else:
		printerr("FAIL ",message)
		failures+=1

func overwrite(path:String,text:String) -> void:
	var file:=FileAccess.open(path,FileAccess.WRITE)
	file.store_string(text)
	file.close()

func _initialize() -> void:
	var path:="user://qa-save-recovery-%d.json"%Time.get_ticks_usec()
	var farm=Farm.new()
	farm.s.coins=23
	farm.story.record("player","note","round_table")
	check(farm.save_to(path),"first save is readable")
	farm.s.coins=35
	check(farm.save_to(path),"second save rotates first checkpoint")
	var checkpoint:=FileAccess.get_file_as_bytes(path+".bak")
	var broken:Dictionary=farm.s.duplicate(true)
	broken.chapter.erase("knowledge")
	overwrite(path,JSON.stringify(broken))
	var recovered=Farm.new()
	check(recovered.restore(path) and recovered.s.coins==23 and recovered.story.knows("player","note"),"incomplete chapter in valid JSON falls back to intact checkpoint")
	check(not recovered.load_notice.is_empty(),"backup recovery produces a load notice")
	recovered.s.coins=48
	check(recovered.save_to(path),"save can resume after recovery")
	check(checkpoint==FileAccess.get_file_as_bytes(path+".bak"),"damaged primary never displaces last good backup")
	var installed=Farm.new()
	check(installed.restore(path) and installed.s.coins==48 and installed.load_notice.is_empty(),"installed progress reloads normally")
	var intact_bytes:=FileAccess.get_file_as_bytes(path)
	installed.s.chapter.errand={"status":"working","target":"ferry_ledger"}
	check(not installed.save_to(path) and FileAccess.get_file_as_bytes(path)==intact_bytes,"invalid in-memory chapter cannot replace a valid file")
	overwrite(path,"{\"version\":3,")
	check(installed.restore(path) and installed.s.coins==23,"physically truncated JSON restores the backup")
	check(installed.save_to(path) and FileAccess.get_file_as_bytes(path+".bak")==checkpoint,"repair after truncated primary retains checkpoint")
	var future:Dictionary=installed.s.duplicate(true)
	future.version=4
	overwrite(path,JSON.stringify(future))
	var future_bytes:=FileAccess.get_file_as_bytes(path)
	check(not installed.restore(path) and not installed.save_to(path) and future_bytes==FileAccess.get_file_as_bytes(path),"newer save takes precedence over backup and survives autosave")
	DirAccess.remove_absolute(path)
	check(installed.restore(path) and installed.s.coins==23,"interrupted rotation with only backup is recoverable")
	DirAccess.remove_absolute(path+".bak")
	var legacy=Farm.new()
	var original:Dictionary=legacy.s.duplicate(true)
	original.erase("chapter")
	overwrite(path,JSON.stringify(original))
	check(legacy.restore(path) and legacy.s.chapter.knowledge.is_empty(),"save predating the chapter acquires defaults")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
	quit(1 if failures else 0)
