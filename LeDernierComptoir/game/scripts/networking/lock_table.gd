class_name LockTable
extends RefCounted
## Authoritative locks for actions lasting longer than one command (NETWORKING.md §4).
##
## Commands already run one at a time on the main thread; a lock only stops a
## second player from interfering between two commands. Keys look like
## "customer:cust_42", "item:item_7", "furniture:furn_3", "cell:4,-2" or
## "station:tap_dispenser_1".

const NO_OWNER: int = 0

# key -> {"peer_id": int, "expires_at": float (seconds, see get_now())}
var _locks: Dictionary[String, Dictionary] = {}
var _clock_offset_sec: float = 0.0


## True when the lock is free, expired or already owned by this peer, in which
## case its lifetime starts again.
func try_acquire(key: String, peer_id: int, ttl_sec: float = GameConstants.LOCK_TTL_SEC) -> bool:
	if key.is_empty() or is_locked_by_other(key, peer_id):
		return false
	_locks[key] = {"peer_id": peer_id, "expires_at": get_now() + ttl_sec}
	return true


## Does nothing when the lock belongs to someone else.
func release(key: String, peer_id: int) -> void:
	if get_owner(key) == peer_id:
		_locks.erase(key)


## Returns the number of locks released. Called when a peer disconnects.
func release_all_for_peer(peer_id: int) -> int:
	var released: int = 0
	for key: String in _locks.keys():
		if _locks[key]["peer_id"] == peer_id:
			_locks.erase(key)
			released += 1
	return released


## Peer holding the lock, or NO_OWNER.
func get_owner(key: String) -> int:
	if not _locks.has(key):
		return NO_OWNER
	var expires_at: float = _locks[key]["expires_at"]
	if expires_at <= get_now():
		_locks.erase(key)
		return NO_OWNER
	return _locks[key]["peer_id"]


func is_locked_by_other(key: String, peer_id: int) -> bool:
	var owner_id: int = get_owner(key)
	return owner_id != NO_OWNER and owner_id != peer_id


## Drops every lock expiring at or before now_sec, on the get_now() clock.
func purge_expired(now_sec: float = get_now()) -> int:
	var purged: int = 0
	for key: String in _locks.keys():
		if _locks[key]["expires_at"] <= now_sec:
			_locks.erase(key)
			purged += 1
	return purged


func clear() -> void:
	_locks.clear()


func get_now() -> float:
	return Time.get_ticks_msec() / 1000.0 + _clock_offset_sec


## Read-only summary: key -> {"peer_id": int, "expires_in_sec": float}.
func to_dict() -> Dictionary:
	purge_expired()
	var summary: Dictionary = {}
	for key: String in _locks:
		var expires_at: float = _locks[key]["expires_at"]
		summary[key] = {
			"peer_id": _locks[key]["peer_id"],
			"expires_in_sec": snappedf(expires_at - get_now(), 0.01),
		}
	return summary


# --- Names used by NETWORKING.md §4 -------------------------------------------

func acquire(key: String, peer_id: int, ttl_sec: float = GameConstants.LOCK_TTL_SEC) -> bool:
	return try_acquire(key, peer_id, ttl_sec)


func release_all(peer_id: int) -> void:
	release_all_for_peer(peer_id)


func is_locked_for(key: String, peer_id: int) -> bool:
	return is_locked_by_other(key, peer_id)


## Skips simulated time. Locks already follow the real clock: never call this
## every frame, it would make them expire twice as fast.
func tick(delta: float) -> void:
	_clock_offset_sec += maxf(delta, 0.0)
	purge_expired()
