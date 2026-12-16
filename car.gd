class_name Car
extends Node2D

const ACCEL := 420.0  # ゴール後の減速
const LANE_SPEED := 18.0  # レーン/秒
const AIR_DIST := 320.0  # 2 拍分。休符 1 拍の穴を手前 1 拍以内の踏み切りで越えられる
const DAMAGE_RATE := 25.0  # 道の外にいる 1 秒あたりのダメージ。100 でクラッシュ
const GRACE := 0.15  # レーン移動中に一瞬外れてもダメージにしない猶予秒

var color := Color.ORANGE
var active := false
var time := 0.0
var dist := 0.0
var speed := 0.0
var lane := 0.0
var target_lane := 0
var air := 0.0  # 残り滞空距離
var off_road := false
var off_time := 0.0
var damage := 0.0
var finish := -1.0
var course: Node  # lane_at() / lane_x() / goal_d を持つ親


func _physics_process(delta: float) -> void:
	if not active:
		return
	time += delta
	if finish >= 0.0:
		speed = move_toward(speed, 0.0, ACCEL * delta)
	else:
		speed = course.PX_PER_BEAT * course.BPM / 60.0  # 常に曲のテンポと同じ速さ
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
	off_time = off_time + delta if air <= 0.0 and finish < 0.0 and course.lane_at(dist) != roundi(lane) else 0.0
	off_road = off_time > GRACE
	if off_road:
		damage = minf(damage + DAMAGE_RATE * delta, 100.0)
	modulate = Color(1, 0.4, 0.4) if off_road else Color.WHITE
	if finish < 0.0 and dist >= course.goal_d:
		finish = time
	queue_redraw()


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
