# 自動運転でゴールできるか確認: godot --headless -s tools/check_race.gd
extends SceneTree

var main: Node2D
var frames := 0


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)


func _physics_process(_delta: float) -> bool:
	frames += 1
	if frames == 2:
		Input.action_press("ui_up")
		Input.action_press("ui_accept")  # スタート
	if not "player" in main:
		quit(1)
		return true
	var p: Car = main.player
	# 1 フレームおきに押し直し (just_pressed を発生させる)
	for a in ["ui_left", "ui_right", "ui_accept"]:
		if Input.is_action_pressed(a) and frames > 2:
			Input.action_release(a)
			return false
	var want: int = main.lane_at(p.dist + p.speed * 0.08)
	if want < 0 and p.air <= 0.0:
		Input.action_press("ui_accept")
	elif want >= 0 and want != p.target_lane:
		Input.action_press("ui_left" if want < p.target_lane else "ui_right")
	if main.state == main.State.RESULT:
		var rivals: Array = main.rivals.map(func(r: Car) -> String: return "%s d=%d" % [r.label, r.dist])
		print("PASS finish=%.2f rank=%d rivals=%s" % [p.finish, main.player_rank, rivals])
		quit(0)
	elif frames > 60 * 60:
		print("FAIL d=%d goal=%d" % [p.dist, main.goal_d])
		quit(1)
	return false
