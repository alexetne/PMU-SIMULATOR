extends Node
## Autoload "LocalizationManager" : langue active et traductions.
##
## Les textes viennent de res://translations/strings.csv, importé par Godot en
## strings.<locale>.translation. Sans ces fichiers, le CSV est lu directement.
## Clés dérivées d'une entrée de données, à partir de sa clé (name_key,
## label_key, text_key, sinon l'identifiant en majuscules) :
##   description -> _DESC, body -> _BODY, role -> _ROLE, result -> _RESULT,
##   catchphrase -> _CATCHPHRASE, relationship_perk -> _PERK, visual_change -> _VISUAL.

const DEFAULT_LOCALE: String = "fr"
const LOCALES: Array[String] = ["fr", "en"]
const TRANSLATION_PATH: String = "res://translations/strings.%s.translation"
const CSV_PATH: String = "res://translations/strings.csv"
const SETTINGS_PATH: String = "user://settings.cfg"
const SETTINGS_SECTION: String = "localization"
const LOG_MODULE: String = "localization"
const BASE_KEY_FIELDS: Array[String] = ["name_key", "label_key", "text_key"]
const FIELD_SUFFIXES: Dictionary[String, String] = {
	"description": "_DESC", "body": "_BODY", "role": "_ROLE", "result": "_RESULT",
	"catchphrase": "_CATCHPHRASE", "relationship_perk": "_PERK", "visual_change": "_VISUAL",
}

var _locale: String = DEFAULT_LOCALE


func _ready() -> void:
	_load_translations()
	var config: ConfigFile = ConfigFile.new()
	var saved: Variant = DEFAULT_LOCALE
	if config.load(SETTINGS_PATH) == OK:
		saved = config.get_value(SETTINGS_SECTION, "locale", DEFAULT_LOCALE)
	_locale = _normalize(str(saved))
	if _locale == "":
		_locale = DEFAULT_LOCALE
	TranslationServer.set_locale(_locale)


## Accepte "fr", "en" ou une variante régionale ("en_GB"). Autre langue : ignorée.
func set_locale(locale: String) -> void:
	var normalized: String = _normalize(locale)
	if normalized == "":
		_log("warn", "Unsupported locale", {"locale": locale})
		return
	_locale = normalized
	TranslationServer.set_locale(normalized)
	_save()
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus != null:
		bus.emit_signal("locale_changed", normalized)


func get_locale() -> String:
	return _locale


func get_available_locales() -> Array[String]:
	return LOCALES.duplicate()


## Traduit une clé et remplace les {arguments}. Une clé inconnue est renvoyée telle quelle.
func translate_key(key: String, args: Dictionary = {}) -> String:
	var text: String = str(TranslationServer.translate(key)) if key != "" else ""
	return text.format(args) if not args.is_empty() else text


## Texte d'une entrée de DataLoader : traduction, sinon <champ>_fr, sinon <champ>.
func localize_entry(entry: Dictionary, field: String = "display_name") -> String:
	var key: String = _get_entry_key(entry, field)
	var text: String = translate_key(key)
	if text != key:
		return text
	var names: Array[String] = [field + "_fr", field]
	if field == "display_name":
		names.append_array(["title_fr", "name"])
	for name_field: String in names:
		if entry.get(name_field) is String and entry[name_field] != "":
			return entry[name_field]
	return key


func _get_entry_key(entry: Dictionary, field: String) -> String:
	if entry.has(field + "_key"):
		return str(entry[field + "_key"])
	var base: String = str(entry.get("id", "")).to_upper()
	for key_field: String in BASE_KEY_FIELDS:
		if entry.has(key_field):
			base = str(entry[key_field])
			break
	return base + FIELD_SUFFIXES.get(field, "") if base != "" else ""


func _normalize(locale: String) -> String:
	var language: String = locale.replace("-", "_").get_slice("_", 0).to_lower()
	return language if language in LOCALES else ""


func _load_translations() -> void:
	var missing: Array[String] = []
	for locale: String in LOCALES:
		var path: String = TRANSLATION_PATH % locale
		var translation: Translation = load(path) as Translation if ResourceLoader.exists(path) else null
		if translation != null:
			# Sans effet si project.godot a déjà chargé la même ressource.
			TranslationServer.add_translation(translation)
		else:
			missing.append(locale)
	if not missing.is_empty():
		_load_csv(missing)


func _load_csv(locales: Array[String]) -> void:
	var file: FileAccess = FileAccess.open(CSV_PATH, FileAccess.READ)
	if file == null:
		_log("error", "No translation available", {"path": CSV_PATH, "locales": locales})
		return
	var header: PackedStringArray = file.get_csv_line()
	var translations: Dictionary[int, Translation] = {}
	for locale: String in locales:
		var column: int = header.find(locale)
		if column > 0:
			translations[column] = Translation.new()
			translations[column].locale = locale
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		for column: int in translations:
			if column < row.size() and row[0] != "" and row[column] != "":
				translations[column].add_message(row[0], row[column])
	for translation: Translation in translations.values():
		TranslationServer.add_translation(translation)


func _save() -> void:
	# GraphicsSettings et AudioManager écrivent aussi dans ce fichier.
	var config: ConfigFile = ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(SETTINGS_SECTION, "locale", _locale)
	var error: Error = config.save(SETTINGS_PATH)
	if error != OK:
		_log("warn", "Cannot save the locale", {"error": error_string(error)})


func _log(level: String, message: String, context: Dictionary = {}) -> void:
	var logger: Node = get_node_or_null("/root/AppLogger")
	if logger != null:
		logger.call(level, LOG_MODULE, message, context)
