extends Node2D

const BPM := 128.0
const PX_PER_BEAT := 160.0
const LANE_W := 90.0
const LEAD_BEATS := 4
const MIX_RATE := 22050
# 左から順にレーン = ハ長調の音階 (C4〜D5)
const SCALE := [60, 62, 64, 65, 67, 69, 71, 72, 74]
# 透視投影。プレイヤー位置 (CAM_BACK 先) で縮尺 FOCAL / CAM_BACK = 1.65、画面 y = 640
const SCREEN_CX := 640.0
const HORIZON := 300.0
const CAM_BACK := 250.0  # 大きいほど前方の道が縦に広がって見やすい
const CAM_H := 206.0
const FOCAL := 412.0
const NEAR := 20.0
const FAR := 3000.0
const CAR_SCALE := 1.95
const SKY_TOP := Color(0.25, 0.55, 0.95)
const HAZE := Color(0.75, 0.88, 1.0)
const WATER := Color(0.2, 0.45, 0.8)
const CLOUDS := [Vector3(120, 90, 30), Vector3(520, 60, 40), Vector3(900, 120, 26), Vector3(1250, 80, 34)]  # x, y, 大きさ

# [MIDI ピッチ, 拍数]。-1 は休符 = コースの穴
const MELODY := [
	[60, 1], [64, 1], [67, 1], [64, 1],
	[65, 1], [69, 1], [67, 2],
	[64, 1], [62, 1], [60, 1], [-1, 1],
	[62, 2], [67, 2],
	[72, 1], [71, 1], [69, 1], [67, 1],
	[65, 1], [67, 1], [69, 2],
	[67, 1], [-1, 1], [64, 1], [65, 1],
	[67, 4],
	[69, 1], [69, 1], [72, 1], [-1, 1],
	[71, 1], [69, 1], [67, 2],
	[65, 1], [64, 1], [62, 1], [-1, 1],
	[64, 2], [67, 2],
	[72, 1], [-1, 1], [74, 1], [72, 1],
	[71, 1], [67, 1], [69, 2],
	[67, 1], [65, 1], [64, 1], [62, 1],
	[60, 4],
]
# 1 小節ごとのベース音
const BASS_ROOTS := [48, 53, 48, 55, 48, 53, 55, 48, 53, 55, 53, 48, 53, 55, 55, 48]

enum State { TITLE, RACE, RESULT }

var state := State.TITLE
var notes: Array[Dictionary] = []
var goal_d := 0.0
var clock := 0.0
var player_rank := 0
var player: Car
var rivals: Array[Car] = []
var audio := AudioStreamPlayer.new()
var hud := Label.new()
var rank_label := Label.new()
var note_players: Array[AudioStreamPlayer] = []  # レーンごとの音
var last_note := -1
var cam_x := 0.0  # カメラはプレイヤーのレーンを追う


func _ready() -> void:
	_build_notes()
	# 速度はプレイヤーと競るよう調整。METRO は曲のテンポぴったり
	var music_speed := PX_PER_BEAT * BPM / 60.0
	for r: Array in [["", Color.ORANGE, 0.0, 0.0], ["METRO", Color.SKY_BLUE, music_speed, 0.0], ["PRESTO", Color.HOT_PINK, music_speed + 70.0, 40.0], ["ALLEGRO", Color.LIME_GREEN, music_speed + 30.0, 60.0]]:
		var car := Car.new()
		car.label = r[0]
		car.color = r[1]
		car.ai_speed = r[2]
		car.ai_wobble = r[3]
		car.ai_phase = randf() * TAU
		car.course = self
		car.dist = 40.0 + 50.0 * (rivals.size() + 1) if player else 40.0
		car.target_lane = lane_at(0.0)
		car.lane = car.target_lane
		car.position = Vector2(lane_x(car.lane), -car.dist)
		add_child(car)
		if player:
			rivals.append(car)
		else:
			player = car

	audio.stream = _make_song()
	for pitch: int in SCALE:
		var p := AudioStreamPlayer.new()
		p.stream = _make_note(pitch)
		add_child(p)
		note_players.append(p)
	add_child(audio)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud.position = Vector2(60, 16)
	hud.add_theme_font_size_override("font_size", 28)
	rank_label.position = Vector2(1000, 560)
	rank_label.size = Vector2(250, 140)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank_label.add_theme_font_size_override("font_size", 96)
	for l: Label in [hud, rank_label]:
		l.add_theme_constant_override("outline_size", 10)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		layer.add_child(l)
	_update_hud()


