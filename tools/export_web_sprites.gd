extends SceneTree

const ActorArt=preload("res://scripts/pixel_actor.gd")

func _initialize() -> void:
	var art=ActorArt.new()
	var directions=[Vector2.DOWN,Vector2.RIGHT,Vector2.UP]
	var actors:Array=art.CAST.keys()
	var atlas:=Image.create_empty(56*12,64*actors.size(),false,Image.FORMAT_RGBA8)
	for row in actors.size():
		for col in 12:
			var pose:Dictionary=art.frame(actors[row],directions[col/4],col%4)
			var sprite:Image=pose.texture.get_image()
			atlas.blit_rect(sprite,Rect2i(0,0,56,64),Vector2i(col*56,row*64))
	var result:=atlas.save_png("res://web/actors.png")
	print("Atlas export: ",result)
	quit(0 if result==OK else 1)
