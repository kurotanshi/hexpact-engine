extends RefCounted

const Style = preload("../game/battle/skin.gd")
const Campaign = preload("../game/campaign.gd")
const Menu = preload("../game/menu.gd")

class TestMain extends "res://game/main.gd":
	func configure_window() -> void:
		pass

# A menu that notes what the title page would draw, without drawing.
class TitleRecorder extends "res://game/menu.gd":
	var texts: Array[String] = []
	var fitted: Array = []
	var images: Array = []
	var portraits := 0
	func txt(value: String, _x: float, _y: float, _width: float, _px: int = 13, _color: String = "paper", _center: bool = false, _role: String = "body") -> void:
		texts.append(value)
	func image(tex: Texture2D, _x: float, _y: float, _d: float, _pixel: bool = false) -> void:
		images.append(tex)
	func fit(tex: Texture2D, box: Rect2) -> void:
		fitted.append([tex,box])
	func illustration(_id: String, _x: float, _y: float, _d: float) -> void:
		portraits += 1
	func button(_label: String, x: float, y: float, w: float, h: float, click: Callable,
			_primary: bool = false, _enabled: bool = true, _icon: String = "", hint: String = "",
			_shortcut: String = "", _danger: bool = false) -> void:
		zone(Rect2(x,y,w,h),click,hint)
	func clear() -> void:
		texts.clear()
		fitted.clear()
		images.clear()
		portraits = 0
		zones.clear()

func test_read_menu() -> bool:
	var plain := Style.read_menu(null)
	assert(plain=={"backgrounds":{},"dim":0.0,"subtitle":true})
	assert(Style.read_menu([])==plain and Style.read_menu({})==plain)
	var bad := Style.read_menu({"background":"missing_picture","backgrounds":{"battle":"frame_panel","title":3},
		"rings":"no","dim":2,"title_logo":"","title_art":true,"title_subtitle":1})
	assert(bad==plain)
	var panel := Style.art("frame_panel")
	var button := Style.art("frame_button")
	assert(panel and button)
	var full := Style.read_menu({"background":"frame_panel","backgrounds":{"dialogue":"frame_button"},
		"rings":true,"dim":0.4,"title_logo":"frame_button","title_art":false,"title_subtitle":false})
	assert(full.background==panel and full.backgrounds=={"dialogue":button})
	assert(full.rings and is_equal_approx(full.dim,0.4) and full.title_logo==button)
	assert(full.title_art is bool and not full.title_art and not full.subtitle)
	return Style.read_menu({"title_art":"frame_panel"}).title_art==panel

func test_background_order_and_rings() -> bool:
	var saved := Style.menu
	var panel := Style.art("frame_panel")
	var button := Style.art("frame_button")
	var drawer := Style.art("frame_drawer")
	# Without a menu block nothing changes: no picture and the rings stay.
	Style.menu = Style.read_menu(null)
	assert(Style.menu_background("title")==null and Style.menu_rings(false))
	Style.menu = Style.read_menu({"background":"frame_panel","backgrounds":{"dialogue":"frame_button"}})
	assert(Style.menu_background("title")==panel and Style.menu_background("settings")==panel)
	assert(Style.menu_background("dialogue")==button)
	assert(Style.menu_background("dialogue","frame_drawer")==drawer)
	assert(Style.menu_background("dialogue","missing_picture")==button)
	assert(Style.menu_background("title","frame_drawer")==panel)
	# The rings turn off behind a picture unless the theme keeps them.
	assert(not Style.menu_rings(true) and Style.menu_rings(false))
	Style.menu.rings = true
	assert(Style.menu_rings(true))
	Style.menu.rings = false
	assert(not Style.menu_rings(false))
	Style.menu = saved
	return true

func test_cover_fills_without_stretching() -> bool:
	assert(Menu.cover(Vector2(200,100),Vector2(100,100))==Rect2(50,0,100,100))
	assert(Menu.cover(Vector2(100,100),Vector2(200,100))==Rect2(0,25,100,50))
	assert(Menu.cover(Vector2(1920,1080),Vector2(1280,720))==Rect2(0,0,1920,1080))
	var wide := Menu.cover(Vector2(1920,1080),Vector2(2400,900))
	return is_equal_approx(wide.size.x/wide.size.y,2400.0/900.0) and wide.size.x==1920