func _process(_delta: float) -> void:
	cam_x = lerpf(cam_x, lane_x(player.lane), 0.15)
	_place_cars()
	queue_redraw()
	if not Input.is_action_just_pressed("ui_accept"):
		return
	if state == State.TITLE:
		state = State.RACE
		for car in rivals + [player]:
			car.active = true
		audio.play()  # Web ではユーザー操作後でないと音が鳴らない
	elif state == State.RESULT and player.time > player.finish + 1.0:
		get_tree().reload_current_scene()


func _physics_process(delta: float) -> void:
	if state == State.TITLE:
		return
	clock += delta
	_play_player_note()
	if state == State.RACE and player.finish >= 0.0:
		player_rank = 1 + rivals.filter(func(r: Car) -> bool: return r.finish >= 0.0).size()
		state = State.RESULT
	_update_hud()


func _update_hud() -> void:
	match state:
		State.TITLE:
			hud.text = "NOTE RACE\n\n↑ accelerate   ↓ brake\n← / → change note   Space jump\nStay on the melody. Rests are holes!\n\nPress Space to start"
		State.RACE:
			var rank := 1 + rivals.filter(func(r: Car) -> bool: return r.finish >= 0.0 or r.dist > player.dist).size()
			hud.text = "TIME %.2f\nSPEED %d" % [clock, int(player.speed)]
			rank_label.text = _ordinal(rank)
		State.RESULT:
			hud.text = "FINISH!   TIME %.2f\n\nPress Space to retry" % player.finish
			rank_label.text = _ordinal(player_rank)


func _ordinal(n: int) -> String:
	return str(n) + (["st", "nd", "rd"][n - 1] if n <= 3 else "th")


# 音符 1 個 = そのレーンの道 [start, end)。休符は道が無い = 穴
func _build_notes() -> void:
	var beat := float(LEAD_BEATS)
	for m: Array in MELODY:
		if m[0] >= 0:
			notes.append({beat = beat, len = float(m[1]), pitch = int(m[0]), lane = SCALE.find(m[0]),
				start = beat * PX_PER_BEAT, end = (beat + m[1]) * PX_PER_BEAT})
		beat += m[1]
	goal_d = beat * PX_PER_BEAT
	notes[0].start = 0.0  # 助走路
	notes[-1].end += 800.0  # ゴール後の減速路


# 距離 d 地点で道があるレーン。穴なら -1
func lane_at(d: float) -> int:
	var i := note_at(d)
	return notes[i].lane if i >= 0 else -1


func note_at(d: float) -> int:
	for i in notes.size():
		if d >= notes[i].start and d < notes[i].end:
			return i
	return -1


# プレイヤーが乗っている音符に入った瞬間その音を鳴らす (助走路では鳴らさない)
func _play_player_note() -> void:
	var i := note_at(player.dist)
	if i < 0 or i == last_note or player.air > 0.0 or roundi(player.lane) != notes[i].lane \
			or player.dist < notes[i].beat * PX_PER_BEAT:
		return
	if last_note >= 0:
		note_players[notes[last_note].lane].stop()
	note_players[notes[i].lane].play()
	last_note = i


func lane_x(lane: float) -> float:
	return (lane - (SCALE.size() - 1) / 2.0) * LANE_W


# 疑似 3D: カートの真後ろ低めから奥 (距離方向) を見る透視投影
func project(x: float, d: float) -> Vector3:
	var s := FOCAL / maxf(d - player.dist + CAM_BACK, NEAR)
	return Vector3(SCREEN_CX + (x - cam_x) * s, HORIZON + CAM_H * s, s)


