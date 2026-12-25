extends RefCounted

## 同梱プラグイン（サンプル）: 回転で光る粒子エフェクト。
## DiskCanvas の CPUParticles2D 設定と発光判定をここに寄せた。
## エフェクトプラグインの最小例。


static func definition() -> Dictionary:
	return {
		"id": "effect.sparkle",
		"name": "回転で光る粒子",
		"kind": "effect",
		"version": "1.0.0",
		"description": "速く回ると盤面から粒子が光る",
		"event_types": [],
		"settings_schema": {
			"threshold": {"type": "float", "default": 1.2,
				"description": "発光する角速度しきい値 rad/s"},
		},
		"hooks": {"configure_particles": configure_particles,
			"should_emit": should_emit},
	}


static func configure_particles(particles: CPUParticles2D, radius: float) -> void:
	particles.amount = 48
	particles.lifetime = 0.7
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = radius * 0.9
	particles.direction = Vector2(0, -1)
	particles.spread = 180.0
	particles.initial_velocity_min = 10.0
	particles.initial_velocity_max = 40.0
	particles.scale_amount_min = 1.5
	particles.scale_amount_max = 3.0
	particles.color = Color(1.0, 0.8, 0.3, 0.8)
	particles.emitting = false


static func should_emit(enabled: bool, angular_velocity: float) -> bool:
	return enabled and absf(angular_velocity) > 1.2
