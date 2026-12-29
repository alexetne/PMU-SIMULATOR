class_name AgeCheckLogic
extends RefCounted

const FIRST_YEAR: int = 2026


static func birth_date(age: int, day: int, rng: RandomNumberGenerator, year: int = FIRST_YEAR) -> String:
	var epoch: int = Time.get_unix_time_from_datetime_dict({"year": year, "month": 1, "day": 1})
	var today: Dictionary = Time.get_date_dict_from_unix_time(epoch + (day - 1) * 86400)
	var month: int = rng.randi_range(1, 12)
	var birthday: int = rng.randi_range(1, [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1])
	var upcoming: bool = month > today.month or (month == today.month and birthday > today.day)
	return "%04d-%02d-%02d" % [today.year - age - int(upcoming), month, birthday]


static func is_minor(age: int, minimum_age: int = 18) -> bool:
	return age < minimum_age


static func evaluate(age: int, approved: bool, rules: Dictionary) -> Dictionary:
	var minor: bool = is_minor(age, int(rules.minimum_age))
	var violation: bool = approved and minor
	var reputation: float = 0.0
	if minor:
		reputation = rules.minor_sale_reputation_penalty if approved else rules.correct_refusal_reputation_bonus
	return {"approved": approved, "was_correct": minor != approved, "violation": violation,
		"reputation": reputation, "satisfaction": rules.wrong_refusal_satisfaction_penalty if not approved and not minor else 0.0}
