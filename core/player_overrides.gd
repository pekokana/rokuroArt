class_name PlayerOverrides
extends RefCounted

## プレイヤー側の再生設定（速度とは別に、回転の効き方を自分好みに変える）。
## パックファイル自体は書き換えない。再生時に物理へ上書き適用するだけ。
## enabled=false の間はパック作者の設定どおりに再生する。

var enabled: bool = false
var mode: String = "friction"  # friction / linear / none / target
var decay: float = 0.35
var target_speed: float = 1.5  # 絶対値。向きは direction で決める
var impulse_scale: float = 1.0  # spin_impulse の効き倍率
var direction: int = 1  # 1=時計回り、-1=反時計回り


func reset() -> void:
	enabled = false
	mode = "friction"
	decay = 0.35
	target_speed = 1.5
	impulse_scale = 1.0
	direction = 1


## パック側の物理設定を適用した直後に呼ぶ。上書きが有効なら差し替える。
func apply_to(physics: RokuroPhysics) -> void:
	if not enabled:
		return
	physics.mode = mode if mode in RokuroPhysics.MODES else "friction"
	physics.decay = clampf(decay, 0.0, 4.0)
	physics.target_speed = absf(target_speed) * float(direction)


## 回転の勢い（spin_impulse）を倍率と向きで変換する。
func transform_impulse(delta_velocity: float) -> float:
	if not enabled:
		return delta_velocity
	return delta_velocity * clampf(impulse_scale, 0.0, 4.0) * float(direction)