func test_title_page_options() -> bool:
	var saved := Style.menu
	var game := TestMain.new()
	game.menu.free()
	var menu := TitleRecorder.new()
	game.menu = menu
	game.size = Vector2(1280,720)
	(Engine.get_main_loop() as SceneTree).root.add_child(game)
	var lang: String = game.prefs.lang
	var title: String = Style.terms.title[lang]
	var other: String = Style.terms.title[Style.Pack.next_language(lang)]
	# Default: the hero, the title text, the second language and four element icons.
	Style.menu = Style.read_menu(null)
	menu.title()
	assert(menu.portraits==1 and menu.fitted.is_empty() and menu.texts==[title,other])
	assert(menu.images.size()==4 and menu.images[0]==Style.icon(Style.ELEMENTS[1]))
	assert(Style.title_icon(Style.ELEMENTS[1])==Style.icon(Style.ELEMENTS[1]))
	# A title picture with the subtitle and a fixed illustration.
	var logo := Style.art("frame_button")
	var hero := Style.art("frame_panel")
	Style.menu = Style.read_menu({"title_logo":"frame_button","title_art":"frame_panel"})
	menu.clear()
	menu.title()
	assert(menu.portraits==0 and menu.texts==[other])
	assert(menu.fitted==[[hero,Rect2(84,31,526,657)],[logo,Rect2(658,100,528,92)]])
	# No illustration and no subtitle: the picture takes the subtitle's room.
	Style.menu = Style.read_menu({"title_logo":"frame_button","title_art":false,"title_subtitle":false})
	menu.clear()
	menu.title()
	assert(menu.portraits==0 and menu.texts.is_empty())
	assert(menu.fitted==[[logo,Rect2(658,100,528,120)]])
	# The text title can drop its subtitle too.
	Style.menu = Style.read_menu({"title_subtitle":false})
	menu.clear()
	menu.title()
	assert(menu.portraits==1 and menu.texts==[title])
	Style.menu = saved
	game.free()
	return true

func test_stage_dialogue_background() -> bool:
	var saved := Style.menu
	var stage: Dictionary = Campaign.stages[0]
	var game := TestMain.new()
	game.menu.game = game
	game.story = Campaign.new()
	game.story.selected = 0
	game.page = "dialogue"
	Style.menu = Style.read_menu(null)
	var layers := game.menu.backdrop()
	assert(layers.texture==null and layers.rings and layers.dim==0.0)
	stage.dialogue_background = "frame_drawer"
	layers = game.menu.backdrop()
	assert(layers.texture==Style.art("frame_drawer") and not layers.rings)
	Style.menu = Style.read_menu({"background":"frame_panel","dim":0.5})
	assert(game.menu.backdrop().dim==0.5)
	# The log opens from the dialogue page and keeps the stage's picture.
	game.page = "log"
	assert(game.menu.backdrop().texture==Style.art("frame_drawer"))
	assert(Style.menu_background("log")==Style.art("frame_panel"))
	game.page = "settings"
	assert(game.menu.backdrop().texture==Style.art("frame_panel"))
	stage.dialogue_background = 3
	assert(Campaign.validation_error().contains("dialogue_background"))
	stage.erase("dialogue_background")
	assert(Campaign.validation_error().is_empty())
	Style.menu = saved
	game.menu.free()
	game.free()
	return true

# Draw the real title and settings pages with every picture option set.
func test_pictured_pages_draw() -> bool:
	var saved := Style.menu
	Style.menu = Style.read_menu({"background":"frame_panel","backgrounds":{"settings":"frame_drawer"},"dim":0.4,
		"title_logo":"frame_button","title_art":"frame_panel"})
	var game := TestMain.new()
	game.size = Vector2(1280,720)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(game)
	var drawn := [0]
	game.menu.draw.connect(func() -> void: drawn[0] += 1)
	for page: String in ["title","settings"]:
		game.show_page(page)
		game.menu.queue_redraw()
		await tree.process_frame
		await tree.process_frame
	Style.menu = saved
	game.free()
	return drawn[0]>=2
