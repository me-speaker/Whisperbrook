extends RefCounted

# Silhouettes use a coarse construction grid; facial and textile details use
# the final 56x64 grid. World size and foot contact stay unchanged.
const PIXEL=1
const CELL=Vector2i(56,64)
const ANCHOR=Vector2(28,60)
const CAST={
	"hero":["#39a99a","#a4edc1","#246576","#ffc66a",28],
	"shop":["#e77979","#ffccaa","#984d68","#ffe49a",27],
	"carpenter":["#d19a58","#ffe0a0","#81536a","#efd3a1",28],
	"fisher":["#548fc5","#b1e2de","#3f557e","#ffe0a0",28],
	"daughter":["#91c968","#dcf5a2","#4d8874","#ff8c9b",23]
}
const FRONT_FACE=[
	"     HHHHHHH     ",
	"   HHhhhhhhhHH   ",
	"  HhhhhhhhhhhlH  ",
	" HhhhhhhhhhhlllH ",
	" HhhhhhHhhhHhhhH ",
	" HhhhHFFhhFFHhhH ",
	" HhhFFFFFFFFFhhH ",
	" HhFFEFFFFFEFFhH ",
	" +FFFEFFFFFEFFF+ ",
	" +FFFwFFFFFwFFF+ ",
	"  FccFFFFFFccFF  ",
	"   FFFFFmFFFFF   ",
	"    fFFFFFFff    ",
	"      fffff      "
]
const SIDE_FACE=[
	"     HHHHHHH     ",
	"   HHhhhhhhhHH   ",
	"  HhhhhhhhhlllH  ",
	" HhhhhhhhhhllllH ",
	" HhhhhhhHhhhhhHH ",
	" HhhhhhhHFFFFFH  ",
	" HhhhhHFFFFFFFH  ",
	" HhhhhHFFFEFFFF  ",
	" HhhhHFFFFEFFFFF ",
	" HhhhHFFFFwFFFFF ",
	"  Hhh+FFFFFFcFF  ",
	"   Hh+FFFFFmFFF  ",
	"    HHfFFFFFFf   ",
	"      ffffff     "
]
const BACK_HEAD=[
	"     HHHHHHH     ",
	"   HHhhhhhhhHH   ",
	"  HhhhhhhhhlllH  ",
	" HhhhhhhhhhllllH ",
	" HhhhhhhhhhhhhhH ",
	" HhhhHhhhhHhhhhH ",
	" HhhHHHhhHHHhhhH ",
	" HhhHHHHHHHHHhhH ",
	" HhhHHHHHHHHHhhH ",
	" HhhhHHHHHHHhhhH ",
	"  HhhhHHHHHhhhH  ",
	"   HHHHHHHHHHH   ",
	"    HHHHHHHHH    ",
	"      fffff      "
]
const JACKET=[
	"   ##K##   ",
	"  #PkkPP#  ",
	" #PPPKPPP# ",
	" #pPPKPPP# ",
	" #pPPPKPP# ",
	" #ppPPKPP# ",
	" #ppPPKPP# ",
	" ####K#### ",
	" #ppPPPpp# ",
	"  #######  "
]
var frames:Dictionary={}

func height_of(id:String) -> float:
	return CAST[id][4]*2

func frame(id:String,heading:Vector2,step:int,activity:="",gesture:=0) -> Dictionary:
	var direction:="side" if absf(heading.x)>absf(heading.y) else ("back" if heading.y<0 else "front")
	var key:="%s:%s:%d:%s:%d"%[id,direction,step,activity,gesture]
	if not frames.has(key): frames[key]=paint(id,direction,step,activity,gesture)
	return {"texture":frames[key],"flip":direction=="side" and heading.x<0}

func fill(image:Image,x:int,y:int,w:int,h:int,ink:Color) -> void:
	image.fill_rect(Rect2i(x,y,w,h),ink)

func stamp(image:Image,rows:Array,x:int,y:int,palette:Dictionary) -> void:
	for row in rows.size():
		for col in rows[row].length():
			var ink:String=rows[row][col]
			if ink!=" ": image.set_pixel(x+col,y+row,palette[ink])

