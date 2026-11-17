#!/usr/bin/env python3
"""Exercise the production outbox query in an isolated SQLite database."""
import json
import sqlite3
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = (root / "WolfGrid/Offline/Repositories/OutboxRepository.swift").read_text()
query = source.split("static func fetchPending(in db: Database, now: String, limit: Int)", 1)[1].split('sql: """', 1)[1].split('"""', 1)[0]
db = sqlite3.connect(":memory:")
db.execute("""CREATE TABLE sync_outbox (
    id TEXT, entity_id TEXT, entity_type TEXT, operation TEXT, payload_json TEXT,
    synced_at TEXT, status TEXT, retry_after TEXT, dependency_key TEXT, created_at TEXT
)""")


def insert(identifier, operation, payload, key=None):
    encoded = payload if isinstance(payload, str) else json.dumps(payload)
    db.execute("INSERT INTO sync_outbox (id, entity_id, entity_type, operation, payload_json, synced_at, status, retry_after, dependency_key, created_at) VALUES (?, ?, 'test', ?, ?, NULL, 'pending', NULL, ?, ?)",
               (identifier, identifier, operation, encoded, key or identifier, identifier))


def pending(limit=50):
    return [row[0] for row in db.execute(query, ("9999", limit))]


target = dict(campaignId="camp", addressId="addr", buildingId="building")
insert("01", "create_manual_address", target)
for index, operation in enumerate([
    "upsert_contact", "upsert_address_capture_metadata", "unlink_address_from_building",
    "delete_address", "move_address", "delete_building", "log_building_touch",
    "record_farm_address_outcome", "link_address_to_building",
]):
    insert(f"1{index}", operation, target)
insert("20", "upsert_contact", dict(addressId="other"))
insert("21", "upsert_address_status", dict(campaignId="other-campaign", addressIds=["addr"]))
insert("22", "upsert_address_status", dict(campaignId="camp", addressIds=["existing", "ADDR"]))
insert("23", "unrelated", "malformed")
insert("24", "upsert_contact", dict(addressId="ADDR"))  # Contact payload has no campaignId.
assert pending() == ["01", "20", "21", "23"]
assert pending(limit=1) == ["01"]
for status in ["conflict", "dead_letter", "failed", "processing", "blocked_upgrade"]:
    db.execute("UPDATE sync_outbox SET status = ? WHERE id = '01'", (status,))
    assert "22" not in pending() and "24" not in pending()
db.execute("UPDATE sync_outbox SET status = 'failed', retry_after = '99999' WHERE id = '01'")
assert pending() == ["20", "21", "23"]
db.execute("UPDATE sync_outbox SET synced_at = 'done' WHERE id = '01'")
assert len(pending()) == 14

# Existing ordering for successive writes to the same entity is retained.
insert("30", "upsert_contact", dict(addressId="other"), key="same-contact")
insert("31", "upsert_contact", dict(addressId="other"), key="same-contact")
assert "30" in pending() and "31" not in pending()
db.execute("UPDATE sync_outbox SET synced_at = 'done' WHERE id = '30'")
assert "31" in pending()
print("PASS: creation dependencies, contacts, multi-home status, removals, retries, malformed payloads, campaign isolation, and existing write order")

# A failed address must not block other homes sharing a farm touch.
db.execute('DELETE FROM sync_outbox')
insert('01', 'create_farm_touch', {'touchId': 'touch'}, key='farm_touch:touch')
insert('02', 'create_manual_address', dict(campaignId='camp', addressId='missing'))
db.execute("UPDATE sync_outbox SET status='dead_letter' WHERE id='02'")
insert('03', 'upsert_address_status', dict(campaignId='camp', addressIds=['missing']), key='farm_touch:touch')
insert('04', 'upsert_address_status', dict(campaignId='camp', addressIds=['existing']), key='farm_touch:touch')
insert('05', 'upsert_address_status', dict(campaignId='camp', addressIds=['EXISTING','other']), key='farm_touch:touch')
assert pending() == ['01'], 'Touch creation must finish first'
db.execute("UPDATE sync_outbox SET synced_at='done' WHERE id='01'")
assert pending() == ['04'], 'Independent home should upload; same-home revisions stay ordered'
db.execute("UPDATE sync_outbox SET status='conflict' WHERE id='04'")
insert('06', 'upsert_address_status', dict(campaignId='camp', addressIds=['independent']), key='farm_touch:touch')
assert pending() == ['06'], 'Conflict must block its own home, not the entire farm'
insert('07', 'upsert_address_status', 'malformed', key='farm_touch:touch')
assert '07' not in pending(), 'Unknown payload must preserve conservative ordering'
print('PASS: farm-touch creation, blocked address isolation, overlapping address revision order, and conflict isolation')

# One-time recovery retries only the repaired building-lookup failure.
migrations = (root / 'WolfGrid/Offline/OfflineMigrations.swift').read_text()
recovery = migrations.split('registerMigration("retry_tiled_manual_address_uploads_v1")', 1)[1].split('sql: """', 1)[1].split('"""', 1)[0]
for column in ['retry_count INTEGER', 'error_message TEXT', 'dead_lettered_at TEXT']:
    db.execute('ALTER TABLE sync_outbox ADD COLUMN ' + column)
db.execute('DELETE FROM sync_outbox')
insert('recover', 'create_manual_address', target)
insert('conflict', 'create_manual_address', target)
insert('other-error', 'create_manual_address', target)
db.execute("UPDATE sync_outbox SET status='dead_letter', error_message='Linked building not found'")
db.execute("UPDATE sync_outbox SET status='conflict' WHERE id='conflict'")
db.execute("UPDATE sync_outbox SET error_message='different error' WHERE id='other-error'")
original = db.execute('SELECT id,payload_json FROM sync_outbox ORDER BY id').fetchall()
db.execute(recovery)
assert db.execute('SELECT id,status FROM sync_outbox ORDER BY id').fetchall() == [('conflict','conflict'),('other-error','dead_letter'),('recover','pending')]
assert db.execute('SELECT id,payload_json FROM sync_outbox ORDER BY id').fetchall() == original
db.execute(recovery)
assert db.execute('SELECT changes()').fetchone()[0] == 0
print('PASS: targeted recovery preserves saved payloads and conflicts and is repeat-safe')
