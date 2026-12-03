// Domain rules for Margaritaville (houseman). Run: node tests/domain.mjs
import strict from 'node:assert/strict';
const assert = Object.assign((v, m) => strict(v, m), strict, { deepEqual: (a, b, m) => strict.deepStrictEqual(JSON.parse(JSON.stringify(a)), b, m) });
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const context = vm.createContext({ Intl, structuredClone, console });
vm.runInContext(readFileSync(new URL('../public/hm-domain.js', import.meta.url), 'utf8') + '\nthis.HM = HM;', context);
const HM = context.HM;
const C = HM.commands, clone = s => structuredClone(s);
let s = HM.emptyState();
const cat = HM.catalog(s);
assert.equal(cat.rooms.length, 186);
for (const id of ['142', '261', '101', '370', '239']) assert(cat.rooms.includes(id), id);
for (const id of ['113', '121', '213', '313', '350', '130', '141', '171', '233', '238', '329', '371']) assert(!cat.rooms.includes(id), id);
assert.deepEqual(cat.zones.map(z => [z.id, z.rooms.length]), [['A1', 27], ['B1', 29], ['A2', 31], ['B2', 32], ['A3', 27], ['B3', 40]]);
assert.deepEqual(['12B', '12', '3', '12A', '101'].sort(HM.compareRooms), ['3', '12', '12A', '12B', '101']);
assert.equal(HM.normalizeRoomId('  171a '), '171A'); assert.equal(HM.normalizeRoomId('x1'), null);
assert.equal(HM.zoneForRoom('171'), 'B1'); assert.equal(HM.zoneForRoom('130'), 'A1'); assert.equal(HM.zoneForRoom('235'), 'A2'); assert.equal(HM.zoneForRoom('401'), 'X');
// People search: prefix from the first significant char, locale, case and diacritics ignored.
const people = [{ id: 'b', name: 'Éloïse' }, { id: 'a', name: 'eloise' }, { id: 'c', name: ' Denise' }, { id: 'd', name: 'Marie-Elo' }];
assert.deepEqual(HM.searchPeople(people, '  ELO').map(p => p.id), ['a', 'b']);
assert.deepEqual(HM.searchPeople(people, 'elo').map(p => p.id).includes('d'), false);
assert.deepEqual(HM.searchPeople(people, '').map(p => p.id), ['c', 'a', 'b', 'd']);
// Catalog edits
let t = C.addCatalogRoom(clone(s), { room: ' 171a ' }, 1); assert(HM.catalog(t).rooms.includes('171A'));
assert.equal(C.addCatalogRoom(clone(t), { room: '171A' }, 2), null);
t = C.removeCatalogRoom(t, { room: '142' }, 3); assert(!HM.catalog(t).rooms.includes('142'));
// Assignment: one room max one cart
s = C.toggleRoom(clone(s), { cart: 1, room: '101', category: 'DO', dueHour: 14 }, 1000);
assert.equal(HM.cartOf(s, '101'), 1); assert.equal(s.rooms['101'].category.v, 'DO'); assert.equal(new Date(s.rooms['101'].dueTime.v).getHours(), 14);
assert.equal(C.toggleRoom(clone(s), { cart: 2, room: '101' }, 1001), null, 'reserved for cart 1');
assert.equal(C.removeCatalogRoom(clone(s), { room: '101' }, 1002), null, 'room in shift cannot be removed');
s = C.setCartCleaner(s, { cart: 1, cleanerId: 'denise' }, 1003);
s = C.toggleRoom(s, { cart: 1, room: '142' }, 1004); s = C.toggleRoom(s, { cart: 2, room: '261' }, 1005);
assert.deepEqual(HM.roomsOfCart(s, 1), ['101', '142']); assert.deepEqual(HM.activeCarts(s), [1, 2]);
// Lock / unlock keeps state
s = C.lock(s, null, 1100); assert(HM.isLocked(s)); s = C.unlock(s, null, 1101); assert(!HM.isLocked(s)); assert.deepEqual(HM.roomsOfCart(s, 1), ['101', '142']);
// Status cycle
s = C.advance(s, { room: '101' }, 2000); assert.equal(HM.statusOf(s, '101'), 'open');
s = C.advance(s, { room: '101' }, 2001); assert.equal(HM.statusOf(s, '101'), 'ready');
assert.equal(C.advance(clone(s), { room: '101' }, 2002), null, 'ready stays ready');
s = C.resetRoom(s, { room: '101' }, 2003); assert.equal(HM.statusOf(s, '101'), 'pending'); assert.equal(s.rooms['101'].category.v, 'DO');
// inProgress compatibility
s.rooms['142'] = { ...HM.blankRoom(), status: { v: 'inProgress', at: 1 } }; s = C.advance(s, { room: '142' }, 2004); assert.equal(HM.statusOf(s, '142'), 'ready');
// Schedule and auto-open once
s = C.schedule(s, { room: '261', at: 5000 }, 3000); assert.equal(HM.statusOf(s, '261'), 'scheduled');
assert.equal(C.processDue(clone(s), null, 4999), null);
s = C.processDue(s, null, 6000); assert.equal(HM.statusOf(s, '261'), 'open'); assert.equal(s.rooms['261'].scheduledAt.v, null);
assert.equal(C.processDue(clone(s), null, 7000), null, 'no second auto-open');
assert.equal(s.events.filter(e => e.kind === 'auto-open').length, 1);
// Manual open from pink clears the schedule
s = C.schedule(s, { room: '142', at: 9000 }, 8000); s = C.advance(s, { room: '142' }, 8001); assert.equal(s.rooms['142'].scheduledAt.v, null); assert.equal(HM.statusOf(s, '142'), 'open');
// VIP separate from status; reset keeps VIP, notes
s = C.setVip(s, { room: '142', value: true }, 8100); s = C.setRoomNote(s, { room: '142', text: 'Звонок' }, 8101);
s = C.resetRoom(s, { room: '142' }, 8102); assert.equal(s.rooms['142'].vip.v, true); assert.equal(s.rooms['142'].note.text, 'Звонок');
// Supplies
s = C.setSupply(s, { cart: 1, supply: 'sheet', count: 7 }, 9000); s = C.setSupply(s, { cart: 1, supply: 'sheet', done: true }, 9001);
assert.deepEqual([s.carts[1].supplies.sheet.count, !!s.carts[1].supplies.sheet.doneAt], [7, true]);
s = C.renameSupply(s, { id: 'sheet', name: 'Простыни большие' }, 9002); assert.equal(s.carts[1].supplies.sheet.count, 7);
assert.equal(HM.supplyTotals(s).sheet, 7);
assert.equal(C.setSupply(clone(s), { cart: 1, supply: 'sheet', count: 7 }, 9003), null);
// Attachments
s = C.addAttachment(s, { attachment: { id: 'att1', kind: 'photo', owner: { type: 'room', id: '142' } } }, 9100); assert.deepEqual(s.rooms['142'].attachments, ['att1']);
s = C.removeAttachment(s, { id: 'att1' }, 9101); assert.deepEqual(s.rooms['142'].attachments, []); assert(!s.attachments.att1);
// Reset shift keeps catalog edits
s = C.addCatalogRoom(s, { room: '171A' }, 9200); s = C.resetShift(s, null, 9300);
assert.deepEqual(HM.activeCarts(s), []); assert(HM.catalog(s).rooms.includes('171A'));
assert(HM.validSnapshot(s)); assert(!HM.validSnapshot({ foo: 1 }));
console.log('PASS domain:', s.events.length, 'events');