func paint(id:String,direction:String,step:int,activity:String,gesture:int) -> ImageTexture:
	var style:Array=CAST[id]
	var body_y:int=30-style[4]
	var front:=direction=="front"
	var side:=direction=="side"
	var picture:=Image.create_empty(28,32,false,Image.FORMAT_RGBA8)
	var dark:=Color("#30374f")
	var trouser:=Color("#435575") if id!="fisher" else Color("#3c4971")
	var skin:=Color("#ffdbb5") if id!="fisher" else Color("#efc397")
	var palette:={"H":Color("#303346"),"h":Color("#555067"),"l":Color("#797084"),"F":skin,"f":Color("#dc9c8c"),
		"+":skin.darkened(0.11),"E":Color("#303346"),"w":Color("#fff5d9"),"c":Color("#f29895"),"m":Color("#a75b78"),
		"#":Color(style[2]).darkened(0.19),"P":Color(style[0]),"p":Color(style[2]),
		"K":Color(style[1]),"k":Color(style[3])}
	var hair_colors:Dictionary={"hero":["#344554","#526779","#8aa2a7"],"shop":["#51334b","#85516a","#c1858a"],"carpenter":["#393643","#635363","#9b7f80"],"fisher":["#3c455b","#66758a","#a8b5bb"],"daughter":["#573c4e","#8b5d6c","#c18a90"]}
	palette.H=Color(hair_colors[id][0])
	palette.h=Color(hair_colors[id][1])
	palette.l=Color(hair_colors[id][2])
	var stride:int=[0,1,0,-1][step]
	# Feet alternate both forward reach and lift, rather than translating the whole sprite.
	for leg in [0,1]:
		var offset:=stride if leg==0 else -stride
		var x:int=10+leg*5
		if side: x+=offset*3
		else: x+=offset
		var y:=25+(2*offset if not side else -absi(offset))
		fill(picture,x,y,4,4,trouser if leg==1 else trouser.darkened(0.16))
		fill(picture,x-1,y+3,5,2,dark)
		fill(picture,x+(1 if side else 0),y+3,3,1,Color("#6c7061"))
	var bob:=1 if absi(stride)==1 else 0
	var jacket_y:=18+bob
	if id=="daughter": jacket_y+=2
	for arm in [0,1]:
		var x:=7 if arm==0 else 19
		var swing:=stride if arm==0 else -stride
		if activity!="" and arm==1:
			x+=2
			swing=-gesture*2
		var sleeve_y:=jacket_y+3+swing
		fill(picture,x,sleeve_y,3,6,Color(style[2]))
		fill(picture,x+(1 if arm==0 else 0),sleeve_y,2,4,Color(style[0]))
		fill(picture,x,sleeve_y+5,3,2,skin)
	stamp(picture,JACKET.slice(0,8),9,jacket_y,palette)
	if id=="carpenter":
		fill(picture,11,jacket_y+3,8,6,Color("#8d634c"))
		fill(picture,15,jacket_y+6,3,2,Color("#ab8060"))
	elif id=="hero" or id=="shop":
		fill(picture,9 if id=="hero" else 17,jacket_y+7,4,4,Color(style[3]))
	elif id=="daughter":
		fill(picture,15,jacket_y+7,4,2,Color(style[3]))
	var head_y:=body_y+bob+2
	stamp(picture,SIDE_FACE if side else (FRONT_FACE if front else BACK_HEAD),6,head_y,palette)
	# Large jewel eyes read at gameplay scale: four pixels tall, with a catchlight.
	# Keep them on the face layer so hats and hair accessories still overlap naturally.
	if front or side:
		var eyes:Array=[10,17] if front else [18]
		var iris:=Color("#387f91") if id=="hero" else Color("#886497")
		if id=="daughter": iris=Color("#648c67")
		if id=="fisher" or id=="carpenter": iris=Color("#9a765e")
		for eye_x:int in eyes:
			fill(picture,eye_x,head_y+7,3,4,Color("#303346"))
			fill(picture,eye_x+1,head_y+9,2,2,iris)
			fill(picture,eye_x,head_y+7,2,1,Color("#fff9e8"))
			fill(picture,eye_x+2,head_y+10,1,1,iris.lightened(0.35))
		if front:
			fill(picture,8,head_y+11,3,1,Color("#f29895"))
			fill(picture,19,head_y+11,3,1,Color("#f29895"))
			fill(picture,14,head_y+11,2,1,Color("#a75b78"))
	match id:
		"fisher":
			fill(picture,4,head_y+4,21,2,Color("#8e6170"))
			fill(picture,5,head_y+3,19,2,Color("#efbd78"))
			fill(picture,8,head_y,14,3,Color("#ffdf9d"))
			fill(picture,10,head_y-1,9,2,Color("#ffefbf"))
			if front: fill(picture,11,head_y+12,7,1,Color("#c899a0"))
		"hero":
			fill(picture,11,head_y-2,6,2,Color("#45493e"))
			fill(picture,7,head_y+3,15,2,Color("#329c9b"))
			fill(picture,8,head_y+3,10,1,Color("#a4edc1"))
			fill(picture,5,head_y+4,3,3,Color("#ffc66a"))
			fill(picture,4,head_y+6,2,4,Color("#e99b59"))
		"shop":
			fill(picture,13,head_y-2,7,3,Color("#51413a"))
			fill(picture,15,head_y-1,6,1,Color("#d69b74"))
			fill(picture,7,head_y+9,2,6,Color("#555067"))
		"carpenter":
			fill(picture,9,head_y,13,2,Color("#696f64"))
			fill(picture,8,head_y+2,14,1,Color("#9c9f87"))
			if front: fill(picture,12,head_y+12,5,1,Color("#9a7380"))
		"daughter":
			for x in [6,19]:
				fill(picture,x,head_y+2,4,3,Color("#4b4036"))
				fill(picture,x,head_y+4,4,2,Color(style[3]))
				fill(picture,x+1,head_y+6,2,4,Color("#655043"))
	picture.resize(CELL.x,CELL.y,Image.INTERPOLATE_NEAREST)
	refine(picture,id,direction,head_y*2,jacket_y*2,palette)
	# One native pixel of contour unifies fine facial detail with the coarse body.
	var outlined:=Image.create_empty(CELL.x,CELL.y,false,Image.FORMAT_RGBA8)
	for y in CELL.y:
		for x in CELL.x:
			if picture.get_pixel(x,y).a<0.5: continue
			for offset in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var at:Vector2i=Vector2i(x,y)+offset
				if at.x>=0 and at.y>=0 and at.x<CELL.x and at.y<CELL.y:
					outlined.set_pixelv(at,Color("#393748"))
	outlined.blend_rect(picture,Rect2i(Vector2i.ZERO,CELL),Vector2i.ZERO)
	return ImageTexture.create_from_image(outlined)

