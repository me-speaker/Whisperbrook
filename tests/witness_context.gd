extends SceneTree

const Farm=preload("res://scripts/farm.gd")

var failures:=0

func _initialize() -> void:
	call_deferred("run")

func check(ok:bool,label:String) -> void:
	if ok: print("PASS ",label)
	else:
		failures+=1
		printerr("FAIL ",label)

func run() -> void:
	var farm=Farm.new()
	var story=farm.story
	var quay:=Vector2(840,358)
	check(story.read_source("player","ferry_ledger","market",quay).status=="denied","source prerequisite checked by the skill itself")
	story.read_source("player","bamboo_basket","storage",Vector2(353,291))
	story.read_source("player","round_table","storage",Vector2(508,308))
	check(story.spots("market").has("story_ferry_ledger"),"player can independently find ledger once note found")
	check(not story.show_to("mother","crossing"),"cannot disclose undiscovered evidence")
	check(not story.record("mother","crossing","player"),"no inferred transfers from an uninformed speaker")
	check(story.read_source("fisher","ferry_ledger","market",quay).status=="denied","player finding a clue does not disclose it to another resident")
	check(story.show_to("fisher","note"),"sharing a note activates its authored reaction")
	check(story.read_source("mother","ferry_ledger","market",quay).status=="denied","on-site reading requires actor access")
	check(story.read_source("fisher","ferry_ledger","market",quay).status=="found","informed and authorized witness can inspect")
	check(story.context_for("fisher").evidence.has("crossing") and not story.context_for("player").evidence.has("crossing"),"private discovery stays with the reader before report")
	check(story.heard_lines("fisher").size()==1 and story.heard_lines("mother").is_empty(),"journal excludes witnesses' undisclosed reactions")
	story.record("player","crossing","fisher")
	check(story.show_to("mother","crossing") and not story.knows("mother","note"),"only the evidence actually shown is disclosed")
	check(story.context_for("mother").provenance.crossing.learned_from=="你","AI receives evidence source and legitimate disclosure provenance")
	var first:Dictionary=story.testimonies().mother.mother_pencil_box.duplicate()
	farm.later(10)
	check(not story.show_to("mother","crossing") and first==story.testimonies().mother.mother_pencil_box,"review repeats lines without changing discovery receipts")
	story.data.clues.cargo={"title":"旧货单","source":"货栈","text":"记有两篓鱼。","show_label":"给{person}看货单"}
	story.data.sources.cargo_book={"kind":"inspect","zone":"market","point":[840,358],"clue":"cargo","requires_knowledge":["crossing"]}
	story.data.witnesses.mother.reactions.recognized_basket={"clue":"cargo","text":"这个记号是我画的。"}
	check(story.read_source("player","cargo_book","market",quay).status=="found" and story.show_to("mother","cargo"),"new clue and witness response work from data only")
	check("这个记号是我画的。" in story.heard_lines("mother"),"journal records the new testimony")
	story.state().erase("testimonies")
	check(story.heard_lines("mother").size()==2 and story.heard_lines("fisher").size()==1,"legacy receipt reconstruction distinguishes shown and privately read evidence")
	quit(1 if failures else 0)
