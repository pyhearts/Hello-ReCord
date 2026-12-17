extends Control
signal requested(id: String)
const Replay = preload("res://core/replay.gd")
const PAGE := 3
var items: Array = []
var selected := -1
var page := 0
var chart := ""

func _ready():
	$Prev.pressed.connect(turn.bind(-1))
	$Next.pressed.connect(turn.bind(1))
	for i in PAGE:
		get_node("Row"+str(i)).pressed.connect(activate.bind(i))

func refresh(config: ConfigFile, key: String):
	if key!=chart:
		chart=key
		page=0
		selected=-1
	items=Replay.rows(config,key)
	page=clampi(page,0,last_page())
	render()

func last_page() -> int:
	return maxi(0,(items.size()-1)/PAGE)

func turn(direction: int):
	page=clampi(page+direction,0,last_page())
	if selected>=0: selected=mini(items.size()-1,page*PAGE+selected%PAGE)
	render()

func activate(slot: int):
	selected=page*PAGE+slot
	render()
	if selected<items.size() and Replay.exists(items[selected].id): requested.emit(items[selected].id)

func handle(key: int) -> bool:
	if key==KEY_TAB and not items.is_empty():
		selected=page*PAGE if selected<0 else -1
	elif selected<0: return false
	elif key==KEY_ESCAPE: selected=-1
	elif key in [KEY_UP,KEY_DOWN]:
		selected=clampi(selected+(1 if key==KEY_DOWN else -1),0,items.size()-1)
		page=selected/PAGE
	elif key in [KEY_LEFT,KEY_RIGHT,KEY_PAGEUP,KEY_PAGEDOWN]:
		turn(1 if key in [KEY_RIGHT,KEY_PAGEDOWN] else -1)
	elif key in [KEY_ENTER,KEY_KP_ENTER]:
		activate(selected%PAGE)
		return true
	else: return false
	render()
	return true

func render():
	$Empty.visible=items.is_empty()
	$Hint.text="ENTER   Replay      ESC   Back" if selected>=0 else "TAB   Select replay" if items.size() else ""
	$Page.text="%d / %d" % [page+1,last_page()+1] if items.size() else ""
	$Prev.visible=last_page()>0
	$Next.visible=last_page()>0
	$Page.visible=last_page()>0
	$Prev.disabled=page==0
	$Next.disabled=page>=last_page()
	for i in PAGE:
		var row: Button=get_node("Row"+str(i))
		var index:=page*PAGE+i
		row.visible=index<items.size()
		if not row.visible: continue
		var item: Dictionary=items[index]
		var available:=Replay.exists(item.id)
		row.set_pressed_no_signal(index==selected)
		row.get_node("Rank").text=("› " if index==selected else "")+"%02d" % (index+1)
		row.disabled=not available
		row.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
		row.tooltip_text="Watch replay  •  "+item.date if available else "No input data for this score"
		var digits:="%07d" % item.score
		row.get_node("Score").text=digits.left(1)+","+digits.substr(1,3)+","+digits.right(3)
		row.get_node("Combo").text="%d COMBO" % item.combo if item.combo>=0 else "BEST"
		row.get_node("Date").text=item.date.left(16)
		row.get_node("Play").text="▶  REPLAY" if available else "Score only"
		row.get_node("Play").modulate.a=1.0 if available else 0.66