func refine(image:Image,id:String,direction:String,hy:int,jy:int,palette:Dictionary) -> void:
	# Small asymmetrical locks and narrow highlights prevent helmet-like hair.
	var front:=direction=="front"
	var side:=direction=="side"
	var edge:Color=palette.H
	var mid:Color=palette.h
	var sheen:Color=palette.l
	if id!="fisher":
		if front:
			for lock in [[16,7,4],[22,6,6],[28,8,5],[35,6,4]]:
				fill(image,lock[0],hy+lock[1],3,lock[2],mid)
				fill(image,lock[0],hy+lock[1],2,2,sheen)
				fill(image,lock[0]+1,hy+lock[1]+lock[2],2,1,edge)
		elif side:
			fill(image,27,hy+7,5,2,sheen)
			fill(image,29,hy+9,3,6,mid)
			fill(image,30,hy+13,2,3,edge)
		else:
			for x in [19,25,32,38]:
				fill(image,x,hy+8,2,3,sheen)
				fill(image,x+1,hy+12,2,5,mid)
	# Fine collar, cloth folds and glinting fasteners, distinct from the outline.
	var style:Array=CAST[id]
	fill(image,25,jy+2,2,4,Color(style[1]))
	fill(image,28,jy+4,2,3,Color(style[1]))
	fill(image,22,jy+8,1,5,Color(style[1]).darkened(0.15))
	fill(image,35,jy+8,1,5,Color(style[2]))
	fill(image,28,jy+11,2,2,Color("#ffe6a5"))
	if id=="hero":
		fill(image,19,jy+14,6,5,Color("#845d69"))
		fill(image,20,jy+14,4,2,Color("#ffd486"))
		fill(image,21,jy+16,2,1,Color("#fff0b8"))
	elif id=="shop":
		fill(image,35,hy-2,3,3,Color("#ffb9aa"))
		fill(image,34,hy-1,5,1,Color("#ffe8ae"))
	elif id=="daughter":
		for x in [13,40]:
			fill(image,x,hy+9,4,2,Color("#ffc6c4"))
			fill(image,x+1,hy+10,1,5,Color("#ee7e9c"))
	elif id=="carpenter":
		fill(image,25,jy+8,7,6,Color("#97666c"))
		fill(image,26,jy+9,5,1,Color("#dba384"))
		fill(image,30,jy+10,1,3,Color("#ffe1a6"))
	elif id=="fisher":
		fill(image,19,hy+1,21,1,Color("#fff0b8"))
		for x in range(18,42,4): fill(image,x,hy+6,1,3,Color("#d79a71"))
	if not front and not side: return
	# Flat-colour irises follow the user's reference: no inner pupil or catchlights.
	# A narrow white edge and the upper lash preserve the large-eye silhouette.
	var eyes:Array=[20,34] if front else [36]
	var iris_colors:Dictionary={"hero":"#388c9b","shop":"#a45b83","carpenter":"#a67d54","fisher":"#6496ab","daughter":"#589a6b"}
	var iris:=Color(iris_colors[id])
	for x:int in eyes:
		fill(image,x-1,hy+14,8,1,edge)
		fill(image,x,hy+15,6,6,Color("#fff9e9"))
		fill(image,x+1,hy+15,5,6,iris)
		fill(image,x+2,hy+21,3,1,Color("#eab19b"))
	if front:
		fill(image,17,hy+22,5,1,Color("#f19e9e"))
		fill(image,38,hy+22,5,1,Color("#f19e9e"))
		fill(image,28,hy+22,3,2,Color("#c17a86"))
		fill(image,29,hy+22,2,1,Color("#fff4df"))
