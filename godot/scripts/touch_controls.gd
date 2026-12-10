# BVNTouchControls — iOS / 触屏操作层（P1 单人模式）。
#
# 设计原则（见 bvn-game-assets skill §9）：
# - 触屏层只负责把触摸翻译成 game.gd collect_input() 已有的同一份键字典，
#   不重写任何战斗逻辑；键盘 KEYMAPS 保持原样、继续可用。
# - 按下瞬间：往 game.pending[side][action + "_pressed"] 写一次边沿事件
#   （与 game.gd _input() 里键盘按下的行为完全一致）；
#   按住期间：held[side][action] 置 true，由 game.gd collect_input()
#   在物理键采样之后合并进来。
# - 菜单/选人/设置屏不需要本层：original_ui.gd 直接吃 InputEventScreenTouch
#   做两段式点选（点一下选中、再点一下确认）；project.godot 已关
#   emulate_mouse_from_touch，真机上触摸不再模拟鼠标。
#   本层只在 game.screen == "battle" 时可见。
# - 启用条件（game.gd _ready 里判断）：真触屏设备、iOS/Android，
#   或桌面调试用命令行参数 --touch。
# - 不用 TouchScreenButton：自定义 Control 自绘按钮，不依赖贴图资源，
#   且 --touch 模式下可用鼠标点按调试。
# - 布局按视口锚定（不再是 800x600 固定坐标）：摇杆贴左下角、按键簇贴右下角、
#   暂停贴右上角，全部按当前视口尺寸 + 刘海安全区算；视口尺寸或安全区一变
#   （换机型、横屏转 180°）就重排，不错位、不挡角色、不被刘海遮住。
#   game.gd 把 800x600 玩法区居中后，两侧是衬底条带，按键落在屏幕边角，
#   既不压血条、也不盖住格斗区中央。
extends CanvasLayer

# 右侧按键簇：相对右下角（视口宽 - 右边距，视口高 - 下边距）的偏移。
# 街机式排布：攻最大最顺手，跳在其左，招/必在上排，冲/援在外侧，变最小在最上。
# 间距已按半径验过：任意两键圆心距 >= 半径和 + 8，不重叠、不挤。
const BUTTON_SPECS := [
	{"action": "attack", "label": "攻", "sub": "ATK", "accent": Color("e8833a"), "offset": Vector2(-64, -78), "radius": 48.0},
	{"action": "jump", "label": "跳", "sub": "JUMP", "accent": Color("7ec8e3"), "offset": Vector2(-182, -64), "radius": 40.0},
	{"action": "skill", "label": "招", "sub": "SKILL", "accent": Color("3bc6ef"), "offset": Vector2(-80, -192), "radius": 38.0},
	{"action": "super", "label": "必", "sub": "SUPER", "accent": Color("ff5a4e"), "offset": Vector2(-198, -176), "radius": 38.0},
	{"action": "dash", "label": "冲", "sub": "DASH", "accent": Color("9ed65c"), "offset": Vector2(-296, -112), "radius": 32.0},
	{"action": "assist", "label": "援", "sub": "ASSIST", "accent": Color("c9a2ff"), "offset": Vector2(-300, -214), "radius": 30.0},
	{"action": "transform", "label": "变", "sub": "FORM", "accent": Color("ffd34d"), "offset": Vector2(-172, -286), "radius": 24.0},
]

const STICK_RADIUS := 75.0
const STICK_KNOB := 30.0
const PAUSE_RADIUS := 22.0

# 触摸事件与模拟鼠标事件会各发一次：真机上只认触摸，桌面 --touch 调试时只认鼠标。
var accept_mouse := false
var game = null
var held: Array = [{}, {}]

var _stick: TouchStick
var _buttons: Array = []
var _pause_btn: TouchButton
var _last_vp := Vector2.ZERO
var _last_safe := Rect2i()


func setup(g) -> void:
	game = g
	layer = 10
	accept_mouse = not DisplayServer.is_touchscreen_available()
	_stick = TouchStick.new(self)
	add_child(_stick)
	for spec in BUTTON_SPECS:
		var b := TouchButton.new(self, spec.action, spec.label, spec.sub, spec.accent, Vector2.ZERO, spec.radius)
		_buttons.append(b)
		add_child(b)
	_pause_btn = TouchButton.new(self, "", "II", "", Color("d6b369"), Vector2.ZERO, PAUSE_RADIUS)
	_pause_btn.is_pause = true
	add_child(_pause_btn)
	visible = false
	# 不在这里 relayout：setup() 时本节点还没进树，拿不到视口；
	# 进树后第一帧 _process 会排布，game._relayout() 也会调 relayout()。


func _process(_delta: float) -> void:
	if game == null:
		return
	# 只在战斗画面显示；暂停时也留着，靠右上角 II 键恢复。
	visible = game.screen == "battle"
	var vp := get_viewport().get_visible_rect().size
	var safe := DisplayServer.get_display_safe_area()
	if vp != _last_vp or safe != _last_safe:
		relayout()


