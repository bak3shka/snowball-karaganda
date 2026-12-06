class_name Enemies
extends Node3D
## Мыши и Мышиный король уровня. Дочерний узел шара, все позиции локальные.
## Рождает врагов у Marker3D групп mouse_spawn и king_spawn. Нет маркеров: нет врагов и нет затрат.
## Герой стоит (hero_hold_changed, его слушает main), пока: рядом страшная мышь (страх, с гистерезисом);
## или он у цели, а король жив, ещё будут волны или бегут мыши.
## Маркер mouse_spawn может нести metadata "wave" (целое, по умолчанию 1).

signal hero_hold_changed(hold: bool)

const CATCH_REASON := "caught"
const HOLD_RADIUS := 2.2 # м до цели: здесь герой ждёт, пока не засыпаны король и мыши (у самой ёлки, у края, его засыпает свой же снег)
const HINT_HEIGHT := 1.6 # м над героем висит подсказка
const POP_COUNT := 16
const FEAR_RADIUS := 2.2 # м: ближе страшной мыши герой замирает
const FEAR_RELEASE := 2.6 # м: дальше этого идёт снова
const FEAR_MIN_HOLD := 0.4 # с: минимум стоит, чтобы не мигать
const MAX_ACTIVE := 5
const KING_HELPERS := 2 # после стольких первых засыпаний король зовёт по мыши

var king_count := 0 # сколько раз засыпало короля
var king: Mouse
var caught_by: Mouse # кто поймал героя (для отладки и баланса)
var mice: Array[Mouse] = []

var _snow: SnowField
var _hero: Node3D
var _goal: Node3D
var _hold := false
var _afraid := false
var _afraid_t := 0.0
var _plan := WavePlan.new()
var _frozen := false
var _lost_sent := false
var _hint: Label3D


func _ready() -> void:
	set_physics_process(false)


## level и hero не null, иначе ничего не делаем.
func start(level: Node3D, snow: SnowField, hero: Node3D) -> void:
	stop()
	if level == null or snow == null or hero == null:
		return
	_snow = snow
	_hero = hero
	_goal = level.get_node_or_null("Goal") as Node3D
	for marker in _markers(level, "mouse_spawn"):
		_plan.add(int(marker.get_meta("wave", 1)), _local(marker))
	_spawn_wave() # первая волна, потом король: порядок в mice важен тестам
	for marker in _markers(level, "king_spawn"):
		if king == null:
			_spawn(true, _local(marker), false)
	if mice.is_empty():
		return
	Events.level_won.connect(_on_level_end)
	Events.level_lost.connect(_on_level_end)
	set_physics_process(true)


func stop() -> void:
	set_physics_process(false)
	if Events.level_won.is_connected(_on_level_end):
		Events.level_won.disconnect(_on_level_end)
	if Events.level_lost.is_connected(_on_level_end):
		Events.level_lost.disconnect(_on_level_end)
	for child in get_children():
		remove_child(child)
		child.queue_free()
	mice.clear()
	king = null
	king_count = 0
	caught_by = null
	_hold = false
	_afraid = false
	_afraid_t = 0.0
	_plan = WavePlan.new()
	_frozen = false
	_lost_sent = false
	_hero = null
	_goal = null
	_hint = null


func is_holding() -> bool:
	return _hold


func _physics_process(delta: float) -> void:
	if _frozen or _hero == null:
		_drop_hint()
		return
	var hero_pos := _local(_hero)
	for mouse in mice:
		mouse.tick(delta, hero_pos, mice)
	_check_caught(hero_pos)
	_spawn_wave(delta)
	_update_hold(hero_pos, delta)
	_show_hint(hero_pos)


func _check_caught(hero_pos: Vector3) -> void:
	if _lost_sent:
		return
	for mouse in mice:
		var gap := Vector2(mouse.position.x - hero_pos.x, mouse.position.z - hero_pos.z).length()
		if mouse.is_threat() and gap < mouse.catch_radius:
			_lost_sent = true
			caught_by = mouse
			Events.level_lost.emit(CATCH_REASON)
			return


## Бегущие или стоящие на виду; сколько мышей в игре (без побеждённых и вмёрзших).
func _count(scary_only: bool) -> int:
	var n := 0
	for mouse in mice:
		if mouse.state == Mouse.State.DEFEATED or mouse.is_stuck():
			continue
		if not scary_only or mouse.is_scary():
			n += 1
	return n


func _spawn_wave(delta := 0.0) -> void:
	var spots := _plan.tick(delta, _count(true), MAX_ACTIVE - _count(false))
	var emerge := _plan.started() > 1 # первая волна просто стоит на месте
	for pos in spots:
		_spawn(false, pos, emerge)


