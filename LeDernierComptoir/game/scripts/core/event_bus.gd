extends Node
## Autoload "EventBus": typed notifications between modules. Holds no state.
##
## Signals say that something HAPPENED; they never ask for a mutation (that is
## the role of CommandRouter). Systems emit them on the server when state
## changes, and on clients when the matching delta is applied, so UI, audio and
## visuals behave the same in solo, host, client and headless modes.
## Dictionary payloads are described in ARCHITECTURE.md. Treat them as
## read-only.

@warning_ignore_start("unused_signal")

# region Simulation: clock, day, phases
signal simulation_started(day: int)
signal simulation_stopped(reason: String)
signal simulation_paused_changed(is_paused: bool)
signal clock_ticked(day: int, game_hour: float, day_progress: float)
signal day_started(day: int)
signal day_phase_changed(previous_phase: String, new_phase: String)
signal bar_opened(day: int)
signal bar_closed(day: int)
signal day_ended(day: int, report: Dictionary)
signal day_duration_changed(seconds: float)
# endregion

# region Economy, reputation, cleanliness
signal cash_changed(balance: float, delta: float, reason: String)
signal transaction_recorded(transaction: Dictionary)
signal debt_changed(remaining: float, paid: float)
signal debt_milestone_reached(milestone: float)
signal price_changed(product_id: String, old_price: float, new_price: float)
signal reputation_changed(value: float, delta: float, reason: String)
signal cleanliness_changed(value: float, delta: float)
signal satisfaction_changed(average: float)
signal establishment_value_changed(value: float)
signal funds_warning(balance: float)
# endregion

# region Inventory, crates, spoilage
signal stock_changed(product_id: String, location: String, quantity: int)
signal shelf_restocked(station_id: String, product_id: String, quantity: int)
signal stock_low(product_id: String, quantity: int, threshold: int)
signal stock_depleted(product_id: String, location: String)
signal stock_reserved(reservation_id: String, product_id: String, quantity: int)
signal stock_reservation_released(reservation_id: String)
signal reorder_threshold_changed(product_id: String, threshold: int)
signal stock_spoiled(product_id: String, quantity: int, loss: float)
signal crate_spawned(crate: Dictionary)
signal crate_received(crate_id: String, peer_id: int)
signal world_item_spawned(item: Dictionary)
signal world_item_removed(item_id: String)
# endregion

# region Suppliers and deliveries
signal supplier_order_placed(order: Dictionary)
signal delivery_scheduled(order_id: String, eta_sec: float)
signal delivery_delayed(order_id: String, extra_sec: float)
signal delivery_arrived(order_id: String, crate_ids: Array[String])
signal delivery_completed(order_id: String)
signal discrepancy_reported(order_id: String, refund: float)
# endregion

# region Customers, orders, age check, checkout
signal customer_spawned(customer: Dictionary)
signal customer_state_changed(customer_id: String, previous_state: String, new_state: String)
signal customer_queued(customer_id: String, slot: int)
signal customer_ordered(customer_id: String, order: Dictionary)
signal customer_served(customer_id: String, product_id: String, peer_id: int)
signal customer_satisfaction_changed(customer_id: String, value: float)
signal customer_left(customer_id: String, reason: String, satisfaction: float)
signal age_check_requested(customer_id: String, product_id: String)
signal age_check_resolved(customer_id: String, approved: bool, was_correct: bool)
signal checkout_started(customer_id: String, peer_id: int)
signal checkout_completed(customer_id: String, total: float, tip: float, peer_id: int)
signal checkout_cancelled(customer_id: String)
# endregion

# region Stations, maintenance, breakdowns
signal station_interacted(station_id: String, action: String, peer_id: int)
signal preparation_started(station_id: String, product_id: String, duration_sec: float, peer_id: int)
signal preparation_completed(station_id: String, product_id: String, item_id: String)
signal preparation_cancelled(station_id: String, reason: String)
signal station_condition_changed(station_id: String, condition: float)
signal station_broken_down(station_id: String)
signal repair_started(station_id: String, duration_sec: float, peer_id: int)
signal station_repaired(station_id: String, peer_id: int)
signal spot_dirtied(spot: Dictionary)
signal spot_cleaned(spot_id: String, peer_id: int)
signal compliance_inspected(is_compliant: bool, fine: float)
# endregion

