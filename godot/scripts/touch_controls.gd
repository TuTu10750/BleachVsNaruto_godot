# BVNTouchControls — iOS / 触屏操作层（原型，P1 单人模式）。
#
# 设计原则（见 bvn-game-assets skill §9）：
# - 触屏层只负责把触摸翻译成 game.gd collect_input() 已有的同一份键字典，
#   不重写任何战斗逻辑；键盘 KEYMAPS 保持原样、继续可用。
# - 按下瞬间：往 game.pending[side][action + "_pressed"] 写一次边沿事件
#   （与 game.gd _input() 里键盘按下的行为完全一致）；
#   按住期间：held[side][action] 置 true，由 game.gd collect_input()
#   在物理键采样之后合并进来。
# - 菜单/选人/设置屏不需要本层：original_ui.gd 已有鼠标 hit_regions，
#   Godot 默认用触摸模拟鼠标（emulate_mouse_from_touch），点按可直接用。
#   本层只在 game.screen == "battle" 时可见。
# - 启用条件（game.gd _ready 里判断）：真触屏设备、iOS/Android，
#   或桌面调试用命令行参数 --touch。
# - 不用 TouchScreenButton：自定义 Control 自绘圆形按钮，不依赖贴图资源，
#   且 --touch 模式下可用鼠标点按调试。
# - 布局坐标按 800x600 逻辑视口写，随 stretch canvas_items 一起缩放；
#   手机上 800x600 区域居中 letterbox，按钮落在游戏区内部，不会被刘海挡住。
extends CanvasLayer

const VW := 800.0
const VH := 600.0

# 触摸事件与模拟鼠标事件会各发一次：真机上只认触摸，桌面 --touch 调试时只认鼠标。
var accept_mouse := false
var game = null
var held: Array = [{}, {}]

var _stick: TouchStick
var _buttons: Array = []
var _pause_btn: TouchButton


func setup(g) -> void:
	game = g
	layer = 10
	accept_mouse = not DisplayServer.is_touchscreen_available()
	_stick = TouchStick.new(self)
	_stick.position = Vector2(30, 400)
	_stick.size = Vector2(170, 170)
	add_child(_stick)
	# 右侧六键 + 变身小键：攻击最大、最顺手；其余按使用频率排布。
	_add_button("attack", "攻", Vector2(688, 484), 46)
	_add_button("jump", "跳", Vector2(592, 500), 38)
	_add_button("skill", "招", Vector2(700, 388), 36)
	_add_button("super", "必", Vector2(600, 404), 36)
	_add_button("dash", "冲", Vector2(508, 448), 30)
	_add_button("assist", "援", Vector2(516, 540), 30)
	_add_button("transform", "变", Vector2(764, 396), 24)
	_pause_btn = TouchButton.new(self, "", "II", Vector2(760, 12), 26)
	_pause_btn.is_pause = true
	add_child(_pause_btn)
	visible = false


func _add_button(action: String, label: String, center: Vector2, radius: float) -> void:
	var b := TouchButton.new(self, action, label, center, radius)
	_buttons.append(b)
	add_child(b)


func _process(_delta: float) -> void:
	if game == null:
		return
	# 只在战斗画面显示；暂停时也留着，靠右上角 II 键恢复。
	visible = game.screen == "battle"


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

class TouchButton:
	extends Control
	var controls = null
	var action: String = ""
	var label: String = ""
	var radius: float = 36.0
	var is_pause := false
	var pressed := false
	var _touch_index := -1

	func _init(c, p_action: String, p_label: String, center: Vector2, p_radius: float) -> void:
		controls = c
		action = p_action
		label = p_label
		radius = p_radius
		position = center - Vector2(radius, radius)
		size = Vector2(radius * 2, radius * 2)
		mouse_filter = MOUSE_FILTER_STOP

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		var c := Vector2(radius, radius)
		var bg := Color(0.05, 0.12, 0.2, 0.55) if pressed else Color(0.05, 0.12, 0.2, 0.35)
		draw_circle(c, radius, bg)
		draw_arc(c, radius, 0, TAU, 48, Color(0.84, 0.71, 0.41, 0.9), 2.0)
		var fs := 22 if radius >= 36 else 16
		var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(font, c - ts * 0.5 + Vector2(0, ts.y * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("fff1cf"))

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
		mouse_filter = MOUSE_FILTER_STOP

	func _draw() -> void:
		var center := size * 0.5
		if not active:
			knob = center
		draw_circle(center, radius, Color(0.05, 0.12, 0.2, 0.30))
		draw_arc(center, radius, 0, TAU, 64, Color(0.84, 0.71, 0.41, 0.7), 2.0)
		draw_circle(knob, knob_radius, Color(0.84, 0.71, 0.41, 0.75) if active else Color(0.84, 0.71, 0.41, 0.45))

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