func _place_cars() -> void:
	for car: Car in rivals + [player]:
		var z := car.dist - player.dist + CAM_BACK
		var p := project(lane_x(car.lane), car.dist)
		car.visible = z > NEAR and z < FAR
		car.position = Vector2(p.x, p.y)
		car.scale = Vector2.ONE * p.z * CAR_SCALE
		car.z_index = clampi(4000 - int(z), 1, 4000)  # 手前の車を上に


func _v(p: Vector3) -> Vector2:
	return Vector2(p.x, p.y)


# 距離 d0〜d1、横 x0〜x1 の地面の四角形。遠いほど地平線の霞に溶ける。
# thick > 0 なら手前に厚み (浮いた床の側面) も描く
func _quad(x0: float, x1: float, d0: float, d1: float, col: Color, thick := 0.0) -> void:
	var cam := player.dist - CAM_BACK
	var near_clipped := d0 < cam + NEAR
	d0 = maxf(d0, cam + NEAR)
	d1 = minf(d1, cam + FAR)
	if d1 <= d0:
		return
	var a := project(x0, d0)
	var b := project(x1, d0)
	var t := (d0 - cam) / FAR
	col = col.lerp(HAZE, t * t)
	if thick > 0.0 and not near_clipped:
		var drop := Vector2(0, thick * a.z)
		draw_primitive(PackedVector2Array([_v(a), _v(b), _v(b) + drop, _v(a) + drop]), PackedColorArray([col.darkened(0.45)]), PackedVector2Array())
	# 細く潰れた四角形でも三角形分割が失敗しないよう draw_primitive を使う
	draw_primitive(PackedVector2Array([_v(a), _v(b), _v(project(x1, d1)), _v(project(x0, d1))]), PackedColorArray([col]), PackedVector2Array())


func _draw() -> void:
	var cam := player.dist - CAM_BACK
	var half := LANE_W * SCALE.size() / 2.0
	var w := SCREEN_CX * 2.0
	# 空 (グラデーション) + 雲 + 遠くの丘。横移動で少しずれる (パララックス)
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, HORIZON), Vector2(0, HORIZON)]),
		PackedColorArray([SKY_TOP, SKY_TOP, HAZE, HAZE]))
	for c: Vector3 in CLOUDS:
		var cx := fposmod(c.x - cam_x * 0.05, w + 200.0) - 100.0
		for k in 3:
			draw_circle(Vector2(cx + (k - 1) * c.z * 0.9, c.y - (k % 2) * c.z * 0.4), c.z * (0.7 + (k % 2) * 0.3), Color(1, 1, 1, 0.9))
	for i in 12:
		var hx := fposmod(i * 160.0 - cam_x * 0.15, w + 300.0) - 150.0
		draw_circle(Vector2(hx, HORIZON + 30.0), 60.0 + (i * 37 % 50), Color(0.35, 0.62, 0.45))
	draw_rect(Rect2(0, HORIZON, w, 720.0 - HORIZON), HAZE)
	# 水面。1 拍ごとの縞でテンポとスピードが見える
	var beat0 := floorf(cam / PX_PER_BEAT)
	for i in int(FAR / PX_PER_BEAT) + 2:
		var d := (beat0 + i) * PX_PER_BEAT
		_quad(cam_x - 12000.0, cam_x + 12000.0, d, d + PX_PER_BEAT, WATER if int(beat0 + i) % 2 == 0 else WATER.lightened(0.12))
	# 音符の床。遠い順に描いて手前を上に重ねる。縁は縁石風の白/色の縞
	var playhead := clock * PX_PER_BEAT * BPM / 60.0
	for j in range(notes.size() - 1, -1, -1):
		var n := notes[j]
		if n.end < cam or n.start > cam + FAR:
			continue
		var x := lane_x(n.lane)
		var col := Color.from_hsv((n.pitch % 12) / 12.0, 0.55, 1.0 if n.start <= playhead else 0.7)
		var x0 := x - LANE_W / 2.0 + 4.0
		var x1 := x + LANE_W / 2.0 - 4.0
		_quad(x0, x1, n.start, n.end, col.darkened(0.15), 14.0)
		var k := 0
		var d: float = n.start
		while d < n.end:
			var curb := Color.WHITE if k % 2 == 0 else col.darkened(0.4)
			_quad(x0, x0 + 7.0, d, minf(d + 40.0, n.end), curb)
			_quad(x1 - 7.0, x1, d, minf(d + 40.0, n.end), curb)
			d += 40.0
			k += 1
	if playhead > cam + NEAR and playhead < cam + FAR:
		draw_line(_v(project(-half, playhead)), _v(project(half, playhead)), Color(1, 1, 0.6, 0.8), 3)
	# ゴール: 床のチェッカー + 2 本の柱と横断幕
	for i in 36:
		for row in 2:
			_quad(-half + i * LANE_W / 4.0, -half + (i + 1) * LANE_W / 4.0, goal_d + row * 20.0, goal_d + (row + 1) * 20.0,
				Color.WHITE if (i + row) % 2 == 0 else Color.BLACK)
	if goal_d > cam + NEAR and goal_d < cam + FAR:
		var l := project(-half, goal_d)
		var r := project(half, goal_d)
		var top := Vector2(0, -260.0 * l.z)
		draw_line(_v(l), _v(l) + top, Color.WHITE, maxf(8.0 * l.z, 1.0))
		draw_line(_v(r), _v(r) + top, Color.WHITE, maxf(8.0 * l.z, 1.0))
		draw_rect(Rect2(_v(l) + top, Vector2(r.x - l.x, 40.0 * l.z)), Color(0.85, 0.15, 0.2))
		draw_string(ThemeDB.fallback_font, _v(l) + top + Vector2(0, 32.0 * l.z), "GOAL", HORIZONTAL_ALIGNMENT_CENTER, r.x - l.x, maxi(int(30.0 * l.z), 1))
	# 左端の進行バー: 各車の現在地
	draw_rect(Rect2(28, 140, 10, 440), Color(0, 0, 0, 0.35))
	for car: Car in rivals + [player]:
		var y := 580.0 - 440.0 * clampf(car.dist / goal_d, 0.0, 1.0)
		draw_circle(Vector2(33, y), 11.0 if car == player else 8.0, car.color)
		draw_arc(Vector2(33, y), 11.0 if car == player else 8.0, 0.0, TAU, 16, Color.WHITE, 2.0)


