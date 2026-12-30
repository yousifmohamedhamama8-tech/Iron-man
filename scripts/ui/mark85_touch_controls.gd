class_name Mark85TouchControls
extends CanvasLayer
## Responsive Android landscape touchscreen controls that dynamically adapt
## according to character mode (Ground Walking vs Hovering/Flying vs Combat).

@export var character: Mark85Character
@export var hud: Mark85HUD

@onready var joystick: VirtualJoystick = $Root/Joystick
@onready var btn_crouch: Button = $Root/LeftCluster/CrouchButton
@onready var btn_boost: Button = $Root/LeftCluster/BoostButton

@onready var btn_flight: Button = $Root/RightCluster/FlightButton
@onready var btn_jump: Button = $Root/RightCluster/JumpButton
@onready var btn_ascend: Button = $Root/RightCluster/AscendButton
@onready var btn_descend: Button = $Root/RightCluster/DescendButton

@onready var btn_lrep: Button = $Root/CombatCluster/LRepButton
@onready var btn_rrep: Button = $Root/CombatCluster/RRepButton
@onready var btn_dual: Button = $Root/CombatCluster/DualButton
@onready var btn_missile: Button = $Root/CombatCluster/MissileButton
@onready var btn_lock: Button = $Root/CombatCluster/LockButton

@onready var btn_suit_drawer: Button = $Root/TopBar/SuitMenuButton
@onready var suit_drawer: PanelContainer = $Root/SuitDrawer
@onready var btn_helmet: Button = $Root/SuitDrawer/List/HelmetButton
@onready var btn_arc: Button = $Root/SuitDrawer/List/ArcButton
@onready var btn_assemble: Button = $Root/SuitDrawer/List/AssembleButton
@onready var btn_dmg: Button = $Root/SuitDrawer/List/DamageButton
@onready var btn_repair: Button = $Root/SuitDrawer/List/RepairButton
@onready var btn_hud: Button = $Root/SuitDrawer/List/HudButton
@onready var btn_dbg: Button = $Root/SuitDrawer/List/DbgButton
@onready var btn_reset: Button = $Root/SuitDrawer/List/ResetButton


func _ready() -> void:
	suit_drawer.visible = false
	btn_suit_drawer.pressed.connect(func() -> void: suit_drawer.visible = not suit_drawer.visible)
	if character:
		bind_character(character)


func bind_character(c: Mark85Character) -> void:
	character = c
	joystick.value_changed.connect(func(v: Vector2) -> void: character.touch_move = v)
	btn_crouch.pressed.connect(character.toggle_crouch)
	btn_boost.button_down.connect(func() -> void: character.touch_boost = true)
	btn_boost.button_up.connect(func() -> void: character.touch_boost = false)

	btn_flight.pressed.connect(character.toggle_flight)
	btn_jump.pressed.connect(character.trigger_jump)
	btn_ascend.button_down.connect(func() -> void: character.touch_vertical = 1.0)
	btn_ascend.button_up.connect(func() -> void: character.touch_vertical = 0.0)
	btn_descend.button_down.connect(func() -> void: character.touch_vertical = -1.0)
	btn_descend.button_up.connect(func() -> void: character.touch_vertical = 0.0)

	btn_lrep.pressed.connect(character.fire_left_repulsor)
	btn_rrep.pressed.connect(character.fire_right_repulsor)
	btn_dual.button_down.connect(character.begin_charge_attack)
	btn_dual.button_up.connect(character.release_charge_attack)
	btn_missile.pressed.connect(character.launch_missiles)
	btn_lock.pressed.connect(character.toggle_target_lock)

	btn_helmet.pressed.connect(character.toggle_helmet)
	btn_arc.pressed.connect(character.toggle_arc_reactor)
	btn_assemble.pressed.connect(character.toggle_suit_assembly)
	btn_dmg.pressed.connect(func() -> void: character.apply_test_damage(25.0))
	btn_repair.pressed.connect(character.repair_suit)
	btn_hud.pressed.connect(func() -> void:
		if hud:
			hud.toggle_hud())
	btn_dbg.pressed.connect(DebugTools.toggle_overlay)
	btn_reset.pressed.connect(character.reset_to_spawn)

	_sync_adaptive_layout()


func _process(_delta: float) -> void:
	if character and visible:
		_sync_adaptive_layout()


func _sync_adaptive_layout() -> void:
	if not character:
		return
	var flying := character.is_flying
	# Ground vs Flight adaptive controls!
	btn_jump.visible = not flying
	btn_crouch.visible = not flying
	btn_ascend.visible = flying
	btn_descend.visible = flying
	btn_boost.visible = flying
	btn_flight.text = "LAND" if flying else "FLY"
	btn_helmet.text = "CLOSE HELM" if character.stats.helmet_open else "OPEN HELM"
	btn_arc.text = "ARC OFF" if character.stats.arc_reactor_active else "ARC ON"
	btn_assemble.text = "DISASSEMBLE" if character.stats.suit_equipped else "SUIT UP"
	btn_lock.text = "UNLOCK" if character.weapons.has_target_lock else "LOCK"
