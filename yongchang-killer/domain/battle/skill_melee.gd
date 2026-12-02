extends RefCounted

const ASSETS := {
	&"B02": &"slash_06",
	&"B03": &"slash_09", &"B04": &"slash_01", &"B06": &"slash_14",
	&"B08": &"slash_10", &"B11": &"slash_06", &"B13": &"slash_08",
	&"B17": &"slash_12", &"B19": &"slash_12", &"B21": &"slash_01",
	&"B22": &"slash_09", &"B24": &"slash_06", &"B27": &"slash_12",
	&"B31": &"slash_11",
}
const IMPACTS := {
	&"slash_01":0.25, &"slash_02":0.25, &"slash_03":0.10, &"slash_04":0.10,
	&"slash_05":0.10, &"slash_06":0.166667, &"slash_07":0.166667, &"slash_08":0.30,
	&"slash_09":0.30, &"slash_10":0.25, &"slash_11":0.216667, &"slash_12":0.216667,
	&"slash_13":0.233333, &"slash_14":0.233333, &"slash_15":0.10, &"slash_16":0.10,
}
const ORDINARY_FAMILIES := {&"B12":&"slash_06",&"B15":&"slash_01",&"B16":&"slash_10",&"B23":&"slash_14",&"B25":&"slash_09"}

static func ordinary_asset(unit) -> StringName:
	if unit==null:return &""
	if unit.is_enemy():
		return {&"WARRIOR":&"slash_01",&"TANK":&"slash_09",&"ASSASSIN":&"slash_10"}.get(unit.def_id,&"")
	if unit.is_summon():return &""
	return ASSETS.get(unit.card_id,ORDINARY_FAMILIES.get(unit.card_id,&""))

static func asset(unit, active: bool, empowered: bool = false) -> StringName:
	if unit == null or not unit.is_ally() or unit.is_summon() or (not active and not empowered):
		return &""
	return ASSETS.get(unit.card_id, &"")

static func impact(asset: StringName) -> float:
	# Align damage with the leading readable blade, not the final dissipating sparks.
	return float(IMPACTS.get(asset,0.12))