# region Fictional horse races
signal race_scheduled(race: Dictionary)
signal race_started(race_id: String, horse_ids: Array[String])
signal race_progressed(race_id: String, progress: Dictionary)
signal race_finished(race_id: String, ranking: Array[String])
signal virtual_race_ticket_placed(ticket: Dictionary)
signal virtual_race_commission_earned(race_id: String, amount: float)
# endregion

# region Construction, renovations, upgrades
signal furniture_placed(furniture: Dictionary)
signal furniture_moved(furniture_uid: String, cell: Vector2i, rotation: int)
signal furniture_removed(furniture_uid: String, refund: float)
signal surface_renovated(surface_id: String, style_id: String)
signal room_unlocked(room_id: String)
signal upgrade_purchased(upgrade_id: String, peer_id: int)
signal modifiers_changed(modifiers: Dictionary)
signal visual_tier_changed(element_id: String, tier: int)
signal navigation_changed(region: Rect2i)
# endregion

# region Employees
signal employee_hired(employee: Dictionary)
signal employee_fired(employee_id: String, reason: String)
signal employee_state_changed(employee_id: String, previous_state: String, new_state: String)
signal employee_task_started(employee_id: String, task: Dictionary)
signal employee_task_completed(employee_id: String, task: Dictionary)
signal wages_paid(total: float)
# endregion

# region Quests, narrative, relationships, events
signal quest_available(quest_id: String)
signal quest_accepted(quest_id: String)
signal quest_progressed(quest_id: String, objective_id: String, current: int, target: int)
signal quest_completed(quest_id: String, rewards: Dictionary)
signal quest_failed(quest_id: String, reason: String)
signal chapter_started(chapter_id: String)
signal dialogue_started(dialogue_id: String, speaker_id: String, peer_id: int)
signal dialogue_node_changed(dialogue_id: String, node_id: String, peer_id: int)
signal dialogue_ended(dialogue_id: String, peer_id: int)
signal relationship_changed(villager_id: String, value: float, delta: float)
signal letter_unlocked(letter_id: String)
signal letter_read(letter_id: String, peer_id: int)
signal game_event_triggered(event: Dictionary)
signal game_event_resolved(event_id: String, choice_id: String, outcome: Dictionary)
# endregion

# region Networking, commands, snapshots
signal session_started(mode: String)
signal session_ended(reason: String)
signal connection_state_changed(state: String)
signal connection_failed(code: String)
signal peer_joined(peer_id: int, player_name: String)
signal peer_left(peer_id: int, reason: String)
signal peer_reconnected(peer_id: int, player_name: String)
signal admin_changed(peer_id: int)
signal latency_updated(peer_id: int, milliseconds: int)
signal command_completed(request_id: int, cmd_type: String, result: Dictionary)
signal command_rejected(request_id: int, cmd_type: String, code: String)
signal snapshot_requested(peer_id: int)
signal snapshot_applied(revision: int)
signal delta_applied(system_id: String, revision: int)
# endregion

# region Players, interaction, held item
signal player_spawned(peer_id: int)
signal player_despawned(peer_id: int)
signal interaction_focus_changed(target: Dictionary)
signal held_item_changed(peer_id: int, item: Dictionary)
signal build_mode_changed(is_active: bool, furniture_id: String)
# endregion

# region UI (local to each client, never replicated)
signal ui_panel_toggle_requested(panel_id: String)
signal ui_panel_visibility_changed(panel_id: String, is_open: bool)
signal toast_requested(message_key: String, args: Dictionary, severity: String)
signal modal_requested(modal: Dictionary)
signal modal_closed(modal_id: String, choice_id: String)
signal locale_changed(locale: String)
signal sound_requested(sound_id: String, position: Vector3)
# endregion

# region Save and load
signal save_started(slot: String)
signal save_completed(slot: String, path: String)
signal save_failed(slot: String, code: String)
signal load_started(slot: String)
signal load_completed(slot: String, day: int)
signal load_failed(slot: String, code: String)
signal save_migrated(from_version: int, to_version: int)
# endregion

@warning_ignore_restore("unused_signal")
