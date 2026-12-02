extends SceneTree

# Render the real game with an isolated save; never touches the player's slot.
const Town=preload("res://scripts/town.gd")
var game

func _initialize() -> void:
	call_deferred("capture")

func capture() -> void:
	root.size=Vector2i(1600,900)
	game=Town.new()
	game.save_path="user://art-preview-unused.json"
	game.daily.ambient_enabled=false
	root.add_child(game)
	await process_frame
	game.map.paused=true
	game.farm.s.minutes=510
	game.toast.hide()
	DirAccess.make_dir_recursive_absolute("res://output/art-review")
	for zone in ["farm","market","marsh","house"]:
		game.map.travel(zone,Vector2(400,310) if zone!="house" else Vector2(478,330))
		game.map.paused=true
		game.update_hud()
		await process_frame
		await RenderingServer.frame_post_draw
		var image:=root.get_texture().get_image()
		image.save_png("res://output/art-review/"+zone+".png")
		print("CAPTURE ",zone)
	# Export a legible animation contact sheet directly from the actual renderer.
	var sheet:=Image.create_empty(744,400,false,Image.FORMAT_RGBA8)
	sheet.fill(Color("#fff0d1"))
	var lineup:=Image.create_empty(1120,256,false,Image.FORMAT_RGBA8)
	lineup.fill(Color("#fff0d1"))
	var ids:Array=game.map.actor_art.CAST.keys()
	for row in ids.size():
		var front:Dictionary=game.map.actor_art.frame(ids[row],Vector2.DOWN,0)
		var portrait:Image=front.texture.get_image()
		portrait.resize(168,192,Image.INTERPOLATE_NEAREST)
		lineup.blend_rect(portrait,Rect2i(0,0,168,192),Vector2i(28+row*220,24))
		for col in 12:
			var directions:=[Vector2.DOWN,Vector2.RIGHT,Vector2.UP]
			var pose:Dictionary=game.map.actor_art.frame(ids[row],directions[col/4],col%4)
			var sprite:Image=pose.texture.get_image()
			sheet.blend_rect(sprite,Rect2i(0,0,56,64),Vector2i(12+col*60,8+row*78))
	sheet.save_png("res://output/art-review/actors.png")
	lineup.save_png("res://output/art-review/character-lineup.png")
	quit()
