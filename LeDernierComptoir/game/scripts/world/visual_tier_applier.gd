class_name VisualTierApplier
extends Node
## The scene owns the meshes. No global groups, so two worlds can coexist.
var _variants: Dictionary[String, Array] = {}
var _tiers: Dictionary[String, int] = {}
var _upgrades: Dictionary[String, bool] = {}
var _reputation := 0.0


func _ready() -> void:
	EventBus.visual_tier_changed.connect(apply_tier)
	EventBus.surface_renovated.connect(apply_surface)
	EventBus.room_unlocked.connect(unlock_room)
	EventBus.upgrade_purchased.connect(_on_upgrade)
	EventBus.reputation_changed.connect(_on_reputation)


func register_variant(element: String, basic: Node3D, improved: Node3D) -> void:
	if not _variants.has(element):
		_variants[element] = []
	_variants[element].append([basic, improved])
	apply_tier(element, _tiers.get(element, 1))


func apply_tier(element_id: String, tier: int) -> void:
	var element := element_id.trim_prefix("visual_tier_")
	if element == "coffee_machine":
		element = "coffee"
	_tiers[element] = tier
	for pair: Array in _variants.get(element, []):
		pair[0].visible = tier < 2
		pair[1].visible = tier >= 2
	if element == "terrace":
		$"../TerraceDeck".visible = tier >= 2
		$"../TerraceExpansion".visible = tier >= 3


func unlock_room(room_id: String) -> void:
	if room_id == GameConstants.ZONE_TERRACE:
		apply_tier("terrace", maxi(2, _tiers.get("terrace", 1)))


func apply_surface(surface_id: String, style_id: String) -> void:
	var style: Dictionary = DataLoader.get_renovation(style_id)
	if style.is_empty():
		return
	var surface: String = style.type
	if surface_id != surface and surface_id != style.get("room_id", ""):
		return
	match surface:
		"lighting":
			for light: OmniLight3D in $"../Lighting/Pendants".get_children():
				light.light_color = Color(style.color)
				light.light_energy = 1.15 if style.is_default else 2.45
			$"../Garland".visible = style.material_hint == "string_lights"
		"room":
			if style.room_id == GameConstants.ZONE_TERRACE:
				apply_tier("terrace", 3)
		"floor", "wall", "facade":
			get_parent().update_surface_material(surface, style)


func _on_upgrade(upgrade_id: String, _peer_id: int) -> void:
	var upgrade: Dictionary = DataLoader.get_upgrade(upgrade_id)
	if upgrade.is_empty():
		return
	_upgrades[upgrade_id] = true
	for key: String in upgrade.effects:
		if key.begins_with("visual_tier_"):
			var element := key.trim_prefix("visual_tier_")
			apply_tier(element, maxi(_tiers.get(element, 1), int(upgrade.effects[key])))
		elif key == "unlock_terrace" and upgrade.effects[key]:
			unlock_room(GameConstants.ZONE_TERRACE)
	_refresh_village()


func _on_reputation(value: float, _delta: float, _reason: String) -> void:
	_reputation = clampf(value / 100.0, 0.0, 1.0)
	_refresh_village()


func _refresh_village() -> void:
	for light: OmniLight3D in $"../Lighting/ShopLights".get_children():
		light.light_energy = 0.2 + _reputation * 2.0 + _upgrades.size() * 0.08
