class_name LobbyUI
extends Control
## Salon multijoueur coopératif : hébergement, connexion et liste des joueurs en direct.

signal start_hosted_game_requested(slot: String)
signal closed

var _mode: String = "host"
var _title_lbl: Label
var _status_lbl: Label
var _name_lbl: Label
var _name_edit: LineEdit
var _tabs: TabContainer
var _host_port_lbl: Label
var _host_port_spin: SpinBox
var _max_players_lbl: Label
var _max_players_spin: SpinBox
var _btn_host: Button
var _join_addr_lbl: Label
var _join_addr_edit: LineEdit
var _join_port_lbl: Label
var _join_port_spin: SpinBox
var _btn_connect: Button
var _roster_title: Label
var _roster_vbox: VBoxContainer
var _btn_start: Button
var _btn_leave: Button
var _btn_back: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.get_theme()
	_build_ui()
	_refresh_texts()
	_connect_signals()


func _exit_tree() -> void:
	_disconnect_signals()


func _connect_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	bus.locale_changed.connect(_on_locale_changed)
	bus.peer_joined.connect(_on_roster_event)
	bus.peer_left.connect(_on_roster_event)
	bus.peer_reconnected.connect(_on_roster_event)
	bus.latency_updated.connect(_on_latency_updated)
	bus.connection_state_changed.connect(_on_state_changed)
	bus.connection_failed.connect(_on_connection_failed)


func _disconnect_signals() -> void:
	var bus: Node = get_node_or_null("/root/EventBus")
	if bus == null:
		return
	for pair: Array in [
		["locale_changed", _on_locale_changed],
		["peer_joined", _on_roster_event],
		["peer_left", _on_roster_event],
		["peer_reconnected", _on_roster_event],
		["latency_updated", _on_latency_updated],
		["connection_state_changed", _on_state_changed],
		["connection_failed", _on_connection_failed],
	]:
		if bus.is_connected(pair[0], pair[1]):
			bus.disconnect(pair[0], pair[1])