func relayout() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport().get_visible_rect().size
	layout_for(vp, DisplayServer.get_display_safe_area(), DisplayServer.window_get_size())


func layout_for(vp: Vector2, safe: Rect2i, win_px := Vector2i.ZERO) -> void:
	# 供 relayout() 与单元测试共用：按给定视口尺寸、安全区（物理像素）与
	# 物理窗口尺寸排布。win_px 为零时向 DisplayServer 查询（真机运行时）。
	# 刘海/灵动岛/ home indicator 各边留出，按钮不被遮住；无刘海时只留基础边距。
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	_last_vp = vp
	_last_safe = safe
	var margins := _safe_margins(vp, safe, win_px)
	var br := Vector2(vp.x - margins.y, vp.y - margins.w)
	for i in range(_buttons.size()):
		var spec: Dictionary = BUTTON_SPECS[i]
		_buttons[i].set_center(br + spec.offset)
	_stick.size = Vector2((STICK_RADIUS + 10.0) * 2.0, (STICK_RADIUS + 10.0) * 2.0)
	_stick.set_center(Vector2(margins.x + STICK_RADIUS + 20.0, vp.y - margins.w - STICK_RADIUS - 20.0))
	_pause_btn.set_center(Vector2(vp.x - margins.y - 14.0, margins.z + PAUSE_RADIUS + 2.0))


func _safe_margins(vp: Vector2, safe: Rect2i, win_px := Vector2i.ZERO) -> Vector4:
	# 返回 (左, 右, 上, 下) 四边边距（逻辑像素）。基础边距保证手指够得着、
	# 不贴边；安全区比基础边距大时按安全区来（刘海在左还是在右，转 180° 会换边）。
	if win_px == Vector2i.ZERO:
		win_px = DisplayServer.window_get_size()
	var m := Vector4(28.0, 28.0, 16.0, 20.0)
	if safe.size.x <= 0 or safe.size.y <= 0 or win_px.x <= 0 or win_px.y <= 0:
		return m
	var sx: float = float(win_px.x) / vp.x
	var sy: float = float(win_px.y) / vp.y
	if sx <= 0.0 or sy <= 0.0:
		return m
	m.x = maxf(m.x, float(safe.position.x) / sx)
	m.y = maxf(m.y, float(win_px.x - safe.end.x) / sx)
	m.z = maxf(m.z, float(safe.position.y) / sy)
	m.w = maxf(m.w, float(win_px.y - safe.end.y) / sy)
	return m


# --- 供 game.gd collect_input() 与按钮/摇杆调用的接口 ---

func press_action(side: int, action: String) -> void:
	held[side][action] = true
	if game != null:
		game.pending[side][action + "_pressed"] = true


func release_action(side: int, action: String) -> void:
	held[side][action] = false


func set_held(side: int, action: String, value: bool) -> void:
	held[side][action] = value


func held_actions(side: int) -> Array:
	var out: Array = []
	for action in held[side]:
		if held[side][action]:
			out.append(action)
	return out


func toggle_pause() -> void:
	if game == null or game.screen != "battle":
		return
	game.paused = not game.paused
	game.pause_menu()


# --- 圆形按钮 ---
# 质感：外层微光晕 + 深色渐变底（同心圆叠出立体感）+ 双描边（外圈按功能着色，
# 内圈细白线）+ 按下时整体微缩变亮；主字带阴影，下方一行小英文，格斗街机味。

