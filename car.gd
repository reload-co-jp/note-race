class_name Car
extends Node2D

const ACCEL := 420.0
const TOP_SPEED := 460.0
const MIN_SPEED := 120.0
const LANE_SPEED := 18.0  # レーン/秒
const AIR_DIST := 320.0  # 2 拍分。休符 1 拍の穴を手前 1 拍以内の踏み切りで越えられる
const FALL_GRACE := 0.25  # 道から外れて落ちるまでの猶予秒

var color := Color.ORANGE
var label := ""
var ai_speed := 0.0  # 0 ならプレイヤー操作
var ai_wobble := 0.0
var ai_phase := 0.0
var active := false
var time := 0.0
var dist := 0.0
var speed := 0.0
var lane := 0.0
var target_lane := 0
var air := 0.0  # 残り滞空距離
var off_road := 0.0
var last_safe := 0.0
var finish := -1.0
var course: Node  # lane_at() / lane_x() / goal_d を持つ親


func _physics_process(delta: float) -> void:
	if not active:
		return
	time += delta
	if finish >= 0.0:
		speed = move_toward(speed, 0.0, ACCEL * delta)
	elif ai_speed > 0.0:
		_ai_drive()
	else:
		# 無入力で曲のテンポと同じ速さ
		var cruise: float = course.PX_PER_BEAT * course.BPM / 60.0
		var a := Input.get_axis("ui_down", "ui_up")
		var target := lerpf(cruise, TOP_SPEED, a) if a >= 0.0 else lerpf(cruise, MIN_SPEED, -a)
		speed = move_toward(speed, target, ACCEL * delta)
		if Input.is_action_just_pressed("ui_left"):
			target_lane = maxi(target_lane - 1, 0)
		if Input.is_action_just_pressed("ui_right"):
			target_lane = mini(target_lane + 1, course.SCALE.size() - 1)
		if Input.is_action_just_pressed("ui_accept") and air <= 0.0:
			air = AIR_DIST

	dist += speed * delta
	lane = move_toward(lane, target_lane, LANE_SPEED * delta)
	if air > 0.0:
		air -= speed * delta
	elif course.lane_at(dist) == roundi(lane):
		off_road = 0.0
		last_safe = dist
	else:
		off_road += delta
		if off_road > FALL_GRACE:
			_respawn()
	if finish < 0.0 and dist >= course.goal_d:
		finish = time
	queue_redraw()


func _ai_drive() -> void:
	speed = ai_speed + ai_wobble * sin(time * 1.7 + ai_phase)
	var ahead: int = course.lane_at(dist + speed * 0.08)
	if ahead >= 0:
		target_lane = ahead
	elif air <= 0.0 and course.lane_at(dist) >= 0:
		air = AIR_DIST


# 穴の手前から助走できるよう少し戻す
func _respawn() -> void:
	dist = maxf(last_safe - 120.0, 0.0)
	while course.lane_at(dist) < 0:
		dist -= 20.0
	target_lane = course.lane_at(dist)
	lane = target_lane
	speed = 0.0
	off_road = 0.0


# 後ろから見たカート。原点 = 接地点。レーン移動中は傾け、ジャンプ中は浮かせて影を残す
func _draw() -> void:
	var lift := 0.0
	if air > 0.0:
		lift = 40.0 * sin(PI * air / AIR_DIST)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.3))
		draw_circle(Vector2.ZERO, 26.0, Color(0, 0, 0, 0.35))
	elif speed > 0.0:
		lift = absf(sin(time * 25.0)) * 1.2  # 走行中の振動
	draw_set_transform(Vector2(0, -lift), clampf(lane - target_lane, -1.0, 1.0) * 0.2)
	var tire := Color(0.12, 0.12, 0.14)
	draw_rect(Rect2(-27, -15, 12, 15), tire)
	draw_rect(Rect2(15, -15, 12, 15), tire)
	draw_rect(Rect2(-17, -16, 34, 10), color.darkened(0.3))
	draw_rect(Rect2(-14, -6, 28, 4), Color(0.25, 0.25, 0.28))  # バンパー
	draw_rect(Rect2(-11, -21, 22, 8), color)
	draw_circle(Vector2(0, -30), 10.0, color.lightened(0.5))  # ヘルメット
	draw_rect(Rect2(-7, -33, 14, 4), Color(0.1, 0.1, 0.2))  # バイザー
	draw_rect(Rect2(-20, -26, 40, 4), color.darkened(0.15))  # リアウイング
	draw_rect(Rect2(-15, -14, 5, 3), Color.RED)
	draw_rect(Rect2(10, -14, 5, 3), Color.RED)
	draw_set_transform(Vector2.ZERO)
	if label != "":
		draw_string(ThemeDB.fallback_font, Vector2(-40, -46 - lift), label, HORIZONTAL_ALIGNMENT_CENTER, 80, 12)
