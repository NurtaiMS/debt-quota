class_name UIKit
extends RefCounted
## Общие кирпичики интерфейса (инвентарь, доска объявлений, трекер задания).
## Палитра взята из Assets/UI/Game UI Pixel Art/4 Palette — окна в одном стиле с остальным UI.
## Окна свёрстаны в сетке 640x360 на CanvasLayer со scale = 2: иконки 32x32 рисуются ровно 2x.

## Fusion Pixel 10px (SIL OFL 1.1, TakWolf; см. Assets/UI/Fonts/FusionPixel/OFL.txt) —
## чёткий пиксельный шрифт с латиницей и кириллицей, сетка 10 px.
## Размеры приводятся к его пиксельной сетке в PixelLabel.px().
const FONT_PATH := "res://Assets/UI/Fonts/FusionPixel/fusion-pixel-10px-proportional-latin.ttf"

const C_INK := Color("25131a")         # самый тёмный (контур)
const C_PANEL := Color("3d253b")       # фон панелей
const C_PANEL_2 := Color("48303e")     # вложенные панели
const C_BORDER := Color("895a45")      # коричневая окантовка
const C_GOLD := Color("ffd569")
const C_ORANGE := Color("d1851e")
const C_GREEN := Color("a9c548")
const C_BLUE := Color("5d96d0")
const C_SLATE := Color("56587b")
const C_PINK := Color("eaa5ff")
const C_RED := Color("e84444")
const C_PARCHMENT := Color("e6deca")
const C_TAN := Color("e1a171")
const C_TEXT := Color(1.0, 0.94, 0.82)
const C_MUTED := Color(0.72, 0.64, 0.66)

## Размер «мелкого» текста в окнах (инвентарь, доска) в экранных пикселях.
## Было 16 — читалось мелковато. Для идеально ровных пикселей шрифта подходит 26.
const TEXT_SMALL := 20

## Редкость предметов: цвет рамки слота и подписи.
const RARITY := {
	"common": {"name": "Common", "color": Color(0.78, 0.72, 0.70)},
	"uncommon": {"name": "Uncommon", "color": C_GREEN},
	"rare": {"name": "Rare", "color": C_BLUE},
	"epic": {"name": "Epic", "color": C_PINK},
	"legendary": {"name": "Legendary", "color": C_GOLD},
}

static var _theme: Theme


## Тема для PixelLabel: белый текст (цвет задаём через modulate) с тёмной обводкой.
static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		var f: Font = load(FONT_PATH)
		# Пиксельный шрифт: без сглаживания, хинтинга и субпиксельного сдвига — иначе «мыло».
		if f is FontFile:
			(f as FontFile).antialiasing = TextServer.FONT_ANTIALIASING_NONE
			(f as FontFile).hinting = TextServer.HINTING_NONE
			(f as FontFile).subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		_theme.default_font = f
		_theme.default_font_size = 8
		_theme.set_color(&"font_color", &"Label", Color.WHITE)
		_theme.set_color(&"font_outline_color", &"Label", C_INK)
		_theme.set_constant(&"outline_size", &"Label", 2)
	return _theme


static func font() -> Font:
	return theme().default_font


## Плоская «пиксельная» панель: без скруглений и сглаживания, с жёсткой тенью снизу.
static func box(bg: Color, border: Color = C_BORDER, border_w: int = 2, shadow: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.anti_aliasing = false
	if shadow > 0:
		s.shadow_color = Color(C_INK, 0.7)
		s.shadow_size = 0
		s.shadow_offset = Vector2(0, shadow)
		s.expand_margin_bottom = 0
	return s


static func panel(bg: Color = C_PANEL, border: Color = C_BORDER, border_w: int = 2) -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override(&"panel", box(bg, border, border_w))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func label(text: String, size_px: int = 32, color: Color = C_TEXT,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> PixelLabel:
	var l := PixelLabel.new()
	l.text = text
	l.font_size_px = size_px
	l.modulate = color
	l.horizontal_alignment = align
	l.outline_px = 6 if size_px >= 32 else 4   # тонкие штрихи Fusion Pixel не «заливаются» обводкой
	return l


## Тёмный текст без обводки (на пергаменте).
static func ink_label(text: String, size_px: int = 16, color: Color = C_INK) -> PixelLabel:
	var l := label(text, size_px, color)
	l.outline_px = 0
	l.align_top = true
	return l


static func icon(tex: Texture2D, size: float = 16.0) -> TextureRect:
	var t := TextureRect.new()
	# expand_mode — до текстуры и размера: иначе минимальный размер = размеру текстуры.
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.texture = tex
	t.custom_minimum_size = Vector2(size, size)
	t.size = Vector2(size, size)
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


static func button(text: String, width: float, height: float = 22.0) -> PixelButton:
	var b := PixelButton.new()
	b.label_text = text
	b.custom_minimum_size = Vector2(width, height)
	b.size = Vector2(width, height)
	return b


## Перенос строк по ширине (в единицах вёрстки при масштабе ui_scale).
static func wrap(text: String, size_px: int, max_width: float, ui_scale: float = 2.0) -> String:
	var f := font()
	# Запас 10%: строка рисуется с обводкой и чуть шире, чем меряет get_string_size.
	var limit := max_width * ui_scale * 0.9
	var out: PackedStringArray = []
	for paragraph in text.split("\n"):
		var line := ""
		for word in paragraph.split(" "):
			var probe := word if line == "" else line + " " + word
			if line != "" and f.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, PixelLabel.px(size_px)).x > limit:
				out.append(line)
				line = word
			else:
				line = probe
		out.append(line)
	return "\n".join(out)


## Звёзды сложности: ★★☆ (рисуются пиксельными ромбиками — в шрифте нет символа звезды).
static func draw_stars(ci: CanvasItem, pos: Vector2, filled: int, total: int = 3,
		on: Color = C_ORANGE, off: Color = Color(0, 0, 0, 0.25)) -> void:
	for i in total:
		var c := on if i < filled else off
		var o := pos + Vector2(i * 9, 0)
		ci.draw_rect(Rect2(o + Vector2(3, 0), Vector2(1, 7)), c)
		ci.draw_rect(Rect2(o + Vector2(2, 1), Vector2(3, 5)), c)
		ci.draw_rect(Rect2(o + Vector2(1, 2), Vector2(5, 3)), c)
		ci.draw_rect(Rect2(o + Vector2(0, 3), Vector2(7, 1)), c)