func _update_hold(hero_pos: Vector3, delta: float) -> void:
	var gap := INF # до ближайшей страшной мыши
	for mouse in mice:
		if mouse.is_scary():
			gap = minf(gap, Vector2(mouse.position.x - hero_pos.x, mouse.position.z - hero_pos.z).length())
	_afraid_t += delta
	if _afraid and _afraid_t >= FEAR_MIN_HOLD and gap > FEAR_RELEASE:
		_afraid = false
	elif not _afraid and gap < FEAR_RADIUS:
		_afraid = true
		_afraid_t = 0.0
	var alive := king != null and king.state != Mouse.State.DEFEATED
	var near := false
	if _goal != null:
		var goal_pos := _local(_goal)
		near = Vector2(hero_pos.x - goal_pos.x, hero_pos.z - goal_pos.z).length() < HOLD_RADIUS
	var hold := _afraid or (near and (alive or _plan.has_pending() or gap < INF))
	if hold != _hold:
		_hold = hold
		hero_hold_changed.emit(hold)


## Пока герой стоит, над ним написано почему и что делать.
## Подсказка живёт только пока герой стоит: без неё у Enemies нет лишних узлов.
func _show_hint(hero_pos: Vector3) -> void:
	if not _hold:
		_drop_hint()
		return
	if _hint == null:
		_hint = Label3D.new()
		_hint.font = preload("res://ui/fonts/NotoSans-Regular.ttf")
		_hint.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_hint.no_depth_test = true
		_hint.fixed_size = true
		_hint.pixel_size = 0.0012
		_hint.font_size = 30
		_hint.outline_size = 10
		_hint.modulate = Color(1.0, 0.93, 0.55)
		add_child(_hint)
	_hint.position = hero_pos + Vector3(0.0, HINT_HEIGHT, 0.0)
	if king != null and king.state != Mouse.State.DEFEATED:
		_hint.text = tr("HOLD_KING")
	elif _afraid:
		_hint.text = tr("HOLD_MOUSE")
	else:
		_hint.text = tr("HOLD_ALL")


func _drop_hint() -> void:
	if _hint != null:
		_hint.queue_free()
		_hint = null


## emerge: вылезает из снега с всплеском и предупреждением (не первая волна).
func _spawn(is_king: bool, at: Vector3, emerge: bool) -> void:
	var mouse := Mouse.new()
	add_child(mouse)
	mouse.setup(_snow, is_king, at, emerge)
	mouse.buried.connect(_on_buried)
	mouse.popped.connect(_pop)
	mice.append(mouse)
	if is_king:
		king = mouse
	if emerge:
		_pop(mouse.position)


func _on_buried(mouse: Mouse, count: int) -> void:
	if not mouse.is_king:
		return
	king_count = count
	Events.king_buried.emit(count)
	if count >= Mouse.KING_LIVES:
		_plan.clear()
		for other in mice:
			other.retire() # король побеждён: остальные норовят уйти под снег
		_update_hold(_local(_hero) if _hero != null else Vector3.ZERO, 0.0)
	elif count <= KING_HELPERS and _count(false) < MAX_ACTIVE and _hero != null:
		var spot := MouseSteer.helper_spot(_snow, _local(_hero))
		if spot != Vector3.INF:
			_spawn(false, spot, true) # король зовёт помощника


func _on_level_end(_a: Variant = null, _b: Variant = null) -> void:
	_frozen = true


func _markers(level: Node3D, group: String) -> Array[Marker3D]:
	var found: Array[Marker3D] = []
	for node in get_tree().get_nodes_in_group(group):
		if node is Marker3D and level.is_ancestor_of(node):
			found.append(node as Marker3D)
	return found


func _local(node: Node3D) -> Vector3:
	return global_transform.affine_inverse() * node.global_position


## Всплеск снега: засыпало, вылез, выпрыгнул.
func _pop(at: Vector3) -> void:
	var puff := CPUParticles3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.05
	ball.height = 0.1
	ball.radial_segments = 6
	ball.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.97, 1.0)
	ball.material = mat
	puff.mesh = ball
	puff.amount = POP_COUNT
	puff.lifetime = 0.7
	puff.one_shot = true
	puff.explosiveness = 1.0
	puff.direction = Vector3.UP
	puff.spread = 70.0
	puff.initial_velocity_min = 1.2
	puff.initial_velocity_max = 2.6
	puff.gravity = Vector3(0.0, -7.0, 0.0)
	puff.emitting = true
	puff.finished.connect(puff.queue_free)
	add_child(puff)
	puff.position = at + Vector3(0.0, 0.1, 0.0)