class TouchButton:
	extends Control
	var controls = null
	var action: String = ""
	var label: String = ""
	var sub: String = ""
	var accent := Color("d6b369")
	var radius: float = 36.0
	var is_pause := false
	var pressed := false
	var _touch_index := -1

	func _init(c, p_action: String, p_label: String, p_sub: String, p_accent: Color, center: Vector2, p_radius: float) -> void:
		controls = c
		action = p_action
		label = p_label
		sub = p_sub
		accent = p_accent
		radius = p_radius
		set_center(center)
		mouse_filter = MOUSE_FILTER_STOP

	func set_center(center: Vector2) -> void:
		position = center - Vector2(radius, radius)
		size = Vector2(radius * 2, radius * 2)
		pivot_offset = size * 0.5

	func get_center() -> Vector2:
		return position + Vector2(radius, radius)

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		var c := Vector2(radius, radius)
		var r: float = radius * (0.93 if pressed else 1.0)
		# 微光晕 + 渐变底。
		draw_circle(c, r + 6.0, Color(accent, 0.10 if pressed else 0.07))
		draw_circle(c, r, Color(0.04, 0.09, 0.16, 0.66 if pressed else 0.55))
		draw_circle(c, r * 0.72, Color(0.10, 0.20, 0.33, 0.60 if pressed else 0.45))
		draw_circle(c + Vector2(-r * 0.22, -r * 0.28), r * 0.42, Color(1, 1, 1, 0.07))
		# 双描边：外圈功能色，内圈细白线。
		draw_arc(c, r, 0, TAU, 64, Color(accent, 1.0 if pressed else 0.92), 3.0 if pressed else 2.5)
		draw_arc(c, r * 0.82, 0, TAU, 64, Color(1, 1, 1, 0.30 if pressed else 0.22), 1.0)
		if is_pause:
			var bw := r * 0.16
			var bh := r * 0.52
			draw_rect(Rect2(c + Vector2(-bw * 1.3, -bh * 0.5), Vector2(bw, bh)), Color("fff1cf"))
			draw_rect(Rect2(c + Vector2(bw * 0.3, -bh * 0.5), Vector2(bw, bh)), Color("fff1cf"))
			return
		var fs := 30 if radius >= 44 else (26 if radius >= 36 else (22 if radius >= 28 else 18))
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var tp := c - ts * 0.5 + Vector2(0, ts.y * 0.35 - r * 0.08)
		draw_string(font, tp + Vector2(0, 2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.65))
		draw_string(font, tp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("fff1cf"))
		if sub != "":
			var sfs := 10
			var ss := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs)
			draw_string(font, c - ss * 0.5 + Vector2(0, r * 0.52), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(accent, 0.85))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _touch_index == -1:
				_touch_index = event.index
				_press()
			elif not event.pressed and event.index == _touch_index:
				_touch_index = -1
				_release()
		elif controls.accept_mouse and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press()
			else:
				_release()

	func _press() -> void:
		if pressed:
			return
		pressed = true
		queue_redraw()
		if is_pause:
			controls.toggle_pause()
		else:
			controls.press_action(0, action)

	func _release() -> void:
		if not pressed:
			return
		pressed = false
		queue_redraw()
		if not is_pause:
			controls.release_action(0, action)


# --- 虚拟摇杆（左下） ---
# 输出与键盘完全相同的 left/right/up/down 四个方向键：
# fighter.gd 里 up 参与跳跃/冲刺方向、down 是防御，方向本身不做任何解释。

class TouchStick:
	extends Control
	var controls = null
	var radius: float = 75.0
	var knob_radius: float = 30.0
	var knob: Vector2
	var active := false
	var _touch_index := -1

	func _init(c) -> void:
		controls = c
		radius = STICK_RADIUS
		knob_radius = STICK_KNOB
		mouse_filter = MOUSE_FILTER_STOP

	func get_center() -> Vector2:
		return position + size * 0.5

	func set_center(center: Vector2) -> void:
		position = center - size * 0.5

	func _draw() -> void:
		var center := size * 0.5
		if not active:
			knob = center
		var gold := Color("d6b369")
		# 底盘：微光晕 + 深色底 + 双环 + 四向刻度 + 死区圈。
		draw_circle(center, radius + 8.0, Color(gold, 0.07))
		draw_circle(center, radius, Color(0.04, 0.09, 0.16, 0.38))
		draw_arc(center, radius, 0, TAU, 64, Color(gold, 0.85 if active else 0.65), 2.5)
		draw_arc(center, radius * 0.55, 0, TAU, 48, Color(1, 1, 1, 0.22), 1.0)
		draw_arc(center, radius * 0.30, 0, TAU, 32, Color(1, 1, 1, 0.18), 1.0)
		for dir in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
			draw_circle(center + dir * (radius - 7.0), 3.0, Color(gold, 0.55))
		# 摇杆头：同心圆叠出立体感，按下时更亮微大。
		var kr: float = knob_radius * (1.08 if active else 1.0)
		draw_circle(knob, kr, Color(gold, 0.90 if active else 0.72))
		draw_circle(knob, kr * 0.62, Color("f4e2b0", 0.90 if active else 0.75))
		draw_circle(knob + Vector2(-kr * 0.2, -kr * 0.25), kr * 0.30, Color(1, 1, 1, 0.30))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed and _touch_index == -1:
				_touch_index = event.index
				_update(event.position, true)
			elif not event.pressed and event.index == _touch_index:
				_touch_index = -1
				_reset()
		elif event is InputEventScreenDrag and event.index == _touch_index:
			_update(event.position, true)
		elif controls.accept_mouse and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_update(event.position, true)
			else:
				_reset()
		elif controls.accept_mouse and event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_update(event.position, true)

	func _update(local_pos: Vector2, dragging: bool) -> void:
		active = dragging
		var center := size * 0.5
		var v: Vector2 = local_pos - center
		if v.length() > radius:
			v = v.normalized() * radius
		knob = center + v
		var n: Vector2 = v / radius
		var dz := 0.30
		controls.set_held(0, "left", n.x < -dz)
		controls.set_held(0, "right", n.x > dz)
		controls.set_held(0, "up", n.y < -dz)
		controls.set_held(0, "down", n.y > dz)
		queue_redraw()

	func _reset() -> void:
		active = false
		knob = size * 0.5
		for dir in ["left", "right", "up", "down"]:
			controls.set_held(0, dir, false)
		queue_redraw()