func _build_ui() -> void:
	UIUtils.make_backdrop(self)
	var win: PanelContainer = UIUtils.make_centered_panel(self, Vector2(680, 500), Vector2(0.18, 0.10))
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	win.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_title_label(_title_lbl, 24)
	header.add_child(_title_lbl)

	_btn_back = Button.new()
	UIUtils.wire_button(self, _btn_back, _on_back_pressed)
	header.add_child(_btn_back)

	# Nom du joueur
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	root.add_child(name_row)
	_name_lbl = Label.new()
	_name_lbl.custom_minimum_size = Vector2(180, 0)
	name_row.add_child(_name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text = "Patron"
	_name_edit.max_length = 24
	_name_edit.text_submitted.connect(func(new_text: String) -> void: _apply_player_name(new_text))
	name_row.add_child(_name_edit)

	# Onglets Héberger / Rejoindre
	_tabs = TabContainer.new()
	root.add_child(_tabs)

	var host_tab := VBoxContainer.new()
	host_tab.name = "HostTab"
	host_tab.add_theme_constant_override("separation", 10)
	_tabs.add_child(host_tab)

	var h_port_row := HBoxContainer.new()
	host_tab.add_child(h_port_row)
	_host_port_lbl = Label.new()
	_host_port_lbl.custom_minimum_size = Vector2(180, 0)
	h_port_row.add_child(_host_port_lbl)
	_host_port_spin = SpinBox.new()
	_host_port_spin.min_value = 1024
	_host_port_spin.max_value = 65535
	_host_port_spin.value = GameConstants.DEFAULT_PORT
	h_port_row.add_child(_host_port_spin)

	var h_max_row := HBoxContainer.new()
	host_tab.add_child(h_max_row)
	_max_players_lbl = Label.new()
	_max_players_lbl.custom_minimum_size = Vector2(180, 0)
	h_max_row.add_child(_max_players_lbl)
	_max_players_spin = SpinBox.new()
	_max_players_spin.min_value = 2
	_max_players_spin.max_value = GameConstants.MAX_PLAYERS
	_max_players_spin.value = GameConstants.MAX_PLAYERS
	h_max_row.add_child(_max_players_spin)

	_btn_host = Button.new()
	UITheme.style_primary_button(_btn_host)
	UIUtils.wire_button(self, _btn_host, _on_host_pressed)
	host_tab.add_child(_btn_host)

	var join_tab := VBoxContainer.new()
	join_tab.name = "JoinTab"
	join_tab.add_theme_constant_override("separation", 10)
	_tabs.add_child(join_tab)

	var j_addr_row := HBoxContainer.new()
	join_tab.add_child(j_addr_row)
	_join_addr_lbl = Label.new()
	_join_addr_lbl.custom_minimum_size = Vector2(180, 0)
	j_addr_row.add_child(_join_addr_lbl)
	_join_addr_edit = LineEdit.new()
	_join_addr_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_addr_edit.text = "127.0.0.1"
	j_addr_row.add_child(_join_addr_edit)

	var j_port_row := HBoxContainer.new()
	join_tab.add_child(j_port_row)
	_join_port_lbl = Label.new()
	_join_port_lbl.custom_minimum_size = Vector2(180, 0)
	j_port_row.add_child(_join_port_lbl)
	_join_port_spin = SpinBox.new()
	_join_port_spin.min_value = 1024
	_join_port_spin.max_value = 65535
	_join_port_spin.value = GameConstants.DEFAULT_PORT
	j_port_row.add_child(_join_port_spin)

	_btn_connect = Button.new()
	UITheme.style_primary_button(_btn_connect)
	UIUtils.wire_button(self, _btn_connect, _on_connect_pressed)
	join_tab.add_child(_btn_connect)

	# Statut & Liste des pairs
	_status_lbl = Label.new()
	_status_lbl.add_theme_color_override("font_color", UITheme.COLOR_BRASS_BRIGHT)
	root.add_child(_status_lbl)

	_roster_title = Label.new()
	root.add_child(_roster_title)

	var roster_panel := PanelContainer.new()
	roster_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_panel.add_theme_stylebox_override("panel", UITheme.make_card_style())
	root.add_child(roster_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_panel.add_child(scroll)

	_roster_vbox = VBoxContainer.new()
	_roster_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_roster_vbox)

	# Pied de page
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	footer.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(footer)

	_btn_leave = Button.new()
	UITheme.style_danger_button(_btn_leave)
	UIUtils.wire_button(self, _btn_leave, _on_leave_pressed)
	footer.add_child(_btn_leave)

	_btn_start = Button.new()
	UITheme.style_success_button(_btn_start)
	UIUtils.wire_button(self, _btn_start, _on_start_pressed)
	footer.add_child(_btn_start)


func open_lobby(mode: String = "host") -> void:
	_mode = mode
	_tabs.current_tab = 0 if mode == "host" else 1
	_refresh_texts()
	_refresh_roster()
	show()


func _apply_player_name(pname: String) -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null and net.has_method("set_player_name"):
		net.call("set_player_name", pname)


func _on_host_pressed() -> void:
	_apply_player_name(_name_edit.text)
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net == null:
		return
	var res: Dictionary = net.call("host_game", int(_host_port_spin.value), int(_max_players_spin.value))
	if not res.get("ok", false):
		_status_lbl.text = UIUtils.tr_key(self, "RESULT_" + str(res.get("code", GameConstants.ERR_IO)))
	else:
		_status_lbl.text = "%s (:%d)" % [UIUtils.tr_key(self, "LOBBY_CONNECTED"), int(_host_port_spin.value)]
	_refresh_roster()


func _on_connect_pressed() -> void:
	_apply_player_name(_name_edit.text)
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net == null:
		return
	var res: Dictionary = net.call(
		"join_game", _join_addr_edit.text.strip_edges(), int(_join_port_spin.value), _name_edit.text
	)
	if not res.get("ok", false):
		_status_lbl.text = UIUtils.tr_key(self, "RESULT_" + str(res.get("code", GameConstants.ERR_NOT_CONNECTED)))
	else:
		_status_lbl.text = UIUtils.tr_key(self, "LOBBY_CONNECTING")
	_refresh_roster()


func _on_start_pressed() -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net == null:
		return
	if str(net.call("get_mode")) != "host":
		_on_host_pressed()
		if str(net.call("get_mode")) != "host":
			return
	hide()
	start_hosted_game_requested.emit("")


func _on_leave_pressed() -> void:
	var net: Node = get_node_or_null("/root/NetworkManager")
	if net != null:
		net.call("leave_session", "user")
	_status_lbl.text = UIUtils.tr_key(self, "LOBBY_DISCONNECTED")
	_refresh_roster()


func _on_back_pressed() -> void:
	_on_leave_pressed()
	hide()
	closed.emit()


func _on_roster_event(_peer_id: int, _detail: String) -> void:
	_refresh_roster()


func _on_latency_updated(_peer_id: int, _ms: int) -> void:
	if visible:
		_refresh_roster()


func _on_state_changed(state: String) -> void:
	_status_lbl.text = UIUtils.tr_key(self, "LOBBY_" + state.to_upper())
	_refresh_roster()


func _on_connection_failed(code: String) -> void:
	_status_lbl.text = UIUtils.tr_key(self, "RESULT_" + code)
	_refresh_roster()


func _refresh_roster() -> void:
	UIUtils.clear_children(_roster_vbox)
	var net: Node = get_node_or_null("/root/NetworkManager")
	var players: Array = net.call("get_players") if net != null else []
	var mode: String = str(net.call("get_mode")) if net != null else ""
	var admin_id: int = int(net.call("get_admin_peer_id")) if net != null else 0
	_roster_title.text = UIUtils.tr_key(self, "LOBBY_PLAYERS", {
		"count": players.size(), "max": int(_max_players_spin.value),
	})
	_btn_start.disabled = mode == "client"
	_btn_leave.disabled = mode == ""
	if players.is_empty():
		var lbl := Label.new()
		lbl.text = UIUtils.tr_key(self, "LOBBY_WAITING" if mode == "client" else "LOBBY_DISCONNECTED")
		UITheme.style_subtitle_label(lbl, 14)
		_roster_vbox.add_child(lbl)
		return
	for p: Dictionary in players:
		var row := HBoxContainer.new()
		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tag: String = " [%s]" % UIUtils.tr_key(self, "LOBBY_HOST") if int(p.peer_id) == admin_id else ""
		name_lbl.text = "%s%s" % [str(p.name), tag]
		row.add_child(name_lbl)
		var ping_lbl := Label.new()
		ping_lbl.text = UIUtils.tr_key(self, "LOBBY_LATENCY", {"ms": int(p.latency_ms)})
		UITheme.style_subtitle_label(ping_lbl, 13)
		row.add_child(ping_lbl)
		_roster_vbox.add_child(row)


func _on_locale_changed(_locale: String) -> void:
	_refresh_texts()
	_refresh_roster()


func _refresh_texts() -> void:
	_title_lbl.text = UIUtils.tr_key(self, "LOBBY_TITLE")
	_btn_back.text = UIUtils.tr_key(self, "COMMON_BACK")
	_name_lbl.text = UIUtils.tr_key(self, "LOBBY_PLAYER_NAME")
	_tabs.set_tab_title(0, UIUtils.tr_key(self, "MENU_HOST_GAME"))
	_tabs.set_tab_title(1, UIUtils.tr_key(self, "MENU_JOIN_GAME"))
	_host_port_lbl.text = UIUtils.tr_key(self, "LOBBY_PORT")
	_max_players_lbl.text = UIUtils.tr_key(self, "LOBBY_MAX_PLAYERS")
	_btn_host.text = UIUtils.tr_key(self, "MENU_HOST_GAME")
	_join_addr_lbl.text = UIUtils.tr_key(self, "LOBBY_ADDRESS")
	_join_port_lbl.text = UIUtils.tr_key(self, "LOBBY_PORT")
	_btn_connect.text = UIUtils.tr_key(self, "LOBBY_CONNECT")
	_btn_start.text = UIUtils.tr_key(self, "LOBBY_START")
	_btn_leave.text = UIUtils.tr_key(self, "LOBBY_DISCONNECT")
