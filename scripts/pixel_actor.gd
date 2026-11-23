extends RefCounted

# Each art pixel spans two world units, for both residents and the farmer.
const PIXEL=2
const CELL=Vector2i(28,32)
const ANCHOR=Vector2(14,30)
const CAST={
	"hero":["#608b84","#a3bca1","#416966","#c2935d",28],
	"shop":["#ab635c","#d5977b","#7c5053","#e4c087",27],
	"carpenter":["#8d7251","#ba946a","#625943","#c3a977",28],
	"fisher":["#5b7891","#8ba3aa","#475e71","#b6a271",28],
	"daughter":["#81985f","#b8c485","#5e764f","#df9787",23]
}
const FRONT_FACE=[
	"   HHHHHHH   ",
	"  HHhhhhhHH  ",
	" HhhhhhHHhhH ",
	" HhfFFFFFFhH ",
	" HfFFFFFFFFH ",
	" HFEFFFFFEFH ",
	" +FFFFFFFFF+ ",
	"  FccFFFccF  ",
	"   FFFmFFF   ",
	"    ffffF    "
]
const SIDE_FACE=[
	"   HHHHHHH   ",
	"  HHhhhhhHH  ",
	"  HhhhhhhhHH ",
	" HHhhhHFFFFH ",
	" HHhhFFFFFFF ",
	" HHhh+FFEFFF ",
	" HHh++FFFFFFF",
	"  Hh+FFFFcFF ",
	"  HHhfFFFmF  ",
	"    fffffF   "
]
const BACK_HEAD=[
	"   HHHHHHH   ",
	"  HHhhhhhHH  ",
	" HhhhhhhhhhH ",
	" HhhHHHHHhhH ",
	" HhHHHHHHhhH ",
	" HHhHHHHHhHH ",
	" +HHHHHHHHH+ ",
	"  HHHHHHHHH  ",
	"   HHHHHHH   ",
	"    fffff    "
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
	return CAST[id][4]*PIXEL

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
	var picture:=Image.create_empty(CELL.x,CELL.y,false,Image.FORMAT_RGBA8)
	var dark:=Color("#373e3a")
	var trouser:=Color("#54645d") if id!="fisher" else Color("#4e5964")
	var skin:=Color("#eac29c") if id!="fisher" else Color("#d9ac85")
	var palette:={"H":Color("#403b33"),"h":Color("#625345"),"F":skin,"f":skin.darkened(0.18),
		"+":skin.darkened(0.11),"E":Color("#423632"),"c":Color("#c48772"),"m":Color("#a3675c"),
		"#":Color(style[2]).darkened(0.19),"P":Color(style[0]),"p":Color(style[2]),
		"K":Color(style[1]),"k":Color(style[3])}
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
	var jacket_y:=15+bob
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
	stamp(picture,JACKET,9,jacket_y,palette)
	if id=="carpenter":
		fill(picture,11,jacket_y+3,8,6,Color("#8d634c"))
		fill(picture,15,jacket_y+6,3,2,Color("#ab8060"))
	elif id=="hero" or id=="shop":
		fill(picture,9 if id=="hero" else 17,jacket_y+7,4,4,Color(style[3]))
	elif id=="daughter":
		fill(picture,15,jacket_y+7,4,2,Color(style[3]))
	var head_y:=body_y+bob+2
	stamp(picture,SIDE_FACE if side else (FRONT_FACE if front else BACK_HEAD),8,head_y,palette)
	match id:
		"fisher":
			fill(picture,5,head_y+3,18,2,Color("#9d7949"))
			fill(picture,6,head_y+1,17,2,Color("#c4a668"))
			fill(picture,9,head_y-1,11,2,Color("#d7bd7c"))
			fill(picture,11,head_y-2,6,2,Color("#e1c88b"))
			fill(picture,8,head_y+3,14,1,Color("#e0bc73"))
			if front: fill(picture,11,head_y+8,7,1,Color("#a3987e"))
		"hero":
			fill(picture,11,head_y-2,6,2,Color("#45493e"))
			fill(picture,9,head_y+2,13,2,Color("#73968b"))
			fill(picture,10,head_y+2,9,1,Color("#abc2a8"))
		"shop":
			fill(picture,13,head_y-2,7,3,Color("#51413a"))
			fill(picture,15,head_y-1,6,1,Color("#d69b74"))
			fill(picture,9,head_y+7,2,6,Color("#554038"))
		"carpenter":
			fill(picture,9,head_y,13,2,Color("#696f64"))
			fill(picture,8,head_y+2,14,1,Color("#9c9f87"))
			if front: fill(picture,12,head_y+8,5,2,Color("#786454"))
		"daughter":
			for x in [6,19]:
				fill(picture,x,head_y+2,4,3,Color("#4b4036"))
				fill(picture,x,head_y+4,4,2,Color(style[3]))
				fill(picture,x+1,head_y+6,2,4,Color("#655043"))
	return ImageTexture.create_from_image(picture)
