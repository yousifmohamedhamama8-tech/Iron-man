class_name Mark85SuitStats
extends Node
## Suit telemetry & resource state: health, armor integrity, arc-reactor energy,
## micro-missile ammo, helmet/assembly/reactor flags, and damage regeneration.

signal stats_changed
signal damage_taken(amount: float)
signal arc_reactor_toggled(active: bool)

@export var max_health := 100.0
@export var max_armor := 100.0
@export var max_energy := 100.0
@export var energy_regen_rate := 16.0
@export var regen_delay := 0.85
@export var max_missile_ammo := 6
@export var missile_reload_time := 4.5

var health := 100.0
var armor_integrity := 100.0
var energy := 100.0
var missile_ammo := 6

var arc_reactor_active := true
var helmet_open := false
var suit_equipped := true
var is_damaged := false

var _regen_cooldown := 0.0
var _missile_timer := 0.0


func _process(delta: float) -> void:
	var dirty := false
	if _regen_cooldown > 0.0:
		_regen_cooldown = maxf(0.0, _regen_cooldown - delta)
	elif arc_reactor_active and suit_equipped and energy < max_energy:
		energy = minf(max_energy, energy + energy_regen_rate * delta)
		dirty = true

	if missile_ammo < max_missile_ammo and suit_equipped:
		_missile_timer += delta
		if _missile_timer >= missile_reload_time:
			_missile_timer = 0.0
			missile_ammo += 1
			dirty = true

	if dirty:
		stats_changed.emit()


func consume_energy(amount: float) -> bool:
	if not arc_reactor_active or not suit_equipped or energy < amount:
		return false
	energy = maxf(0.0, energy - amount)
	_regen_cooldown = regen_delay
	stats_changed.emit()
	return true


func drain_energy_continuous(amount: float) -> bool:
	if not arc_reactor_active or not suit_equipped or energy <= 0.5:
		return false
	energy = maxf(0.0, energy - amount)
	_regen_cooldown = 0.35
	stats_changed.emit()
	return true


func consume_missile(count: int = 1) -> bool:
	if not suit_equipped or missile_ammo < count:
		return false
	missile_ammo -= count
	_missile_timer = 0.0
	stats_changed.emit()
	return true


func apply_damage(amount: float) -> void:
	var absorbed := amount * (0.75 if armor_integrity > 0.0 else 0.0)
	armor_integrity = maxf(0.0, armor_integrity - absorbed)
	var hp_loss := maxf(amount * 0.25, amount - absorbed)
	health = maxf(0.0, health - hp_loss)
	is_damaged = armor_integrity < 99.0 or health < max_health
	damage_taken.emit(amount)
	stats_changed.emit()


func repair_suit(amount: float = 100.0) -> void:
	armor_integrity = minf(max_armor, armor_integrity + amount)
	health = minf(max_health, health + amount)
	is_damaged = armor_integrity < 99.0 or health < max_health
	stats_changed.emit()


func set_arc_reactor(active: bool) -> void:
	if arc_reactor_active == active:
		return
	arc_reactor_active = active
	arc_reactor_toggled.emit(active)
	stats_changed.emit()


func reset_all() -> void:
	health = max_health
	armor_integrity = max_armor
	energy = max_energy
	missile_ammo = max_missile_ammo
	arc_reactor_active = true
	helmet_open = false
	suit_equipped = true
	is_damaged = false
	_regen_cooldown = 0.0
	_missile_timer = 0.0
	stats_changed.emit()