func _hz(pitch: int) -> float:
	return 440.0 * pow(2.0, (pitch - 69) / 12.0)


# 素材ファイル無しで伴奏を合成: カウント 4 拍 + ベース (三角波)。メロディは走りに合わせて _make_note() の音を鳴らす
func _make_song() -> AudioStreamWAV:
	var spb := 60.0 / BPM
	var buf := PackedFloat32Array()
	buf.resize(int((goal_d / PX_PER_BEAT + 2.0) * spb * MIX_RATE))
	for i in LEAD_BEATS:
		_add_tone(buf, i * spb, 0.05, 1760.0 if i == 0 else 1320.0, 0.25, false)
	for bar in BASS_ROOTS.size():
		for half in 2:
			_add_tone(buf, (LEAD_BEATS + bar * 4 + half * 2) * spb, spb * 1.8, _hz(BASS_ROOTS[bar]), 0.35, true)
	return _to_wav(buf)


# 4 拍分減衰する矩形波。次の音符に入ると止める
func _make_note(pitch: int) -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(4.0 * 60.0 / BPM * MIX_RATE))
	_add_tone(buf, 0.0, buf.size() / float(MIX_RATE), _hz(pitch), 0.18, false)
	return _to_wav(buf)


func _to_wav(buf: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(buf.size() * 2)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.data = bytes
	return wav


func _add_tone(buf: PackedFloat32Array, start: float, dur: float, hz: float, amp: float, triangle: bool) -> void:
	var s0 := int(start * MIX_RATE)
	for i in mini(int(dur * MIX_RATE), buf.size() - s0):
		var t := float(i) / MIX_RATE
		var ph := fmod(t * hz, 1.0)
		var w: float = 4.0 * absf(ph - 0.5) - 1.0 if triangle else (1.0 if ph < 0.5 else -1.0)
		var env := minf(t / 0.005, 1.0) * exp(-3.0 * t / dur) * minf((dur - t) / 0.01, 1.0)
		buf[s0 + i] += w * amp * env
