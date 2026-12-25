class_name RokuroPhysics
extends RefCounted

## ロクロの回転状態の唯一の正本。
## angle / angular_velocity はここだけが持ち、描画ノードは angle を写すだけ。
## mode:
##   "friction" 摩擦で指数減衰: w *= exp(-decay * dt)
##   "linear"   一定量ずつ減衰: w を 0 へ decay*dt だけ近づける
##   "none"     減衰なし（回し続け）
##   "target"   目標角速度 target_speed へ approach_rate で近づく

var angle: float = 0.0
var angular_velocity: float = 0.0  # rad/s、正=時計回り
var mode: String = "friction"
var decay: float = 0.35  # friction: 1/s、linear: rad/s^2
var target_speed: float = 1.5
var approach_rate: float = 2.0
var bpm: float = 120.0  # BPM同期スピン用
var beats_per_rotation: float = 4.0  # 何拍で1回転するか
var scratching: bool = false  # スクラッチ中は step で回さない（手が正本）

const MODES: Array[String] = ["friction", "linear", "none", "target"]


func step(delta: float) -> void:
	if delta <= 0.0 or scratching:
		return
	match mode:
		"friction":
			angular_velocity *= exp(-decay * delta)
			if absf(angular_velocity) < 0.0005:
				angular_velocity = 0.0
		"linear":
			angular_velocity = move_toward(angular_velocity, 0.0, decay * delta)
		"target":
			angular_velocity = move_toward(angular_velocity, target_speed, approach_rate * delta)
		"none":
			pass
	angle = fposmod(angle + angular_velocity * delta, TAU)


## BPM同期: 目標角速度 = 2π * (bpm/60) / beats_per_rotation
func bpm_target_speed() -> float:
	return TAU * (bpm / 60.0) / maxf(beats_per_rotation, 0.25)


func sync_to_bpm() -> void:
	mode = "target"
	target_speed = bpm_target_speed()


## スクラッチ開始。手で掴んでいる間、物理は角度を進めない。
func scratch_begin() -> void:
	scratching = true
	angular_velocity = 0.0


## スクラッチ中に角度を直接セットする。速度推定は呼び出し側（canvas）が持つ。
func scratch_set_angle(new_angle: float) -> void:
	angle = fposmod(new_angle, TAU)


## スクラッチ終了。離した瞬間の速度で慣性回転に戻る。
func scratch_end(release_velocity: float) -> void:
	scratching = false
	angular_velocity = clampf(release_velocity, -16.0, 16.0)


func impulse(delta_velocity: float) -> void:
	angular_velocity += delta_velocity


func stop() -> void:
	angular_velocity = 0.0


func reset() -> void:
	angle = 0.0
	angular_velocity = 0.0


func to_dict() -> Dictionary:
	return {
		"mode": mode,
		"decay": decay,
		"target_speed": target_speed,
		"approach_rate": approach_rate,
		"angular_velocity": angular_velocity,
		"bpm": bpm,
		"beats_per_rotation": beats_per_rotation,
	}


func apply_dict(d: Dictionary) -> void:
	mode = str(d.get("mode", mode))
	if mode not in MODES:
		mode = "friction"
	decay = float(d.get("decay", decay))
	target_speed = float(d.get("target_speed", target_speed))
	approach_rate = float(d.get("approach_rate", approach_rate))
	if d.has("angular_velocity"):
		angular_velocity = float(d["angular_velocity"])
	bpm = float(d.get("bpm", bpm))
	beats_per_rotation = float(d.get("beats_per_rotation", beats_per_rotation))
