# POWER DoLLS 2: combat rules spec

> The rules as OpenPD2's engine (`godot/core`) implements them. The text names the
> project's Python reference implementation (`rules.py`) and the emulator checks behind
> each "Emulated" rule. Those, and the other reverse‑engineering tools, are not part of
> OpenPD2.

Read from `Pd2.exe` (*Plus Dash*, Windows, MSVC 5) and compared with
`TACTICS1.EXE` (*Advanced*, PC‑98, Borland C with overlays). The Python
reference implementation is `tools/rules.py`.

**Confidence levels**
- **Emulated:** the real machine code was run under Unicorn and matched the Python reference over many inputs.
- **Code:** read from the disassembly.
- **Inferred:** a consistent interpretation that the code has not fully confirmed yet.

Addresses are virtual addresses in `Pd2.exe` (image base 0x400000), plus PC‑98
overlay segment and offset (`ovseg N 0xOFS`, resolved with `tools/fbov.py`).

---

## 0. The unit record: Code (fields named from the code, the game messages and the manual)

Each unit is 55 bytes (Pd2.exe DS:0x506C93; PC‑98 DS:0x819, same layout).

**Where the records come from on Windows** (`load_init_npc`, 0x417030, Code; checked against the data):
- **Units:** the table holds 255 units (0–254), and the 64 group records follow it
  directly at DS:0x50A35C. `INIT` (14,780 B) loads at **unit 27** (DS:0x507260): 228
  unit records (units 27–254), then the 64 group records.
  - Units 0–26 are the player's, filled in by the briefing.
  - In the data, units 27–38 are allied support and enemies start at 40.
  - This differs from the PC‑98 reading of `INIT` (254 units + 5 B + 23 groups).
- **Crew table** (64 × 16 B, DS:0x506734): it starts as `Pd2.exe`'s initialised data.
  Crews 37–63 are the computer's pilots, graded by AP and abilities. Over that:
  - the roster goes in crews 0–26;
  - `NPC` goes in crews 27–36.
- **Ammunition:** 96 records (DS:0x50B835 up to the name pointers at 0x50BCB5), not 72.
  Only ids 0–71 have names. The missions' enemy units carry ids up to 92.

The
names below come from three sources:
- the code that reads each field;
- the in‑game messages in `WMES.PCK` that the same code shows;
- the manual's rules chapter (14.3.3, equipment damage).

**Part states** (2 bits each): 0 good (良好), 1 malfunction (不調: no effect yet,
a warning), 2 broken (故障).

| Field | Meaning | Evidence |
|---|---|---|
| +0 bit 0x01 | destroyed | set when condition reaches 0 |
| +0 bits 0x04, 0x08 | both needed for "active" (deployed on the map) | 0x482FD0 |
| +0 bit 0x10 | spotted by the enemy | set by the spotting roll after a hit |
| +0 bit 0x20 | concealed | the 隠蔽 command sets it ("既に隠蔽済みです" = already concealed). Manual: concealment doubles terrain cover |
| +0 bit 0x40 | has made a reaction shot | set on the shooter after opportunity fire |
| +1 bits 0–1 | **head: recon unit (sensor)** | broken: recon range drops to 2 and penetration to its minimum (`recon_range`, 0x450A80 / `recon_penetration` (0x450AF0)). Manual: only the absolute recon range is left. The EMP round targets it |
| +1 bits 2–3, 4–5 | **right / left movement gear** | an airdrop landing failure shows "移動装置損傷！" (movement gear damaged!) and damages one side. Once one is broken, "移動装置が故障しています" and the unit cannot move. Both sides malfunction before either breaks (manual 14.3.3.2) |
| +1 bits 6–7, +2 bits 0–1 | **right / left manipulator (hands)** | each broken hand costs one melee strike (¼ of melee, as the manual says). Both broken: "両腕が故障しているので…" refuses hand weapons, items and magazine swaps, and the unit can no longer carry another |
| +2 bits 2–3 | **torso: fire control unit** | broken: −15 to hit (−35 for missiles). Manual: accuracy drops sharply |
| +2 bits 4–5, 6–7 | PC‑98 only: EMP counter / saved sensor state | §4.5 |
| +4 bits 4–5 | **movement mode**: 0 high‑speed, 1 normal, 2 careful, 3 searching | stored by each movement step and by the search (索敵) command, cleared by an airdrop. The move cost factors ×1 / ×2 / ×3 (§5.2) confirm the order against the manual (14.2). Also sets the evasion AP paid under opportunity fire: 4 / 2 / 1 / 2 |
| +5 bits 0–2 | facing | randomised on landing |
| +9, +10 | x, y | |
| +0xB / +0xC / +0xD | crew index / machine type / condition (HP) | |
| +0xE | **current AP** | `spend_ap` (0x47CC60) spends it (floored at 0); an airdrop refills it to the maximum (0x450690); the carry command needs 8, or 4 with engineering, as the manual says |
| +0xF + 2k | slot k launcher | slots 0–1 shoulders, 2–3 hands (manual: shoulders, hands and pockets give up to 10 weapons) |
| +0x10 + 2k | slot k: pocket index (bits 0–3), state (bits 4–5) | |
| +0x1B + 2p / +0x1C + 2p | pocket p: ammo id / count (bits 0–5, signed), state (bits 6–7) | |
| +0x34 | **carried unit** (0xFF = none) | the carry and release (搬送 / 放棄) commands. A carrying unit is +15 to hit and pays double evasion AP |
| +0x36 | side / status (≥ 3 = enemy) | |

---

## 1. Random numbers: Emulated

Combat does not use the C runtime `rand()`, which serves only new‑game setup and
between‑mission bookkeeping. It uses the game's own generator, **`random(n)`**:

- **Where:** `Pd2.exe` `random` (0x48F800), called from 86 functions. On the PC‑98 the same
  role is played by `0x118:6`.
- **State:** a 16‑bit word (Pd2.exe DS:0x50AD90). Each call:
  1. byte‑swaps the state into `s`;
  2. does 4 × `x = (x << 15) | (x16 >> 1)` on a 32‑bit register to extract a feedback bit;
  3. sets the new state to `rotl16(s, 1) ^ bit`.
  Nothing seeds it: the word is part of the saved block, 1 in both SAVEDATA.ORG, and only
  `random` itself writes it. So a mission starts from the last one's word, and a loaded
  save (a battle's too) gives the same rolls again for the same orders.
- **Result:** `state % n` (0 … n−1).
- **Verification:** the Python port `rules.Random` matches the machine code on
  all 65,536 states × 2 moduli.
- **PC‑98 differs** (TACTICS1 res 13A0:6, state DS:0x4911): the same byte swap, rotations
  and `rotl16(s, 1)`, but the bit mixed in is bit 0 XOR bit 8 of the rotated word
  (`xor al, ah`), where Plus Dash takes bit 8 alone. `rules.Random(pc98=True)`, emulated
  3000 / 3000 (`verify_pc98 random`). So PC‑98 and Plus Dash roll different sequences
  from the same state.

## 2. Experience and levels: Emulated; identical on PC‑98

Each crew member has a 13‑byte experience record (Pd2.exe DS:0x506B34; PC‑98
DS:0x6BA), indexed by crew byte +15. Offsets 0–4 hold experience for AP,
ATTACK, ANTI AIRCRAFT, CLOSE‑COMBAT and DEFENSE.

`grow(ability, amount)`:
1. `exp = min(255, exp + amount)`.
2. If `exp ≥ T[level]`, then `exp = 0` and `level = min(10, level + 1)`.

`T = [75, 86, 98, 112, 128, 146, 167, 191, 218, 250]`. The table is the same in
both versions (Pd2.exe DS:0x50CC4C; TACTICS1 DS:0x5F18, TACTICS2 0x5F06, TACTICS3 0x5E98), and
has an 11th byte, 0: at level 10 every gain puts the counter back to 0. AP has its own table
(DS:0x50CC11; 0x5EDD, 0x5ECB, 0x5E5D, by the AP level: 22 at 20 to 117 at 40) and rises to 40.

Generic NPCs (crew +15 = 0xFF) have no experience record and always count as
level 1.

**A gain counts at once.** The game gives it at the point of the attack where it is won: a level
reached by the first shot is used by the next roll of the same attack, by the next blow of the same
melee. The engine does the same (`Pd2World.grow` → `Debrief.grow_exp`; model `grow_unit`; until
2026‑12‑29 battle gains were only noted, never given). Two cases read past the tables:
- *A pilot without the skill* (level −1) compares with the byte before the table.
- *A unit without a crew* (crew number −1) uses the 16 bytes before the crews, the end of the base's stock:
  its "record" is the stock of round 95 (24 in a new PD2 campaign, 6 in DASH and Advanced), so its gains go to the
  pilot with that record number, and its "levels" are the stocks of rounds 89–93 (24 each), which a level won
  changes. Kept: it is what both versions do. Not looked for in play: whether such a unit ever wins experience there.

**How this was checked** (`tools/verify_grow.py`): the five routines on their own in Pd2.exe and TACTICS1–3, tables
included (`routines 500`, no difference); then the battle checks of `verify_rules.py` / `verify_pc98*.py` (fire, melee, strikes,
reactions, flights, the upkeep, the AI, the strike event ..) with the game's own gains running instead of stubs, each gain
compared with the level and the counter it met. In Godot: 26 fixture suites with the gains given, 11 of 11 planted mistakes
caught, and `tests/experience.gd` in the game's own worlds (both campaigns, the three parts, saved and loaded).

## 3. Melee: Emulated; identical on PC‑98

**Machine melee value** `M(unit)` (`machine_melee_of`, 0x4509E0; PC‑98 0x38:0x499):
- For a PLD (machine byte +26 = 6): machine close‑combat (+6) minus 3 × total
  load. The load is the sum of launcher +7 (signed 5‑bit) over the six fitted
  launchers, plus ammo +6 (low 5 bits) over the twelve pocketed rounds.
- For any other machine: machine +6.

**One exchange**, attacker A against defender B (0x424290; PC‑98 ovseg 8 0x4D6):
```
e   = (M(A)² / M(B)) / 2
c   = A pilot CLOSE-COMBAT (crew +12), +1 if A's pilot is Yao Feilun (name id 1)
sq  = c·|c|
dmg = ( (100−sq)·e/4 + (100+sq)·e/2 + (100+sq)·e/4 ) / 100 / 4      (C integer division)
```
- **Easy‑mode option** (DS:0x551D29 bit 1; PC‑98 DS:0x9B2D bit 1): damage to a
  non‑enemy unit is ÷4, and damage by a non‑enemy unit is ×4. A unit counts as
  "enemy" when its status (unit +54) is ≥ 3.
- **Special case:** if A is an enemy and B's unit +3 nibble is 0xF, then
  `dmg = 100`. The nibble is selected by a global flag (PC‑98: the alert flag
  DS:0x4972).
- **Apply:** `B.condition (unit +13) −= dmg`, floored at 0.
- **Experience:** A's pilot +1 CLOSE‑COMBAT, B's pilot +1 DEFENSE.

Verified by emulating 0x424290: 392 / 392 cases match (PLD types 0–6 against
each other, close‑combat 1/4/7/10, with and without Yao).

**Melee sequence** (0x424490, one strike 0x425170; `rules.melee` / `melee_strike`;
PC‑98 ovseg 8 0x77A, emulated too: §6.4 "The melee"): Emulated 299 / 299, with the windows
stubbed and the experience recorded. 0x4235B0 / 0x424290 are a second copy of the same code.
1. **Melee weapon:** the attacker's first pocket holding a warhead‑11 round (stun pod
   etc.) that is not broken and has rounds.
   - An enemy attacker always uses it. A player attacker is asked first (message
     0x1A7).
   - If used, the defender gets 3 strikes instead of 4, and one round is spent.
   - If the pocket is then empty it is cleared, whether or not the weapon was used.
2. **Strikes:** the attacker gets 4 (3 with the right manipulator broken), −1 with the
   left one broken. The defender gets its 4 or 3, −1 per broken manipulator. If Yao
   attacks and the defender has strikes, `random(100) < 40` takes one more.
3. **First strike:** the attacker strikes once. If the defender is destroyed, the
   result is 0.
4. **Rounds:** up to 3 while both stand. `random(100) < 50`: the attacker strikes
   first and the defender replies; otherwise the other way round. A side with no
   strikes left does not strike, but its count still goes down. The count then goes
   negative and that side strikes again on later turns (a quirk).
5. **Final strike:** if both still stand and the defender has strikes left, it
   strikes once more.
6. **Result:** 0 defender destroyed, 1 both stand, 2 attacker destroyed, 3 both.
   - The winner's pilot gets +4 CLOSE‑COMBAT and the loser's +2 DEFENSE; for 3, both.
   - The winner's crew gets a kill credit (§4.4).
   - Result 2 credits the defender's crew with the defender itself as the victim (a quirk).

**One strike** (`melee_strike`, 0x425170): the exchange formula above, with two differences:
- the final ÷4 is an arithmetic shift for any sign;
- in easy mode the damage to a player unit is `d >> 4`, taken from the undivided `d`.

An enemy defender whose order nibble is 0xF takes 100. Each strike gives +1
CLOSE‑COMBAT to the striker and +1 DEFENSE to the target.

**The melee window** (0x424AC0 opens it, 0x424B50 draws it; TACTICS3 ovseg 8 0x0 / 0x24, the
same; `rules.melee_window` / `melee_redraw` / `melee_bar_length` through `melee(win=…)`,
`Melee.window` / `redraw` through `Melee.melee`'s ui; drawn by `battle.melee_ui`). Display
only. Emulated whole inside the melee: Plus Dash `verify_rules meleewin` 199 / 0 (Win32
calls stubbed), TACTICS3 `verify_pc98_p3 meleewin` 246 / 0; fixtures `melee` and
`adv_start` "melee" (the events in their log); planted bugs 10 / 10.
- *The window*: 30 × 11 text cells, framed; Plus Dash centres it in the main window,
  TACTICS3 puts it at (0x18, 0x14). It opens before the weapon's question (0x1A7).
- *Its first drawing*: the attacker's line ("攻撃側:" and, for a status below 3, the crew's
  given and family names, name id 1 without a crew), its machine's name, "白兵戦能力" (the
  melee value, a byte) and "白兵戦補正" (the crew's close combat, crew +0xC signed); "HP:"
  on rows 4 and 6; then the defender's close combat, melee value, machine and "防御側:" line.
  The bars: frames (0x20, 0x48)–(0xE8, 0x57) and (0x20, 0x68)–(0xE8, 0x77) in colour 4, then
  each bar from x 0x20, **condition × 100 / max × 200 / 100** long (max the machine's +2), at
  most 200, in colour 0xD. TACTICS3 computes it in 16 bits: past 32767 it wraps, so a
  condition of 164 or more (every machine's max is 100) draws a short or empty bar; Plus
  Dash's is 32-bit.
- *Each strike* (after the damage, before the experience): the struck unit's bar is erased
  one pixel column at a time, from its length before to its length now (colour 4), then a
  wait: Plus Dash 500 ms, TACTICS3 5AC:8E5(0x1E, 1), 30 vertical syncs (about 0.53 s; the
  vsync interrupt's countdown DS:0x8334, an input ends it). In the 100 path (an enemy
  defender with order nibble 0xF) the "before" is never set: Plus Dash passes the pointer to
  the striker's record (0x506C93 + 55 × striker: scaled, it clamps to 0 or 200), TACTICS3 a
  local never written (play-safe P19).
- *The end*: the window closes; then Plus Dash's ui_window_wait / TACTICS3's 5AC:7D9 (until
  both mouse buttons are up), except after a first strike that destroys the defender. A
  machine with max 0 would stop TACTICS3 ("error", exit) and end Plus Dash's melee with a
  message: no machine has it (a guard: an empty bar).
- The texts are the same bytes in Pd2.exe (0x513EEC–0x513F48) and TACTICS1–3 (TACTICS3
  DS:0x8DD0–0x8E1F; part 1 0x96 later, part 2 8 earlier), so both share exe.csv.

## 4. Ranged fire: Emulated; identical on PC‑98 except a movement‑mode quirk and the EMP round

**How this was checked:** `tools/verify_rules.py` builds random game states
(units, crew, map layers, terrain block, RNG state). It runs each one through the
game's own functions and through `rules.py`, then compares results, unit bytes
and the RNG state afterwards. Every case matches:
- hit chance 0x415B50: about 16,000 cases;
- damage 0x413A90: about 18,000;
- interception 0x4149F0: 10,000;
- applying a hit 0x413D90: 10,000.

**Final weapon stats** (getters `gnd_attack_of` (0x450940) / `aa_attack_of` (0x4509B0) / `range_of` (0x4508D0); PC‑98 the
same): attack = ammo base + launcher bonus, and range likewise. They reproduce
the Data Book exactly.

**Fire resolution** (`fire_resolution`, 0x415150(area, s, slot, mode, x, y), `rules.fire_resolution`;
PC‑98 ovseg 5 0x1781, same structure): Emulated with the AI fire command below.

**Before the hexes:**
- **Reveal:** the shooter is revealed if its hex is in the other side's view.
- **Experience** (jump table 0x415B04 / 0x415B18): modes 0, 1 and 5 grow ATTACK
  +1, and 6 and 10 grow ANTI AIRCRAFT +1, whatever happens.
- **Shots counter:** the crew's shots counter goes up (see the combat record
  below).
- **Mode with bit 0x80:** the mode is `arg − 0x80` and move = 0. Otherwise
  move = −1, except in modes 5 and 10, where it is the shooter's movement mode.

**Then, for each hex of the area** (skipped if 30+ levels above the shooter):
1. **Smoke** (warhead 8): sets F‑layer bit 0 there. Nothing else happens.
2. **A unit there:**
   - *Valid targets:* direct fire (launcher kind 0) only hits spotted units of
     the other side. AA modes only hit aircraft; the other modes only hit
     ground units.
   - *Interception:* missiles not fired in reaction go through interception
     first (§4.4).
   - *Hit roll:* the roll (§4.2) is **always made**, even after an
     interception, so it moves the random stream.
   - *Miss:* a shot‑down or decoyed missile, or a missed roll, gives the
     target's crew +1 DEFENSE.
   - *Hit:*
     1. The crew's hits counter goes up.
     2. Damage is rolled (§4.3, 0x413A90), and experience grows by mode
        (0x415B24: ATTACK for 0, 1, 5; ANTI AIRCRAFT for 6, 10).
     3. If the target would die, the shooter's crew gets a kill credit by the
        target's machine category (`_kill_credit`, 0x480B10).
     4. The hit is applied (§4.5, 0x413D90). A destroyed target is removed
        at once (`destroy`, 0x480140). The shooter, if it hit itself, is removed after
        the loop.
3. **An empty hex,** DASH campaign only (campaign flag 0; always on PC‑98):
   warhead 13 lays a mine of the shooter's side (F‑layer bit 7 enemy, bit 6
   player). If one is already there it is set off instead (next step).
4. **Mines,** DASH campaign only: after a miss, a decoy or an empty hex, a shot
   with warhead below 3 or 13 sets off a mine on the hex. The blast hits a
   ground unit there (unowned ammo 12, mode 4).

**The AI fire command** (0x415D50(u, slot, x, y), `rules.ai_fire`): Emulated
2812 / 2812. Area, interception, smoke and mines all occur; the shot‑down
path only once.
1. **Mode:** an aircraft on the hex means mode 6 with radius 0. Otherwise it is
   mode 0 with the launcher's blast radius.
2. **Area** (`fire_area`, 0x47DFC0): (x, y) first, then the rest of the blast area (§5.8)
   shuffled with `random()`. An area of 2 hexes or fewer is just (x, y).
3. **Resolve, then pay:** run the resolution, pay the launcher's AP and use a
   round.
4. **Return fire:** a spotted shooter that has not reacted draws reaction fire.

**Combat record** (DS:0x506B39, 26 × 13 B, indexed by crew +15):
- +0 to +3: kills by target category (0: category 0; 1: 6; 2: 1, 7, 8;
  3: aircraft and others);
- +4: shots (16‑bit);
- +6: hits (16‑bit).

All counters saturate.

**Warhead types** (ammo +8 low nibble; PC‑98 ammo +7 bits 2–5), from the round
names: 7 = guided missile warheads (ATM / SAM), 11 = stun pod (melee pocket
weapon), 12 = decoy (DM1 / DM2), 13 = mines and high explosive. PC‑98 only:
14 = passive sensor (L200E), 15 = `.80W800` 電障弾 (electronic disruption round).

**Reaction fire and the 0x80 bit** (`reaction_shot`, 0x4731F0; see §5.4):
- **Reaction against a move** (trigger flag 0): a plain reaction shot (mode 5,
  or 10 against aircraft). Afterwards the moving target pays its evasion AP: 4 / 2
  / 1 / 2 by its movement mode, doubled while carrying.
- **Other triggers** (flag 1, return fire at a unit that just fired; flag 10,
  the other move routines): the mode argument carries bit 0x80. The mode is then
  `arg − 0x80`, and **move** = unit +4 bits 4–5 *of the shooter*, so the
  shooter's movement mode sets the evasion term, and no evasion AP is spent.

For normal fire, move = −1. Both versions behave the same way.

### 4.1 Common helpers

| Helper | Address | Definition |
|---|---|---|
| Hex distance | `hexdist` (0x47D8C0) | Offset‑row hex distance (`rules.hexdist`); the row parity of the *shooter* matters |
| Active | `active` (0x482FD0) | On the map (`0 < x < 71 − (y & 1)`, `0 < y < 71`), flags & 8, condition ≠ 0, not flags & 1, flags & 4 |
| Class | 0x4538A0 | Machine +0 low nibble → `[0,1,2,2,2,2,1,1,1,3,2,2,2,2,2,2]`; class ≥ 2 is airborne |
| Armour type | `armour` (0x47C900) | Machine +0 high nibble (0–4) |
| Warhead | `warhead` (0x47C690) | Ammo +8 low nibble. The round in slot *k* is `unit[0x1B + 2·(unit[0x10 + 2k] & 15)]`; the launcher is `unit[0xF + 2k]` |
| Skill curve | `skill_table` (0x412EF0) | `f(a) = a(a+1)` (kind 0) or `a(a+1)/2` (kind 1), keeping the sign |
| Terrain cover | 0x47CD20 | `S[608 + 16·(5 + class) + S[tile]]`, where tile = the T layer at the unit |

### 4.2 Hit chance (0x415B50)

```
ace(x)   = crew name id of x ∈ {0 Hardy, 4 Fan, 6 Alice, 7 Selma}
base     = max(0, (45 if mode == 1 else 0) + 20·ace(shooter) − 20·ace(target))
total    = accuracy + base + fire control + skill + height + evasion − cover − defense − range
eff      = EFFECTIVENESS[armour(target)][warhead]
eff 1    → never hits (no roll)
eff 2    → hits on random(100) < 98 (one roll)
otherwise: chance = clamp(total·10 / eff, 15, 98)
           r = random(100)
           an ace shooter hits outright on a second random(100) < 30
           hit if r < chance
```
All divisions are C integer divisions (they truncate toward zero). AA modes are
6 and 10; an "air target" has class ≥ 2.

| Term | Function | Value |
|---|---|---|
| accuracy | 0x413090 | Launcher AA accuracy (+5) for AA modes or air targets, else ground accuracy (+2) |
| fire control | 0x413050 | Shooter's fire control unit (+2 bits 2–3) broken: −15 (−35 for missiles); else 0 |
| skill | 0x412FF0 | `f(crew ATTACK)`, or `f(crew ANTI AIRCRAFT)` for AA modes; 0 with warhead 7 |
| height | 0x413380 | `H(shooter) − H(target)`: ≤ −2 → −10, −1 → −5, 0 → 0, 1 → +5, ≥ 2 → +10. 0 for AA modes, air or inactive targets, or warhead 7 |
| evasion | 0x4132F0 | See the evasion rule below the table |
| cover | 0x412E60 | Terrain cover of the target's tile for its class. If the target is concealed (flags bit 0x20): `2·cover + 7·(F & 1)`. 0 for AA modes, air or inactive targets |
| defense | 0x4130F0 | Target crew `DEFENSE·(DEFENSE+1)/2` |
| range | 0x413250 | `max(0, 10·(dist − 3) / weapon range)` if dist > 0 and the shooter is active; 0 with warhead 7. A range‑0 weapon divides by zero (the game crashes too) |

**Evasion rule:**
- `m` = 15 if the target is carrying a unit (+0x34 ≠ 0xFF), else 0.
- Move −1 (normal fire): the term is `m`.
- Move 0, 1, 2: the evasion cost is 4, 2 or 1 AP, doubled if carrying.
  - If the target's current AP (+0xE) ≥ the cost, it can dodge: the term is 0.
  - Otherwise it is `m` + 50 (move 0), + 20 (move 1) or + 5 (move 2).
- Move 3 (searching) has no cost of its own here and uses a unit index instead (the quirk in §6); its bonus is `m` + 5.

Guided missiles (warhead 7) ignore the fire control, skill, height and range terms.

**Effectiveness** (0x412840; PC‑98 ovseg 5 0x132, table DS:0x8B1C): armour type
× warhead.
- Plus Dash has a second table, selected by the campaign flag DS:0x554B10 = 1 (the
  PD2 campaign: see §5.7). It differs only at warhead 13, where armours 0–2
  get 2 instead of 7.
- PC‑98 has only the first table.
```
warhead:  0  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15
armour 0  7  7  7 20 10 10 40 10  1  1  1  1  1  7  1 10
armour 1  2  2  2 10  7  7 10  7  1  1  1  1  1  7  1 10
armour 2  2  2  2 10  7  7 10  7  1  1  1  1  1  7  1 10
armour 3  1  1  1 10 10 10 10 10  1  1  1  1  1  1  1 10
armour 4  1  1  1 10 10 10 40 10  1  1  1  1  1  1  1 10
```

### 4.3 Damage (0x413A90)

Arguments: shooter, slot, target and mode. A shooter of −1 means no shooting
unit (e.g. scripted fire); the slot is then an ammo id and the warhead counts
as 13.

```
class   = DAMAGE_CLASS[armour(target)][warhead]                     (0x413650)
A       = attack power                                              (attack_power, 0x413540)
          ground (mode 9, or not an AA mode and target class ≤ 1, or no shooter):
              launcher +3 + ammo +1;  mode 3: crew ATTACK + ammo +1;  mode 4: ammo +1
          air:  launcher +6 + ammo +2;  mode 3: crew ANTI AIRCRAFT/2 + ammo +2;  mode 4: ammo +2
if A == 0: no damage
D       = target machine +4 (ground armour), or +5 if the shooter is airborne
cd      = target crew DEFENSE
class 200 ("soft target"):
    div = (cover' + 10) / 10   if the target is active, else 1      (cover_divisor, 0x413490)
          cover' = terrain cover (×2 if concealed) + 7·(F & 1)
    n   = ((A − cd) / div) · (100 − D) / 100
    dmg = (random(n) + random(n) + random(n)) / 2
other classes (0, 20, 50, 100, 201):
    if class 201 and no shooter: A = A / 2
    v      = (A − cd) · (100 − D) · class / 10000
    spread = clamp(v / 4, 2, 10)
    dmg    = max(1, v − spread/2 + 1 + random(spread))
then, by the target's condition (unit +13) before the hit:
    < 11:  enemy ×2,   player ÷2
    < 21:  enemy ×3/2, player ×8/10
easy mode (DS:0x551D29 bit 1): player units take dmg >> 4
dmg is at least 1
```
"Enemy" means unit status (+54) ≥ 3. Each roll keeps only the low 16 bits of the
generator's result; as in the game, a negative `n` wraps to 16 bits.

**Damage class** (PC‑98 table DS:0x8B96, identical for warheads 0–13):
```
warhead:   0   1   2   3   4   5   6   7  8  9 10 11 12  13
armour 0 200 200 200 100 100 100  50 100  0  0  0  0  0 200
armour 1 200 200 200  20  20 100 201 201  0  0  0  0  0 201
armour 2 200 200 200 201 100 201 201 201  0  0  0  0  0 200
armour 3   0   0   0 100 100 100 100 100  0  0  0  0  0   0
armour 4   0   0   0 100 100 100 100 201  0  0  0  0  0   0
```
Warheads 8–12 (class 0) do no fire damage. With no shooting unit the warhead
counts as 13, so mines use the row for 13.

### 4.4 Missile interception (0x4149F0)

Arguments: shooter, slot, target. Checked by emulation over 10,000 random cases,
with the UI calls (prompt, weapon picker, animation) stubbed. All outcomes
occurred: shot down, decoyed and not stopped.

**1. Shoot it down.** Only a target of class 0 can do this.
- **Candidates:** weapon slots 0–3. A slot is excluded if:
  - it has no launcher, or the slot is broken (state 2);
  - its launcher kind is 2 or 3;
  - its pocket is empty, or its round has no AA attack.
  The hand slots 2–3 are also lost when both manipulators are broken.
- **Choice:** score = round AA attack + launcher kind. The first slot with the
  highest score wins. Computer units (status 3+) fire it automatically. A player
  unit is asked "intercept the missile?" (message 0x1E5, with the pilot's given and
  family names and the machine's name), then the weapon picker opens in mode 7 until
  it returns a slot 0–3 or a cancel (−2: no interception). Declining is −2 too.
- **Firing:** one round is spent. `sq = (crew ANTI AIRCRAFT)²` (the code takes
  `abs()` of the square, so the sign is lost). Two percentages:
  - `track = clamp(launcher AA accuracy + sq, 15, 100)`;
  - `kill = clamp(final AA attack + sq, 15, 100)`, where final AA attack = launcher +6 + round +2.
- **Ace target:** if `random(100) < 50`, both percentages get +30 (after the clamp, so they can pass 100).
- **Roll:** shot down if `random(100) < track` **and** `random(100) < kill`.
  The second roll happens only if the first succeeds. The target's pilot gets
  +1 ANTI AIRCRAFT experience.

**2. Decoy.** If the missile was not shot down, the target uses a decoy if it has
one, of any class. A decoy is a pocket with a warhead‑12 round, rounds left, and
state ≠ 2; the last such pocket is used. There is no roll: the missile is
decoyed. One round is spent, and an emptied pocket's ammo id is set to 0xFF.

**Result:** 2 = shot down, 0 = decoyed, 1 = not stopped (the normal hit roll follows).

### 4.5 Applying a hit (0x413D90)

Arguments: target, damage, shooter, slot. The shooter is −1 for no shooting unit;
with slot 12 this is a mine blast. Checked by emulation over 10,000 random cases.

1. **Destroyed:** if condition ≤ damage, condition = 0 and flags |= 1. The game
   then runs its destruction handler (`destroy`, 0x480140). Otherwise:
2. **Mine blast** (target class ≤ 1, no shooter, slot 12): the **movement gear**
   is damaged (below).
3. **Spotting:** if the unit is not yet spotted (flags bit 0x10 clear), compute
   `hide = (cover + 10) × (2 if concealed) × (2 if the pilot has the concealment skill, crew +8 bit 3) + (30 if F & 1)`.
   The unit is spotted (flags |= 0x10) if `random(70) ≥ hide`.
4. **Condition** −= damage.
5. **Critical check:**
   - Damage ≤ 10 causes part damage only on `random(100) ≥ 100 − damage`, i.e. damage %.
   - Easy mode: player units never take part damage.
   - **Count:** 1 critical. If the damage class is not 200, it is 3 on `random(100) < 10`, or, for an ace shooter, on a further `random(100) < 60`.
   - An **ace target** ignores all of it on `random(100) < 20`.
6. **Each critical:** `k = random(13)`. A "step" takes a part from 0 → 1
   (always), or 1 → 2 on `random(100) < 50`; a part at 2 stays at 2.

| k | Part stepped | Condition |
|---|---|---|
| 0 | sensor (head; unit +1 bits 0–1) | — |
| 1 | movement gear (unit +1 bits 2–3 / 4–5) | class ≠ 3 |
| 2–5 | weapon slot k−2 state (slot byte bits 4–5) | class ≠ 3, the slot has a launcher |
| 6–9 | pocket k−6 state (pocket count byte bits 6–7) | the pocket holds a round |
| 10 | right manipulator (unit +1 bits 6–7) | class 0 |
| 11 | left manipulator (unit +2 bits 0–1) | class 0 |
| 12 | fire control unit (torso; unit +2 bits 2–3) | — |

**Movement gear** (`damage_pair`, 0x414310): if either side is already broken, nothing happens.
Otherwise the less damaged side is stepped; when both are equal, `random(2)` picks one.
Melee strikes and interception slots 2–3 depend on the same part bytes. They
look like arms, legs and sensors, but the names are still inferred.

**PC‑98 only, EMP round (warhead 15):** before the mine check, a hit from it does three things:
- breaks the sensor (unit +1 bits 0–1 = 2);
- saves the old value in unit +2 bits 6–7, if +2 bits 4–5 was 0;
- sets +2 bits 4–5 to 3.

The counter runs down in `emp_countdown` (PC‑98 ovseg 2 0x2A53), which the turn loop (res
0x14852) calls right after the end‑of‑phase upkeep (ovseg 2 0xACC) and ovseg 2 0x9FE. For
each of the 254 units with +2 bits 4–5 non‑zero, it subtracts 1. When that reaches 0, it
copies +2 bits 6–7 back to +1 bits 0–1 and clears bits 6–7. So the sensor stays broken
for three passes and then returns to its state before the hit.

`apply_hit(..., pc98=True)` and `emp_countdown` model this. Emulated against PC‑98
(`verify_pc98.py`): the whole hit application (ovseg 5 0xD88) 300 / 300 and the
countdown 300 / 300. In the hit application, the PC‑98 code also runs the unit's
destruction itself (res 7DC:2EE0, skipped when a unit hits itself), where Plus Dash leaves
it to the caller, and its easy flag is DS:0x9B2D bit 1.

**The player's fire command** (`cmd_fire`, 0x425AF0, behind the menu's normal / aimed /
anti‑air fire; `rules.fire_target_map` / `fire_check` / `player_fire`): Emulated 51 / 51
whole commands with the UI scripted, and the target map 60 / 60 on its own.
1. **Weapon:** the picker offers slots 0–3; choices 4+ are its magazine swaps (they pay
   their AP and never fire). A hand weapon (slot 2–3) with both manipulators broken is
   refused (message 0x1A8).
2. **Target map** (0x4118C0): an aircraft counts 6 levels higher while it is built.
   - **Direct fire:** the search map of the weapon's range with penetration 1.
   - **Indirect fire:** the spiral of the range, every hex with a clear arc.
   - **Missiles:** hexes on that spiral less than 30 levels above the shooter and more
     than 5 hexes away, holding a spotted unit of the other side, with a clear arc.
     Armour type 4 counts only in mode 6, and mode 6 only at armour type 4.

   Only hexes of this map can be clicked.

   Then, with option 0x2000 (範囲内表), the question 0x1EE in a message box (asked even
   without a map). Its yes shows, before each click, the list of the spotted enemies on the
   marked hexes (0x4E9AC0). The list opens only when a marked hex holds a unit; with units
   but none of them a spotted enemy it prints 0x1EF instead.

   Each pass of the target loop marks the map's hexes first (`move_destinations(map, 0)`,
   0x47CED0: every cell that is not 0xFF). **With nothing marked** the command prints 0x1EF
   (a message line) and goes back to the weapon picker without a click
   (`rules.fire_no_target`; Emulated with the whole command: 44 / 44 empty maps at seeds 1 and 9). Without a map (an unknown
   launcher kind, a one-hex window) it goes back to the picker at once.
3. **Decision** for the clicked hex. Its unit counts as none if it is an unspotted enemy.
   - **Direct fire:**
     - a smoke round fires at any hex;
     - no unit or a friend: refused (0x1A9);
     - an enemy on the ground fires;
     - in mode 6, any enemy of armour type 4 fires; any other enemy is refused (0x1AB);
     - an airborne enemy outside mode 6 is refused (0x1AA for armour type 4, no message
       otherwise).
   - **Indirect fire:** always asks first (0x1AC if the target is within the blast
     radius, else 0x1AD with the AP).
   - **Missiles:** ask first for an enemy on the ground, or any enemy in mode 6 (0x1AD);
     otherwise refused (0x1A9).
4. **Shot:**
   - the fire area around the hex: blast radius 0 in modes 6 / 7 / 10, else the
     launcher's;
   - the fire resolution;
   - the launcher's AP (doubled for aimed fire) and one round;
   - if the shooter is spotted and has not reacted, the other side's return fire: the
     reaction candidates shoot by the computer's rule (flag 1).
5. The command repeats on the same weapon while the AP, the rounds and the unit last.

**The player's move command** (unit menu entries 0–2: normal speed, high speed,
careful; `unit_command_menu` 0x4EE8D0; `rules.move_refusal` / `can_move` /
`move_destinations` / `move_click` / `player_move`). Emulated whole, menu included,
with every answer scripted: 499 / 499 matching.
1. **Refused:** both manipulators broken while carrying a unit (0x1DA); movement gear
   broken, +1 bits 2–3 at 2 or bits 4–5 at 2 (0x1DB).
2. **Marked hexes** (0x47CED0): every reachable hex of the move map. For machines other
   than wheeled / tracked (category 2–5) a hex held by a unit of the same side is left
   out, the unit's own hex too; helicopters and machine 12 count as "other". With no
   marked hex the command does nothing. Only marked hexes take a click.
3. **The click:**
   - **An adjacent hex**, with a height step below 2 (any step for class 2+ machines):
     a plain step (`ai_walk`) when it is empty, its unit is not spotted, or the mover
     flies (class 3). A spotted unit there: "melee?" (0x1E4, with the hex's AP), then
     the melee. **Results:** 0 the defender is removed and the mover steps in; 1 the
     mover pays the hex's AP; 2 the mover is removed; 3 both.
   - **Any other hex:** "move here?" (0x1DC, with the hex's AP), then the path
     (`ai_path`). A spotted unit on the hex: nothing happens.
4. The command asks for the next click while the unit has AP, is not destroyed and its
   movement gear holds (0x47D780). A right click ends it.

**Mines in the player's phase** (phase flag DS:0x50DDC8 = 0; `step_mine_found` 0x4756A0,
`rules.step_mine_found`). In careful mode a mine of the other side is found:
- **On a single step:** "mine found" (0x1A6), then:
  - with more than 3 AP and the engineering skill (crew +8 bit 1): "clear it?" (0x1A3).
    Yes: 4 AP, the mine is gone, result 2;
  - otherwise, or on no: "destroy it by shooting?" (0x1A4). Yes opens the weapon picker
    (mode 3). The chosen slot pays its launcher's AP and one round; the mine is
    destroyed (0x1A5), result 2;
  - no (or cancel): the mine stays, result 0, and the unit stands on it unharmed.
- **On a path** (with 4+ AP and the skill): "clear it?" (0x1C9). Yes: 4 AP, the mine is
  gone and the walk **stops** (result 1). No: the unit walks on over it.
- **Outside the player's phase** the mine is cleared without asking (result 2). Emulated
  for player movers in the player's phase: 988 / 988 steps matching.

**The player's search, conceal, carry and release** (unit menu entries 8, 9 and 10;
`rules.player_search` / `conceal_check` / `carry_candidates` / `player_carry` /
`release_candidates` / `player_release`). Emulated whole with their prompts answered:
search 306, conceal 290, carry 282 and release 322, all matching.
- **Search** (`cmd_search`, 0x426B10 → `step_search` (0x47F950) in mode 8):
  - **Cost:** 8 AP, 4 with the recon skill; with less the command refuses.
  - **Area:** the unit's own search map, shown with "search here?" (0x1C8). An aircraft
    counts 6 levels higher meanwhile.
  - **On yes:** the area goes into the side's view, and the other side's units in it are
    spotted (as `spot_in_map`, mode 8). The unit pays the AP and its movement mode
    becomes "searching". A window shows each enemy found.
- **Conceal** (`cmd_conceal`, 0x426C00): the AI's rule (`ai_conceal`: 6 AP, 3 with
  crew +8 bit 3), after a prompt showing the cover (0x1B0). Already concealed: 0x1AF.
- **Carry** (entry 10 when the unit carries nobody; `cmd_carry`, 0x427150):
  - **Refused:** both manipulators broken (0x1DD); short of 8 AP (4 with the
    engineering skill); an aircraft (0x212); no candidate (0x1B3).
  - **Candidates:** a neighbouring player PLD (class 0, status 0) at most one level up
    or down. A candidate that carries a unit itself is refused (0x1B4).
  - **On confirmation** (0x1B5): the carrier's +0x34 = the unit, which leaves the map
    (x = y = −1, its hex cleared). The carrier pays the AP.
- **Release** (entry 10 when carrying; `cmd_release`, 0x426D70):
  - **Cost:** 2 AP.
  - **Candidates:** an empty neighbour the carrier's machine category can enter, at most
    one level up or down. None: 0x1B1.
  - **On confirmation** (0x1B2): the unit takes the hex and is spotted only if the hex
    is in the enemy's view. It loses its concealment, and the carrier pays 2 AP.

**Hits without a shooter** (mines, map hazards; 0x413D90 with shooter −1): the
"shooter is an ace" test still runs, on **unit −1**. Its crew byte is the byte just
before the unit table: combat‑record byte 302 (DS:0x506C67). When that crew is an
ace, the hit can damage three parts (`random(100) < 60`), with an extra roll.
Emulated with mine blasts during steps: 2,073 / 2,073 after the fix
(`rules.crew_memory` maps a crew index past 63 onto the combat records and units, as
the game's memory runs on).

## 5. AP and movement: Emulated; identical on PC‑98

Checked with `tools/verify_rules.py` over 5,000 random maps and crowds of units:
max AP (0x450690) and the whole movement map (`make_move_map()`, 0x471C40, named
by the game's own debug string) match byte for byte.

### 5.1 AP per turn (0x450690; PC‑98 res 4E8:4)

```
base   = crew AP (crew +9) × machine +0x18 / 10          (no machine: crew AP)
load   = Σ fitted launchers: launcher +7, signed 5 bits
       + Σ pockets: min(L, (count·200 / capacity) · L / 100)
                    L = round +6 low 5 bits, capacity = round +0 (rounds per pocket)
max AP = base − load                                     (byte arithmetic)
```
A pocket at half capacity or more weighs its full load; an emptier one weighs
proportionally less. The current AP is unit +0xE. Every action spends it
(`spend_ap`, 0x47CC60, floored at 0), and it is refilled to the maximum at the start of the
unit's turn (seen on airdrop landing).

PC‑98 computes the same values in 16‑bit arithmetic. It differs only for
impossible data, such as a pocket holding more rounds than its capacity.

### 5.2 Movement cost map (`make_move_map`, 0x471C40, step costs `move_map_expand` (0x471F10); PC‑98 ovseg 0 0x3A)

The game builds the AP cost to reach every hex this turn with a bucket‑queue
Dijkstra search:
- 64 buckets, indexed by cost mod 64;
- bounded by the unit's current AP;
- over a window around the unit, `move_box` (0x47D7E0).

The move prompt then reads the cost of the chosen hex from this map ("必要ＡＰ /
現在ＡＰ / 地形防御 / 移動・中止").

**Neighbours** (`hex_step`, 0x47D930), odd rows offset right:
- even rows: (−1,−1) (0,−1) (+1,0) (0,+1) (−1,+1) (−1,0);
- odd rows: (0,−1) (+1,−1) (+1,0) (+1,+1) (0,+1) (−1,0).

**Movement type:**
- air: machine categories 2–5;
- "other": category 9, or machine type 12 (no terrain flag, height or blocking rules apply to it);
- ground: everything else.

**Cost of one step** into hex g (from hex c, with `cur` AP already spent):
```
cost = S[528 + 16·category + kind(T[g])]       terrain row by machine category; 0 = impassable
       0 if H[g] = 0                            (height 0 is impassable)
ground: ×2 if F[g] & 1
        height step H[g] − H[c]: −1, 0 → ×1;  +1 → ×2;  other → impassable
× movement mode: high‑speed ×1, normal ×2, careful ×3   (unit +4 bits 4–5)
× 2 while carrying a unit (+0x34 ≠ 0xFF)
```
**Units in the way** (ground and "other"):
- **First step (`cur = 0`) into an enemy‑side unit:** +2 AP, and the hex is
  flagged 0x80 if that unit is spotted. Entering it starts a melee; the manual's
  melee rule is "2 AP more than a normal move".
  - Not allowed when carrying, for non‑ground types, or against armour type 4.
- **Later steps:** a spotted enemy blocks the hex. An unspotted one doesn't (you
  find it by bumping into it).
- **Status:** a unit with status 1 always blocks.

Then `total = cur + step`. It is dropped if it exceeds the current AP, and kept
only if it beats the hex's existing value (compared on the low 7 bits). Melee
hexes (flag 0x80) are never expanded further.

**Result:** the unit's own hex = 0, unreachable = 0xFF, otherwise the cost (with
0x80 for a melee step).

The movement mode factors match the manual (14.2): high‑speed costs about half
of normal, and careful about 1.5×. This confirms the mode order 0 = high‑speed,
1 = normal, 2 = careful. Search mode 3 has no factor (an uninitialised
variable), so it is never used for moving.

**S map layer** (as the move and cover code read it):
- bytes 0–255: terrain kind per tile id;
- bytes 528–847: 20 rows × 16 kinds, through the pointer table DS:0x50D8D8:
  - rows 0–9: movement cost by machine category;
  - rows 10–13: cover by unit class;
  - rows 14–19: unknown;
- bytes 848+: AI waypoints;
- bytes 512–527: **sight blocking** per terrain kind (bit 0; §5.5);
- bytes 256–511: still unknown.

### 5.3 Action AP costs: Code

| Action | AP | Source |
|---|---|---|
| Normal fire (mode 0) / AA fire (mode 6) | the launcher's AP cost: launcher +8 low 5 bits, signed (`launcher_ap`, 0x47C450) | `cmd_fire` (0x425AF0), the fire‑command routine shared by all three fire commands |
| Aimed fire (mode 1; +45 to hit) | 2 × the launcher's AP cost | same; the manual: "twice a normal shot" |
| Move | the move map (§5.2) | |
| Melee | the step cost + 2 (§5.2) | the "消費ＡＰは%3dです" prompt |
| Carry / release | 8 (4 with engineering) / 2 | `cmd_search` (0x426B10); the manual |
| Clear a mine | 4 | messages 0x1A3, 0x1C9 |
| Use an item (throw, place a sensor) | the round's ammo +7 low 5 bits (§5.16) |
| Conceal | 6 (3 with crew +8 bit 3, as `ai_conceal`) | `cmd_conceal` (0x426C00) |
| Set explosives / lay a mine | the round's +7 low 5 bits, halved for an engineer (crew +8 bit 1) | 0x428D80 (`lay_explosive`) |

Each shot also uses one round from the slot's pocket. Launcher +8 bits 5–7 are
the launcher **kind** (2 = missile, which triggers interception), and launcher
+9 low 3 bits its **class** (1 = direct fire; only class‑1, kind‑0 weapons react
against ground targets).

### 5.4 Reaction fire: Emulated (weapon choice and the computer's rolls)

**When reactions are checked** (`reaction_candidates`, 0x472410 builds the list, `reaction_loop` (0x472920) resolves it):
- after each movement step (trigger flag 0);
- after a unit fires, if it is **spotted** and has not itself reacted this turn
  (flag 1; the fire command `cmd_fire` (0x425AF0) and others);
- from the other move routines (flag 10).

**The player's reaction menu** (`reaction_loop`, 0x472920, when the target is an enemy;
`rules.player_reactions` / `weapon_choices`). Emulated: the menu loop 600 / 600 with the
player's answers scripted, and the weapon picker 600 / 600.
1. **Menu** (`reaction_menu_list`, 0x472ED0): the candidates (`reaction_candidates`, in
   order) that have not reacted yet, after two fixed entries:
   - entry 0 marks the *target* as having reacted (flag 0x40, through 0x4EE870), then ends;
   - entry 1 just ends.
2. **Weapon picker** (`ui_reaction_weapon_picker`, 0x4E7EE0, mode 5, or 10 at an
   aircraft, at the reactor's distance to the target). Items 0–3 are the slots, 4–7
   their magazine swaps. Slot k is disabled when:
   - its range is 0, or below the distance in modes 5 / 10;
   - it is a hand slot and both manipulators are broken;
   - in anti‑air modes (6 / 7 / 10): the launcher's AA accuracy is 0 or the AA attack is 0;
   - in the other modes: the ground accuracy or attack is 0 (smoke exempt), aimed fire
     uses a blast radius, or a ground reaction uses a launcher of radius other than 1;
   - the AP is short, except in modes 5 / 7 / 10;
   - the launcher kind is 3, is not direct in modes 1 / 5, or is a missile in mode 7;
   - the slot is empty, its pocket is broken, or the slot is broken.

   A swap item is disabled when the launcher takes no magazines (+9 bit 3), takes a
   single round type (+0xB = 0xFF), or the count reads −1. An empty slot reads launcher
   −1, the 17 bytes before the launcher table (machine 31's tail).
3. **Choice:** a slot fires a reaction shot (`reaction_shot`). A swap item only reopens
   the picker; no magazine is changed here. Cancel goes back to the menu.
4. **Repeat:** the menu comes back after each shot until it is empty, the player ends it,
   or the target is destroyed. Unlike the computer's branch, this one writes nothing to
   the AI memory.

The same picker, in modes 0 / 1 / 6, offers the weapons of the fire command.

**Who can react** (`reaction_candidates`, 0x472410): every unit that meets all of these:
- on the other side, status ≠ 1, active;
- its order nibble (unit +3, low or high nibble by the alert flag DS:0x50ADF1)
  is not 0xF;
- it has a reaction weapon (below);
- it is not 30 or more height levels below the target;
- it can see the target (§5.5):
  - a class‑2 target (aircraft) is always seen;
  - within 2 hexes, the short trace decides;
  - otherwise the line of sight decides.

**The weapon** (`reaction_weapon`, 0x472790): a unit that has already reacted this turn (flags
0x40) cannot react again. Otherwise it picks, among slots 0–3, the weapon with
the highest final attack (AA attack against aircraft, ground attack otherwise).
A slot qualifies when:
- it has a launcher, the slot isn't broken, it has rounds, and its pocket isn't broken;
- for a hand slot 2–3, the unit has a working manipulator;
- against a ground target, the launcher is class 1 and kind 0;
- its range reaches the target.

**Computer units** (`reaction_loop`, 0x472920, when the target is a player unit): each candidate,
in list order, fires if `random(100) ≤ p`:
- `p = 100` if its condition is below 40;
- else `p = 80` for flag 1 or 10;
- else by the target's movement mode: high‑speed 90, normal 75, careful 60.

  While the target is searching, `p` keeps its previous value: initially the
  target's index in Plus Dash, an uninitialised local on PC‑98.

Each shot sets the shooter's 0x40 flag. Reactions stop once the target is
destroyed. A target with index < 40 has its position recorded for the AI
(DS:0x551DA0, 3 B per unit).

**Player units** reacting to an enemy get prompts instead (`reaction_menu_list`, 0x472ED0 / `ui_reaction_menu` (0x4730E0)
and the weapon picker). These are not modelled.

### 5.5 Line of sight: Emulated; identical on PC‑98

Checked with `tools/verify_rules.py`: 18,000 random lines (both variants) and
1,500 full reaction‑candidate lists (`reaction_candidates`, 0x472410) match the game.

**Line of sight** (`line_of_sight`, 0x410A90; PC‑98 res DDF:A), from a viewer hex to a target hex:
- **Heights:** the eye is the viewer hex's height + 1. An aircraft (class ≥ 2)
  standing on the viewer hex raises it to 31, or one more if already 31 or
  above. The target point is the target hex's height (no +1).
- **The line:** it runs in doubled‑x coordinates (X = 2x + row offset), stepping
  along the major axis (`line_point`, 0x4DE4A0), for `max(2·|Δx| + 2, |Δy| + 1)` steps. Each
  step's point is turned back into a hex. Hexes repeated in a row, and hexes
  farther than the target, are skipped.
- **Two variants:** the game runs the line twice, once with each rounding for
  points between hexes. Sight is clear if **either** line is clear.
- **At each hex** on the line, at distance `d` from the viewer (`D` = viewer to
  target):
  - **Height 0:** blocks.
  - **Terrain:** blocks if `(h − eye)·D > d·(target − eye)`, i.e. the ground
    rises above the sight line.
  - **Obstacles:** F‑layer bit 0 (smoke or cover) and sight‑blocking terrain
    (S bytes 512 + kind, bit 0) each count as one obstacle. They count only if
    they reach the line (`(h − eye + 1)·D ≥ d·(target − eye)`) and `h ≥ eye − 1`.
  - **Obstacle limit:** more obstacles than the limit (callers pass 1) block. Reaching
    the limit is allowed only on the target hex itself, so a target can stand in
    a forest, but you can't see through one.

**Short range** (≤ 2 hexes, inside `reaction_candidates` (0x472410)):
- The game traces from the *target* toward the viewer with both line variants
  until each leaves the target hex.
- The viewer sees the target unless **both** first hexes are 2 or more levels
  above the target hex.
- Both traces take the target's starting row parity from its *x* coordinate
  instead of its y. This is a quirk of the original code; PC‑98 has it too.

**Other gates for reactions:** the reactor is not 30 or more levels below the
target. Class‑2 targets skip the sight test entirely.

### 5.6 Recon and spotting: Emulated; same structure on PC‑98

Checked with `tools/verify_rules.py`, all matching the game:
- 600 sight‑level lines (`sight_levels`, 0x410F30);
- 285 search maps, both the raw builder `search_map` (0x4114C0) and the unit search `unit_search_map` (0x411760);
- 300 recon range readings;
- 800 unit‑sees‑unit tests (`sees_unit`, 0x412190);
- 135 spotting passes (`spot_in_map`, 0x47EDC0), with 512 units spotted.

**Recon range and penetration** (`unit_search_map`, 0x411760 picks them by search mode):

| Mode | Range / penetration |
|---|---|
| 0 | 2 / 2 (the absolute range only) |
| 1 (while moving), 2, 8 (search command) | the unit's own: machine +7 / +8 plus round +4 / +5 of each fitted, unbroken weapon slot (`recon_range`, 0x450A80 / `recon_penetration` (0x450AF0)). A broken sensor gives 2 / 2 |
| 12 | a pocket item's round +4 / +5 (probes) |
| 13 | a placed item's round +4 / +5, at the given position |

**The search map** (`search_map`, 0x4114C0):
- **Window:** the same window as the move map (§5.2), sized by the range. The
  own hex starts at 6.
- **Rings:** for each ring r from the range down to 1 (`ring_start`, 0x480EA0 corner, 0x4113D0
  ring), it takes each ring hex not yet decided (level < 6 and ≠ 4).
- **Lines:** it traces a sight line to that hex with both variants (`sight_levels`, 0x410F30).
  - **First variant:** level 4 sets 4; other levels add to the hex.
  - **Second variant:** level 4 sets 4; level 6 overrides; level 1 is ignored.
  - In both, a hex already at 6 or more, or at 4 meeting a level 1, is left alone.
- **Result:** a hex is **seen** if its total is 6 or more, compared as a signed byte.

**Sight levels along a line** (`sight_levels`, 0x410F30): it uses the same line, eye and target
heights as the line of sight (§5.5), with the obstacle limit set to the
penetration. Each hex gets a level:

| Level | When |
|---|---|
| 4 | height 0, or height 60 or more |
| 1 | below the running horizon (the highest slope met so far), unless within 2 hexes with no rise yet |
| 1 | past more obstacles than the penetration (beyond 2 hexes), or anything beyond once blocked |
| 6 | otherwise (seen) |

**Spotting** (`spot_in_map`, 0x47EDC0): every unit on a seen hex that is on the other side and
not yet spotted becomes spotted (flags |= 0x10). Armour type 3 is never spotted
this way. By mode:
- **Search command (8; also 0 and 2):** everything seen is spotted. It costs 8 AP,
  or 4 with the recon skill (crew +8 bit 0), from `search_command` (0x47F500).
- **While moving (1):** a unit is spotted only within 2 hexes, or when its
  **concealment** (terrain cover, doubled when concealed, + 7 on the F‑layer
  flag) is below 10.

These are the manual's two rules: the search command finds everything in range,
while moving finds only units in the absolute range or on open terrain.

**Aircraft** (still `spot_in_map` (0x47EDC0)): every active aircraft on the other side (class
≥ 2) that the searcher **sees directly** is also spotted:
- the searcher's own recon range must reach it;
- then the unit‑to‑unit sight line (0x411EC0) with the penetration as the obstacle limit.

The unit‑to‑unit line differs from §5.5 in three ways: the eye is the viewer's
ground height (no +1), the aim point is the target's height + 1, and height‑0
hexes do not block. During the search command, an airborne searcher's hex is
raised 6 levels for this check (manual: "helicopters climb 6 to search").

### 5.7 Turn flow: Code; upkeep, recon pass and the passes around the AI Emulated

The mission routine (`mission_loop`, 0x436690) sets up the mission, runs the mission script with
stage 2, then loops. The loop is a state machine on a command code, but one turn
runs in this order. `phase` is DS:0x50DDC8: 0 = player, 3 = enemy.

**1. Turn start** (before the player acts):

| Step | Routine |
|---|---|
| airdrop approaches (§5.17) | 0x44AEA0 |
| the player side's fire‑support strikes (§5.13) | `strike_executor` (0x4E37A0(0)) |
| the player side's strike marks again (as `refresh_strikes`) | 0x483ED0(0) |
| reinforcements enter or leave the map ("進入開始!!", §5.14) | 0x44F2E0 |
| sensors rescan their area, then count down (§5.16) | 0x480910, table DS:0x50AC58 |
| timed explosives (bombs set with a fuse) go off (§5.15) | 0x480280, table DS:0x50AC1C |
| every unit's "has reacted" flag is cleared | `clear_reacted_all` (0x4361A0) |
| the view centres on the first player unit | 0x436360 |

**2. Player phase:** the "user turn start" banner, then commands (`command_loop`, 0x4EF600)
until the turn ends. A command that leaves the end code DS:0x50ADF2 set ends the phase
(§5.18). (Table 0x51EC68, once taken for a state check here, is the sortie screen's
deploy check.)

**3. End of the player's turn**, in order:
1. mission state (`mission_state`, 0x484160);
2. player‑side support fire (`support_fire`, 0x4E0BF0);
3. mission script stage 1;
4. **every spotted flag is cleared** (`clear_spotted_all`, 0x437440), so spotting lasts one turn.
   Option bit 0x80 keeps enemies spotted.
5. the turn recon pass for the player side (`recon_pass`, 0x483490);
6. phase := 3; upkeep and AP refill for the enemy side;
7. the recon pass for the enemy side;
8. the enemy side's fire‑support strikes (`strike_executor` (0x4E37A0(3)), §5.13), the AI
   memory aged, then "has reacted" cleared again;
9. **the computer's units act** (`ai_turn`, 0x42A950, the generic AI in §5.8);
10. enemy support fire;
11. phase := 0; upkeep and AP refill for the player side;
12. phase := 3; mission script stage 0 (the mission's events for this turn).

Every mission also has its own **event scripts** (§5.8), called at fixed points
through 16 tables indexed by the mission number (DS:0x50CE72).

**Turn recon pass** (`recon_pass`, 0x483490, stage 0): every active unit of the phase's side
runs a search (`search_command`, 0x47F500) with its **movement mode** as the search mode:
- high‑speed → range 2 / 2 only;
- normal → its own recon with the "while moving" spotting rule;
- careful → its own recon, spotting everything it sees.

This is the manual's table of movement modes (§14.2).

**Upkeep** (`turn_upkeep`, 0x483250), emulated 150 / 150. For each active unit:
- AP experience +2 if it ends the phase with at most 1/16 of its max AP left;
- on the **supply tile** (tile id 0xFE), condition is repaired up to 100;
- with option bit 0x20, when the selected unit's pilot is an ace, +5
  experience in all five abilities.

The details depend on the campaign flag DS:0x554B10. It is 1 for the missions numbered
1–10 (the PD2 campaign) and 0 for 11–22 (DASH), set in 0x46D780. The file opener
(0x408BE0) reads from the `pd2\` folder when it is set and from `dash\` when clear, and
0x409240 copies that campaign's record block and name tables into the working copy.
PC‑98 has only the flag‑0 version:

| | flag 0 (DASH; PC‑98) | flag 1 (PD2) |
|---|---|---|
| Units | 0–63 | all |
| AP refill | separate, in `refill_ap` (0x483090) only | also here, for every active unit |
| Repair per phase | 1 + random(5) | 1, not in the enemy phase |
| Aces for the training bonus | name ids 0, 4, 6, 7; not in the enemy phase | 4, 6, 7 |

**AP refill** (`refill_ap`, 0x483090), emulated 150 / 150: every unit of the side whose phase
begins gets its AP set to the maximum (§5.1).

**The passes around the computer's turn**, read in `mission_loop` and emulated one by one
(`rules.py`; `verify_turn_passes`, `verify_recon_pass`, `verify_support_fire`):
- **View reset** before each recon pass: `clear_view` (0x47D5C0) clears the side's view
  marks on the map; with option bit 0x80, `view_all` (0x437370) marks the whole map
  instead.
- **Spotted flags** (`clear_spotted_all`, 0x437440): cleared for units 0–253; with
  option bit 0x80 the computer's units (status 3+) are set spotted instead.
- **Turn recon pass** (`recon_pass`, 0x483490(0)), emulated 300 / 300: see above. The
  side is the current phase's. With the campaign flag, F‑layer bit 5 is first cleared
  on the map. Each unit's search is `search_command` without its prompt, which for
  movement modes 0–3 is `step_search`. It ends with the sensor list DS:0x50AC58
  (42 × 4 B: x, y, turns, ammo id, filled by the item command 0x4ECC60): its on‑map
  entries with turns > 0 search from their hex (0x4806A0: unit −1, mode 13, the
  ammo's recon range; §5.16).
- **AI memory pruned** (0x480BF0), just before the computer's turn: entry k of the 40
  is cleared to −1 unless unit k is an active player‑side unit whose remembered hex
  is on the map and **not** in the computer's view.
- **AI memory recorded** (0x480C60), at each turn start: an active, spotted
  player‑side unit standing in the computer's view is remembered at its hex.
- **Strike marks** (0x46F590(0)) are cleared on the map after the player's upkeep.
- **Smoke clears** (0x483B50) at each turn start: every hex with smoke (F‑layer
  bit 0) loses it with `random(100) < 25`, in row order.
- **Support state** (`support_fire`, 0x4E0BF0(side)), after each side's turn: in every
  group with members, a support state (+0x21 high nibble) of 3, 4 or 5 and +0x16 set,
  the first member that changes something decides: a unit of the side (status side to
  side + 2) with support order +6 = 1 sets the group's +2 high nibble to 0xA; in state
  5, a unit of another side sets it to 2 when +2 has bits 4–5 = 2 and bits 6–7 = 1.
- **Turn start** (`LAB_00436b39`, also reached at a new mission after the player's
  upkeep and AP): smoke clears; spotted flags; the computer's view reset and recon pass
  (phase 3); AI memory recorded; phase := 0; the player's view reset and recon pass.
- 0x483AD0 lists the active flying units at DS:0x551D60, but nothing in the exe reads
  the list. 0x4361C0 (the date window), 0x436360 (the camera) and 0x4F3DA0 (a map
  built for the display) are UI.

**Unit removal** (`destroy`, 0x480140), emulated 1,000 / 1,000:
1. +0 bit 0 (destroyed) and condition 0;
2. the unit leaves the map (0x47FEE0): its hex is emptied (0x46ED80, the edge hexes
   too), a unit it carries is put down there (not concealed), its status is reset to
   its crew's +2, then x = y = −1;
3. a player unit (status 0, after the reset) loses its weapons (+0xF.., 6 slots) and
   pockets (+0x1B.., 12) to 0xFF (0x43BD60);
4. the first group (of 64) with members and +2 bits 4–5 set that lists it drops it:
   - status ≤ 2 (0x4549B0): members are crew numbers below 27 (28 with the campaign
     flag) and unit numbers above. The rest of the list moves up, freed slots get 0xFF
     and the count drops. The crew goes back to the free‑pilot pool (crew +5 = 0xFF,
     appended to DS:0x50AD02, count DS:0x50AD00); with the campaign flag, a member
     listed by unit number keeps its crew while DS:0x50663A is set (it is 1 in the
     battle: 0x487D70 sets it before 0x436530 runs `mission_loop`), and a pool of more
     than 64 is first rebuilt from the crews whose +4 is not after DS:0x50AD92, with
     +2 ≤ 2, +5 = 0xFF and +6 bits 0–1 clear;
   - status 3+ (0x441F40): groups below 20 as above; others clear the member slot and
     drop the count, and the unit leaves the map again.

**A new mission** (`mission_loop` with DS:0x50AD94 = 0), emulated where it is rules:
1. the mission's data is loaded (0x482910): the S, M and H layers from chunk
   DS:0x50663D − 1 of `MISSON?D.PCK`; the map graphics (P, C) from the same chunk, except
   that with the DASH flag (0) they go through a table in which mission 3 uses chunk
   5's graphics. The occupancy layer is emptied and every F‑layer bit but bit 5 is
   cleared (smoke, views, strikes and mines included);
2. `start_units` (0x437490): every unit (0–253) carries nobody and gets its maximum AP;
3. the mission script, stage 2 (§5.8, for the missions ported);
4. the occupancy layer is rebuilt from the active units (0x483030, units 0–253 in order);
5. the mission's start script (table 0x51F0F8; §5.8, for the missions ported);
6. phase 0: upkeep and AP refill; phase 3; then the turn start (see the passes above).

**When the mission ends** (`mission_loop` returning anything but 0xC0), emulated:
0x4373B0 resets every unit (0–253): movement mode 0, not concealed, not reacted,
carrying nobody, +6 = 0, all parts and slot / pocket states repaired (0x429950), off the
map; the timed‑explosive list (DS:0x50AC1C, 15 × 4 B) and the sensor list are emptied.
Then 0x4374C0 marks units 0–39 whose machine has +0x1C set as destroyed (a unit with
no machine reads the end code DS:0x50ADF2 there: §5.18).

### 5.8 The computer side: generic AI and per‑mission event scripts

**Mission numbering.** The global mission number (DS:0x50CE72, 1–22) indexes
every per‑mission table:
- scripts 1–10 are the PD2 campaign's mission chunks 0–9, played in the order
  1, 3, 2, 5, 7, 8, 6, 4, 9, 10 (step table DS:0x50CC0D, then 0x50CC17 after step 7);
- scripts 11–22 are the DASH campaign's chunks 0–11 (step table 0x50CC14);
- the data chunk is DS:0x50663D − 1.

The DASH chunk numbering is traced (RE_NOTES' step table, 2026-11-16).

**The generic AI** (`ai_turn`, 0x42A950, run once in the computer's phase) moves and fights
the computer's units. It walks the **order codes** in a fixed priority:

`8, 3, 4, 9, 0, 7, 10, 2, 1, 5, 6, 11`

For each code, every active enemy unit whose order matches runs that code's
behaviour (`_ai_dispatch`, 0x42B990). The order is the unit's +3 low nibble, or the high nibble
once the alert flag DS:0x50ADF1 is set (the S layer has 8 normal and 8 alert
waypoint sets to match). Order 0xF never reacts (§5.4).

**The turn driver** (0x42A950, `rules.ai_turn`): Emulated 24 / 24 whole turns, and
the sight map 30 / 30 on its own.
1. **Player sight map** (`player_sight_map`, 0x42B440 → `player_sight_bits` (0x42B4A0) → `unit_sight_cells` (0x42B5C0), `rules.player_sight_map`).
   Each active player unit 0–24 with status 0 marks what it sees within 14 hexes:
   - within 2 hexes: everything not 30+ levels below it. At exactly 2 hexes a short
     two‑variant trace hides the hex when both first steps are 2+ levels below the
     viewer;
   - farther out: a line of sight (limit 1) *from the hex to the unit*, unless the
     hex is 30+ levels below.

   Units 0–15 set a 16‑bit mask and 16–23 a byte. Unit 24's bit falls off the byte.
2. **Strike marks** (0x483CB0(3), `rules.refresh_strikes`): the F‑layer strike bits are
   cleared and set again around the aims of enemy fire‑support members still under
   orders.
3. **The behaviours:** for each order code in priority order, units 0–253 with
   status ≥ 3 that are active and carry that order run its behaviour (`_ai_dispatch`, 0x42B990). A UI
   abort code ends the turn.
4. **Groups arriving at the fire point:** groups at DS:0x50AD95 with units, type 0xF
   (+33) and +2 bits 4–5 = 2. Their enemy members that are neither destroyed nor
   deployed, but stand on the map, are deployed (flags | 0x0C) and run their order:
   - **Where:** on their own hex if it is free and reachable (class 3 or height ≥ 30);
   - **else** on the edge columns 1 / 69 / 70, the hex above or below;
   - **else** on the edge rows 1 / 70, the hex left or right.

   The scan of a group stops at its first member below status 3. The reachability
   test reads the unit class of the **group index**, a quirk.

**The behaviours:** Code (structure); names inferred.

Every behaviour is built from the same blocks, in its own order and with its own
branches:

| Block | Routine | What it does |
|---|---|---|
| reload | `ai_reload` (0x42D140) | reload empty slots from compatible pockets, or drop the launcher (`rules.ai_reload`) |
| fire support | `ai_fire_support` (0x42C850) | **call in fire support** from artillery‑type groups (`rules.ai_fire_support`; see below) |
| engage | `ai_engage` (0x42D770) | pick a target among three kinds of candidate (`ai_pick_indirect`, 0x42DFF0 / `ai_pick_direct` (0x42DD50) / `ai_pick_aa` (0x42DA50)) and act, with `random()`; takes (radius, threshold, shots), e.g. (2, 80, 2), (1, 300, 2), (0, 40, 2) |
| conceal | 0x42D3D0 | conceal (`rules.ai_conceal`) |
| search | 0x42D430 | the search command (`rules.ai_search`) |
| weapon check | `ai_longest_range` (0x42D700) | longest non‑missile range with a ground attack (`rules.ai_longest_range`) |
| enemy near | `ai_player_within` (0x42C790) / `ai_any_player` (0x42C810) | a player unit within r hexes / any player unit active (`rules.ai_player_within`, `ai_any_player`) |
| destination | `ai_destination` (0x42E310) | a destination of a given **type** |
| move | `ai_move` (0x42EE00) | move toward it: move map (§5.2), destination choice, `random()` |

The table counts the enemy units with each order across the 22 missions' `INIT`
data, so it doubles as a porting priority:

| Order | Routine | Size | Units (normal / alert) | Destination type, move | Notes |
|---|---|---|---|---|---|
| 1 | `ai_behaviour_1` (0x42BA90) | 3.3 KB | 726 / 1177 | type 6 (hunt) or 0 | **ported** (`rules.ai_behaviour_1`). Charges when strong (condition ≥ 55 / 60 and melee value > 60); engages, searches. The main **alert / attack** behaviour |
| 2 | `ai_behaviour_2` (0x430A80) | 1.9 KB | 943 / 397 | type 1, then stay | **ported** (`rules.ai_behaviour_2`). Reload, search, conceal, support, engage. The main **normal / guard‑post** behaviour |
| 3 | `ai_behaviour_3` (0x4311C0) | 3.1 KB | 160 / 195 | type 2, move mode 6 → 7 / 8 | **ported** (`rules.ai_behaviour_3`). Hunt the hidden: goes for the nearest unspotted player; a 40 % branch |
| 4 | `ai_behaviour_4` (0x431770) | 1.7 KB | 117 / 89 | type 3 then 1, move mode 6 | **ported** (`rules.ai_behaviour_4`). Advance, then hold: 50 % and 20 % branches |
| 5 | `ai_behaviour_5` (0x432350) | 0.8 KB | 13 / 262 | type 3, move mode 3 | **ported** (`rules.ai_behaviour_5`). Go to the destination, fighting on the way |
| 6 | `ai_behaviour_6` (0x432690) | 2.4 KB | 367 / 190 | type 3, move mode 3 | **ported** (`rules.ai_behaviour_6`). Patrol: a 30 % search each round, a single opening shot |
| 7 | `ai_behaviour_7` (0x432B40) | 1.2 KB | 129 / 205 | type 3, move mode 4 | **ported** (`rules.ai_behaviour_7`). Careful advance: shoot, move, search |
| 8 | `ai_behaviour_8` (0x431E00) | 1.4 KB | 34 / 23 | type 4, move mode 4 | **ported** (`rules.ai_behaviour_8`). Patrol the waypoints; 50 % and 20 % branches |
| 9 | `ai_behaviour_9` (0x4334F0) | 0.4 KB | 33 / 22 | type 5, move mode 4 | **ported** (`rules.ai_behaviour_9`). Move and dig in: conceal, support, search (PC‑98 also fires once) |
| 10 | `ai_behaviour_10` (0x433020) | 1.2 KB | 37 / 53 | type 1, move mode 1 | **ported** (`rules.ai_behaviour_10`). Hold the post: conceal and search first; one round only (a quirk) |
| 11 | `ai_behaviour_11` (0x433690) | composite | 107 / 1 | type 3 | **ported** (`rules.ai_behaviour_11`). Acts as order 1 when a player unit is in weapon range and some spotted player is active (`_any_spotted_player`, 0x4334A0), else takes destination type 3 and acts as order 5 |
| 0, 12–14 | — | — | 2552 / 2594 (0); 5 / 5 (12–14) | — | no behaviour (12–14 fall outside the dispatcher) |

**Destination types** (0x42E310, `rules.ai_destination`): Emulated 300 / 300
over all 7 types, including the memory updates and the RNG.

"Own destination" is unit +7 / +8; "seen" is the side's view bit in the F layer
(`in_view`, 0x46F2D0: bit 3 for the player side, bit 2 for the enemy side).

| Type | Destination |
|---|---|
| 0 | own destination if on the map, not reached, and **not** in the enemy side's view; else the nearer of the nearest spotted player unit (`ai_nearest_spotted`, 0x42E990) and the nearest remembered one; else a waypoint |
| 1 | none once at the own destination (stay); else the destination if on the map; else a waypoint |
| 2 | the nearest **unspotted** active player unit among units 0–39 (`ai_nearest_unspotted`, 0x42ED30: the AI knows where hidden units are); else the nearest remembered unit; else a waypoint |
| 3, 5 | the own destination while on the map and not reached; else a waypoint |
| 4 | the own destination, unless it is occupied by a unit within 2 hexes of us; once there or if off the map, the **next** waypoint after it. With no waypoint this returns (0, 0), a quirk |
| 6 | the own destination if on the map, unseen and empty; else **hunt**: the spotted player unit with the lowest melee value (below 100), taking a nearer or equal one each time; else as type 0 |

All candidates must stand on terrain the unit's machine category can enter (§5.2).

**Waypoints** (0x42EA60, `rules.ai_waypoint`):
- **Set:** each unit uses one waypoint set, chosen by unit +4's low nibble
  (+ 8 once the alert is raised). Each set is 4 points of (x, y) at S‑layer
  byte 848 + 8·set.
- **Type 4:** the point after the one the unit is heading for, cycling 0 → 1 → 2 → 3 → 0.
- **Other types:** up to 4 tries of `random(4)`, re‑rolled while already tried.
  A point is skipped if it is impassable, off the map, or the current
  destination.

**Enemy memory** (DS:0x551DA0, 3 B per player unit 0–39): a player unit's
position is recorded when it is shot at by reaction fire (§5.4). Emulated: the reaction loop (`reaction_loop`, 0x472920) writes it after its shots when at
least one reactor fired. The AI goes for
the nearest remembered position. An entry is forgotten (set to 0, 0, 0xFF) when
that hex, or the unit's real position, is in the AI side's view.

**Choosing a shot** (0x42DC80, `rules.ai_fire_score`): Emulated 283 / 283.

`score = (AP left / weapon AP cost) × min(estimate, 100) / 10 × expected damage`

AA mode is used against class‑3 targets. The AI estimates with its own copies of
the fire rules, which differ from the real ones:
- **Hit estimate** (`ai_hit_estimate`, 0x413110): the nine hit terms, but **no ace bonuses**, and an
  aimed‑fire base of **+50 in the DASH campaign (flag 0) and +30 in PD2 (flag 1)**. The real roll uses +45.
- **Expected damage** (`ai_expected_damage`, 0x413C80): class 200 gives n with no dice; other classes
  give `v − spread/2`, at least 1, with **no halving for class 201** and no
  low‑condition multipliers. It still calls `random(v − spread/2)` and throws
  the result away, so estimating moves the random stream.

**Engage** (`ai_engage`, 0x42D770(u, radius, threshold, max_shots), `rules.ai_engage`):
Emulated 600 / 600, with the shot itself (`ai_fire`, 0x415D50) and reloading (`ai_reload`, 0x42D140)
stubbed; the stub spends the weapon's AP and a round, and sometimes destroys the
shooter. All three pickers score in the check. Engage fires repeatedly:

1. **No player unit active** (`ai_any_player`, 0x42C810): return 0.
2. **Each round runs the three pickers, in this order.** The order matters
   because every shot score (see Choosing a shot) moves the random stream.
   - **Indirect** (0x42DFF0, `ai_pick_indirect`):
     - *Targets:* spotted ground player units (status 0, class ≤ 1) in range.
     - *Weapon:* launcher kind 1, or kind 2 at 6 hexes or more.
     - *Arc:* the arc from the target to u must be clear (`arc_clear`, 0x410D70). Only a hex
       at least 30 levels above the eye blocks it.
     - *Aim point:* for each hex h of the target's blast area (`blast_area`, 0x47DDB0: the
       spiral of the launcher's blast radius, +9 & 7, filtered by the arc
       check), the score is the sum of the shot scores of the spotted units in
       h's own blast area. Enemy‑side units there (status ≥ 3, u included) are
       **subtracted**. The best h is the aim point.
   - **Direct** (0x42DD50, `ai_pick_direct`):
     - *Targets:* the same kind of target, with launcher kind 0 and line of
       sight either way.
     - *Score:* the sum of the shot scores of the spotted player units on the
       blast spiral around the target, ×3 within 2 hexes.
   - **Anti‑air** (0x42DA50, `ai_pick_aa`):
     - *Targets:* player aircraft (status 0, class ≥ 2) in range and in line of
       sight.
     - *Weapon:* AA accuracy (launcher +5) and an AA attack; missiles only at 6
       hexes or more.
     - *Score:* the shot score, ×3 within 2 hexes.
     - *Quirk:* it tests **u's own** spotted flag instead of the target's, so
       the AI only fires anti‑air while it is itself spotted.
   - `radius` restricts the indirect and direct pickers to launchers of that
     blast radius (−1 = any).
3. **Choice:**
   - **Anti‑air**, if it scores at all.
   - **Indirect**, if it scores more than direct. On a tie, `random(100)` odd
     picks indirect and even picks direct.
   - **Otherwise direct.**
   - The chosen score must reach `threshold`, or engage stops.
4. **After the shot:**
   - u no longer active → return 0.
   - The slot is empty → reload (`ai_reload`, 0x42D140).
   - It stops, returning 1, when nothing qualifies or after max_shots + 1 shots.

The behaviours call engage as (u, radius, threshold, shots), e.g. (2, 100, 3)
then (1, 300, 2) then (0, 65, 3): try the wide‑blast weapons first, at high
thresholds, then smaller ones at lower thresholds (see the behaviours below).

**The AI move** (0x42EE00(mode, u), `rules.ai_move`): Emulated 188 / 188 (148 random cases over modes 0–9 plus 40 mode‑5 cases that reach the melee; 2 mode‑10 cases are now `None`), with
the steps, the melee and unit destruction stubbed and recorded. Its two map
fields (`rules.ai_distance_field`, `rules.ai_tactical_field`) are Emulated
65 / 65, compared cell by cell (the node‑pool overflow never came up). One turn of movement goes like this:

1. **Destination:** unit +7 / +8, or the position of unit +8 when +7 = 0xFF.
   - Already there: return 3.
   - Off the map: the unit's own hex is used.
   - +8 = 0xFF: the game reads uninitialised locals (`None` in the port).
   - Modes above 9: the kind‑0 weight is never set (`None` in the port).
2. **Movement gear broken** (+1 & 0x0C = 8, or +1 & 0x30 = 0x20): return 0.
3. **Weights, by move mode** (jump table 0x42F918, `AI_MOVE_WEIGHTS`):

   | Mode | flag | area | cover | kind‑1 | kind‑0 | Movement mode |
   |---|---|---|---|---|---|---|
   | 0 | 10 | 0 | 1 | 10 | 10 | by nearby players |
   | 1 | 10 | 4 | −8 | 2 | 2 | high speed |
   | 2 | 10 | 1 | 1 | 8 | 8 | normal |
   | 3 | 10 | 1 | 0 | 0 | 0 | by nearby players |
   | 4 | 0 | 1 | 10 | 2 | 2 | high speed; only hexes within 6 |
   | 5 | 6 | −10 | 0 | 0 | 0 | by nearby players; melee charge first |
   | 6 | 10 | 4 | −6 | 3 | 3 | by nearby players |
   | 7 | 10 | 4 | −12 | 2 | 2 | careful |
   | 8 | 8 | 4 | −10 | 4 | 4 | by nearby players |
   | 9 | 10 | 4 | −12 | 0 | 0 | high speed |

   - **By nearby players** (`ai_players_near`, 0x4309D0) counts the spotted active player units
     (0–39) within 4 hexes: none → high speed, 1–3 → normal, 4 → careful.
   - **Five or more** leave the mode as it was: high speed for most modes, but
     6 for mode 6. Movement mode 6 then reaches the step‑cost code (`move_map_expand`, 0x471F10),
     which multiplies by an **uninitialised** local (`None` in the port).
4. **AP reserve:**
   - **Mode 6 at high speed:** `random(100) < 50` keeps 8 AP, or 4 with crew
     +8 bit 0. If that would leave less than half the AP, it keeps nothing and
     moves at normal speed instead.
   - **Mode 9:** keeps 6 AP, or 3 with crew +8 bit 3, on the same half‑AP
     condition.
5. **Move map** (§5.2) for that movement mode. If no hex is reachable, return 0.
6. **Mode 5, melee charge** (0x430660, `rules.ai_charge`):
   - **Target:** an adjacent player unit (status 0), checked in direction
     order. A unit is taken if its condition (+0xD) is below half of ours, or
     if its melee value is lower than the best so far (starting from 100).
   - **No charge:** no target → 0 (carry on moving); target hex unreachable →
     0x7F; our own melee value not higher → 7.
   - **Charge:** spend that hex's AP (`spend_ap`, 0x47CCA0), then fight (`melee`, 0x424490).
     - Result 0: the target is destroyed and we step into its hex if it is free
       → 5.
     - Result 1 → 6.
     - Result 2 (we are destroyed) or 3 (both are) → −1.
     - Any other result → the AP cost.
7. **Distance field** (`ai_distance_field`, 0x42FA20, into the int field at *DS:0x5546A4): a
   bucket‑queue search run **backwards** from the destination.
   - **Step costs:** the terrain cost row of the unit's category. Ground units
     pay ×2 on F‑layer bit 0 and ×2 for a +1 climb, and cannot change height by
     more than 1. Height 0 is impassable. Occupancy is ignored.
   - **Queue:** 64 LIFO buckets and a pool of 512 nodes; running out returns
     0x10000. A popped node is expanded at the bucket's level, even when its own
     cost is 64 higher (a quirk).
   - **Stops** after 64 empty buckets, at level 1024, or 20 levels after the
     unit's own hex first gets a cost.
   - **Afterwards:** other active enemy units (40 and up) become −1, unreached
     hexes −1, and the destination 0.
   - **Mode 5 run‑in:** if the unit's own cost + 2 exceeds its AP, the weights
     become 10 / 0 / 1 / 6 / 6, only hexes within 6 count, and reaching the
     destination returns 10.
8. **Tactical field** (`ai_tactical_field`, 0x42FF00, lower is better). For each on‑map hex:
   - **Base:** 4000 + cover × wCover / 8 + F‑bit‑4 × wFlag.
   - **Exposure:** for each spotted active player unit that sees the hex
     (player sight map *DS:0x554660; only units 0–23 have bits), at distance d,
     and for R = the range of the unit's best kind‑0 weapon, then of its best
     kind‑1 weapon (`ai_best_weapon_k0`, 0x4303F0 / `ai_best_weapon` (0x4304C0): ground accuracy, a ground attack, the
     AP to fire): subtract weight × (d if d ≤ R/2, |R − d| if R/2 < d < R).
     The kind‑1 test reuses the value the kind‑0 test may have replaced.
   - **Plus** the distance field.
   - **Blocked (0x7FFF):** unreached, height 0, outside 0–10000, a unit with
     status > 0 there (the mover's own hex too), F‑layer bit 7 unless the mover
     is class 3. 0 also becomes blocked.
   - **Area pass:** each spotted active player unit adds wArea − distance over
     a spiral of radius wArea (4 if wArea ≤ 0) around itself (0x47DC60).
   - **Destination:** set to the field's minimum (from 5000) − 10.
9. **Choice:** among free move‑map hexes that are not melee hexes and cost at
   most AP − reserve, take the lowest score. On a tie, take the nearer hex; at
   high speed it must also be cheaper.
   - **Fallback:** if none qualifies, the costliest blocked‑free hex in the
     direction (`ai_direction`, 0x47E270) of the nearest player unit (`ai_threat_direction`, 0x42F960, spotted or not).
   - **No move (return 0):** the hex is no closer to the destination than the
     unit, by the distance field, or by hexes when the hex has no distance.
10. **Step:**
    - **Walk** (`ai_walk`, 0x475AE0): an adjacent hex with a height change below 2, or any
      adjacent hex for class ≥ 2.
    - **Path** (`ai_path`, 0x474510): any other hex, following the move map.
    - **Return codes:** UI abort codes pass through. A step result ≥ 4 → −1;
      0 at the destination → 3 (10 after a run‑in); 1 → 1; 2–3 → 2; else 4.

**The small blocks**: Emulated 1500 / 1500, comparing the whole unit table, the
F layer, the heights and the AI memory afterwards.
- **Conceal** (`ai_conceal`, 0x42D3D0): 6 AP, or 3 with crew +8 bit 3. Sets the concealed
  flag (0x20) unless it is already set.
- **Reload** (`ai_reload`, 0x42D140): nothing if the manipulators are broken (`manipulator_state`, 0x47CBD0: +1
  bits 6–7 plus +2 bits 0–1 = 4) or u has no AP. Each empty slot 0–3 whose
  pocket is not state 2 is then handled:
  - **Magazine launcher** (+9 bit 3) with a pocket to reload from (`reload_pockets`, 0x480990):
    the pocket must hold a round the launcher takes (+0xA..+0xC), not be
    state 2, and not feed another fitted slot. If u has the reload AP (round
    +7 & 0x1F of the launcher's first round type), it takes the first such
    pocket with rounds. The slot switches to it and the empty magazine's pocket
    is cleared. Spent or broken pockets met on the way are cleared for 1 AP each.
  - **Otherwise:** the launcher is **dropped** (slot = 0xFF) and its pocket
    cleared, for 1 AP. So the AI throws away empty single‑load weapons.
- **Search** (`ai_search`, 0x42D430), the player's search command (§5.6):
  - **Cost and need:** 8 AP (4 with crew +8 bit 0), and a recon range of 3 or
    more.
  - **Climb:** class‑3 searchers climb 6 levels first. With the mode‑8 climb in
    spotting, that makes 12.
  - **Nothing new:** if no hex of the search map is new to the side's view and
    the caller didn't force it, nothing happens.
  - **Otherwise:** mark the hexes in view, spot units there (`spot_in_map_list`, 0x47F150, which
    matches `spot_in_map` mode 8), store spotted player units 0–39 in the AI
    memory, pay the AP, and set movement mode 3.
  - **Reactions:** a class‑3 searcher that is spotted and has not reacted draws
    reaction fire.
- **Weapon check** (`ai_longest_range`, 0x42D700): the longest range among slots 0–3 that are not
  missiles and have a ground attack.

**Fire support** (0x42C850(u, limit), `rules.ai_fire_support`): Emulated
940 / 940. The check compares the unit table, all 64 group records, the F layer
and the RNG; the missile, area, memory and no‑target paths all occur.

u calls in fire support on the point at DS:0x50AD95 / 97.
- **The point is one place** (two signed words): the mission scripts write it (their camera
  point; mission 13 also from a map click, 0x48BA40), and the AI, the strikes, the drops and
  the reinforcements read it. Nothing resets it at a battle's start, so a new battle starts
  with the value in the image (savedata.tmp's DS block). Both ports keep it there:
  `World.fire_point` reads and writes DS:0x50AD95 / 0x50AD97. Before, the ports kept a
  separate copy that only a battle's save or load synced, so a point a script set never
  reached its readers.
- **Cost:** 12 AP per order, 6 with crew +8 bit 2. u's own AP is only
  **checked**: each **member** that takes an order pays the cost, so one call can
  order every member up to `limit` (−1 = all). PC‑98 does the same.
- **Supporting groups** are groups 20–63 (the group table has 64 records). Each
  must have units (+5), +2 & 0x30 = 0x20, and type (+33 high nibble) 3, 4 or 5.
  A group is skipped if a group 1–19 of type 3 or 4 sits on its position
  (+22 / +23). A match with group 0 does not count.
- **Members** (+6..+21) of a group without +2 bits 6–7 that are not already
  ordered (unit +6 ≠ 1, 2) offer their best slot 0–5:
  - ranked by kind × ground attack;
  - the slot needs rounds, must not be broken, and needs ground accuracy or
    warhead 8;
  - for type‑5 groups and missiles, the point must lie within 10 × range,
    measured by a grid line length in hundredths: 100 per straight step, 140
    per diagonal (`grid_distance`, 0x440FA0).
- **Aim** (0x42CD10, `support_target`):
  - **Missiles:** the spotted player unit in the worst condition (+0xD, below
    200). One that can shoot back at aircraft is skipped unless
    `random(100) > 60`. The result is a **unit** target: +7 = 0xFF, +8 = the unit.
  - **Other weapons:** each spotted player unit's blast area (the spiral of the
    launcher's radius) is scored:
    - the damage (the real damage formula, mode 9, with its rolls) to spotted
      units there, minus that to enemy‑side units;
    - minus 5 per occupied hex with F‑layer bit 7;
    - 0 once those reach a fifth of the hexes counted, so an area of fewer than
      5 hexes always scores 0;
    - hexes already struck are skipped unless `random(100) < 5`.

    The best area wins, but the aim point is the **last hex of its spiral**,
    not the target's hex (a quirk).
  - **Nothing found:** with `random(100) < 10`, the last suitable remembered
    position (AI memory of an unspotted active player unit, with no bit‑7 hex
    around it and not struck yet).
- **Order:** the blast area around the aim is marked as struck (F‑layer bit 4,
  `mark_strike` (0x483B90)). The member gets +7 / +8 = the aim, +0x35 = the slot and +6 = 1.
  Its group, if of type 3 or 4, moves its target point to the called point
  (`group_retarget`, 0x4410B0), and its +2 bits 4–5 are kept.

**Behaviours 1 and 2**: Emulated 126 / 126 (63 order 1, 57 order 2 plus 6 earlier), run whole on top of every block above.
Steps, melee, destruction, the shot and the searcher's reactions are stubbed and
recorded. The checks compare the result, the call log, the units, the F layer,
the groups, the AI memory and the RNG.

Shared conventions:
- **Engage** means: if the unit has a weapon (weapon check > 0), a player unit is
  within that range, and, where the code checks it, any player unit is active,
  engage (radius, threshold, shots). Engage firing nothing ends the turn (return 0).
- **A round** has these steps:
  1. Head for the destination of the given type (`ai_destination`, 0x42E310).
  2. Move with the given move mode (`ai_move`, 0x42EE00), unless already there.
  3. Call one fire‑support order.
  4. Act on the move result.

  The turn has at most 3 rounds, while the unit has AP.
- **Abort codes** from any block end the behaviour with that code.

**Order 2** (`ai_behaviour_2`, 0x430A80), the guard post:
1. Reload, search, conceal, fire support (1 order).
2. **Stop** if the unit has no weapon or no player unit is active.
3. Engage (2, 100, 3), (1, 300, 2), (0, 65, 3), (−1, 20, 6).
4. **Rounds:** toward destination type 1 (the own post), in move mode 1. By
   move result:

   | Move result | Then | Ends the rounds |
   |---|---|---|
   | 0 (did not move) | conceal, support (2), engage (−1, 1, 10) | yes |
   | 1 | conceal, search, engage (2, 100, 3), (0, 60, 4), (1, 400, 4) | no |
   | 2 | conceal, search, support (2), engage (−1, 1, 10) | yes |
   | 3 (arrived) | conceal, support (3), engage (−1, 1, 10) | yes |
   | 4 | switch to move mode 2 | no |
   | other | support (all) | yes |

5. **End:** conceal, reload, search (forced), support (all).

**Order 1** (`ai_behaviour_1`, 0x42BA90), the attack:
1. **Opening:**
   - *Strong* (condition ≥ 55 and melee value > 60): it will charge, in move
     mode 5 toward destination type 6 (hunt). It engages (2, 80, 2),
     (1, 300, 2), (0, 40, 2) first.
   - *Otherwise:* a class‑3 unit searches and calls support. It engages
     (2, 80, 3), (1, 300, 3), (0, 40, 3), then moves in mode 0 toward
     destination type 0.
2. **Rounds.** By move result ("strong" now needs condition ≥ 60):

   | Move result | Then | Ends the rounds |
   |---|---|---|
   | 0 | class 3: search, support; engage (−1, 1, 6) | yes |
   | 1, 2 | conceal (not class 3); **dig in** (destination = here); search; engage (2, 60, 2), (1, 150, 3), (0, 40, 5) for 1, or (2, 60, 3), (1, 150, 3), (0, 30, 4) for 2; then strong → charge (mode 5, type 6), else class 3 searches and calls support, and it moves carefully (mode 2, type 0) | no |
   | 3 | strong → charge; class 3 → search, support, mode 0; else mode 2; type 0; engage (−1, 10, 10) with the last range found | no |
   | 4 | as 3, then engage (−1, 10, 2) | no |
   | 5, 6 | strong → charge; else conceal, engage (−1, 10, 10), mode 2 type 0; then engage (−1, 10, 2) | no |
   | 7 | engage (−1, 50, 10); mode 2, type 0 | no |
   | 10 | engage (−1, 5, 10) | no |
   | 8, 9, other | engage (−1, 10, 10) | yes |

3. **End:** conceal (classes 0–1), reload, search (forced), engage (−1, 10, 10).

PC‑98 (ovseg 11 0x483B = order 2, 0x4136 = order 1) calls the same blocks in the
same order, with the same engage parameters and condition tests.

**Orders 5, 6 and 7**: Emulated 159 / 159 (55 order 5, 63 order 6, 41 order 7), whole turns as for orders 1 and 2. All three head for destination type 3
(the own destination, then waypoints) for up to 3 rounds. "Engage" below is
engage (−1, threshold, shots) under the shared conditions. "Support (n)" is a
fire‑support call for n orders (−1 = all).

| | Order 5 (`ai_behaviour_5`, 0x432350): go and fight | Order 6 (`ai_behaviour_6`, 0x432690): patrol | Order 7 (`ai_behaviour_7`, 0x432B40): careful advance |
|---|---|---|---|
| Start | reload | support (1), reload | reload, support (1) |
| Each round, before moving | — | support (1); `random(100) < 30` → search; engage (1, 1) | engage (1, 3) |
| Move mode | 3 | 3 | 4, then search |
| After moving | — | support (1) | — |
| Result 0 (did not move) | support (1), engage (1, 10)\*, done | support (1), engage (1, 10)\*, support (all), done | support (1), conceal, engage (1, 10), support (all), done |
| Result 1, 2 | support (all) | conceal, support (all), engage (1, 10), done | support (all), engage (1, 10), done |
| Result 3 (arrived) | support (all), engage (1, 10), done | as 1–2 | conceal, support (1), engage (1, 10), done |
| Result 4 | support (all) | as 1–2 but going on | support (1), conceal, engage (1, 10), going on |
| Other | support (all), done | support (all), done | done |
| End of round | — | support (1) | support (1) |
| End | conceal, reload, support (all) | conceal, reload, support (all) | conceal, reload, support (all) |

\* also needs some player unit active.

PC‑98 (ovseg 11 0x54F2 / 0x5690 / 0x5983) has the same tables. It also routes
order 5's result 2 to the result‑1 code and fixes order 6's move mode at 3.

**Orders 3, 4 and 11**: Emulated 159 / 159 (60 order 3, 57 order 4, 42 order 11), whole turns as for orders 1 and 2.

**Order 3** (`ai_behaviour_3`, 0x4311C0), hunt the hidden:
1. **Opening:** engage (1, 5), with the any‑player condition, then reload.
2. **Rounds** (up to 3): search; support (1); head for destination type 2 (the
   nearest **unspotted** player, then memory, then waypoints) in the current
   move mode. That starts at **6** (which can hit the undefined movement mode
   of §5.8, step 3), and the unit conceals after each move in mode **7**.

   | Move result | Then | Ends the rounds |
   |---|---|---|
   | 0 | support (1), engage (1, 10)\*, support (all) | yes |
   | 1 | `random(100) < 40`: support (1), switch to mode 8; else support (1), conceal, engage (1, 10)\* | no |
   | 2 | forced search; if it found units, support (1) and switch to mode 7 | no |
   | 3 | search, conceal, support (all), engage (1, 10)\*, switch to mode 8 | no |
   | 4 | support (1) | yes |
   | other | support (all) | yes |

   It reloads between rounds.
3. **End:** conceal, reload, support (all).

**Order 4** (`ai_behaviour_4`, 0x431770), advance then hold:
1. **Opening:** reload, support (1).
2. **Rounds** (up to 3): search; `random(100) < 50` → support (1); engage (1, 1)\*;
   head for destination type 3 (taken only when it is on the map) in move mode 6.

   | Move result | Then | Ends the rounds |
   |---|---|---|
   | 0 | support (all), search, engage (1, 3)\* | yes |
   | 1 | support (1), engage (1, 3)\* | no |
   | 2 | support (1), search, engage (1, 3)\* | no |
   | 3 (arrived) | the destination becomes type 1 (stay); `random(100) < 20` → conceal; support (all), engage (1, 10)\* | yes |
   | 4 | support (1). Its engage only runs on a second visit, which cannot happen since the case ends the turn (dead code, on PC‑98 too) | yes |
   | other | — | yes |

3. **End:** conceal, reload, support (all).

**Order 11** (`ai_behaviour_11`, 0x433690): if u has a weapon, a player unit is within its range,
and a spotted player unit is active, it plays order 1. Otherwise it sets
destination type 3 and plays order 5.

PC‑98 (ovseg 11 0x4BA2 / 0x4E87 / 0x6000) matches, including order 4's dead case.

**Orders 8, 9 and 10**: Emulated 154 / 154 (47 order 8, 57 order 9, 50 order 10; 8 more order‑10 cases hit the undefined path and were skipped).
- **Order 8** (`ai_behaviour_8`, 0x431E00), patrol the waypoints:
  1. Reload, support (1).
  2. **Rounds** (up to 3): search; `random(100) < 50` → support (1); head for
     destination type 4 (the next waypoint) in move mode 4.

     | Move result | Then | Ends the rounds |
     |---|---|---|
     | 0 | support (all) | yes |
     | 1, 2 | search, support (1), engage (1, 10)\* | no |
     | 3 | `random(100) < 20` → conceal; support (all), engage (1, 10)\* | yes |
     | 4 | search, support (all), engage (1, 10)\* | no |
     | other | — | yes |

  3. End as usual.
- **Order 9** (`ai_behaviour_9`, 0x4334F0), move and dig in:
  1. Reload.
  2. Head for destination type 5 in move mode 4.
  3. After a move result 0–4, or no move: conceal, support (all), search.
  4. Conceal, reload, support (2).

  PC‑98 (ovseg 11 0x5EF2) also engages once after the search, E(−1, 1, −1),
  which allows a single shot, when u's longest range is above 0 and a unit of status
  below 3 is within it; it returns if engage returns 0 or u was destroyed. Plus Dash
  dropped that shot.
- **Order 10** (`ai_behaviour_10`, 0x433020), hold the post:
  1. Conceal, search, and support (all) if a spotted player is active.
  2. **Round:** destination type 1 in move mode 1, then by move result: 0 engage
     (1, 5), support (all); 1 support (all), engage (1, 5); 2 search, support
     (all), engage (1, 10); 3 conceal, then as 2; 4 the same as 3 but going on.
     All except 4 end the rounds.
  3. End as usual.

  **Two uninitialised variables:**
  - **The "done" flag.** It is never set before the loop. Plus Dash keeps it in
    the unit‑index argument slot, so any unit other than unit 0 gets exactly one
    round. On PC‑98 it is stack garbage.
  - **The move result.** It is also unset, so a first round without a move
    switches on what its stack slot holds: from `ai_turn`, 0 or the order, 0x4F4790
    when the view follows, 0x42ADFB at the fire point (5.23). Called alone, the port
    returns `AiUndefined` there.

All 11 orders are now ported. The PC‑98 dispatcher pairs them one to one with
the Plus Dash routines.

Its order dispatcher (ovseg 11 0x6095) pairs orders 1–11 with 0x4136, 0x483B,
0x4BA2, 0x4E87, 0x54F2, 0x5690, 0x5983, 0x5227, 0x5EF2, 0x5C4C and 0x6000.

**Cleared pockets.** Reload clears a spent magazine's pocket to ammo id 0xFF, and
the slot keeps pointing at it until it is reloaded. The weapon lookups (range,
attack, warhead) do not check for this. They read "ammo record −1", which in
Plus Dash is the last 12 bytes of the launcher table (the ammo table follows it
directly). In practice such a slot has range 0, so the pickers skip it. The
behaviour check found this, and the port's ammo table (`rules._AmmoTable`) now
reads negative ids the same way.

**The reaction shot** (0x4731F0(b, slot, t, flag), `rules.reaction_shot`): Emulated
1838 / 1838 with the real fire resolution.
1. **Mode:** fire mode 5, or 10 at an aircraft, + 0x80 for return fire.
2. **Shot:** `fire_resolution` at t's hex, and b is marked as having reacted
   (flag 0x40).
3. **Evasion AP:** after a reaction to a move, t pays 4 / 2 / 1 / 2 by its
   movement mode, doubled while carrying.
4. **Round:** b uses a round.
5. **Result:** 6 if t died, else 2.

The computer's reaction loop (`ai_reactions`, above) calls it. When player units
react to an AI mover, the game opens a menu of candidates (`reaction_menu_list`, 0x472ED0 /
`ui_reaction_menu` (0x4730E0)) and a weapon picker (`ui_reaction_weapon_picker`, 0x4E7EE0). That is player input; each choice
ends in this same shot.

**Fire‑support strikes**: the orders above are carried out by the strike executor
(`strike_executor`, 0x4E37A0), §5.13.

**Movement steps** (`rules.ai_walk` 0x475AE0, `rules.ai_path` 0x474510): Emulated
704 / 704 for a computer‑side mover, all result codes occurring. Inside whole
AI turns they are Emulated with the behaviours. Reactions (the player's
decision) and display are stubbed.
- **One step** (`ai_walk`, 0x475AE0, used for an adjacent hex):
  1. Pay the hex's AP and move (`move_unit`, 0x47ED20). Moving sets the facing and the
     movement mode and clears concealment.
  2. **Visibility** (`step_visibility`, 0x474E20): the mover is spotted while its hex is in the
     other side's view, and unspotted otherwise. An aircraft out of view is
     still spotted by any opposing unit whose own recon sees it. A spotted
     player unit 0–39 is written to the AI memory.
  3. **Mine** of the other side on the hex (F‑layer bit 7 for player movers,
     bit 6 for enemies; aircraft never set them off):
     - *Careful mode:* it is found and cleared for 4 AP (result 2).
     - *Otherwise it goes off* (`step_mine_blast`, 0x474230): unowned ammo‑12 damage, 4 AP lost
       at high speed or 2 at normal speed, and the hit applied. Result 4 if
       the blast kills, else 2. The mine bit is cleared with an XOR.
  4. **Look** (`step_search`, 0x47F950), unless the result is 4: a search with range and
     penetration 2 / 2 at high speed, the unit's own recon otherwise (mode 3
     searches as the search command). It marks the side's view and spots units
     (§5.6). Anything spotted sets result bit 0.
  5. **Reactions:** a spotted mover that has not reacted draws reaction fire.
     The loop's result bits are ORed in.
- **Path** (`ai_path`, 0x474510): the path comes from `move_path` (0x473CD0). That routine backtracks
  from the target to the neighbour with the lowest move‑map cost, ground
  units only across height steps below 2, taking the middle of equal ones
  with alternating rounding.
  - The walk **stops after the first step with a non‑zero result.**
  - **Blocked:** an occupied hex of the other side stops it (1).
  - **Friendly units passed through** are put back on their hexes.
  - **Mines:** only on hexes that were empty. In careful mode a mine is
    cleared only with 4 AP and the engineer skill (crew +8 bit 1); without
    them the unit passes over it harmlessly.
  - **Spotting and reactions:** only count on empty hexes.
- **Result codes** as `ai_move` reads them: 0 nothing, 1 spotted or blocked,
  2 mine found or survived, 4 mine kill, plus the reaction loop's bits.

**Per‑mission event scripts:** objectives, escapes, demolitions, scripted
destruction, map changes, dialogs and deployment rules. They do **not** move or
fire units: none of them calls the movement or fire engine, except that two
DASH missions apply damage directly. There are 16 tables of 23 entries (entry
0 = default). Their roles, from their callers:

| Table | Caller | Role |
|---|---|---|
| 0x51EAE8 / 0x51EB48 / 0x51EBA8 / 0x51EC08 | 0x443F60 | the operation plan's pages A–D (display only, §5.22) |
| 0x51EC68 | the sortie screen 0x45ED60 (0x460D60) | deploy check: 1 passes, 0 refuses (after a dialog) |
| 0x51ECC8 | 0x4DD2F0 | mission init (camera, timers) |
| 0x51ED28 | 0x444730 | objective message (an id or −1) |
| 0x51EEB8 | 0x4403D0 | speech / message window hook |
| 0x51EF18 | 0x4DDF70 (the unit menu's entries) | menu hook: 1 adds entry 11 (its label: DS:0x517F1C points at the mission's string), 0 none |
| 0x51EF78 | `unit_command_menu` (0x4EE8D0) | the mission's own command (unit menu entry 11) |
| 0x51EFD8 | turn loop: stage 2 at start, 1 after the player's turn, 0 in the computer's turn | turn events |
| 0x51F038 | command 0x82 | the mission's scenario command (シナリオコマンド) |
| 0x51F098 | 0x428D80 (set explosives) | bomb rule: −1 an ordinary fused bomb, −2 refused, below 0x15 the hook byte (fuse asked), 0x15 + n no fuse, hook byte n + 1 |
| 0x51F158 | 0x480280 | timed bomb detonation |
| 0x51F0F8 | `mission_loop` after the occupancy rebuild (and 0x4847C0) | start script (puts back what a saved mission had changed, e.g. blown bridges) |
| 0x51F1B8 | `mission_loop`'s first call (and 0x4847C0) | load script: copies the mission's tables into place |

`rules.MISSION_SCRIPTS[script][role]` holds the ported routines (roles: load, init,
objective, deploy, turn, speech, menu, command, scenario, bomb_rule, start, bomb);
`verify_rules.verify_missions` runs every one against the game's on random worlds (the
windows stubbed and logged, answers random and replayed, a time limit per call) and
compares the result, units, crews, groups, the DS block, bombs, the H / T / F / O layers,
the stock, the turn counter, DS:0x506651, the RNG, the exe data and the log. The
tables 0x51EAE8..0x51EC08 are the operation plan's pages (§5.22): they only draw.

**Set explosives** (0x428D80, the machine status window's pocket menu entry 7: a round of
warhead 13 with rounds left and a pocket not broken; AP = the round's +7 low 5 bits,
halved for an engineer, crew skills bit 1). Emulated 600 / 600 (`lay_explosive`):
- under that AP: 0x1E9;
- a round with warhead bit 5: 0x1BD, and on yes a mine of the unit's side on its hex;
- else the mission's bomb rule: −1 asks 0x1EA (yes / no) and the fuse list (0x1EB: 5, 10,
  ... minutes, one turn each), and the first entry of the bomb list off the map takes
  (x, y, fuse + 1, 0xFF); −2 nothing; below 0x15 the fuse list, the hook byte its value;
  0x15 and up no fuse (0xFF, so it never counts down) and the hook byte value − 0x14. The
  entry taken then is the first whose x is −1 or out of the row, or y out of 0–71.
- laid: the pocket loses a round (cleared at 0) and the caller charges the AP.

The scripts' windows: 0x43BA20 (a message, or a choice list whose label array the
script passes), `ui_message_box` 0x451FB0 (buttons DS:0x50CBC9[kind]: 了解 / 中止, 実行 /
中止; 1 for the first, 0 for the second or a cancel), 0x4521C0 (a line), 0x4DD390 (the
sortie's refusal), the explosion window 0x40F590 / 0x40F730 / 0x417410 / 0x410510 (0x417410
returns 0x80000 when the player skips; its end empties the hex of a unit at condition 0),
the radio's talk windows (0x488DE0 / 0x489140 / 0x489390; 0x489430 the portrait of a crew, 0 for crew −1), the
radar map's close (0x43F060) and redraws (0x466790, 0x4830E0, 0x4361C0, a hex 0x4F2150)
and the speech window 0x4403D0.

**The approach (0x4403D0, `rules.speech_window`; Emulated, verify_speech_window 730 / 730
at seeds 1 and 7, fixtures `speech_window`).** It opens the flight window (0x43E510(0)) and
its status list (0x43E9D0). Then, pass by pass:
- the mission's speech hook runs (table 0x51EEB8);
- of groups 0, 2, 4 with +5 set, it counts those without +3 bit 0 (still flying) and those
  with it whose next group's +5 is set;
- none of either: the dialog MES 0x1D, the end code 0x82, the window closed. The game then
  returns a local never set on that path; the ports return 0, which every caller only
  tests for an abort code;
- else a 17 ms wait, and 0x4405B0 picks the landing group: the first of 1, 3, 5 with someone
  alive (0x441FF0) and +2 bits 4–5 = 2, bits 6–7 = 0; else the first of 0, 2, 4 of type 7 or
  8 under the same tests. A group closes the window and is returned;
- none: the mission turn DS:0x50663B + 1, the status list, the next pass.
The battle runs it with the sortie's groups; with the engine's stand-in squad (no group
formed) it is skipped as before. `occupant_at` 0x46EC80, as the scripts call it,
has no bounds check (x = −1 reads the row before's last hex).

0x51F218 is per‑mission data rather than code.

`tools/mission_scripts.py` inventories all of it: for each mission, every
routine and its subroutines, the shared helpers it calls, the messages it shows
(with their text from the mission's `WMES.PCK` chunk), and the group and unit
fields it reads.
- **Size:** 226 KB of mission‑specific code, from 2.5 KB (script 5) to 27 KB (script 21).
- **Shared calls:** 112 shared or engine functions in all. The most used are a
  group scan (0x4DE090, all 22 missions), message text, `random()`, "set
  destroyed", view scrolling, a dialog (0x4DD390, choice → −100 / −101 / −102),
  a speech window (0x4403D0), and "remove unit from map" (0x47FFA0, for
  escapes).

**Group records** (DS:0x50A35C, 23 × 35 B) carry much of the mission state:
+5 looks like the number of units still present, and +33's low nibble a group
status.

**When the tables run** (read in `mission_loop` and its callers): the load script
(0x51F1B8) first; the init (0x51ECC8) in the pre‑battle screen (0x416CF0 → 0x4DD2F0);
at a new mission the turn script with stage 2 (between `start_units` and the occupancy
rebuild) and then the start script (0x51F0F8); in each turn, stage 1 after the player's
support state, stage 0 in the computer's turn after the player's upkeep; the state
check after every player command; the mission's command as unit‑menu entry 11.

**Mission 1** (script 1, PD2 chunk 0: a diversion and a capture). Emulated 800 / 800 for
the objective, init, turn script and command (`verify_m01`), 200 / 200 for the state
check:
- **State** (0x499480): the mission goes on while group 0 or group 2 has units (+5 ≠ 0)
  and a clear status (+33 & 15 = 0); otherwise dialog 0x12B ends it.
- **Objective** (0x4995E0): −1 once group 0 or 2 has a clear status, else 0x10A.
- **Init** (0x499540): camera point (5, 13), drop points cleared, DS:0x50ADB1..0x50ADF0
  copied from DS:0x524130 / 0x524150 (nothing in the code was seen to write them), and
  DS:0x506651 = 0. **Load** (0x49A700): the 14 exit hexes at 0x519FE8 → 0x519FB0.
- **Turn script** (0x49A190):
  - stage 0: the mission turn counter DS:0x50663B + 1; while the alarm has not gone up
    (DS:0x50AD6E / 0x50AD74 bit 0): if a timed explosive is about to go off (an entry
    of DS:0x50AC1C with x ≠ −1 and fewer than 2 turns), both flags and the **alert**
    (DS:0x50ADF1) are set and every computer unit (status 3–5, with a machine and
    condition, order +3 = 1x) heads for a random one of those sites (+7/+8,
    `random(n)`). Otherwise the alert goes up (DS:0x50AD74 bit 0) if fewer than 3
    player units are at full condition, a player unit is spotted, any smoke is on the
    map, fewer than 32 computer units stand, a spotted player unit is damaged, or any
    crew's combat record shows a shot. Then the speech hook (§5.9: the group flight
    engine 0x43BDB0 and the arrival scenes);
  - stage 1, once the target is recovered (DS:0x50AD7A bit 0): each player unit on an
    exit hex is asked "%s %sを脱出させますか？" (0xAA, given and family names; 実行 / 中止)
    and leaves the map (0x47FFA0) on yes, unless it carries a unit (0xAB);
  - once (DS:0x50AD4E bit 0): the group scan (0x4DE090), groups 0 and 2 placed at the
    camera point, the speech window (0x4403D0);
  - finally, with no player unit left on the map and no group 0, 2 or 4 still waiting
    (members, +2 bits 4–5 clear) while the target is not recovered, the end code
    DS:0x50ADF2 = 0x80.
- **Command** (0x499F40, unit‑menu entry 11: **indoor search**): under 20 AP, 0xA9.
  Otherwise "indoor search: 20 AP. Search?" (0xA5, はい / いいえ). On yes, on hex (47, 24) or
  (46, 24) before the target is recovered: "target found, recovered" (0xA6), 20 AP, and
  DS:0x50AD7A's low byte records the crew (bits 1–5) and bit 0. Elsewhere it looks for a
  building (terrain type 7 or 8) in the ring around the unit: found, "nothing here"
  (0xA7) and 20 AP; else "no building here" (0xA8). **Quirk:** it walks `spiral`'s
  list (pairs of ints) 4 bytes at a time as (x, y) shorts, so it really tests the T
  layer at offsets y₀, x₁, y₁, x₂, … (hexes of row 0): in practice "no building".

**Mission 2** (script 2, PD2 chunk 1: two bridges to blow, then a rescue). Emulated
2,200 / 2,200 (`verify_missions`):
- **Charges:** six points per bridge (DS:0x517F3C, x/y shorts: bridge 0 at x 21–22, y
  16–21, bridge 1 at x 13, y 53–58), their states at DS:0x50AD51 + 12 b + 2 i (low nibble
  0 none, 1 set, 2 blown). The bomb rule (0x49C2F0) finds the unit's hex among 15 entries
  (the 12, then (−1, −1)); none: −1 (an ordinary bomb). On a bridge already down: 0xA7.
  Else 0xA1 (n set, 3 − n to go) or 0xA2; an empty point asks 0xA3 (設置 / 中止) and is
  set: 0xA4 (2 − n to go) or 0xA5, then 0x15 + the point (a charge with no fuse).
- **Turn script** (0x49B850): stage 0, with a player unit active: a bridge with more than
  two charges asks 0xA8 (爆破 / 待機) after scrolling to it; yes marks its six points blown,
  clears the first bomb-list entry on each point and blows it (0x49BE70: DS:0x50AD78 bit 6
  / 7, its 16 hexes at 0x51A1E8 + 0x40 b take the broken tiles of 0x51A2E8, T and H; the
  first eight are blasted and their occupant destroyed twice over). Then the speech hook
  (0x49B490: a type-6 group holding raises the alarm DS:0x50AD70 and the alert; the flight
  turn). Stage 1: each rescue group 12–19 (type 6, holding, sub-state 2) asks "take off?"
  by its counter +0x20 (0xAC at 2, 0xAD at 1, with its call sign; 実行 / 中止): 中止 puts
  it off (DS:0x50AD75's nibble + 1; at 2 groups 0x19 / 0x1A arrive at turn + 8 / + 7, at 4
  groups 0x1B / 0x1C), 実行 lets it go (sub-state 1). The mission ends when no rescue group
  is left to wait for and no player unit stands (the exact test in `m02_turn`): the units
  carried by themselves are destroyed, the others flagged with their crews; the end code
  is 0x80 for both bridges, 0x83 for one, 0x82 for none. The first call also picks the
  computer's layout: random(3), 0 / 1 move units 56–71 to 0x51A0A8 / 0x51A1A8's set, 2
  keeps the map's.
- **Command** (0x49B500, "機体放棄 0AP"): a pilot within 2 hexes of a unit with machine 0xC
  (the rescue aircraft), with a rescue group landed, abandons and blows up its machine
  (0xAB, 了解 / 中止) and boards it (+0x33 / +0x34). Carrying a unit: 0xAE.
- **Withdraw** (0x49C130): every player unit's fate is drawn (carried ones destroyed,
  random(100) marking the crew; the others marked and destroyed or flagged on
  random(100)), then the bridge end code.
- **Init** (0x49B170): camera (8, 7), drop points (14, 7–9) and (0, 3–5), the explosives
  (round 12) topped up to 10 in the stock. **Start** (0x49C570): a blown bridge is put
  back down. **Deploy** (0x49AFA0): a drop group formed (0x12C) and a rescue group with a
  machine (0x12D).

**Mission 3** (script 3, PD2 chunk 2: a capture and an escape, built as mission 1).
Emulated 1,100 / 1,100. As mission 1 with: the target on (0x33, 0x35) / (0x34, 0x35)
(0xA6), a second lead on (0x2F, 0x18) / (0x2E, 0x18) (0xAC, DS:0x50AD7A bit 7); the
exits (14) and landing hexes in tables the load script copies (0x51A418, 0x51A488,
0x51A4B8); the alarm under 5 fit player units (not 3), no machine check for the units
sent to a fused bomb, and a damaged computer unit raising it too; group 2's arrival lines
0xAE / 0xAD. At the end (no player unit on the map, nobody left waiting) every player
unit's fate is drawn (0x49E480) and the end code is 0x80 with the target found and its
finder alive, 0x83 with only the second lead, else 0x82 (the withdraw gives the code
without the draws). Init: camera (5, 13), every combat record's kills, shots and hits
cleared, DS:0x506651 = 0xA8.

**Mission 4** (script 4, PD2 chunk 3: hold the enemy while the division arrives; four
demolitions). Emulated 1,300 / 1,300:
- **Turn script** (0x49F300): stage 0 counts the computer units that get past the bottom
  edge (x > 1, y > 0x45: they leave their group, DS:0x50AD78 bits 1–5, to 20) and shows
  the count (0xA1: n, 21 − n); during the enemy's retreat (DS:0x50AD70 bit 0) units past
  x 0x23 at y < 3 leave their groups. Six turns into the retreat, with a player unit on
  the map, the operation succeeds (0x49FBA0: the radio, 0xA2 / 0xA3; 0x80 with fewer than
  10 through, else 0x83). Stage 1: under 120 computer units fit, the alert and their
  destinations cleared; under 50 left, the retreat: every computer unit on the map takes
  order 5, every computer group leaves for one of the computer's points (random(3)), the
  64 pairs at DS:0x50DC78 are filled (0x27–0x3D, 1). With no player unit on the map, or
  more than 20 through (0x49FDB0: 0xA4 / 0xA5), 0x82.
- **The end's fates** (0x49FFD0): on 0x82 every member of groups 0–19 is drawn on
  random(100) (flagged, destroyed, the crew marked); on 0x80 / 0x83 a destroyed member
  marks its crew when random(100) % 3 is 1. The withdraw is 0x82 with these fates.
- **Demolitions:** the bomb rule (0x49F710) gives the site 1–4 for a charge laid on its
  hexes (a fuse is asked; the hook byte is the site); the bomb hook (0x49F9C0) breaks the
  site's 8 or 9 hexes (tables 0x51A560 / 0x51A5B0 / 0x51A610 / 0x51A660 of 5 B: x, y and
  the T byte; H = 0x1E) and sets its flag (DS:0x50AD50 + 2 i). The start script puts the
  broken hexes back (and runs the bomb hook on entries 1–4 first, a quirk).
- **Command** (0x49F2B0, "状況確認 0AP"): the count (0xA1). Init (0x49F050): camera (7, 7),
  the player's drop points (14, 9), (14, 11), (11, 14). No deploy check.

**Mission 5** (script 5, PD2 chunk 4: clear the enemy out of rows 15–51). Emulated
900 / 900. Stage 0 runs the flight turn; stage 1 ends the mission with 0x80 when no
computer unit (on duty, with condition, not destroyed, on the map) stands in rows 15–51,
0x83 when none is left at all, 0x82 when no player unit is; the end first draws for each
destroyed player unit (random(100) odd marks its crew, +6 bit 1; 0x4A0FC0). The withdraw
(0x4A0F10) gives 0x80 with no computer unit left with condition, else 0x82 with one in the
rows and 0x83 without. The command ("状況確認 0AP") says whether one is still in the rows
(0x127 / 0x126). Init: camera (7, 7), the player's drop points (9, 0), (10, 0), (11, 0).

**Mission 6** (script 6, PD2 chunk 5: inspect the cargo of the trailers, units 42–49,
before they drive off). Emulated 900 / 900:
- **Command** (0x4A17A0, "積荷検分 20AP"): the trailers on the six hexes round the unit are
  marked (F bit 1, set_target_mark); the player clicks one (ui_map_click mode 2): one
  not inspected asks 0xA3 (実行 / 中止) and on 実行 is inspected (flag bit 1, 0xA4, 20 AP,
  DS:0x50AD6F's nibble + 1); one inspected says 0xA2; the marks are cleared
  (ui_map_hover_clear). Under 20 AP: 0xA1; no trailer next to it: 0xA5.
- **Turn script** (0x4A1BE0): stage 0, a trailer on column 1 or past 0x44 leaves the map,
  the flight turn, 0xA7 (the count). Stage 1: a player unit past column 0x44 is asked
  0xA6 (実行 / 中止) and leaves; the result (DS:0x50AD71's nibble) becomes 2 with all 8
  inspected, 1 with more than 3. With no player unit or no computer unit left, the result
  is set when the computer's side is gone, and the end code is 0x80 (result 2), 0x83 (1)
  or 0x82, after the fates (0x4A2080: a destroyed player unit marks its crew unless
  random(100) & 3 is 2). A first inspection raises the alert (DS:0x50AD76).
- **Withdraw** (0x4A2000): the same code, the player units still on the map destroyed
  first unless random(100) & 3 is 2. Init: camera (6, 6), drop points (4–6, 0) and
  (14, 5–7).

**Mission 7** (script 7, PD2 chunk 6: find the President's son among the buildings, then
fly him out). Emulated 1,300 / 1,300:
- **Search** (0x4A2E50 before the find, "人質捜索 15AP"): 0xA6 (実行 / 中止), 15 AP; ten points
  (DS:0x51A828) in two sets of five, each with a flag at DS:0x50AD4E + 2 × its byte at
  0x51A878; the set searched first is noted (DS:0x50AD6E bit 6 / 7) and the target is
  found (0xA1; bit 0, the finder's crew in bits 1–5) when the other set was noted first
  and all five of this one are searched; else 0xA2; a point searched before 0xA4; off
  the points 0xA3. **After the find** ("機体放棄 0AP") the pilot boards the rescue aircraft
  as in mission 2 (0xA7 / 0xA8 / 0xA9 / 0xB4), the finder aboard setting DS:0x50AD6F
  bit 0. The menu hook switches the label by DS:0x50AD6E bit 0.
- **Turn script** (0x4A3470): stage 1, before the alarm (DS:0x50AD80), a walk over the
  units counts the player's spotted, damaged and destroyed ones and the damaged computer
  units; at the first unit on duty after which one is set, the alarm: the alert, groups
  25–30 head for the camera point with +0x1C = 7, 0xE, 0x15, 0x1C and, for 29 and 30, two
  bytes of the caller's stack (mission_loop's saved EDI: not known statically; the battle
  leaves them). **Quirk:** the alarm sets the walk's counter back to 0x1F but not its
  pointer, so the walk runs on past unit 253 through the memory after the table,
  repeating the alarm. Then the rescue group 12, landed, asks "take off?" by its counter
  (0xB2 / 0xB3, はい / いいえ). The first call opens with a radio scene: a short one (0xAA)
  that puts groups 0, 2, 4's members on (4, 4) when the first formed group's type nibble
  is 0, else the submarine launch (0xAB–0xB1, a pause 0x453CD0) and DS:0x50AD4E bit 6.
- **End** (any stage): with no player unit on the map, the rescue gone (DS:0x50AD82) or
  group 12 empty: the fates (0x4A47B0: the VTOLs' passengers, every player unit drawn on
  random(100)) and 0x82 without the find, 0x80 with the finder intact and aboard before
  turn 20, else 0x83. The withdraw gives the same.
- **Demolitions:** eight sites (the bomb rule 0x4A3F50), the bomb hook (0x4A4520) sets
  their flags and tiles (H 0x1C on six bridge hexes, else 0x1E) and damages a unit on a
  bridge hex (+1 & 0xEB | 0x28); a hook byte outside 1–8 makes the game read low memory.
  The start script puts the tiles back. The load script copies the tables in 30 pieces.
- **Deploy** (0x4A29D0): the drop groups must share their task (0x12B) and the rescue
  group 12 be formed (0x12C).

**Mission 8** (script 8, PD2 chunk 7: destroy units 40–45, then leave by submarine).
Emulated 1,300 / 1,300:
- **Pickup call** (0x4A5A60, "回収依頼 8AP"; the menu hook writes the digit 0x51AED2 as '4'
  for a crew with skills bit 2, and drops the entry once the call is made): under the AP
  0xA1. Else 0xA2 (はい / いいえ); on はい DS:0x50AD6E bit 0, the AP spent, the radio (the
  unit's crew, 0xA3), the pickup point (0x51AEFC, three choices 0x51AD78: the west quay,
  the cape's quay, the east beach → DS:0x50AD6F's nibble 1–3) and the submarine's 0xC3.
  With the radar map open it is closed (0x43F060) and the unit panel (0x466790), the map
  (0x4830E0) and the date window (0x4361C0) are redrawn.
- **Turn script** (0x4A5DF0). Stage 0, after the call: the first time the submarine
  answers (0xAE, then 0xC4, or 0xAF after the alarm), surfaces (DS:0x50AD72 bit 0) and its
  pier appears (the start script 0x4A7240: 8, 8 or 6 hexes of 0x51ADE8 / 0x51AE38 /
  0x51AE88, H 0x1E); then its wait counter (bits 1–5) counts the turns to 6; at 2 the scene
  0xB0–0xB6, at 4 the scene 0xB7–0xC1 (the captain waits after all). Then the flight turn.
  Stage 1: before the alarm (DS:0x50AD70) any spotted, damaged or destroyed player unit,
  or a damaged one of units 40–45, raises it: the alert, groups 21–31 head for the camera
  point (+0x1C from a 10‑byte local table; group 31 reads the byte after it, never set),
  groups 32–35 one row above it with +0x1D = turn + 5, 8, 11, 14. Once the submarine is
  up, each player unit on the chosen point's area (x 0–12, y 28–35; x 26–36, y 55–62; x
  61–70, y 18–29) is asked 0xC2 (its crew's names) and leaves the map on はい.
- **The first call:** groups 0, 2, 4 land on the points their +0x1F picks (0x51AC58 /
  0x51ACB8 / 0x51AD18; another value reads the stack or low memory), the radar map, the
  landing scene 0xA4–0xAD, group 0 holds at the camera point, and units 40–45 go to six
  of the twelve points of 0x51AD88 (random(12), each point used once).
- **End:** with no player unit on the map (any stage) or at the withdraw: 0x80 with all
  six of units 40–45 destroyed, 0x83 with five, else 0x82; the fates (0x4A7410): each
  player unit on the map, unless random(100) & 3 is 2, marks its crew and is flagged (odd
  random(100)) or destroyed; a destroyed one, unless random(100) & 3 is 2, marks its crew
  bit 0 or 1. Init: camera (7, 7), the computer's points (0, 6), (4, 0), (11, 0),
  DS:0x506651 = 0xD3. The load script copies the seven tables.

**Mission 9** (script 9, PD2 chunk 8: find the dry test shaft; two bridges). Emulated
1,300 / 1,300. The command ("坑内確認 25AP", 0x4A8380) checks a shaft: on four decoy hexes
0xA2 then 0xA3 (seawater), on the four test shafts (DS:0x51AFD0) 0xA2 and the shaft's
flag (DS:0x50AD70 + 2 i); all four checked: 0xA4 and DS:0x50AD6E bit 0; under 25 AP
0xA1, elsewhere 0xA5. Stage 1 ends the mission when either side has no unit on the map
(the enemy gone: DS:0x50AD78 bit 0): 0x80 with the shafts done and the enemy gone, 0x83
with one of the two, else 0x82, after the fates (0x4A8A10: a destroyed player unit marks
its crew when random(100) & 3 is 2; at the withdraw each player unit on the map is first
destroyed on that draw). Two demolition sites: the bomb rule (charge points 0x51AFF0 /
0x51B010 → 1 / 2), the bomb hook breaks 9 hexes each (0x51B030 / 0x51B090, H 0x22; flags
DS:0x50AD50 / 0x50AD52), the start script restores them. Init: camera (7, 7).

**Mission 10** (script 10, PD2 chunk 9: the last mission; ten demolition sites, then the
control room). Emulated 1,300 / 1,300:
- **Init** (0x4A9240): camera (7, 7), every drop point cleared, DS:0x506651 = 0x101 (a
  word). On a new mission (DS:0x50AD94 = 0; else it returns that byte), every crew 0–63
  in service (+4 not after DS:0x50AD92, +2 = 0) has its unit unequipped (0x457130: the
  machine, launchers and rounds back to stock) and, in a group, leaves it
  (group_drop_player 0x4549B0; not listed: the note 0x1CE, whose negative answer is
  returned) and loses flag bit 2 (0x4EE800). Then the stock is set to a fixed issue (39
  stores over DS:0x506654–0x506733: launchers 0x0C / 0x18, rounds 0x3C, the rest 0;
  `rules.M10_STOCK`). It returns 0x3C3C3C3C, its last store.
- **Turn script** (0x4A99F0): stage 0 the turn counter and the flight turn; the first
  call holds group 0 at the camera point (+0x1C = +0x22 = 0), puts its members on the
  successive points of 0x51B1A0 and plays the radio (0x121, 0x122); with no member left
  in groups 0, 2 and 4, 0x82.
- **Command** (0x4A9700, "状態確認 30AP"): under 30 AP 0xA1; on the control room hex
  (0x24, 0x29) the radio 0xA2 with the time (0x453900: (turn + DS:0x506651) × 5 minutes,
  "HH:MM" written over DS:0x515170) and 0xA3, the radar map closed as in mission 8, and
  the end code 0x80 (result 1); elsewhere 0xA4.
- **Demolitions:** the bomb rule (0x4A9C10) gives site n (1–10) for a charge on one of
  its six points (0x51B200 + 0x30 (n − 1)); the bomb hook (0x4AA190) sets the site's
  flag (DS:0x50AD50 + 2 (n − 1)), turns the guards of sites 2–9 to their alert orders
  (+3 = +3 >> 4 | +3 & 0xF0 for each member slot of their groups; an empty slot, 0xFF,
  reaches unit 255, i.e. group 0's +3), site 10 raises the alert, and the site's 14 hexes
  take their T and H bytes (0x51B3E0 + 0xB0 (n − 1), 6 B entries), each redrawn. Another
  hook byte reads low memory. The start script breaks the blown sites again; the
  withdraw is 0x82.

**DASH mission 2** (script 12, DASH chunk 1: hold the airport's north gate while two
enemy sapper groups blow its walls). Emulated 1,300 / 1,300:
- **The sappers:** groups 21 and 26 carry rounds 12 to four sites (group 21: sites 1 then
  4, its stage in DS:0x50AD50 bits 1–5 and fuse in DS:0x50AD51's nibble; group 26: sites
  2 then 3, DS:0x50AD52 / 0x50AD53; DS:0x50AD8A / 0x50AD8C count the blasts for the start
  script). In stage 1 a unit with a round 12 standing on a site's two charge hexes lays it
  (the pocket cleared, the fuse 2, its group heading 4 rows up); a fuse at 0 blows the
  site (0x4B0670, live: the explosion window, each of its 15 hexes blasted and its occupant
  hit twice by a no‑shooter blast, `fire_damage` / `apply_hit` with slot 12 and mode 4,
  then the broken tiles, each hex redrawn), the alert goes up and the group moves on. A
  group with no round left takes a destination from a table on both stages (fixed points
  (0x41, 0x3C) / (0x46, 0x46) or one of two hexes by random(2) for x and y). **Quirk:**
  after site 2 the destinations are written for group 26's members by group 21's slots
  (an empty slot of group 26 reaches unit 255, i.e. the group table).
- **The enemy's retreat:** with more than 49 computer units destroyed (counted on top of
  group 21's rounds: the routine reuses the counter) every computer group runs for the
  nearer map edge (DS:0x50AD76 bit 0); stage 0 then takes its units on row or column 1 off
  the map, and after six turns of it with player units on the map the mission is won
  (0xAC, DS:0x50AD81 nibble 1, 0x80). Two player units past (0x20, 0x26) inside rows
  0x26–0x2F for three turns send both sapper groups home (stages 4).
- **Defeat:** more than four enemy units past (0x3D, 0x37) end it (0xA9 / 0xAA, or the
  lost scene 0x4B0A10 with group 0 gone; DS:0x50AD7F 2), as does losing every ground unit
  (0x4B0A10, DS:0x50AD7D 2; during the retreat 0xA1–0xA5 and nibble 1, a win). The end code
  (0x4B0960) is 0x80 with DS:0x50AD7D or 0x50AD81 at 1, else the fates (a destroyed unit
  with condition marks its crew bit 1 unless random(100) & 3 is 2) and 0x82; the withdraw
  gives 0x83 during the retreat.
- **Command** ("状況確認 0AP", 0x4AE930): the count of enemy units past (0x3D, 0x37)
  (0xAD). Objective (0x4AE730): 0x10A, 0x10B or −1 by the groups' status nibbles. Init:
  camera (0xB, 7), drop points (0xE, 7–9), the computer's (0, 3–5), stock byte
  DS:0x5066E0 = 0, DS:0x506651 = 0x36. The first call lands group 0 on 0x51C0A8's points;
  the start script blasts the counted sites again (not live).

**DASH mission 3** (script 14, DASH chunk 3: hold Bronax airport until the reserve comes).
Emulated 1,300 / 1,300:
- **The reserve** (stage 0, once, DS:0x50AD8C bit 0): with player units on the map and
  the turn counter at 15 (10 once a unit is lost), the crews waiting (+4 = 3, +2 = 0) are
  called up: three ground crews (+3 = 0) into group 2, two air crews into group 3, then
  three and two more into groups 4 and 5; each crew +4 = 2 (+6 bits 0–1, +7 cleared), its
  unit (the same number) made ready (condition from its machine's +2, launchers' bits
  4–5 cleared, pockets refilled to the round's +0 & 0x3F, +1 = 0, +2's low nibble). An air
  group short of half its ground group stops the turn with the debug line "Bad condition"
  (0x51C8AC / 0x51C8BC; 0x10000 or the window's code). With an air group formed: the radar,
  the called-up crews on duty take +4 = DS:0x50AD8E and their unit flag bit 2, and the
  radio (0xA6–0xAA, the arrival time turn + 4 by 0x453900).
- **Stage 1:** groups 20 / 21 are sent in (DS:0x50AD50 bit 0, the alert 2) when group 8 or
  10 has taken off, or once the reserve is in and more than 49 units are lost
  (0x4BAD80); under 25 computer units left, every computer unit retreats (orders 5, to
  the nearer of column 0x45 / row 0x46, columns 0x2A / 0x2D shifted left; DS:0x50AD76),
  and stage 0 takes those reaching it off the map. Groups 22–31 with no member left on
  the map are sent to their fallback points (8, 0xE) / (0xE, 8).
- **End:** with groups 0 and 2 empty, 0x82 (and a scene when the reserve's air groups
  still fly), or 0x80 during the retreat (0xB5–0xB7); six retreat turns with them alive:
  0x80 (0xB5, 0xB8, 0xB6). The fates (0x4BAB60) by the code: 0x82 two even random(100)
  destroy a member (a third marks its crew), 0x80 / 0x83 random(100) % 3 = 1 marks a
  destroyed member's crew. The withdraw is 0x82 and sends the called-up crews not on the
  map back to waiting. Init: camera (0xC, 8), DS:0x506651 = 0x5A. No unit command.
- `take_off_map` (0x47FEE0) and 0x47FFA0 read the status from the crew table by the unit's
  signed crew number: a number below 0 reads the stock before the table (found here).
  Every read of a unit's crew record does the same (`World.crew_of`, GDScript `ucrew`):
  a crew number below 0 or past 63 reads the memory around the table, not a wrapped crew.

**DASH mission 4** (script 15, DASH chunk 4: get four trailers, units 27–30, out by column 1
across two bridges with gates). Emulated 1,300 / 1,300:
- **The gates** (A on (0x34, 0x28), B on (0x13, 0x1C); DS:0x50AD68 bit 6 / 7 open): the unit
  command on a gate hex (20 AP; "ゲート 20AP", DS:0x51CB00) opens it (0xB6, its four hexes'
  tiles 199–0xCA, DS:0x50AD6E / 0x50AD70 bit 6) or closes it (0xB7; not with a unit in the
  way, 0xB9 with its machine's name), then 0xB8; a blown bridge gives 0xBA, a blown gate
  0xBB. Elsewhere, before the trailers are called (bit 0), "通信 10AP" (DS:0x51CAF0) and
  0xBC call them (units 27–30 +0x36 = 0; the AP spent first and given back on 中止).
  Under the AP 0x1E. In stage 0 an enemy on a gate hex opens again a gate opened before, and
  sends units heading for an open gate to a random one of its bridge's charge points.
- **The bridges:** three charges on a bridge's points (0x51CA50 / 0x51CA90, flags
  DS:0x50AD80 / 0x50AD72 + 2 i; 0xC0, 0xC1, 0xC2 and 0xC5, the bomb rule returning 0x15 /
  0x16 with no fuse) arm it (DS:0x50AD51 / 0x50AD53 nibble 1): stage 0 asks 0xBD and blows
  it (0x4BEA50: five hexes blasted, occupants hit twice by a no‑shooter blast, the twelve
  span hexes broken). It also goes by itself when a trailer comes within reach and two
  enemy units stand on its points. **Quirk:** the third charge on bridge A does not mark
  its point. The far banks' walls and the gates take charges too (bomb rule 3 / 4 / 5 / 6;
  the bomb hook breaks them by the entry's hex, 0x4BED30).
- **Stage 1:** the reinforcements (groups 23–26 arrived at their targets send groups 31,
  38, 39 / 32, 40, 41 to the camera point), the enemy called out to an open gate or a blown
  bridge (DS:0x50AD6F / 0x50AD71; for B their units' set mode + 4), and each trailer on
  column 1 leaves the map (0xCA, DS:0x50AD68 bits 1–5 + 1).
- **End:** with no trailer on the map, or no player unit or trailer carrying one, the end
  code (0x4BF2D0): four away 0x80, some 0x83, none 0x82, then the fates (0x4BF310, read in
  the disassembly: a destroyed unit marks its crew bit 1 on an odd random(100), else bit 0
  under 35; a damaged ground machine with 0x82 under 40 marks bit 0 and under 60 is
  destroyed). The withdraw gives the code without the fates. The first call sets the
  enemy's timetable by group 0's +0x1F, lands the trailers (0x51C920) and plays the
  launch scene. Init: DS:0x506651 = 0x54, the stock of rounds 12 topped to 14 with those
  loaded. **Quirk:** 0xCE and 0xD1 format two and four numbers from one argument.

**DASH mission 5** (script 16, DASH chunk 5: recover the research data from two buildings
and leave by air). Emulated 1,300 / 1,300:
- **Board** ("回収 0AP", DS:0x51D240, shown with a VTOL or transport, machine 0xC / 7, within
  two hexes): one in reach is taken, several are marked and clicked (0xAC confirms, 0xAB
  for a full transport); a transport with room takes the unit aboard (0xAD; +0x33 /
  +0x34, off the map, result −1), a VTOL or a full transport takes the crew only (0xA1:
  the machine blown in the explosion window, condition 0).
- **Survey** ("建物調査 20AP", DS:0x51D250) on (0xE, 7) / (0x1C, 0x24): five steps of 20 %
  (DS:0x50AD6E / 0x50AD70 bits 1–5, 0xAA / 0xA4, 0xA6 / 0xA5, 0xA7; bit 0 done); blown
  (DS:0x50AD62 / 0x50AD64) 0xA2, done 0xA3. **Quirk:** an abort of the confirmation box
  returns the answer of the message before it. From the third step on, each player turn
  advances the building's self-destruct (DS:0x50AD72 / 0x50AD74 bits 1–5, 0xA8, then 0xAE
  each computer turn) and at 6 it blows (sites 10 / 11).
- **Sites:** eleven (16‑B entries x, y, T, H as ints: sites 1–9 on row 0x40, two hexes per
  column pair); the bomb rule gives the site (fused, hook byte n) unless blown (0xA2) or
  already charged (0xA9); the bomb hook marks DS:0x50AD4E + 2 n (n unchecked) and blows it
  (occupants destroyed twice over). Sites 4–6 or the buildings call groups 27–29 in.
- **Stage 1:** the rescue groups 12–19 (type 6x) ask to take off (0xB2 / 0xB3, as mission
  7's); the mission ends when no rescue group waits and nobody is left (the exact test
  in `m16_turn`): 0x80 with both buildings done, 0x83 with only the second after three
  steps of the first, else 0x82, and the fates (0x4C1FE0, mission 7's for VTOLs and
  transports). Deploy (0x4C0900): 0x128 (naming the group: its call sign, DS:0x50C7E5 by its +1) for a
  rescue group with the wrong machines, 0x127
  with none. Init: camera (3, 4), DS:0x506651 = 0x66.

**DASH mission 6** (script 17, DASH chunk 6: three demolitions on the tidal flats, then away
by air). Emulated 1,300 / 1,300:
- **The tide:** the level is (turn ÷ 6) mod 10, mapped 0–5 → 3–8 and 6–9 → 7–4; when it
  changes (DS:0x50AD7C bits 1–5), rows 0x24–0x46 of the T layer take MAP_CHG.PCK's entry
  for it (0x4C4B70: 72 × 35 tile bytes read from the file, each hex redrawn; the import
  exports the entries as `map_chg`), and site 3's tiles are put back if it is blown. A
  failed or short read gives 0x10000.
- **Sites:** the bomb rule gives 1 / 2 / 3 on (0x22, 0xD), (0x41, 0xB), (0x27, 0x41) (fused);
  the bomb hook breaks its twelve hexes (6‑B entries) and sets DS:0x50AD50 / 52 / 54. The
  end code (0x4C4830) is 0x80 with all three, else 0x82, and the fates (0x4C4870, one pass:
  VTOLs and transports and their passengers as mission 5's, other units as mission 7's).
- **Stage 1:** groups 25, 23 (with group 26's flags: a quirk), 26 (tide level 5 or 6) and
  27 (site 1 blown) are sent to the camera point; the rescue groups and the end test as
  mission 5's. The unit command only boards (mission 5's). The deploy check wants three
  rounds 12 in groups 0, 2, 4 (0x12E) and mission 5's rescue groups (0x130, naming the group by its call sign / 0x12F).
  Init: camera (7, 0xB), DS:0x506651 = 0x30.

**DASH mission 7** (script 18, DASH chunk 7: hold the trenches until the 24th Combat Unit
lands). Emulated 1,300 / 1,300. Stage 0 takes every computer unit past row 0x45 off the map
and counts it (DS:0x50AD5A bits 1–5, 0xB9 while under 21). Every stage (after the first
call): more than 20 through with player units left ends it at 0x82 (the scene 0xB0–0xB8);
else group 19 landed with player units counts the six trench zones the enemy (status 3)
still holds (0x4C6E90: six dword counters at DS:0x5242F0, in the exe's zeroed data, which
the import now carries up to 0x526000): none 0x80, one or two 0x83, more 0x82 (0xA2–0xA6
or 0xA7–0xAF with the free count); no player unit left 0x82 (0xBA–0xBC). The speaker is
unit 1 or 16 on the map, else the lead crew of group 4, 0, 2 or 4 (0x4C7240: none, the
debug line "no members left"). The fates: every unit on duty destroyed or without
condition, on random(100) & 3 ≠ 2 with 0x82 or an odd one otherwise, marks its crew and
is flagged or destroyed. The withdraw is 0x82 with the fates. Init: camera (7, 7),
DS:0x506651 = 0x54. No unit command.

**DASH mission 8** (script 19, DASH chunk 8: survey the empty town, then take a helicopter).
Emulated 1,300 / 1,300:
- **Survey** (the unit command, 調査, label DS:0x51D838): 0xC9 asks how thoroughly (中断する /
  軽く 5 AP / 普通に 10 AP / 詳しく 15 AP); on one of sixteen points (0x51D7B8; points 0 and 1
  are building 1) building i's progress (DS:0x50AD4E + 2 i bits 1–5, full at 0x14) gains the
  choice (twice with the pilot's skill, crew +8 bit 0); a full one gives the AP back. Its
  line by building and progress (0xCD–0xE6; buildings 1, 4 and 6 with building 1 blown give
  the AP back and 0xE7, after the progress was added); a building's find when it reaches full
  (bit 6; buildings 1–6) moves the story step (DS:0x50AD6E bits 1–5) on; then 0xCC with the
  percentage. Off the points 0xE7 (the AP given back).
- **Capture** (once DS:0x50AD6E bit 6 is set, 奪取 10 AP, label DS:0x51D848; none on the
  captured helicopter, machine 0x1D): a computer helicopter (machine 0x1F) on or next to the
  unit, after ui_message_box 0xCB (0xC8 none, 0xCA while carrying): the two records swap
  (each keeps its crew), the unit becomes machine 0x1D (status 0, its AP), the other is blown
  up and destroyed; 10 AP. The start hook makes machine 0x1F machine 0x1D's record (+0 0x27,
  +4 / +5 8, +6 3, +0x1A 0x18, and its names) and redraws the blown buildings.
- **Charges:** the bomb rule gives 1 on (0xE, 0x35) / (0xE, 0x39) while building 1 stands
  (past half its survey after ui_message_box 0xA1), else the point's building 2–15 unless it
  is blown (4 and 6 also need building 1). The bomb hook sets the building's bit 0 and breaks
  it (0x4CB450: building 1 from MAP_CHG.PCK entry 9, its hexes' mines cleared and their
  occupants losing random(20) + 1; the others' fixed tiles); building 1 also blasts five hexes,
  waits a second (ui_wait) and destroys every unit on duty west of x 0x20, south of y 0x22.
- **Stage 0:** the flight turn; until the sequence ends (DS:0x50AD6E bit 0) a radio call by
  story step (the HQ "Beachside Café" and the squad's name, DS:0x51F218 by its group): step
  0 with three of buildings 7–14 found (0xA3–0xA5) or computer loaders seen (0xA6–0xAB);
  steps 1–5 the finds' calls (0xAC–0xBC); step 6 the end of the survey: two of group 20 in
  sight open the capture (0xBD), else 0xBE; then groups 6 and 8 leave. At steps 4–5 a
  counter (DS:0x50AD8D) calls the return (0xBF–0xC5) after three turns; the losses of groups
  21 / 22 (0xC6 / 0xC7). Groups 6 / 8 and 21 / 22 fight off the map (random(16) picks a
  target, random(10) + 1 damage).
- **Stage 1:** a player unit on column 1 or row 0x46 is asked 0xAA (了解 / 中止): yes takes it
  (and what it carries) off the map (the captured helicopter's pilot's +4 = DS:0x50AD92 + 2);
  none left: the end code. Groups 30 / 31 / 32 fly in at turns 10 / 7 / 4; groups 21 / 22 head
  for the camera when groups 6 / 8 are gone. The first call lays MAP_CHG.PCK entry 10's mines
  (the computer's side if unit 0x28's status is 3 or more), places groups 0 and 2 (0x51D6D8 /
  0x51D748) and plays the arrival (0xF2–0xF4).
- **End** (0x4CB350): the fates (each unit on duty intact on the map destroyed on random(100)
  & 3 = 2, a destroyed one's crew marked on another), then 0x80 at story step 6, 0x83 past
  step 3 or with building 3 or 5 fully surveyed, else 0x82. The deploy check always passes.
  Init: camera (4, 0xB), DS:0x506651 = 0xF0.

**DASH mission 9** (script 20, DASH chunk 9: bring the dome down on the tunnels). Emulated
1,300 / 1,300:
- **Bulkheads:** four, east (0x3A, 0x21), south (0x20, 0x3D), west (0x0A, 0x21), north
  (0x20, 0x0B); each one's state is DS:0x50AD72 / 74 / 76 / 78 bits 1–5 (0 open, 2 shut,
  4 blown while shut, 6 wrecked while open). The unit command (entry 11, 操作 10 AP, label
  DS:0x51E1E8; under 10 AP 0x1E, off the four hexes 0xA7, wrecked 0xA8) opens a shut one
  (tiles 12 + s, 0xAC) or shuts an open one when its 4–5 hexes are clear (else 0xA6):
  tiles 8 + s, then any charges laid in it (the bomb rule set its DS:0x50AD68 + 2 s bit 6,
  hook byte 0xD + s) go off, each blasted (until skipped) and freed, and the bulkhead is
  blown (tiles 4 + s, DS:0x50AD60 + 2 s |= 1, 0xAA); else 0xAB. Both cost 10 AP.
- **Pillars:** eight charge points (0x51DC28), two per section; the bomb rule (0x4D01B0)
  says 0xA1 / 0xA2 (neither / one of the pair set), 0xA5 and -2 when that point has its
  charge, else asks 0xA3 (設置 / 中止): yes sets DS:0x50AD4E + 2 n's state to 2, 0xA4,
  and fuses the charge with hook byte n (1–8). The bulkheads' charge hexes (6 each) give
  9–12. The bomb hook (0x4D0790): 9–12 blow a shut bulkhead; 1–8 bring their section
  down while it stands: its bulkhead open becomes 6, shut is blown; DS:0x50AD50 + 4 w and
  + 2 |= 1, the ruin, the section's counter (DS:0x50AD7C + 2 w bits 1–5) + 1.
- **Tiles** (0x4D0E70): sets 0–3 are a section's ruin, MAP_CHG.PCK's entry 0xC / 0xE /
  0xD / 0xB read as 4‑byte records (x, y, T, H), each hex's occupant destroyed with what
  it carries (0x4D1BB0); then the section's quarter is cleared to T 0, H 0x3E (section 0
  also (0x46, 0x1C) and (0x26, 0x1F) / (0x27, 0x1F) with T 0x8C / 0xA7). Sets 4–15 are
  6‑byte tables (x, y, T, H; 4–7 destroy the occupants). A missing entry gives 0x10000.
  The start hook puts back each bulkhead's tiles (shut 8 + s, blown 4 + s) and the fallen
  sections' ruins.
- **Stage 0:** the turn count and the flight turn; the alarm DS:0x50AD7A (bit 0 set when
  a computer unit is damaged or destroyed or a player unit is seen (flag 0x10); then its
  count goes up each turn, and at 5 groups 20–31 get +0x1D = the turn + 1); each shut
  bulkhead with a computer unit on its three outer hexes counts a turn in the low nibble
  of the byte after its state, and past 6 it is blown (scrolled to, blasted, tiles 4 + s).
- **Stage 1:** a player unit on an exit hex ((0x26, 0x27), (0x1F, 0x27), (0x1F, 0x1F),
  (0x26, 0x1F)) is asked 0xA9 with its pilot's name (脱出 / 中止): yes takes it (and what
  it carries) off the map. All four sections down: 0x80 and the fates. Then each
  bulkhead's guard groups (20/21, 22/23, 24/25, 26/27): shut with their members inside its
  box (0x4D1AE0), they head for its hex (+7 / +8); else their +4 low bits take the
  bulkhead's number and +7 / +8 are cleared.
- **End:** no player unit on the map, or the withdraw: the end code (0x4D0C10) first sets
  off each standing section's first charge (scrolled to, blasted, the ruin, the counter);
  four sections down 0x80, three 0x83, fewer 0x82; the fates (0x4D0DE0, the same for every
  code) mark the crew of every unit on duty except those intact, with condition and off
  the map. A window's abort code from it is lost: the turn and the withdraw store its low
  byte (0) as the end code. The first call places groups 0, 2, 4 at the camera with their
  members on the points of 0x51DAA8 / 0x51DB28 / 0x51DBA8 (one per member present).
  The deploy check counts rounds 12 of groups 0, 2 and 4's members whose "crew" (the table
  indexed by the unit's number, a quirk) has +3 clear: three or fewer, 0x132. Init:
  camera (5, 5), DS:0x506651 = 0x101.

**DASH mission 11** (script 11, DASH chunk 0: hold the bridges and the dam while the
division withdraws). Emulated 1,300 / 1,300:
- **Bridges:** A at (0x1A–0x1C, 0x24), B at (0x1D–0x1F, 0x3A). The bomb rule fuses a charge
  on one standing (0xAE: hook byte 1 / 2; already set 0xAD); a charge going off on row 0x24
  / 0x3A brings A (DS:0x50AD56 bit 7) / B (DS:0x50AD57 low nibble) down: its tile set
  (0x4AD1F0, 0x51BCF8: rows of 3 and 4 (T, H), sets 0 and 2 destroying the occupants). Both
  down: group 20's held members (orders 0xF) attack and units 0x9E–0xCD's +4 low nibble
  random(7) + 1.
- **Dam:** two charges on (0x14–0x17, 0x15) (0xAF, then another hex 0xB1 / 0xB2; DS:0x50AD54
  bits 6 / 7), laid with no fuse; stage 1 then asks 0xAC: yes breaches it (0x4AD420: rows
  0x15 / 0x16 blasted and retiled from 0x51BD68, their occupants destroyed), floods the
  valley (MAP_CHG.PCK entries 0–2, 0x4ACD00) and destroys every unit on a hex of height
  0x1E; DS:0x50AD58 counts 14 turns, then the second flood.
- **Stage 0:** group 19 near the west edge (+0x16 under 2) starts the withdrawal call
  (0xB6–0xBB; DS:0x50AD60 bit 0) and clears the computer's destinations; until then
  computer units reaching column 1 leave the map and count (DS:0x50AD62), computer groups
  at the camera with nothing on the map turn back; 20 of them through with a group past
  column 4 ends it (0xBC / 0xBD, DS:0x50AD64); groups of type 0xF at column 5–6 bring the
  call 0xBE–0xC2 (DS:0x50AD76 bit 6).
- **Stage 1:** group 20's held members released (one or two at random), the player's units
  on column 1 asked 0xAA (they and what they carry leave), groups 24 / 25 sent to the
  camera once at most 20 computer units remain or from turn 12.
- **End:** nobody left on the map (units 0x1B–0x1E aside), the withdraw (DS:0x50AD64 |= 1)
  or the failed call: 0x80 / 0x83 (more than 40 computer units left) with the withdrawal
  called and not failed, else 0x82; the fates (0x4AD790: each unit on duty with condition,
  intact on the map, destroyed unless random(100) & 3 = 2, the destroyed ones' crews marked
  on the same odds). The start hook redraws the dam and bridges and makes machine 0x1F
  machine 0x1E's record. Init: camera (7, 7), DS:0x506651 = 0x47. No unit command.

**DASH mission 10** (script 21, DASH chunk 10: the enemy base on Corleo Island). Emulated
1,300 / 1,300:
- **Gates:** sixteen hangar exits (0x51E700); gate g's counter is DS:0x50AD4E + 2 g bits
  1–5 (30 = spent; bit 0 blown). Stage 1, once fewer than 48 computer units (40–253) are
  active (DS:0x50AD7C bit 0): each free slot 40–199 comes back at a gate (with more than
  five gates spent or held by a player unit, any in order; else every other one from 1 or
  2 by the turn's parity), the first not spent and empty: a template record (units 0xE0 /
  0xE9 / 0xF2 + random(3) by the counter when the hex two to the west is free, ordered
  towards it; else 0xDD / 0xE6 / 0xEF + random(9), orders 0x88 / 0x11), the counter + 1;
  no gate left ends the respawns for the turn. The bomb rule fuses a charge on a gate not
  blown (hook byte g + 1); the bomb hook gives the gate tile 2 and spends it.
- **Search** (the unit command, 調査 10 AP, DS:0x51E858; 回収 DS:0x51E848 next to a VTOL /
  transport for a class-0 machine): on a gate 0x102 (the PLDs left) or 0x103; on the three
  passage points 0xA7 / 0xA8 (the radio: the enemy's chief engineer caught, DS:0x50AD70
  bit 6) then the hidden switch (after 15 searches, 0xA4: the door's tiles, DS:0x50AD70 bit
  7); at the door (0x3D, 0x12) with it open, 0x104 sends the pilot in (the envoy:
  DS:0x50AD82 / 83). Next to a carrier: aboard (0x109), or blown up and aboard a full one
  or a VTOL (0x106).
- **The envoy's talks** (stage 0, DS:0x50AD82 bit 6): each turn 0xA3 (調査を続行する / 機に帰還
  する): no ends them; yes moves the round (DS:0x50AD83 low nibble): 1–4 the passages, 5 an
  ambush (pilot attack 8 or more fights on, else the envoy returns), 6–8 nothing, 9 the
  safe, 10 the leader caught: 0x10A (降伏勧告をする / 戦闘を続ける): the surrender is 0x80 at
  once; else DS:0x50AD82 bit 0 (the deal) and the envoy returns.
- **The exchange** (DS:0x50AD72–7A, five slots set at the first call from the crews whose
  +4 is DS:0x50AD8E + 1, their units made from records 253 / 254): a slot's unit on row
  0x46 is asked 0x106; yes swaps it for a prisoner (record 0xF8 + the clock's pick of five,
  0x48F7A0, a time-seeded rand()); exchanged ones count down and come on at the points of
  0x51E7A0, and the submarine Skipjack's calls (0xC9–0xD9, the Cargo Bird launches) follow.
- **The HQ's calls:** at turns 4 and 12 (group 4 alive), and by the turns since the
  landing (DS:0x50AD4E bits 1–5): 5, 10, 15, 20, 25 (the last sends group 6 home); the
  rebels' sabotage offer (DS:0x50AD84 counting to 8 after the landing, 0x110), carried out
  at its seventh turn by charges on random gates (one per two gates left, at most the free
  entries); the stage-1 surrender offer 0xA2 when DS:0x50AD70 bit 6 and DS:0x50AD80 bit 6.
- **End:** every gate spent with no computer unit left, or nobody left (players, holding
  rescue groups, slots): 0x80 with the deal, 0x83 with the engineer or the base empty, else
  0x82; the fates (0x4D9370: carriers' passengers, the captured helicopters' crews' +4 =
  DS:0x50AD8E - 2). The withdraw is 0x82. Speech: groups 0, 2 and 4 announced on arrival
  (0xB6–0xB8) and placed at 0x51E7D0. Objective (0x4D3340): 0x112 / 0x113 / -1 by the
  states of groups 0 and 2. Init: camera (5, 5), DS:0x506651 = 0x71, round 12 made up to 15.

**DASH chunk 2** (script 13: an exercise against captured machines that turns into the
theft of the new X4S; it is not in the DASH step table 0x50CC14). Emulated 1,300 / 1,300
(ten skips: the cases the game cannot finish or reads from its stack). Unit 0x2F is the
test pilot's X4S, 0x2E its carrier; the counters are bits 1-5 of the flag bytes.
- **Load / init:** the drop and placing points (0x51C638 / 0x51C658, 4 x (x, y) each),
  0x51C678 and the template unit 0x51C680 from their copies. Init: camera (7, 7), the
  drop points (0xE, 0xD) x 3, DS:0x506651 = 0xA8; a fade to 100 (0x4875D0, its level
  from 0x487AE0 restored after), 0x12E (no X4S, linear cannon or P9), crew 0 taken out
  (+4 = step + 1, 0x12D) while in service; every unit not out on foot or in a class-0
  machine gives back machine 6, launchers 6 / 7 / 0x15 and rounds 0xF / 0x10 / 0x29.
- **Deploy** (0x4B19C0): groups 0 and 2 each formed (0x12A) with two or three ground
  crews (0x12C / 0x12B); with unit 0 in service 0x12D. 0x12A, 0x12B and 0x12C name the
  group (its call sign: DS:0x50C7E5 indexed by the group's +1); 0x12A's two %s both get it
  (0x4B1A42 pushes it twice; the decompiler shows one argument). Menu: 時間確認 (DS:0x51C6F0)
  before the escape; the command says the minutes left (0x12A, (12 - clock) x 5).
- **Stage 0:** the clock (DS:0x50AD4E) + 1 each turn; at 12 time is up (0x12E: 0x82, the
  destroyed units' crews hurt unless random(100) & 3 is 2); 0x11D the minutes left,
  0x11E under three turns (at 11 without DS:0x50AD74: the hurry, DS:0x50AD72). With the
  rescue crews called (DS:0x50AD7A bit 0, not 7C): the Cargo Bird's launch (0x158..0x163,
  the route window, the radar's point), group 4 put down around the speaker or 0x2F
  (0x4B74B0: the template unit, random hexes of a 3-ring spiral, the rescue crews at the
  points), the two crews' talk (0x168..0x16E), DS:0x50AD7C bit 0.
- **Stage 1:** a player unit in the corner (x + y < 6) may be evacuated (0x133, with the
  pilot's family name before the given one, 0x4B2411; the other missions' questions give the
  given name first); the end
  check (0x4B6F40: nobody of the player's left on the map gives 0x83 / 0x82 / 0x80 by the
  escape and unit 0x2F, with 0x16F / 0x132 / 0x131 / 0x12F); time up 0x12E; 0x2F hurt
  0x12D once. Unit 0x2F gone ends the stage. After the escape, 0x2F in the corner leaves
  (DS:0x50AD7E bit 6), and next turn every unit out on the map is blasted and taken off
  (0x167, 0x14D / 0x166 / 0x128: 0x82). With 0x2F's bit 4 and fewer than three of the
  player within 7 hexes the carrier is blasted and destroyed and four of groups 0 / 2 talk
  (0x11F.., 0x123.., 0x126, 0x15F -- its portrait is the second talk window's slot, a bug
  of the game kept). **The escape** (the hurry, the carrier boarded on its second turn, or
  an escort group under seven) re-arms 0x2F, shows its data (0x134..0x142), restores the
  dead ground units from their copies (units 0x1B-0x20; the loop's counter is the copy
  search's index too, so after a search it runs on from 0x1B..0x21) at the points, flashes
  the radar ten times and moves groups 21 / 22 to 17 / 18 (DS:0x50AD6E bit 0). Its second
  turn brings them back (0x149..0x14C), its fourth sends groups 30-33 from the drop point
  (0x14D / 0x165, 0x14F, 0x164), then with fewer than four of the player left the rescue
  crews are picked (0x4B7330: by crew +9, skill bit 0) into group 4 (0x150..0x157, 0x154).
  Group 21's members get unit 0x2F's y as their x (the game writes dest x twice).
- **First call** (any stage, DS:0x50AD4E bit 0 clear): the group scan, group 19 = 0x2E /
  0x2F, the radio 0x11A..0x12C, DS:0x506651 += the turn counter, the radar closed, groups
  0 / 2 at the points, groups 1 / 3 away, every member of groups 0, 2, 4, 6 copied to units
  0x1B.. (crew, slots, pockets; +0x36 = 1, off the map).
- **The end:** after the escape, once 0x2F is gone or DS:0x50AD70 bit 0, the speaker's
  0x172 (crew 0's 0x171 with the rescue on the map) and the radio 0x173 / 0x177 / 0x178 /
  0x174, or 0x17A with nobody left: 0x80. The withdraw (0x4B6DC0) says 0x127 / 0x128 /
  0x129 and takes 0x4B6F00's code (0x83 before the escape counts as 0x82). Speech: the
  flight turn. Objective: -1. Its RMES slots (0x32 / 0x34) are empty.

**DASH chunk 11** (script 22: rescue the prisoners held in twelve cells, then get away by
air; it is not in the DASH step table 0x50CC14, which lists scripts 12, 14–21 and 11).
Emulated 1,300 / 1,300 (three skips: occupant reads and a mine off the layer):
- **Load / init:** the cells' points (0x51EA48 from 0x51EA78, 12 × (x, y)); camera (4, 4),
  the player's drop points (0xE, 7–9), DS:0x50ADB1 / 0x50ADD1 from 0x51E9F8 / 0x51EA18,
  DS:0x506651 = 0x60.
- **Deploy** (0x4DB6C0): the rescue groups 12–19 as DASH mission 10's (0x128, naming the group by its call sign, for a misfit),
  1 with a transport or VTOL among them, else 0x127.
- **The first call** (stage 2, DS:0x50AD4E bit 0 clear): the group scan, the speech
  window, every cell emptied (DS:0x50AD50 + 2 i bits 1–5 = 31); each crew with +6 bit 0
  (captured), +2 = +3 = 0 and +4 neither 0xFF nor 0xF goes to a random empty cell
  (random(12) + 1 until one is empty; with none left the game loops forever). The
  enemy's alert level DS:0x50AD68 bits 1–2 is set by the player's units whose crew is a
  drop‑troop crew (+3 = 0): under 3, 3–5, 6 or more.
- **The command** (0x4DBC10; menu 救出 DS:0x51EAB8, or 搭乗 DS:0x51EAA8 by a carrier within
  two hexes, 0x4DC830): by a carrier with room, 0xAD boards it (-1); a full one or a VTOL
  0xA1 blows the machine up and boards. Else 25 AP (short: 0x1E): on a cell with a
  prisoner not yet found 0xA4 (the name) marks it found (bit 0); an empty or searched cell
  0xA5; off the cells 0xA3.
- **Stage 1:** the first time the enemy sees a player unit or one is hit, groups 0x16–0x1B
  are sent by the alert level (2, 4 or 6 groups: +0x1C = 0x1E, +2 state 1, +0x1A/1B = 4);
  rescue groups due (state 2, type 6x) ask 0xB2 / 0xB3 (yes: away, state 6). It ends when
  the rescue groups leaving have no one left to wait for, or nobody is left (players on
  the map, holding groups, groups 0, 2 and 4): 0x80 if a unit of groups 0, 2 or 4 is
  aboard a rescue group's carrier (+0x33 = +0x34 = it), else 0x82; the fates follow.
- **The fates** (0x4DCCA0): a prisoner not found (or any with 0x82) is lost (crew +4 =
  0xF), a found one rescued (+7 = 1); carriers' passengers as DASH mission 10's; then as
  many free crews as were lost are recruited (+4 = DS:0x50AD92 + 1). The withdraw is 0x82
  with the fates. Speech: the flight turn. Objective: -1. Its RMES slots (0x68 / 0x6A)
  are empty.

**The group scan** (0x4DE090): groups 0–19 not yet placed (+3 bit 0 clear, +2 bits 4–5
clear, +0x16 = 0xFF, with members) get their drop point at +0x18/+0x19: player point
g mod 3 (DS:0x50AD99/9B + 4k), or for type 9 (+0x21 = 9x) the bytes at units[0] +
0x33BC + 0x46 g, which past unit 254 is the group table. Groups 20–63 take the
computer's points (DS:0x50ADA5/A7 + 4k). Groups 1, 3, …, 11 of type 0, 1 or 6 aim
(+0x1A/+0x1B) at the camera point.

### 5.9 The group flight engine: Emulated

Aircraft, transports, support batteries and set‑down teams move as **groups** on a
15 × 15 grid of the operation area (DS:0x50A35C, 64 records of 35 B; groups 0–19 are
the player's, 20–63 the computer's). Fields: +2 flags (bits 1–3: 3 = a radar, 4 =
engaging; bits 4–5 the state: 0 waiting, 1 flying, 2 holding, 3 leaving; bits 6–7 the
sub‑state), +5 the member count, +6.. 16 members, +0x16/+0x17 the position, +0x18/+0x19
the drop point, +0x1A/+0x1B the target (x = 0xFF: follow group +0x1B), +0x1C the step's
price still to pay, +0x1D the arrival turn (s16), +0x1F seen by radar, +0x20 a counter,
+0x21 the type (high nibble: 0 / 1 transports with an escort, 2 a transport of the
group before it, 3 ground attack, 4 fighters, 5 a set‑down team, 6 a carrier, 9 an
escort, 15 a ground site) and +0x22 the step along the line.

**The flight turn** (0x43BDB0, emulated 1000 / 1000 whole, `verify_flight_turn`), run by
the mission's speech hook in the computer's phase:
1. the grid is cleared; for every group: its counter counts down while holding (or
   flying with sub‑state 1); a type‑3 group with no ground‑attack round left becomes
   type 4 (0x440310); a group whose counter ran out turns back (state 3) to a random one
   of its side's three points, `random(3)` (0x440240; a player group of type 3 or 4 calls
   the radio, event 0x11); a leaving group at its target leaves the grid; a waiting group
   whose arrival time has come (0x43C3C0: the arrival turn, less the flight time
   ⌈distance / the slowest member's speed⌉) starts flying from its drop point, with its
   escort for odd groups below 12, and arrives at once if it starts on its target;
2. the radar sweep (0x43CC90, below), then every follower whose leader is off the grid or
   dead holds where it is (0x43CC30);
3. twice: the grid is cleared; fighters pick targets (0x43D3E0: the other side's type 9,
   then 4, 3, then below 3 -- this last pass only for the computer's fighters and only
   odd-numbered groups, the transports: a player fighter never goes after a transport;
   the game tests the fighter's own target where it means the candidate's); groups en route move (0x43C5E0: the slowest member's speed / 2 pays the
   step price, 140 diagonal and 100 straight, leftover speed carried over), the others at
   their goal arrive (0x43FC90); every group in flight engages (0x43D9C0).

**Arriving** (0x43FC90) by type: transports call the radio and hold, their type‑9 escort
heading for the camera point; a type‑2 transport sets the group before it down at its
position (type 5, members flagged on map duty with x = y = −1) and leaves; type 3 holds,
with sub‑state 2 when on the camera point (DS:0x50AD95/97), else once no member waits
for a support destination; fighters following a fair target fight it (0x441130).

**The air fight** (0x441130, emulated `verify_air_fight`): after the animation, each
group fields its first two members; while both have someone alive the pairs a0–b0,
a1–b1, a0–b1, a1–b0 fight the melee of §3 (the copy 0x4235B0 of 0x424490, weapon prompt
0x1A7, alert DS:0x50ADF1). The losing player aircraft go down (0x441A80: crew marks by
`random(100)`, carried units destroyed, a transport's cargo group loses all but 2 or 6
of its units) and are destroyed; the computer's leave their group. The game's slips are
kept: pair 2's "both down" for a computer attacker crashes a1 twice; pair 4's "both
down" drops b1 (player attacker) or a0 (computer). With no pair left while both groups
live the game loops forever. A wiped‑out group is reported (radio event 9 with a copy
of its record) and leaves the grid.

**Missiles** (0x43DD70 / 0x43E0C0 / 0x43DF50 / 0x43E3C0): a member's missile slots
(launcher +8 kind 2, a loaded pocket, a non‑zero AA attack) fire at most twice per
volley, at the group followed (attack) or the first enemy group in range flying away or
engaging (defence; range = launcher +4 × 10 on the grid). Hit chance: launcher AA
accuracy (+5) − the target crew's DEFENSE² (signed), 15 to 98; ANTI AIRCRAFT grows by 4
per shot and 4 more per hit. Damage: AA attack × (100 − air armour − DEFENSE) / 100. A
set‑down team (0x441810) meets the other side's groups on its hex: a ground site (type
15) shoots it down on `random(200)` below their count; another team triggers radio event
0x0A and clears its members' support orders. (The game's scan counts from 0 to the side's
end while its record pointer starts at the side's first group: a player team looks at
groups 20–83, past the table into whatever memory follows; a computer team at 0–19.)

**The radar sweep** (0x43CC90, emulated 800 / 800, `verify_radar_sweep`): player groups
with a radar (+2 bits 1–3 = 3 or 4) flying or holding, or fighters leaving, watch for
computer groups not yet seen (+0x1F = 0) with bits 1–3 = 3. The watcher is the last one
holding with sub‑state 0, else flying, else holding with sub‑state 1, then 2 (0x43D350).
Each contact hex is shown once, every contact gets +0x1F = 1, and the watcher's radio
reports their living count (event 0xD by default, 0xE for type 3; fighters flying or
holding with sub‑state 0 report 0xC and turn on the nearest contact: state 2, sub‑state
2, type 9 → 4). Event 0x10 cannot be reached there (no leaving group is ever picked).

**The radar map** (0x43E510, emulated 300 / 300): opening it (DS:0x50DD44 = 1) clears the
grid the first time and marks every group on the map but even groups below 12 still
waiting; closed, the redraw (0x43F150) clears the grid. The grid is only read by the
radar's drawing.

**The radio** (0x4896C0, emulated 1500 / 1500, `verify_radio`): the chatter for event
kinds 0–0x11, for groups below 20 with someone alive (kind 9 takes a copy of the lost
group's record). It draws its lines and speakers with `random()`: each line is the first
of its list on `random(10)` < 5, else another (`random(n − 1)`); the speaker mode is
`random(n)` of the line's modes, each drawing `random(2)` for the window side; the face
and voice come from the group's first member (crew name id, machine class, `random(2)` /
`random(100)` for some). The lines are WMES messages 0x21–0x9A with the call signs
(DS:0x50C7E5, 39 per campaign, then 34 more read past them), the time ("HH:MM" of
(the mission turn + the group's +0x20 + DS:0x506651) × 5 minutes, 0x453900) or a count. With the radar closed, the first talk window
opens it.

**Mission 1's speech hook** (0x499830, emulated 1500 / 1500, `verify_m01_speech`): the
flight turn, then for group 0 and then group 2, once each (flags DS:0x50AD76 / 0x50AD78),
on its arrival turn with members: the speaker lookup (0x489510), its arrival scene
(0xA1 / 0xA2 when the other group has arrived, 0xA3 otherwise, 0xA4 for a group whose
type low nibble is not 0; group 0 ignores its second window's result there, group 2
checks it), then its members are set down on the hexes of a word table on its stack:
group 0 on (9, 30), (8, 29), (8, 30), (9, 34), (8, 33), (8, 34), group 2 on (9, 34),
(8, 33), (8, 34); a member past the table gets whatever the stack holds.

### 5.10 Starting a campaign and loading a mission: Emulated

**The save** (0x4987C0): a save file is "PD2DATA\0" and a memory image of DS:0x506638,
0x47BD bytes: the crew table, combat records, all 255 units, the 64 groups and the DS
block (then a check, 0x436130). A new game loads its campaign's SAVEDATA.ORG: the 27
player units carry their crews (+0xB = their number) but, in PD2, no machine (+0xC =
−1); DASH's are equipped. No group has members.

**A new campaign** (0x421B90, run by game_mode_loop 0x487D70 before the first mission;
emulated 786 / 786 from both saves, `verify_new_campaign`):
- the **pilot choice** (0x422050 with its list 0x422950): PD2 offers crews 2–15, DASH the
  crews from 2 with +2 = 0 and +3 = 0, each listed with +4 = −1. The player toggles
  pilots, each toggle confirmed, up to 5 (PD2) or 11 (DASH); "done" with the count
  reached is confirmed once more, below it the game offers to fill the rest at random
  (`rand() % 14` over the list until a free entry). The C runtime's `rand()` (0x4F5F90,
  state × 0x343FD + 0x269EC3, bits 16–30) is seeded from the clock (0x48F7A0), apart from
  the game's own generator (§1). Picked pilots get +4 = 0 (PD2: only crews up to 15),
  the others −1; PD2 then numbers its picks from the third on in pairs, +4 = (n + 2) /
  2 + 1: the turn of the campaign they become available;
- crew 1's +4 = 0, and the free‑pilot list (DS:0x50AD00 / 02) is rebuilt;
- **PD2**: unit 1 takes the unit template at DS:0x5138A0 with crew 1 and joins group 0;
  the first other crew already available (+4 ≤ DS:0x50AD92, +2 = 0, +5 = −1) takes
  0x5138D7 into group 0, the second 0x51390E into group 2 — mission 1's squad;
- **DASH**: the available crews keep their unit; those with +3 = 0 are drafted (+4 = 3)
  on an odd `rand() % 100` until 6 are, those with +3 = 1 take the template at
  0x513948; more are drafted from the free‑pilot list until 6; then the crews take the
  six templates at 0x513750 in order. No group is formed: DASH's sortie comes from the
  sortie screen (0x45ED60, §5.11).

**Joining a group** (0x454690, emulated 2000 / 2000, `verify_group_join`): the unit's
machine class (machines +0 low nibble) decides where it may go — class 0 into a group
with +2 bits 1–3 = 0, class 1 into one with bits = 2, classes 2–3 into groups 0, 2, …,
10 (+3 bit 0 set; class 3 only up to group 5), classes 4–5 into groups 12–19; no more
than two members whose crew +3 is 1, and of one class. A group holds 16 units (groups
12–19 two). The unit is appended, its crew's +5 = the group, it leaves the free‑pilot
list, and its flag bit 2 is set. Return codes: 0 joined, 1 full, 2 wrong group, 3 mixed
classes, 4 no machine, 5 not in the free‑pilot list (still joined), 6 two pilots
already, 7 the group's +3 bit 0 clear, 8 class 3 past group 5.

**Loading a mission** (0x416CF0 with load_init_npc 0x417030, read in the disassembly):
the mission's INIT entry is written over units 27–254 and the 64 groups (0x39BC
bytes), its NPC entry over crews 27–36. On the campaign's first chunk (DS:0x50663D = 1)
groups 0 and 2 keep their count and members across it; on later chunks the player's
groups with +2 bit 0 are emptied and every crew with +2 = 0 and +4 ≤ DS:0x50AD92 gets
+5 = −1. Then the operation plan (0x443F60) and the sortie screen (0x45ED60) run before
the battle (DS:0x50663A = 1, 0x436530); the sortie screen is §5.11.

### 5.11 The sortie screen: Emulated

The sortie screen (0x45ED60, "hensei_g.pac") runs before every battle, after the
briefing (0x4DD2F0, which loads the mission's SCN_MIS record, 0x1C6 bytes, to
DS:0x50DE41) and the operation plan. Emulated whole, 400 / 400 runs driven through its
buttons (`verify_sortie`).

- **Opening**: each transport group 1, 3, …, 11 with members (DASH: only with +2 bit 0)
  hands them to the ground group before it (appended, crew +5 = that group; the
  transport's count becomes 0). The free‑pilot list is rebuilt: crews with +4 ≤
  DS:0x50AD92, +2 < 3, +5 = −1 and +6 bits 0–1 clear.
- **Buttons** (0x437AC0 regions): the formable groups (+2 bit 0; the buttons reach groups
  0, 2, …, 10 and 12–19); a free pilot joins the selected group through 0x454690 (§5.10;
  its refusals show MES 0x1D8, 0x1D7, 0x1D6, 0x1D5, 0x1D4, 0x1D3, 0x1DB, 0x1DC for codes
  1–8); a member leaves through group_drop_player (flag bit 2 cleared; not listed: 0x1CE).
  Its member button 1 opens the armament screen (§5.12).
- **Scrolling**: the pool and the member list scroll (the screen's layout DS:0x50D741
  stays 1, four rows each): a join takes pool row scroll + p, a drop member scroll + p; a
  join that empties the rows below the scroll resets it, as does a drop; selecting a
  group resets the member scroll.
- **The roster** (region 0x31, 0x46A240): every crew with +4 ≤ DS:0x50AD92, +2 < 3 and +6
  bits 0–1 clear, in crew order; its twelve column headers sort it (§5.19). When it
  closes, **the free pool and the groups' member lists are rewritten in its order**: each
  row's crew goes to the next pool entry (+5 = −1) or the next member slot of its group,
  from slot 0, the counts untouched — so merely opening it orders members by crew number.
  An empty roster notes 0x1CE and ends the screen (−1). Picking a free pilot scrolls the
  pool to it (n < i + 4: n − 4, or 0 below 4 rows; else i); picking a member selects its
  group and scrolls its members the same way; the member scroll is reset either way.
- **The bulk menu** (regions 0x32 ground, 0x33 air; 0x462390): a scope — 全員 (crews with
  +4 ≤ DS:0x50AD92), 選択中部隊 (the selected group's), 未編成のみ (the free pool) —, an
  action — 装備除装 (slots and pockets 0–5 back to stock), 装備除装と編成解除 (and leave
  the group), 兵器降機と編成解除 (everything back, 0x457130, and leave); the pool's two:
  装備除装, 兵器降機 —, then MES 0x1CF, for crews with +2 = 0 and +3 = ground / air.
  Cancelling the action shows the scopes again. Leaving is group_drop_player (a refusal
  notes 0x1CE) and flag bit 2 is cleared either way. It returns 1 / 2 / 3 (what to redraw;
  1 and 2 reset the member scroll).
- **Start** — the checks, in order:
  1. PD2: crew 1 (Yao) must be in a group (else MES 0x21);
  2. each ground group 0, 2, …, 10 with +2 and +3 bit 0: its pilots' transport capacity
     (machine +9) against its ground units' load (+0xA) — too little: 0x22, a spare
     transport: 0x24 (with the group's name);
  3. groups 0, 2, 4 hold a machine of class 0 (else 0x23);
  4. the mission's deploy hook (table 0x51EC68) may refuse;
  5. DASH: no rescue group (12–19, type 6) may arrive before the drop groups (0x1E2);
  6. every group with members meets its type's three requirements from the mission
     record (+7 + type × 0x1C, 7 bytes each): 0 a machine‑10 member; 1 more than 2
     rounds of ammunition 12 (TX48); 2 and 8 only machines 7 and 12; 3 only machine 8;
     4 at least one TX48; 5 appear before the groups of type 0; 6 at most 5 members; 7
     at least 10 TX48; 9 / 10 the group's bytes at units[0] + 0x3384 / 0x3386 + 0x46 g.
     A failure shows MES (type × 3 + 0x11 + i) × 3 with the group's name.
  Then "start the operation?" (0x1C).
- **Yes**: each ground group 0, 2, …, 10 with +3 bit 0 gives its transport (the next
  group) its arrival turn, +0x1F and type (groups 6–10 also +0x1A/+0x1B), and its pilots
  (crew +3 = 1) move there. Escorts (12–17, type 9) aim at their bytes at units[0] +
  0x33BE + 0x46 g. Groups whose type's record entry +0x19 is 2 or 3 take positions from
  DS:0x50ADB1 / 0x50ADD1 (index +0x1F): types 1 and 8 place their class 0–1 members,
  type 6 heads for the camera point with its members' destination there. The mission
  flags DS:0x50AD4E–0x50AD8D are cleared and the timed‑explosive and sensor lists
  emptied.
- **Yes or no**: every member of groups 0–19 is refitted — crew = unit for the player's
  27, condition from the machine (+2), launcher slots unjammed, each pocket refilled to
  its round's capacity, parts repaired. Units 0–253 below status 3 (a signed byte: 0x80
  and above count as below) lose flag bits 0, 1, 3–6 and their support order, and take status 0 once their crew is available (+4 ≤
  DS:0x50AD92); the alert is reset. With no the screen goes on.

- **Back** (region 0x46): a fade (−3 / −2 / −1 give 0x20000 / 0x40000 / −1), then the
  screen's result 2: the mission start's loop (0x416CF0, §5.22) runs the briefing, the
  mission's init and the plan again, then the sortie.
- **The system menu** (region 0x45, its list DS:0x50D70D; −12 / −11 end the screen with
  0x20000 / 0x40000, −1 or a failed window with −1):
  - 作戦中止, abort the operation: "abort?" (MES 0x1D9) answered yes, a fade, and the
    result 1 (0x416CF0's 0x81: the title);
  - ＳＡＶＥ: 0x497F60 (§5.20), then for a slot KEMURInn.DAT, the image's first 0xD20 B (a
    file that cannot be made ends the screen with 1, one that cannot be written with −1)
    and MEMBERnn.DAT (not written: −1);
  - ＬＯＡＤ: 0x4983A0 (the load list without MEMBERnn.DAT, §5.20), then for a slot a fade,
    MEMBERnn.DAT (0x40D7A0 with 1; −1 ends the screen with −1) and the record set; the
    result 2, or 3 when the load changed DS:0x50663A. It cannot: 0x498070 lets the sortie
    (DS:0x50663A = 0) confirm only a save with 0 there (a battle's save gets the note
    0x519F0C), so a load always goes round the loop, on the loaded state (another
    mission's save: that mission's briefing and plan; INIT / NPC are not loaded again, the
    save holds the units).
  Emulated with the rest of the screen: `verify_sortie` 400 / 400 with these regions
  (0x497F60 and 0x4983A0 answering a script; 0x40D7A0, the files and the record set
  real or logged). `rules.sortie_system` / `sortie_back`, `Campaign.sortie_system` /
  `sortie_back`; fixtures (suite `sortie`) 300 / 300.

The combat records (DS:0x506B39) are read and written by index (crew +15): an index of
26 or more runs past the 26 records into the 8 bytes before the unit table and on into
unit 0, as the game does (the save holds such crews).

### 5.12 The armament screen: Emulated

Opened from the sortie screen for one player unit (0x454E60, "busou_g?.pac"; emulated
whole, 600 / 600 runs through its buttons and lists, `verify_equipment`). Everything
it fits comes from the base's **stock**, kept in the save: one count per machine
(DS:0x506654), launcher (DS:0x506674) and round (DS:0x5066D4). Fitting takes one, removing
gives it back:
- a pocket's round (0x457320); a slot's launcher with the pocket it loads from (0x457250);
  everything (0x457130): the six slots, pockets 0–5 and the machine (machine = −1).
- **Machine** (button 2): the list (0x457870) offers, for a ground crew (crew +3 = 0),
  machines of class 0–1 and, for an air crew, class 2 — with machine +0x1C = 0 and +0x1E ≤
  DS:0x50AD92 (available by now), each with its stock; one out of stock is refused (MES
  0x1B0). The pick first returns everything to stock, then takes the machine.
- **A slot** (buttons 6–11): (launcher, round) pairs (0x4582D0) — launchers whose mask
  (+0, 16 bits) meets the machine's slot mask (machine +0xB + 2 × slot), with +0xE = 0 and
  +0x10 ≤ DS:0x50AD92, and each of its rounds (+0xA..+0xC) available by now; "remove"
  first when the slot is filled. Out of stock: 0x1B3 (launcher), 0x1B4 (round). Slot s
  loads from pocket s + 6, filled to the round's capacity (+0, 6 bits).
- **A pocket** (0–5, up to the machine's +0x17): remove, a pocket item (rounds with +9 = 0,
  +8 bit 4, available, and +8 bit 5 or a kind 10–13) or a spare magazine for a fitted
  launcher with +9 bit 3 (its rounds). An empty list notes 0x1B6 / 0x1B9 — and then the
  pocket is emptied, the picker's −2 being read as "remove".
- **Remove all** (button 3, 0x1A3) and **undo** (button 5, after a machine change or a
  removal: 0x1A5) — undo frees everything, restores the unit as it was on opening, and
  takes its machine, launchers and pockets 0–5 from the stock again (not pockets 6–11:
  the game's slip).
- **Close** (button 4): in a group, a unit left without a machine (0x1DA) or whose machine
  no longer fits (class changed; or an air group with two pilots and a different machine
  unless both are 7 / 12; class 2–3 in a group above 10, class 4–5 below 12; 0x1A4) is
  asked to leave it (group_drop_player, flag bit 2 cleared).
The pickers' column headers sort their rows (§5.19); a click equal to the last one a
picker remembers does nothing (the machine list remembers values below 6, the slot list
below 0xC — so its column 12 sorts again each time —, the item list below 7).
- **Layout** (local_ac, busou_g<n>.pac): on opening, no machine: 0 for a ground crew, else
  2; with one: 2 for an air crew (+3 = 1), else 0 when the machine's class (+0 low nibble)
  is 0, else 1; a machine pick sets 0x4538A0's class of it.
- **The template menu** (the right button, 0x45A700): offered with no machine unless the
  layout is 2 (layout 1 becomes 0), or with a machine of 0–6. Three entries:
  - **登録** (register): "新規登録" (new; absent when all ten registers are used) and the
    used registers. New writes register *n* (n = the registers in use); a register picked
    twice in a row asks 上書きします and overwrites it. A register takes flags |= 7, the
    machine (sign‑extended to 16 bits), **slots 0–3 only** with their magazines (pockets
    6–9; a slot's state keeps the register's bits 6–7) and pockets 0–5; then reg_unit.dat is
    written (0x45CCE0, 0x186 bytes) and 登録完了 noted.
  - **呼出** (recall): the used registers (none: 登録されていません); picking one shows it
    and, **in the register itself**, launchers of slots 0–5 with +0x10 > DS:0x50AD92 and
    rounds of pockets 0–11 with +0xB > DS:0x50AD92 become −1. Then the list holds four copies
    before the registers: 0 machine + weapons + items, 1 machine + weapons, 2 weapons, 3
    items, applied from the register shown last.
  - **複写** (copy): the same four copies from another member — crews with +4 ≤
    DS:0x50AD92, +2 < 3, a machine 0–6, +6 bits 0–1 clear, not the unit's own crew (none:
    複写可能なメンバーはいません).
  The copies: 0 / 1 need the source's machine in stock (else a note): everything goes back
  to stock, the machine is taken, then each source slot whose launcher and loading pocket's
  round (state low nibble) are in stock is fitted with its magazine — a register's slots
  0–3 (state's low 6 bits), a unit's 0–5 (whole) —; 0 then each pocket 0–5 whose round is
  in stock. 2 needs a machine (0x1DE): slots 0–3 are freed, then the source slots that also
  meet the machine's slot mask are fitted (a unit's slots 4–5 too, over what they hold,
  which is not returned). 3 needs a machine: pockets 0–5 freed, then pockets 0 .. machine
  +0x17 − 1 copied where the round is in stock (no −1 test: a −1 round reads the stock byte
  before the rounds', the last launcher's). Stock indices are signed bytes (a register's
  machine a signed 16‑bit value).
- **reg_unit.dat** (0x186 bytes at DS:0x50CCEA, read from the campaign's folder each time
  the screen opens): ten 0x27‑byte registers — +0 flags (bit 0 machine, 1 slots, 2
  pockets; in use when any is set), +1 the machine (i16), +3 + 2s slot s (launcher, state),
  +0xF + 2p pocket p (round, count) for p 0–11. The shipped file is ten empty registers
  (each register's odd bytes 0xFF, the others 0). The menu treats registers 0 .. used − 1
  as the used ones.
Emulated with the stock, reg_unit.dat and other members' loadouts varied: 794 / 794 runs
(6 skipped: 5 where a −1 machine's stock is the save header's last byte, outside the
model; 1 where every scripted close was answered no and the screen stayed open).
- **The debug menu** (0x4595F0: region 18, the ground layout's (0, 0)–(7, 0) strip at the
  screen's top-left corner, pressed with Ctrl and Alt held: GetKeyState(0x11) / (0x12); `rules.debug_menu`, `Equipment.debug_menu`): a cheat editor
  the shipped game kept. A list 隊員 / 兵器 / 武器 / 備品 (DS:0x5158FC..; 0x452A10 at (0, 0)),
  then:
  - **Crews** (0x459750): the crews with +2 = 0 and +4 not 0xF, each with its step and its
    combat record (crew +15: the kills PLD / TNK / TRK / FLY, shots, hits). A pick asks
    復帰 when +6 bits 0–1 are set (yes: cleared), 技能 (yes: +8 bits 0–3 set), and 登場 when
    the step DS:0x50AD92 (signed) is below +4 (yes: +4 = 0, then a note).
  - **Machines / launchers / rounds** (0x459CA0 / 0x45A020 / 0x45A390): the records whose
    unused field (+0x1C / +0x0E / +0x09) is 0 and step field (+0x1E / +0x10 / +0x0B) not
    0xF. A pick of one above the step asks 登場 (yes: the step field = 0).
  - Each list's rows are built once (a change shows when it opens again), then the list
    comes back; a right click leaves. The questions' and lists' aborts give −101 / −102 /
    −103, and the armament screen returns them (closes).
  - The rows are wsprintfA's (DS:0x515958 / 0x515A38 / 0x515A80 / 0x515AC8), cut to the
    list's columns: the launchers' rows overflow the list's 0x11 columns in the game.
  Emulated (verify_debug_menu, the lists and questions scripted, the rows read back as the
  game formats them): 200 / 200 runs at seed 1, 600 / 600 at seed 7.

---

### 5.13 Fire‑support strikes: Emulated

The strike executor (`strike_executor`, 0x4E37A0(side); `rules.strike_executor`,
`Strike.executor`) carries out the support orders that `ai_fire_support` and the player's
support calls leave on group members: +6 the order, +7 / +8 the aim (+7 = 0xFF: unit +8),
+0x35 the slot. mission_loop runs it for the computer (side 3) before the AI memory is aged,
and for the player (side 0) at the turn start. Emulated whole: 1,500 / 1,500 random states
for either side (`verify_strike`), with interception, apply‑hit and the game's own unit removal;
the reaction loop, the radio, the questions and the pickers are scripted. Only members of the
side (status side .. side + 2) that are not destroyed, in positioned groups (+0x16 ≠ 0xFF),
act. A group is **held** when its +2 bits 4–5 are 2 and bits 6–7 are 2.

**PC‑98** (TACTICS ovseg 22 0x2266; `strike_executor(pc98=True)`, `Strike.executor` with
`w.pc98`; notes/strike-pc98.md): the same three passes and sub-routines, with these
differences. Orders end at 3 (Plus Dash 5), and the group update has no type‑5 copy of
+0x16 / +0x17 and no order‑5 case. The order‑2 damage keeps (100 − armour) × ground attack
as a signed 16‑bit word. Its own fire (0x2D9, `strike_fire_pc98`) draws the records'
windows (§5.25), reads the occupant for every warhead, never looks at the campaign, and
damages with ovseg 22 0x10F. A striker hit by its own strike is not destroyed (5:D88 leaves
the shooter to its caller, which ignores it). The AI memory wipe skips the unit's own
position, wipes only on rng(100) < 50 for units in play, and leaves the +2 byte. The
interception turns the interceptor through its own record and plays no animations. Moves
use the PC‑98 move, flight path and fire point (DS:0x4916 / 0x4918). A strike aimed at a
unit destroyed since its order reads hex (−1, −1): P22. **Emulated** with TACTICS1
(`verify_pc98 strikes`).

1. **Off‑map artillery (type 5 groups):**
   - *Order 1:* the slot fires at the aimed unit's hex, or over the aimed hex's strike area
     (on the map only). The round is used and the other side answers (counter‑battery,
     below). The order becomes 3.
   - *Order 2* (a counter‑battery order): the round is used. An aimed unit that is not
     destroyed, in a held group, takes the order‑2 damage. At 0, a player unit alone in its
     group gets radio line 8, and it is destroyed. The other side answers too; order 3.
2. **Support that flies in (type 3 / 4 groups):**
   - *Order 1 at a unit:* if it is not destroyed and is spotted, the slot fires at its hex
     ("ターゲットロックオン！", 0x206, on the player side) and a round is used; else "target
     lost" (0x205). Order 3.
   - *Order 1 at a hex on the map:* every reaction flag is cleared, and the striker flies in:
     - **Entry side** (0x47E380): the side the fire point lies on, seen from the group's
       +0x18 / +0x19.
     - **Entry hex** (0x4E2A60): random rolls along that edge.
     - **Flight** (0x4E4B00): it flies the line to the aim (0x480CD0), step by step
       (0x4E4560, `move_unit`). Each step puts back the unit it displaced on its last hex
       (DS:0x51F3B4, hex DS:0x5243B0 / 0x5243B4) and saves the new hex's occupant.
     - **Reaction fire:** it is spotted at every step and draws reaction fire (flag 10).
     - **End of the flight:** it stops within its slot's range of the aim.
     - **Shot down:** the same member index runs again.
     - A flight line point with x = −1 ends the game's list: a striker standing off the
       map does not move.
     - **Otherwise:** it leaves the map where it is, the displaced unit comes back, a round
       is used, "爆弾投下" (0x207, warhead 0) or "ロケット発射" (0x208, warhead 2) shows, and
       the slot fires over the strike area. Order 3, also when the aim is off the map.
   - *Order 2:* "%s 反撃砲撃実施中" (0x20B, the group's call sign) on the player side, a
     round, and the order‑2 damage to the aimed unit with no other check. At 0, radio 8 for a
     player unit alone in its group, then it is destroyed. Order 5.
3. **Group update**, decided by the last member alive seen (any side):
   - **Type 5 with bits 6–7 = 1:** a type‑5 group with a member of the side, +2 bits 4–5 = 2
     and bits 6–7 = 1 has bits 6–7 cleared.
   - **All struck:** a held group with a member that struck (order 3 or 5) and none still
     under orders (1 / 2) is reset, and every member alive gets order 0:
     - for the player side, unless one has order 5, a type‑5 group's +0x18 / +0x1A take
       +0x16 and +0x19 / +0x1B take +0x17, and the group is retargeted back
       (`group_retarget(-1, 0)`); the +2 high nibble becomes 6;
     - for the computer's side, bits 6–7 are cleared.
   - **Other side under orders:** a group with a member of the other side under orders, bits
     4–5 = 2 and 6–7 = 0, gets bits 6–7 = 2.

**The strike** (0x4E1A90) differs from the fire routine (§4):
- **Targets:** no reveal, no height, side or class filter. Whatever stands on a hex is hit,
  friend or foe, ground or air.
- **Experience:** the striker's ATTACK grows once before the hexes, and once per hit that
  does damage.
- **Hit roll** (0x4DF3D0), mode 9: (accuracy + fire control + skill − cover − defence) × 10
  / effectiveness, kept within 15–98, with no base, height, aim or range terms.
- **Damage:** the fire damage in mode 9 (`support_damage` 0x4DF4B0 is the same formula). A
  kill credits the striker; apply‑hit destroys at once.
- **Smoke** only lays smoke.
- **Mines** (DASH only): an empty hex takes a mine of the striker's side (warhead 13).
  Warheads below 3, or 13, set off a mine on the hex unless one was just laid. Its blast
  hits the ground unit read there before the shot, even one the shot destroyed.
- **AI memory** (DASH only too): every warhead but smoke wipes the AI memory entries on the
  hex. For an active unit not standing there it is a 50 % roll; an inactive unit's x and y
  are always wiped.
- **Strike area** (0x47E130): the aimed hex first, then the rest of the spiral of the
  launcher's radius (no arc test, unlike the fire area), shuffled.

**Order‑2 damage** (0x4E2300): the slot's ground attack (launcher +3 + round +1) × (100 − the
target machine's ground armour) / 100.

**Counter‑battery** (0x4E2CF0, after each type‑5 strike):
- **Candidates:** members of the other side's type 3 / 4 / 5 groups, positioned, with +2 bits
  4–5 = 2 and 6–7 = 0, no unit of the striking side in a group on their hex, and order 0.
- **Slot:** each offers its slot with the highest ground attack, among slots that:
  - reach the striker's group: 10 × range ≥ the grid distance;
  - are not broken, with rounds and a usable pocket;
  - have a missile launcher (types 3 / 4) or a kind‑1 one (type 5).
- **The player struck:** one candidate at random is ordered: order 2 on the striker.
- **The computer struck:** the player is asked (0x203, "敵の砲撃地点を探知しました…"). While the
  answer is yes:
  - a unit is picked (0x4E3230) and a slot (0x4E0450), and that unit is ordered;
  - "さらに、攻撃を加えますか？" (0x204) asks again until the candidate count is used up.

**The pickers' rows** (`rules.cb_unit_refused` / `cb_slot_refused`, `Strike.*`; Emulated
2026-11-16: verify_cb_pickers runs 0x4E3230 / 0x4E0450 with each row clicked, 1908 / 1908
units and 3600 / 3600 slots at seeds 1 and 5; fixtures in the strike suite). A refused row
keeps the list open.
- **Units (0x4E3230):** a row is refused unless its group's +2 bits 6–7 are 0 and its
  order is not 1 or 2. A unit in no group reads the bytes before the group table. The pick
  answers the list's i‑th entry, counting the 0xFF entries that have no row.
- **Slots (0x4E0450, against its third argument: 0 the fire point, else group arg − 1; the
  counter‑battery passes its group + 1, the support request 0):** a slot is refused when:
  - it is empty;
  - the group is of type 5 or the launcher of kind 2, and it is out of range (10 × range
    below the grid distance);
  - with a group target, the kind doesn't fit the type (5: kind 1; 3 / 4: kind 2);
  - the ground accuracy or ground attack is 0, without warhead 8;
  - it has no rounds, or it is broken.

Edge cases kept from the game:
- an aimed unit already off the map is struck at (−1, −1); the port reads nothing there;
- an entry row of 72 clears a byte past the occupancy layer, which the port skips.

The counter-battery pickers (display, read in the decompilation): the unit list
(0x4E3230) refuses a unit whose group is not standing by (+2 bits 6–7 set, or a support
order 1 / 2); the weapon list (0x4E0450) refuses a slot that is empty, out of range of
the struck group (10 × range < grid_distance; type 5 groups and missiles only), of the
wrong launcher kind for the group's type (5: 1; 3 / 4: 2), without ground accuracy or
ground attack (unless warhead 8), without rounds, or broken (state 2).

### 5.14 Reinforcements: Emulated

At the turn start, after the player's strikes and their marks (0x483ED0(0), which leaves
the same state as `refresh_strikes`: 150 / 150), reinforcements arrive or leave (0x44F2E0;
`rules.reinforcements`, `Strike.reinforcements`). Emulated whole: 150 / 150 random states (`verify_reinforcements`),
with the game's unit removal and a scripted reaction loop. The routine reads some of its
locals before writing them; the check puts the same values on the emulator's stack.

It runs for **type‑6 groups** (+0x21 high nibble 6) among groups 0–19 that are:
- positioned on the called point (+0x16 / +0x17 = DS:0x50AD95 / 0x50AD97);
- in state 2 (+2 bits 4–5 = 2).

**Arriving** (+2 bits 6–7 = 0), member by member:
1. **Entry** (0x44F030): a random first hex and edge hex on the side the group comes from
   (+0x1F, 0–7). The member is set on the edge hex.
2. **Message:** "%s%d 進入開始!!" (0x1FF), with the group's call sign and the member slot
   counter (1–16). The member is deployed (flags | 0x0C).
3. **First step** (0x44F730, mode 2): the member steps onto the first hex, unspotted.
4. **Walk to its destination** (+7 / +8; 0x44FD50). An occupied destination is replaced by
   the first hex of the growing spirals around it (radius 1–71) that is passable for
   category 0, 30 or more high, and free. The walk follows the line (0x480CD0) step by
   step (0x44F730, mode 0).
5. **Each step:**
   - the unit the member displaced comes back (DS:0x514E04, hex DS:0x523E48 / 0x523E4C);
   - the member is spotted when an active computer‑side unit has it within its recon range
     (0x44FC70);
   - spotted and not yet reacted, it draws reaction fire (flag 10). Shot down, the
     displaced unit comes back and the walk ends.
6. **Result:** a member that is not destroyed and keeps condition gets status 1, and the
   next slot is taken. Otherwise the same slot runs again, since `destroy` took the member
   out of the group (a member left in place would loop forever).
7. **Group:** with any arrived, +0x20 = 4 and +2 bits 6–7 = 2.

**Leaving** (+2 bits 6–7 = 1), every member:
1. It walks out to an edge hex (the entry routine's, taken as its destination). The game's
   easy‑mode bit is forced on for its reaction fire (DS:0x551D29 bit 1).
2. It gets status 0, its hex is emptied unless it is destroyed, and it leaves the map
   (`remove_from_map`).
3. **Group:** with any gone, the group is retargeted back (`group_retarget(-1, 0)`) and
   +2 | 0x30.

**Quirks kept from the game:**
- The entry for side 3 reads the previous member's b before setting it (for the first
  member, a leftover stack value). A side outside 0–7 sets nothing and keeps the previous
  values; the port starts them at 0.
- A path point whose x is −1 ends the game's list, so a unit standing off the map does
  not move. The same holds for the strikers' flight (§5.13).
- An edge hex on row 72 makes the game read and write the byte past the occupancy layer.
  The port skips that byte.

### 5.15 Timed explosives: Emulated

At the turn start, after the reinforcements, the 15 timed explosives (DS:0x50AC1C: x, y,
fuse, hook flag) are run in order (0x480280; `rules.timed_explosives`,
`Turn.timed_explosives`). Emulated whole: 1,500 / 1,500 random states (`verify_bombs`).
The explosion animation is stubbed by its state effect, below.

**Countdown:**
- An entry on the map with a fuse of 1 or more counts down by one.
- Any other entry (none, off the map, or a fuse below 1) is cleared (x = 0xFF) when its x
  is 0 or above 71.

**Going off:** an entry on the map whose fuse is now 0 goes off over its hex and the six
around it, in direction order 0–5. On each hex that is on the map:
1. **Animation:** the explosion is animated (0x417410), unless the player has skipped the
   animations this turn. Its end empties the hex of a unit at condition 0 (`clear_hex`).
   Option bit 0x10 turns that animation, and so the emptying, off.
2. **Damage:** the unit there, read after that, takes the no‑shooter damage (round 12,
   mode 4). The hit is applied when it does damage.
3. **Mines** (DASH only): a mine on the hex goes off. It is animated, with the same
   emptying, then cleared. An active ground unit read before takes that damage again,
   applied even at 0.

**Afterwards:** unless the entry's fourth byte is 0xFF, the mission's bomb hook runs (table
0x51F158 by mission number, with the entry's index; mission 1's, 0x49A6F0, does nothing).
Then the entry is cleared.

**PC‑98 (TACTICS3 res 7E4:2FD4, read in the code; `rules.timed_explosives_pc98`,
`AdvScripts.timed_explosives_pc98`; emulated 300 / 300 states, missions 1–3, `verify_bombs`
in `tools/verify_pc98_p3.py`).** The same countdown, order and damage (round 12, mode 4),
with these differences:
- the record's start (ovseg 12 0x761) refreshes the view (res 144E:21D) first, every turn;
- the explosion window, ovseg 14 0x278, has no skip: it returns at once only with the debug
  word's bit 4 (DS:0x9ABF, the system menu's toggle, `w.adv_debug`); otherwise its end
  empties the hex of a unit at condition 0;
- a kill (condition less damage below 1) moves the record's target to this hex and plays
  ovseg 12 0xA43 there: unless bit 4, the unit standing at that target has **its own** hex
  emptied (ovseg 13 0xE9E);
- the mines go off in every campaign (no DASH gate): the ground blast (ovseg 0 0x194B, its
  own record: a refresh, the window, 0xA80) on the hex, the mine cleared, then a unit in play
  of class below 2 takes the damage again, the kill at the record's last target, applied even
  at 0;
- the blast hook is DS:0xFA by DS:0x143 (part 3's missions 1–3), then x = 0xFF. Parts 1 and 2
  have the same routine (TACTICS1 res 7DC:2FD3, TACTICS2 res 7E4:2FD4) with **seven** entries,
  DS:0x16A by DS:0x1C3 (`p1bombs` / `p2bombs` in `tools/verify_pc98_p12.py`: 293 / 293 and
  292 / 292). Until 2026-12-30 the port stopped at three: a charge in 1‑4 to 1‑7 or 2‑4 to 2‑7
  exploded without its script (2‑4's big valves never closed, 1‑5's tunnel never shut).

In the battle scene the windows are Plus Dash's frames: the bomb's (0x417410) for ovseg 14
0x278 and 0 0x194B, the kill's (0x420CD0) at the record's target for 12 0xA43; none with
bit 4.

### 5.16 Items and sensors: Emulated

**Using an item.** A pocket round with ammo +8 bit 5 set can be used from the machine status
window (0x4279F0, the pocket menu 0x427FF0). It costs the round's AP (ammo +7, low 5 bits).

**Refusals:**
- both manipulators broken (0x1B9);
- not enough AP;
- a broken pocket (0x1B8, checked in 0x4286D0).

**Target:** the hex must be on the target map, `fire_target_map(u, 0x80 + pocket)`: the
spiral of the round's range (ammo +3), hexes with a clear arc.

**The item command** (0x4ECC60; `rules.item_command`, `Item.command`) then runs. Emulated
whole after the click: 500 / 500 random states (`verify_items`).

**A sensor round** (warhead 9):
- It goes into the sensor list (DS:0x50AC58, 42 × 4 B: x, y, turns, round), with 4 turns,
  in the first free entry. Free means no x, or x / y outside the map's rows and columns.
- The game's loop then goes on from entry 22, so every free entry from 22 on is filled
  too: a quirk.
- The sensor searches at once, and each computer‑side unit it spots shows "敵ユニットを発見"
  (0x1C7).

**Any other round:**
- **Question:** 0x1CB ("投擲ユニットにも損害を与える恐れがあります") when it is warhead 1 and
  the target lies within its radius. Otherwise 0x1CC, with the AP needed, the AP left and
  the distance.
- **Area:** the radius is 0 for a mine round and 1 otherwise; the area is the strike area
  (§5.13).
- **The throw** (0x4ED380), per hex:
  - smoke (warhead 8) lays smoke;
  - an empty hex in DASH takes a mine of the thrower's side from a mine round, even on a
    mine;
  - a unit there takes the hit roll, random(100) < 98, which never hits an aircraft. A
    miss gives it DEFENCE +1;
  - a hit gives a kill credit if it kills, then the item damage (0x4EDA00) and the item
    hit (0x4EDEB0);
  - DASH mines go off as in the fire routine (§4), hitting a unit of class below 3.
- **No experience:** there is no ATTACK growth and no shot count.
- **Item damage:** the fire damage formula with these differences:
  - the damage class table differs at armour 1, warhead 13 (200);
  - the attack comes from the thrower's class (ATTACK and the round's ground attack, or
    ANTI AIRCRAFT / 2 and its air attack);
  - the cover divisor applies in every class, with the cover doubled when the target is
    *spotted*.
- **Item hit:** one part‑damage roll, random(12). Each part steps from intact to damaged to
  broken, with no 50 % rolls. A thrower destroyed by its own throw is removed after the
  hexes.

**After use:** the pocket loses a round. An empty pocket is cleared (`clear_pocket`).

**Sensors search as "unit −1"** (0x4806A0):
- **Search map:** the round's recon range (+4) and penetration (+5) around the sensor.
- **View:** the map is marked in the view of unit −1's side. Unit −1's record is the 55
  bytes before the unit table, in the combat records.
- **Spotting** (0x47F150, mode 8): units on hexes seen, not of that side, not armour 3, are
  spotted. So are aircraft that unit −1's own recon sees (its record's recon range, from
  its position; `sees_unit(o, −1)` has the viewer second). That position is 6 levels
  higher when unit −1's machine is airborne.

**Every recon pass** (0x483490, stage 0) ends with each sensor on the map with turns left
searching. **At the turn start** (0x480910) each such sensor counts down and searches. One
that is off the map or spent is dropped.

### 5.17 Airdrops: Emulated

First at the turn start (0x44AEA0; `rules.airdrop`, `Drop.airdrop`): the groups positioned
on the called point with +2 bits 4–5 = 2 and 6–7 = 0, by type (+0x21 >> 4). Emulated whole
with the player's clicks, menus and confirmations scripted: 23 / 23 random states
(`verify_airdrop`; melee and the reaction loop scripted).

**Type 0, transports** (+2 & 0x0E = 8). Each member in turn:
1. **Load:** it carries the previous group's members that are not destroyed or deployed
   (flags & 9). Each takes its machine's size (+0xA) of the transport machine's capacity
   (+9). Once a member does not fit, no later one does. With no passenger left, the
   transports stop.
2. **Entry** (0x44AC10): random hexes on its side (+0x1F) — the edge hex it is set on and
   the first hex. It shows "%s %s降下アプローチ開始！" (0x1F7: the carried group's name and
   call sign) and gets its full AP.
3. **The player flies it** (0x44BAC0):
   - every reaction flag is cleared; any reaction fire on the first step (mode 2,
     unspotted) ends its turn;
   - while it has AP, is not destroyed and the drop menu has not finished: a click on a
     neighbour steps there (0x44C1B0, 1 AP, spotted as reinforcements are, reaction fire
     with flag 10; shot down, its passengers drop where it was); a click elsewhere asks
     0x1DC and flies the line (0x44D0D0); a click on the transport opens the drop menu
     (ui_map_click mode 4 takes only marked hexes — the move command's and the
     transport's — and returns the hex's occupant, which is what is compared);
   - out of AP: "空域離脱!! 各機降下開始!!" (0x1F5) and everyone drops around it; otherwise
     "空域離脱!!" (0x1F6). It leaves from the last clicked hex: its hex emptied, the unit it
     displaced (DS:0x514D18) back, x = y = −1.
4. **Lost:** a transport destroyed or at condition 0 has its slot run again.
5. **Afterwards:** the carried group's +2 high nibble becomes 0xA and its position this
   group's; this group is retargeted back and +2 | 0x30.

**The drop menu** (0x44C7F0):
- **One by one:** a passenger, then a hex. Hexes within 2, passable, 30 or more high, free
  or holding a ground enemy, are marked; none: 0x1F0. The click is taken wherever it is,
  then confirmed (0x1F4). The menu ends when no passenger is left.
- **All:** in DASH confirmed first (0x213). Everyone drops around the transport.
- When done, the transport leaves.

**A drop** (0x44B300):
- **Hex check:** the hex is refused when it holds a unit of the dropper's side or an
  aircraft, the dropper's category cannot cross it, it is lower than 30, or (but for
  set‑downs, mode 2) on random(100) < 30. The first acceptable hex of growing spirals
  (radius 1–71) is taken instead. None: 0x1F1 (but for set‑downs) and the unit is
  destroyed.
- **On an enemy:** 0x1BB, then melee again while both stand. The defender falling lets it
  land; the attacker falling, or both, ends it.
- **Landing:** a random facing; a jump (mode 0) by a non‑ace damages a leg on
  random(100) > 89 (0x1F2). Then it searches (step_search, mode 0; enemies found are
  announced) and is deployed (flags | 0x0C).
- **Dropping everyone** (0x44B960): for each passenger, x and y come from two separate
  picks among the radius‑6 spiral (its centre excluded). So a unit can be set on
  (70, odd row), off the map; its search from there stays inside the layers (defined,
  emulated: 5.23).

**Type 1** (+2 & 0x0E = 8): the previous group's members drop around the last of them on
the map (mode 1). Its +2 high nibble becomes 0xA and its position the called point; this
group is retargeted.

**Types 7 and 8:** their members on the map are set down where they are (mode 2); the group
takes the called point and +2 high nibble 0xA.

**Advanced** (TACTICSn ovseg 19 0x1353, the same code in the three programs; `rules.airdrop`
pc98): the same rules, read whole and emulated (`verify_pc98.py airdrop`: 280 / 280 random
states, the clicks, lists, questions, melee and reaction fire scripted; the entry 0x10C6, flight
0xE97, step 0x598, line 0xDE1, menu 0x9FB, list 0x804, drops 0x86 / 0x4B6 real). *Kept slip:* until
it lands a passenger's x and y are the called hex. When it is lost before that (its landing melee, or no
hex free), its removal empties the called hex on the occupancy map, even when another unit stands there:
that unit is still in the battle, but its hex counts as free until it moves (emulated:
`verify_pc98.py airdrop_lost`; seen in the campaign games, 1‑1; Plus Dash the same, 0x47FEE0; "Fix bugs" B9). What differs:
- the facing is in the word at +4 (bits 6–8), the AP cost unsigned (R18), the line PC-98's
  (7DC:388B), units 0–253 may react, the destruction PC-98's;
- the hexes to click are the move entry's (ovseg 0 0x751): F bit 1 on them and on the
  transport's own, until the click;
- "all" is always confirmed (0x213);
- the displaced unit is kept in DS:0x92AA.

### 5.18 The end of a mission and the way back to the base: Emulated

**How a mission ends** (`mission_loop` 0x436690). It clears the end code DS:0x50ADF2
before it loads the mission. Then it leaves its turn loop:
- when DS:0x50ADF2 is set after the mission's start script (stage 2), after the turn
  script's stage 1 (the end of the player's phase) or after its stage 0 (the end of the
  computer's turn). The mission scripts set it: 0x80 success, 0x83 success in part, 0x82
  failure;
- when the player's command loop (0x4EF600) returns. A unit command that leaves the end
  code set ends the player's phase (code 0); the loop then runs on to the check after the
  turn script. The command menu also returns:
  - entry 0xB "withdraw" (WMES 0x1DE answered yes) gives **0x82, the scenario command**:
    the loop breaks and calls the mission's hook from table 0x51F038 (by DS:0x50CE72),
    and the end code is DS:0x50ADF2. Mission 1's hook (0x49A6C0) sets 0x80, so
    withdrawing from mission 1 clears it. Entry 0 (0x4DE070) only shows "bad story
    level". The other missions' hooks are ported with their scripts (§5.8; all of PD2 and
    DASH's scripts 12 and 14-18 so far);
  - entry 0xC (WMES 0x1DF) gives 0x81, which quits to the title;
  - 0x99 becomes 0x82, and 0xC0 returns at once.

On any code but 0xC0, the mission's end runs (§5.7: 0x4373B0, 0x4374C0). 0x4374C0
sign-extends the machine number, so a unit without one (−1) reads DS:0x50ADF2, the end
code itself, as its machine's +0x1C, and is marked destroyed. 0x436530 then writes
savedata.tmp, a memory image of DS:0x506638..0x50ADF4 (0x47BD bytes after "PD2DATA\0";
checksum 0x436130 at DS:0x50ADF3). Emulated: the hook 200 / 200 (`verify_scenario`), the
mission end widened to units without a machine 214 / 214 (`verify_mission_start`).

The table 0x51EC68 (mission 1's 0x499480, earlier taken for a state check after every
command) has one caller, the sortie screen (0x460D60): it is the mission's deploy check
(§5.11). Mission 1's passes when group 0 or 2 is formed and its status is clear, and
otherwise shows MES 0x12B and refuses.

**The title's new game** (0x46D780 with "0"; emulated 100 / 100, `verify_new_game`):
- the campaign flag is set and PD2's SAVEDATA.ORG is loaded;
- the mode word DS:0x506638 = 1, the step DS:0x50AD8E = DS:0x50AD92 = 1, DS:0x50AD94 = 0;
- the experience counters are converted (`convert_exp`): each crew's record (+15) holds 5
  counters at DS:0x506B34 + 13 r, and each becomes the ability's threshold less the
  counter (AP from DS:0x50CC11 by +9, the others from DS:0x50CC4C by +0xA..+0xD);
- crews 0–26 and units 0–26 are copied to DS:0x50CE73 / 0x50D023, outside the save;
- the chunk DS:0x50663D and the mission DS:0x50CE72 = 1;
- then the save and PD2's record set. game_mode_loop runs the new campaign (§5.10) next,
  then the mission start.

The title's other entries (the continue, the scenario select, the rescue mission) are in
§5.20.

**The debrief** (0x48FA40; game_mode_loop calls it with DS:0x50663A = 2 for any result
from 0x80 up but 0x81). It clears DS:0x50663D, loads RMES.SLD (0x4719D0: its texts) and
reads savedata.tmp back, so random()'s word DS:0x50AD90 is the saved one. USERDISK.ID's
third word (0 on the CD) is the "disk flag" below.

It was emulated whole: 200 / 200 random saves of both campaigns, every mode and result,
with every branch reached (`verify_debrief`). The windows, pictures, fades, music and lists
were stubbed (the lists close at once). DASH's SAVEDATA.ORG was read for the hand-over.
The new campaign and the score screen 0x468490 were stubbed, and they write nothing to the
save.

The comparison covered the return code, the image it saves (or memory when it saves
nothing), DS:0x50CE72, the campaign flag, the kept crews and units, clearinf.bin, and the
two generators.

In a campaign (mode 1), PD2 (flag 1):
1. **The result.** At step 1 a failure (0x82) counts as 0x80.
   - **Cleared** (0x80, 0x83): the step's flag DS:0x50AD41 + step is set, the clear
     picture (M_CLR.pac) shows with its RMES texts, then the results screen. At step 1
     these are the story, RMES 0x20–0x25. Otherwise they are chunk × 6 + 0x20 and + 0x21,
     2 later for 0x83.
   - **The last step (10) cleared** ends the campaign: end0.pac, RMES 0x66–0x69, the score
     screen, the credits; 0x81, and nothing is saved.
   - **A failure** clears the step's flag and shows m_fail.pac and the results screen. At
     step 10 it is the game over: gameover.pac, RMES chunk × 6 + 0x24, 0x81.
2. **The results screen** (0x495B70) lists every crew 0–63 with +4 up to DS:0x50AD92 and
   +2 = 0 whose unit (by number) is in a group (+0 bit 2): the name, the unit's condition
   and machine, and its state. A hurt crew is sent to hospital: +6 bit 0 is badly hurt,
   bit 1 hurt. Its +7 = random(2) + 1 missions; it is 1 for crew 22, for crew 1 with bit 0
   and for crew 0 with bit 1 alone.
3. **The end checks.** The game is over (RMES 0x62–0x64, 0x81, no save) in two cases:
   - from step 3, fewer than 3 drop‑troop crews (+3 = 0) or fewer than 3 air crews (+3 ≠ 0)
     are alive. That is, units 0–63 with +0x36 = 0 whose crew has +2 = 0 and +4 up to the
     step;
   - from step 5, fewer than half the steps are cleared (the flags DS:0x50AD42..).
4. **The next step** (below step 10): step + 1, its mission from DS:0x50CC0D (from step 8
   DS:0x50CC17). That table gives PD2 missions 1, 3, 2, 5, 7, 8, 6, then DASH at step 8 (see
   below), then 4, 9, 10 at steps 8–10 after DASH. DS:0x50AD8E = DS:0x50AD92 = the step;
   DS:0x50CE72 = DS:0x50663D = the mission. Then:
   - **New stock:** every machine, launcher and round whose restock size (machine +0x1D,
     launcher +0xF, round +0xA, signed) is above the stock raises the stock to that size.
     Rounds 0xF, 0x10 and 0x29 do so only with the disk flag. The records that come with
     this step (+0x1C / +0xE / +9 = 0, and +0x1E / +0x10 / +0xB = the step) are listed;
   - **recruits:** each crew whose +4 is the step and +2 = 0 takes its unit (+0xB = the
     crew, +0x36 = 0);
   - **the groups are emptied:** groups 0–11 lose every member through group_drop_player,
     the unit's bit 2 cleared, until they are empty. Then every crew with +4 up to the step
     and +2 < 3 leaves its group (+5); a refusal of a crew with +2 = 0 shows a note. Its
     unit's bit 2 is cleared;
   - **the hospital:** the hurt crews (with +4 up to the step and +2 < 3) count +7 down by
     one. At 0, or always for crew 1, they are back: +6 bits 0–1 are cleared, and their
     unit loses its launchers and rounds.
5. **The units** 0–63 whose crew (by number) has +4 up to DS:0x50AD92 and +2 = 0 are
   restored:
   - each comes off the map (bit 3), is no longer spotted, concealed or reacted, and has its
     parts repaired (+1 = 0, +2 low nibble 0);
   - a destroyed one (+0 bit 0 or 1) loses its launchers, rounds and machine, and the two
     bits;
   - the others have their slots' states cleared. Each loaded pocket gets its round's full
     magazine (ammunition +0 low 6 bits), but the code writes it to the pocket numbered
     like the slot. Then each slot's pocket moves to pocket 6 + slot, the slot points there,
     and pockets 0–5 are emptied.
6. **The restock** of every machine, launcher and round of the steps so far (+0x1C / +0xE
   / +9 = 0 and +0x1E / +0x10 / +0xB up to DS:0x50AD92; launchers 6, 7 and 0x15 only with
   the disk flag):
   - the count held is the stock plus what units 0–63 carry whose crew has +2 ≤ 2 and +4 up
     to DS:0x50AD92 (launchers: below it), with 0xFF past 255 (0x495EA0 / 0x495F00 /
     0x495F70);
   - with x the restock size, a count below x adds x, and otherwise rand() % x + 1 (the C
     runtime's generator, §5.10), capped at 255;
   - then the count over 3x comes off the stock (to 0 at least). For rounds the register
     keeps the amount just added when the count is not over 3x, so that amount comes off
     again: rounds only fall.
7. **Experience** of 30 on 0x80, 10 on 0x83 and 0 otherwise (ATTACK, ANTI AIRCRAFT,
   CLOSE‑COMBAT, DEFENSE; AP 9 / 3 / 0; grow_* 0x4710C0..0x471430). It goes to the crews
   whose unit still has bit 2, which step 4 has just cleared, so after a normal step nobody
   gains any.
8. **The wrecks:** units 0–253 with a machine and +0 bit 0 lose their launchers, rounds
   and machine. DS:0x50AD94 = 0.
9. **PD2's step 8 goes on in DASH:**
   - the 27 crews and units are kept aside (DS:0x50CE73 / 0x50D023), the flag is cleared and
     DASH's SAVEDATA.ORG is loaded (random()'s word with it);
   - its counters are converted, the mode is 1 at step 1, and the new campaign's pilot
     choice runs (0x421B90);
   - then mission 12 (chunk 2) at step 1, with DASH's record set;
   - DASH's caps: machine 6 and launchers 6, 7 and 0x15 lose the count over 13; rounds 0xF,
     0x10 and 0x29 become 99 less what the units carry.
10. Then savedata.tmp is written and the debrief returns 0x80.

DASH (flag 0) follows the same steps with these differences:
- the clear also sets clearinf.bin's CLEAR_FLAG + 10 + chunk;
- before its end checks (RMES 0x6E–0x70), units 0–26 get +0x36 = 0;
- its last step is 11, its missions come from DS:0x50CC14, and a failure at steps 1, 4, 6
  and 8 (DS:0x519020) skips the next step;
- the new stock raises machine 6 only with the disk flag, and launchers only for 6, 7 and
  0x15 with it;
- the restore fills the magazines twice. The hospital also lets crews 0 and 18 back at
  once and skips counts of 0xFF. There is no experience;
- the restock applies the caps after every item;
- the mode becomes 1, and when mission 4 is next the campaign goes back to PD2 at step 8:
  crews and units 0–26 return from DS:0x50CE73 / 0x50D023 with the four abilities they have
  now (+0xA..+0xD), and PD2's record set is loaded;
- its step 10 cleared shows the credits (staff2_*.pac) and goes on.

Single missions (mode 2) and replays (mode 3) only show their pictures. DASH mode 2
cleared on chunk 3 sets CLEAR_FLAG + 14.

**The next mission** (game_mode_loop): after 0x80 it reads the saved mode word and
DS:0x50AD92 back. While the mode is 1 and DS:0x50AD92 is at most 20, it runs the mission
start 0x416CF0, which reads savedata.tmp and loads chunk DS:0x50663D from pd2\ or dash\ by
the flag (§5.10, then the sortie §5.11). Otherwise the game goes back to the title.
0x4783A0, the title's case 3, is the opening (op_*.pac) and changes no state.

`rules.debrief` / `Debrief.debrief` (with `results_screen`, `mission_exit`,
`scenario_command`, `new_game`, `next_mission`; fixtures 400 / 400 with the scenario and
new-game cases).

### 5.19 The lists' sort buttons: Emulated

A list window (0x452A10) returns its column headers as 0, 1, … before its rows; the
screen sorts its rows with **0x4172B0**, an exchange sort (for i, for j > i: rows i and j
swap when cmp(row i, row j) > 0, row i then compared on) — not stable. The comparators
(read in the disassembly; "largest first" is a swap when the first row's key is smaller):

| Table | List | Columns (largest first unless noted) |
|---|---|---|
| 0x5170F0 | the sortie's roster (crews) | 0 crew number, smallest first; 1 state (4 +6 bit 0, 3 bit 1, 2 in a group, 1 free), smallest first; 2–6 crew +9..+0xD (signed); 7–10 crew +8 bits 0–3; 11 the unit's machine (signed), smallest first, **equal rows swapped** |
| 0x513980 | the new campaign's pilots (crews) | 0–4 crew +9..+0xD (signed); 5–8 crew +8 bits 0–3 |
| 0x5152E8 | the armament machines | 0–4 machine +4, +5, +6, +7, +0x18; 5 its stock |
| 0x515300 | the armament slot pairs (launcher, round) | 0 range (launcher +4 + round +3, a byte); 1 launcher +2; 2 ground attack (round +1 + launcher +3); 3 launcher +5; 4 air attack (launcher +6 + round +2); 5 round +4; 6 sign‑extended launcher +7 low 5 bits + round +6 low 5 bits; 7 launcher +8 low 5 bits (as a signed byte shifted up 3); 8 launcher +9 low 3 bits, smallest first; 9 launcher stock; 10 launcher +9 bit 3; 11 round +0 (signed; 0xFF rows last, two 0xFF rows swapped); 12 rounds whose +0 is negative last, else round stock |
| 0x515338 | the armament items (rounds) | 0 round +0 as column 11 above; 1 +1; 2 +2; 3 +4; 4 +6 low 5 bits; 5 +7 low 5 bits; 6 stock |

The new campaign's pilot choice ignores its last sort header clicked again; its marks move
with their rows, so the random fill (rand() % 14 over the list) picks list positions in
the sorted order. The slot list sorts only its pairs ("remove" stays first). Emulated in
verify_new_campaign (779 / 779 with sorts), verify_sortie (800 / 800 with the roster and
the bulk menu) and verify_equipment. A DASH new campaign then draws random pool pilots
until six ground pilots are set (0x421B90); with too few eligible ones left — which the
sorted random fill can bring about — the game draws for ever: the port stops there.

### 5.20 The title's starts and the saves: Emulated

**The title** (game_mode_loop 0x487D70). Its button 0 opens a list (DS:0x50D86C):
キャンペーンを始める (start the campaign, after the question 0x518A08), シナリオ選択 (the
scenario select), 救出ミッション (the rescue mission); its button 1 is the continue. Each
calls 0x46D780 with "0", "2", "3" or "1". There is no separate DASH start: the campaign
runs PD2 steps 1–7, DASH, then PD2 steps 8–10 (§5.18), and DASH is entered by the
campaign's hand-over, a continued save, the scenario select or the rescue mission.

**0x46D780** first sets the chunk DS:0x50663D = 0 and DS:0x50663A = −1, and loads MES0.SLD
(0x471990: message_text reads it at the title).
- **"0"** is the new game (§5.18). It returns 1.
- **"1", the continue.** The load list 0x4985A0 shows the 41 slots (0x498290). A slot is
  confirmed with its header line (0x498070, wsprintfA "%8s %-18s %-5sを%sします": the
  mode word's text — Campaign (1), One Shot (2), else Rescue —, the save's name (head +6,
  to its NUL), the time and the verb). The time is 0x453900's "HH:MM" of the mission turn
  (head +3, u16) from the start (head +0x19, u16), five minutes a turn, the hour mod 24,
  for a save made in a battle (head +2 set); else 0x50CBD1's 編成. With the "load" verb
  (its second argument 1) a save whose head +2 is not DS:0x50663A (unless that is −1, as
  at the title) is refused with the note 0x519F0C and the answer 0. A file that does not
  open, or has no 8 + 0x1C byte head or no "PD2DATA" is taken as confirmed (1).
  Then PD2RECnn.BIN is read (0x4987C0):
  - 1–3 (no file, no header, not "PD2DATA\0"): note MES0 6, the result is 0;
  - 4 (not 0x47C5 B): note MES0 0xC, 0;
  - else the image is loaded and its CRC is left at DS:0x50ADF3; not 0 is code 5: note
    MES0 9, −1.
  Then MEMBERnn.DAT is read (0x40D7A0 with 1, below), the messages are loaded, and
  DS:0x50AD94 = slot + 1. The title reads MEMBERnn.DAT a second time. Its result is
  DS:0x50CE72. Below 11 (PD2), crews and units 0–26 come back from the kept ones, the
  chunk is the mission, the step loses 10 past 17, and the flag is 1. Otherwise the
  result loses 10 and becomes the chunk, and the flag is 0. DS:0x50AD92 = the step. The
  result gets bit 0x80 when the save's DS:0x50663A is set (a save made in a battle).
  For a PD2 single mission (the mode word 2) the result then goes through the scenario
  list DS:0x523EE0 (`list[result] | result & 0x80 | 0x40`). With bit 0x80 that reads
  0x523F61-0x523F6A, past the list: the move map's queue heads (DS:0x523F48), all 0 between
  searches, so the battle goes on (0xC0). The port returned to the title here before.
  game_mode_loop then goes straight to the battle (0x436530, below: **the resume**).
- **"2", the scenario select.** The list holds the missions of steps 1–22 (DS:0x50CC0D)
  whose byte at DS:0x5173C0 is set: PD2's 3, 2, 5, 7, 8, 6, 4, 9 and DASH's 12, 15, 16,
  18, 19, 11, 13. It is kept at DS:0x523EE0 and stays there after the title. With no
  save file (0x4988B0 counts PD2RECnn.BIN with the header), the mission's own
  SAVEDATA.ORG is loaded. Otherwise the game asks デフォルトデータ / セーブ済みデータ
  (0x5173A0). Saved data comes through the load list. Its mission must belong to the same
  campaign as the one picked (else note 0x517490 / 0x517474), and the save must not come
  from a battle (else note 0x5174AC / 0x517458). Either way the setup follows:
  - PD2: the flag 1, the step DS:0x5173D8[m] less 10 past 17, the chunk m;
  - DASH: the flag 0, the step DS:0x5173D8[m] − 7, the chunk m − 10.
  A mission with DS:0x5173A8[m] > 0 needs that many crews with +2 = 0, +3 set and +4 up
  to DS:0x50AD92. Otherwise it shows two notes (0x517508, 0x517534) and the list again.
  At the end:
  - the mode word is 2;
  - the step becomes the first step whose mission is m (DASH: less 7);
  - every crew 0–63 with +4 up to the step and +2 below 3 leaves its group
    (group_drop_player; refused: 0x517560), and its unit leaves the map (+9 = −1, +0
    bit 2 cleared);
  - DS:0x50AD94 = 0.
  The result is m | 0x40: game_mode_loop plays that one mission and its debrief goes
  back to the title (§5.18: mode 2).
- **"3", the rescue mission.** The load list 0x4983A0 is the same but reads no
  MEMBERnn.DAT; the title reads it after. The save must be a campaign save (mode 1) made
  outside a battle (else 0x517574), in DASH (else 0x51759C). Then:
  - the step and DS:0x50AD92 each lose 1;
  - the flag is 0, the mission 22, the chunk 12;
  - it counts the missing crews: +4 up to the step, +2 below 3, +7 not 0xFF, +6 bit 0
    set and +3 = 0. With none it shows 0x5175C8 and the list again;
  - the crews leave their groups as in "2" (0x517644);
  - DS:0x50AD94 = 0 and the mode word is 3.
  The result is the step. Mode 3's debrief then sets mode 1, and the campaign goes on
  (§5.18).

**The end of 0x46D780.** In DASH (flag 0):
- the result −1 returns 0 at once;
- for "2" and "3" the chunk is set again (mission − 10, but not in mode 3), and
  DS:0x50AD92 = the step;
- unless the result has bit 0x80, USERDISK.ID must open. Without it the game shows a
  fade, then 0x517664, and returns 1, writing no savedata.tmp;
- but for the continue, the stock of machine 6 and of launchers 6, 7 and 0x15 is brought
  to 13 in all. The count is the stock plus what units 0–63 carry whose crew has +2
  below 3 and +4 up to DS:0x50AD92 (0x4DDBA0 / 0x4DDC10; above 13 the stock falls, to 0
  at least). The stock of rounds 0xF, 0x10 and 0x29 becomes 99 less what those units
  carry (0x4DDC80, the stock counted as 0).

In PD2 (flag 1):
- the result −1 loads the record set and returns −1;
- in mode 2 the result is DS:0x523EE0[result] | 0x40;
- the step loses 10 past 17, the chunk is DS:0x50CE72, and DS:0x50AD92 = the step.

Then savedata.tmp is written (0x4981F0) and the record set loaded (load_campaign_set).

game_mode_loop runs the new campaign (§5.10) when the result is 1 for a button-0 entry
other than the scenario select: "0", and also "3" when the rescue's step is 1. A result
over 20 goes back to the title; anything else starts the mission (§5.18).

**The save files.**
- **PD2RECnn.BIN** (nn = 00–40) is "PD2DATA\0" followed by the image DS:0x506638..0x50ADF4.
  0x4981F0 first zeroes DS:0x50ADF3 and puts the CRC there (0x436130). The CRC uses the
  polynomial 0x1021: its register starts as the image's first two bytes (high byte
  first), every later bit is shifted in from the right, and it is stored high byte first.
  Run over a good image, it gives 0.
- **MEMBERnn.DAT** is 0x77E B from DS:0x50CE72: the mission number, then PD2's kept 27
  crews and 27 units. 0x40D7A0 with 0 writes it; in PD2 it first copies crews and units
  0–26 into the kept ones. With 1 it reads the file: a short file is read as far as it
  goes, then the error box 0x408B70 and −1. Then the flag is 0, or 1 (with crews and
  units 0–26 restored) when the mission is below 11.
- **The sortie's save** is entry ＳＡＶＥ of the sortie's system menu (region 0x45,
  DS:0x50D70D), 0x497F60:
  - the slot list 0x497A10, then the slot confirmed (0x498070, "上書きします");
  - the mission's name copied to DS:0x50663E (lstrcpyA, by the chunk: DASH's table
    0x50CB76, PD2's 0x50CB4E);
  - PD2RECnn.BIN written, with the note セーブ完了;
  - then KEMURInn.DAT (the image's first 0xD20 B) and MEMBERnn.DAT.

The sortie runs with DS:0x50663A = 0 (the mission start 0x416CF0 leaves it there), so its
saves continue as saves made outside a battle.

**The battle's saves** (the command menu's entry 0x10: the system menu 0x4847C0, labels
DS:0x518224..: ＳＡＶＥ, ＬＯＡＤ, アニメ, ローダー, HP・AP, 範囲内表, 命中率, 地雷; its
list's −12 / −11 give 0x20000 / 0x40000, a failed window 0x10000, other answers nothing):
- **ＳＡＶＥ** (0x477220): a slot (0x477580: the saves and, while there are at most 0x27
  and the disk has room, a new one numbered the saves' count + 1), confirmed (0x477EB0 =
  0x498070's line with the format 0x517990 and the verbs 0x517978 / 0x517988; a file with
  no head is taken as confirmed); the mission's name **by DS:0x50CE72** (table 0x50CB4E;
  the sortie's takes the chunk) to DS:0x50663E; PD2RECnn.BIN written (0x4778D0: "PD2DATA"
  and the image with its CRC; a file that cannot be written gets no note), the note
  セーブ完了 0x5178E0. Then mission_state (0x484160) writes **KEMURInn.DAT**: 0x484470 packs
  each pair of F‑layer bytes (e, o) into one — bits 0–3 e's bits 0, 2, 3 and 6, bits 4–7
  o's bits 0, 2, 3 and 6 (PD2: bit 5 instead of 6) — 0xA20 B, the AI memory DS:0x551DA0
  (0x78 B), and in DASH 0x484560's 0x288 B, bit 7 of every F byte (eight to a byte, the
  first in bit 7): 0xD20 B (PD2 0xA98). A file that cannot be written: the note "KEMURI
  open error" (−3 / −2 / −1 give 0x20000 / 0x40000 / 0x10000, else the save goes on).
  Then MEMBERnn.DAT (0x40D7A0 with 0; not written: 0x10000).
- **ＬＯＡＤ** (0x477370): the saves' list (0x477770; none: MES 0xD) until a slot is
  confirmed (0x477EB0 with 1: only a save made in a battle; another gets the note
  0x5179AC and the list again); 0x477970 = 0x4987C0's codes: 1–3 MES 6, 4 MES 0xC (then
  nothing), 5 MES 9 and 100 0x5178EC (then 0x10000: the game ends); MEMBERnn.DAT (−1:
  the menu goes on with slot −2, "MEMBER0..DAT", and ends the game); DS:0x50AD94 = slot +
  1. Then the mission's load script (0x51F1B8), the unit panel reset (0x466790(0, −1)),
  MEMBERnn.DAT read again, in PD2 (DS:0x50CE72 below 11) crews and units 0–26 back from
  the kept ones, the chunk DS:0x50663D, DS:0x50AD8E less 10 past 0x11, the campaign flag,
  DS:0x50AD92 = DS:0x50AD8E, the record set, the map loader's reset (0x482910: the
  occupancy emptied, F cleared but bit 5), **KEMURInn.DAT read** (0x484680: per pair e's
  bits 0, 2, 3 from bits 0–2 and bit 6 from bit 3 with bit 7 cleared — PD2 then bit 5
  from bit 3 as well —, o's bits 0, 2, 3 from bits 4–6 and bit 6 (PD2: 5) from bit 7,
  DASH clearing o's bit 7; the other bits stay; the AI memory; DASH ORs bit 7 back in,
  0x4845A0; a missing or short file: 0x408B70's error and 0x10000), the start script
  (0x51F0F8), the occupancy (0x483030), refresh_strikes(0), the map and the date, and the
  view on the first active unit of status 0. The player's phase goes on; DS:0x50AD94
  stays slot + 1 (nothing reads it before the next save or load).
- **2–7, the options** (DS:0x551D29 bits 4, 8, 12, 13, 14, 15): a question by the bit's
  state (set / clear: MES 0x1F9 / 0x1FA, 0x209 / 0x20A, 0x20D / 0x20C, 0x20E / 0x20F,
  0x1CA / 0x210, 0x214 / 0x215); entries 2–4 flip the bit on 1, 5–7 on any answer but 0;
  4 and 7 redraw the map (0x46F9A0 / 0x46F880). Bit 4 is the explosions' animation
  (explosion_clear reads it, §5.15); the others only change what is drawn: ローダー the
  unit panel (0x466790 with DS:0x50DE06), HP・AP the units on the map (0x46F9A0 redraws
  them), 範囲内表(示) cmd_fire's question 0x1EE, 命中率 its hit-chance window
  (cmd_fire 0x425AF0, ui_show_hit_estimate), 地雷 the marks of F bit 7 and the strikes
  (0x46F880).

**The resume** (game_mode_loop with the title's bit 0x80): no mission start (0x416CF0),
DS:0x50663A = 1, then 0x436530 reads savedata.tmp (0x477970; an error: back to the title)
and runs mission_loop (0x436690) with DS:0x50AD94 = slot + 1: the load script, DS:0x50ADF2
= 0, the map loader's reset, **no start_units nor the turn script's stage 2**, KEMURInn.DAT
read (slot DS:0x50AD94 − 1; no file: 0x10000, the game ends), an end code then ends the
mission (it cannot be set there), else the occupancy, the start script, the map, the phase
3, the byte DS:0x50AD94 cleared (only that byte of the dword), refresh_strikes(0), and the
loop's top: the date window, the flyers' list, the phase 0 — the player's phase goes on
**without the turn start nor the upkeep**. The battle then ends as any other (§5.18).

`rules.battle_menu` / `battle_save` / `battle_load` / `battle_state` / `kemuri_pack` /
`kemuri_unpack` / `slot_line` / `mission_resume`; GDScript `Title.*` of the same names.
Emulated: `verify_battle_save` — KEMURI both ways (mission_state run) 400 / 400, the
title's line 0x498070 with its wsprintfA arguments 361 / 361 (39 skipped: a name with no
NUL in the head, below), the whole menu 0x4847C0 (0x477220 / 0x477370 / 0x477EB0 /
0x477970 / 0x4778D0 / mission_state / 0x40D7A0 / refresh_strikes / the occupancy real,
the scripts and windows logged) 400 / 400; `verify_battle_resume` — mission_loop on a
battle save until the first command (answered 0x81, so mission_end follows) 300 / 300.
Fixtures (suite `battle_save`) 300 / 300.

`rules.title_start` / `Title.title_start` (with `load_pick`, `member_read` /
`member_write`, `read_save` / `write_save`, `save_crc`, `save_game`, `sortie_save`).
Emulation: `verify_title` 299 / 299 over the four entries, with the pickers, the file
readers and the DASH stock rule run as the game's (1 case skipped, below);
`verify_save_crc` 300 / 300; `verify_save_game` 150 / 150 with 0x40D7A0 both ways. The
fixtures (suite `title`) pass 300 / 300.

Undefined:
- the continue reads its local result (esp+0x14) before setting it, and only −1 there
  would change the path. The port takes any other value;
- the rescue's pilot check runs when the scenario list's 13th entry (DS:0x523EEC, left
  from an earlier visit of the scenario select) needs aircraft pilots. It then reads that
  same local, which the rescue never sets. The port refuses;
- a One Shot save (mode 2) continued in PD2: the end reads DS:0x523EE0 at the result as if
  it were the list's index, though it is the mission number (with 0x80 for a battle
  save). Within the list the port reads it as the game does; past it, the game reads other
  memory and the port refuses;
- the group drop takes crew +5 as a group number unchecked: 64–254 reach past the group
  table. The port refuses;
- the slot line prints the save's name with %-18s from a 0x1C-byte copy of the head: a
  name with no NUL in its 22 bytes runs on into the stack. The port cuts it at the head's
  end (display only; the game's names are lstrcpyA copies of at most 21 bytes).

### 5.21 Pocket actions: magazine swaps and handing over: Emulated

`rules.slot_menu` / `pocket_menu` / `magazine_rows` / `pick_magazine` / `hand_over`,
GDScript `Pockets`, checked by `verify_rules.verify_pockets`.

**Where they are offered.**
- **The weapon picker** (0x4E7EE0) returns 4 + slot when the slot's magazine column is
  clicked. The fire command (0x425AF0) and the mine dialog (0x4756A0) then:
  - refuse with 0x1B9 when both arms are broken (+1 bits 6-7 = 2, +2 bits 0-1 = 2);
  - otherwise open the slot menu with only its swaps;
  - refuse with 0x1AE (ui_not_enough_ap) when the entry costs more AP than the unit has;
  - then ask the weapon again.
- **The machine status window** (0x4279F0) opens the same menu on a slot (both arms broken:
  0x1B9), or the pocket menu on a pocket (manipulators broken: 0x1B9). The same AP check
  follows.

**The slot menu** (`ui_slot_picker` 0x427530). Its entries, with their AP (texts at exe
0x514008 ...):
- A magazine launcher (+9 bit 3) with manipulators not broken:
  - with rounds left: **swap** (0), twice the slot's round reload AP (ammo +7, low 5 bits);
  - always: **reload** (1), the reload AP of the launcher's first round (+0xA).
- Outside a picker:
  - a hand slot (2+) with manipulators not broken: **hand over** (2) and **discard** (3,
    1 AP);
  - slots 0-1: **unequip** (4, 1 AP).
- The hand-over AP of a slot (0x4507C0) is the launcher's load (+7, signed 5 bits) plus
  the round's load (ammo +6) scaled by how full the magazine is, + 1:
  `count * 200 / capacity * load / 100`, unsigned 32-bit, its low byte capped at the load.
- An empty slot reads the 17 bytes before the launcher table (machine 31's tail).

**The pocket menu** (0x427FF0). With A the pocket's round:
- **use** (5), A's reload AP: warhead bit 5 and rounds left (the item command, 5.16);
- **recon** (6), the reload AP: warhead 10 and rounds left;
- otherwise **set** (7), the reload AP halved for an engineer: warhead 13, rounds left,
  pocket not broken (5.15);
- then always **hand over** (2), A's load + 1, and **discard** (3, 1 AP).

**The pocket picker** (`ui_pocket_picker` 0x4E95C0):
- It lists `reload_pockets` (0x480990). An empty slot takes no round there.
- Each row is 0x1D8: name, count, ground and air attack, recon range:penetration,
  -load:reload AP, and the state ○ / △ / × (pointed at by DS:0x51F6A0..A8).
- No row: 0x1D9.
- After a pick:
  - **swap** (0x427930): the slot feeds from the picked pocket and the old magazine stays
    in its pocket;
  - **reload** (0x427980): the same, then the pocket it fed from is cleared.
- Either way the menu's AP is paid.

**Handing over** (0x4287A0). It marks (F bit 1) each neighbour holding a unit o where:
- o's status is 0 (`is_enemy` 0x47CD40 returns the status);
- the heights differ by less than 2;
- o has the AP;
- for a slot: o's slot 2 is empty and the launcher's mount bits (its first word) meet
  o's machine word +0xF, or o's slot 3 is empty and they meet word +0x11;
- for a pocket: o holds fewer loose rounds (pockets with a round, not fed by a fitted
  slot 0-3) than its machine allows (+0x17).

No mark: 0x1E7. Otherwise each click is handled as follows:
- **Cancel or a hex without the mark:** the marks are cleared and nothing happens.
- **A marked empty hex:** the game asks for another click.
- **A marked unit:** the game asks 0x1E8 (the AP):
  - no: it asks for another click;
  - yes: the item moves, the marks are cleared, and both units pay the AP.

Any F bit 1 already set counts as a mark.

**Discard and unequip** (0x428400 / 0x4284F0, `rules.drop_item`). The two are the same
routine with different questions:
- It asks 0x1B6 (discard) or 0x1B7 (unequip), with the item's name: the launcher's for a
  slot, the round's for a pocket.
- Yes:
  - a slot loses its launcher (0xFF) and the pocket it fed from (ammo 0xFF);
  - a pocket is cleared;
  - the unit pays the menu's 1 AP.

**Recon** (0x4285E0, `rules.recon_round` / `recon_spend`). It runs `step_search`
(0x47F950) in mode 0xC:
- The search map is drawn from the unit's hex at its own height, with the round's recon
  range (+4) and penetration (+5); an empty pocket gives 0 / 0. No map: nothing happens.
- Then it asks 0x1C8:
  - **search:** the map's hexes go into the side's view, and the units there are spotted
    as by the search command (spot_in_map, mode 8). Each one of status 3+ is announced
    (0x47E790).
  - **check the area:** a click on the map, then the question again.
  - **cancel**, or a closed window: nothing. An abort is not passed on.
- After a search, the machine status window charges the AP. The pocket loses a round
  (low 6 bits) and is cleared at 0.

What moves:
- **A pocket:** its round, count and state go to o's first empty pocket. If o has none,
  nothing happens and no AP is paid.
- **A slot:** the launcher and slot state go to o's slot 2 when empty, else slot 3. The
  round, count and pocket state go to o's **last** empty pocket (pocket 0 when there is
  none, overwriting it). The giver's slot and its pocket are emptied.

### 5.22 The briefing and the operation plan: Emulated

0x416CF0, after the mission load, runs a loop (read in the disassembly at 0x416F37):
DS:0x50663A = 0 and the mission turn (u16 DS:0x50663B) = 0, then per round the briefing
(0x4DD2F0), DS:0x50AD94 = 1, the operation plan (0x443F60), the sortie screen (0x45ED60).
The round's code: the briefing's 0x80 gives 0x80, its 1 gives 0x65, its 0x10000 / 0x20000
/ 0x40000 give 0x7F; the plan's 0x10000 / 0x20000 / 0x40000 give 0x7F; then the sortie's
result overrides: 0x20000 → 0x68, 0 → DS:0x50AD94 = 0, the mission turn 0, savedata.tmp
written (0x4981F0), 0x80; 3 → the save without the reset, 0x80; 1 → 0x81; −1 → 0x66;
0x40000 → 0x67; any other leaves it. A code of 0 goes round again: the briefing, and the
mission's init with it, run once more (the sortie's 2). `rules.pre_battle`, emulated 1000 /
1000 (`verify_pre_battle`).

**The briefing** (0x4DD2F0) draws nothing itself: it loads the MES messages (0x471930), reads
the mission's SCN_MIS.PCK entry (chunk DS:0x50663D − 1, 0x1C6 bytes) to DS:0x50DE41 (no
entry or a failed read: 1, the record as it was) and returns the mission's init (table
0x51ECC8 by DS:0x50CE72). In play every init returns 0, mission 10's 0x3C3C3C3C (no code).
`rules.briefing`, emulated 600 / 600 (`verify_briefing`, the inits stubbed: each is checked
by `verify_missions`).

**The record** (DS:0x50DE41): three words of plan-type masks (+0 groups 0–5, +2 groups 6–11,
+4 groups 12 on; type i is bit 0x8000 >> i), then 16 entries of 0x1C bytes at +6: +0 the
name (DS:0x50C965, 18 names), +1 three requirements of 7 bytes (the kind, 0xFF none; the
test: 1 the time within the two words, 2 outside them, 3 equal to the first; a direction
mask for a kind-1 plan), +0x16 / +0x18 the first and last time (u16), +0x1A the kind (0 a
target cell, 1 a direction, 2 a site of DS:0x50ADB1, 3 a site of DS:0x50ADD1, others
none), +0x1B the high nibble the group's +0x21 takes.

**The operation plan** (0x443F60, plan_g.pac, the mission's name, SMAP.pac): a fade
(0x4875D0: −3 / −2 / −1 give 0x20000 / 0x40000 / 0x10000) in, page A, then nine buttons:
0–3 the mission's pages A–D (状況 situation, 目的 objective, 敵兵力 enemy, 味方兵力
friendly: the hooks of tables 0x51EAE8 / 0x51EB48 / 0x51EBA8 / 0x51EC08; B's non-zero
result ends the plan), 4 the orders (0x444730), then page A again, 5 the groups' plans
(0x4442C0), 6 done (a fade out, then 0), 7 the area maps (0x444500: AMAP.pac, four per
chunk, next / back wrapping), 8 the XMS line (0x452200). The 88 page hooks only draw:
their MES lines (0x121 on), the small map's blinking points and, in m21 C / D and m22 A,
lines chosen from the crews and units (m22 A with no matching crew names crew −1, the
byte before the crew table). Emulated whole, 1500 / 1500 (`verify_plan`: the pages, the
orders' display 0x446320, the camera blink 0x446E80, the site list 0x446F50 and the
objective hooks run; the fades, lists, the target pick 0x4459E0, the flash 0x445750 and
the questions answer a script).

**The orders** (0x444730) are the plan's only state: group 0 selected, six buttons:
- 0 leave: the mission's objective hook (0x51ED28; m21's writes groups 0 and 2, §5.8);
  −1 leaves, else MES (id + 0x20) with 無視 / 再考 (0x4DD390): the first leaves, the second
  stays, −100 / −101 / −102 give 0x10000 / 0x40000 / 0x20000. Left, the plan sees
  UpdateWindow's 1;
- 1 a group: groups 0–19 with +2 bit 0, the odd ones below 12 left out;
- 2 its name: +0 = one of 34 (DS:0x50C881), if it differs;
- 3 its type: from the mask for its class; a different one sets +0x21 = entry +0x1B << 4
  | type, +0x1D = its first time, then by the kind: 0 +0x1A = DS:0x50AD95's byte, +0x1B =
  DS:0x50AD97's word − 1 (1 at 0); kinds 0 and 2 +0x1F = the first site of DS:0x50ADB1
  (the eight (x, y) words with x ≠ −1), 3 of DS:0x50ADD1 (none: +0x1F kept);
- 4 its time: +0x1D = first + the pick of last − first + 1 (a negative count: the
  allocation fails, 0x10000);
- 5 by the kind: 0 a cell of the 15 × 15 grid other than the camera point's (+0x1A / +0x1B);
  1 a direction 0–7 (+0x1F, if it differs); 2 / 3 a site, confirmed with
  the site question (0x514BB8, 0x451E30: yes sets +0x1F; −3 / −2 / −1 abort).
The lists answer −12 / −11 for the window closed / quit (0x20000 / 0x40000).

**The plan's window** (display only; `ui/plan_view.gd`): plan_g.pac (640 × 400) at (0, 0)
with the window palette 0x487120 sets from DS:0x50D6A1 (16 entries B, G, R, pad; the
drawing codes 0–15 are palette entries 10–25), the mission's name (DS:0x50CB4E by
DS:0x50CE72) in the window at (0x38, 10), SMAP.pac (entry chunk − 1) at (8, 0x20). The nine
buttons are the regions DS:0x514968 (18 B each: left, top, right, bottom, style): A
(0x180, 0x158)–(0x1C6, 0x16A), B (0x1C8, 0x158)–(0x20F, 0x16A), C (0x180, 0x16C)–(0x1C6,
0x17E), D (0x1C8, 0x16C)–(0x20F, 0x17E), the orders (0x1BC, 0x10C)–(0x203, 0x11F), the
plans (0x1C8, 0x144)–(0x20F, 0x156), done (0x230, 0x164)–(0x26F, 0x177), the area maps
(0x228, 0x118)–(0x277, 0x12B), and XMS the 8 × 1 spot (0x278, 0x18F): its box says "XMS :
USE" or "XMS : unUSE" by DS:0x50CBE4. The orders draw plan_gb.pac (264 × 160) at (0x178,
0xF0) and their title (0x50E053) at (0x188, 0x18), and put plan_gc.pac there when they
close. Every page opens the title window (0x188, 0x18; 28 × 1) and the text window
(0x188, 0x38; 28 × 11, 16 px lines); some frame the mission's mini-map — mmap.pac
(144 × 144, entry chunk − 1) at (0xB0, 0x50) in the window at (0xA8, 0x48) — and then
**blink, each blink waiting for a click**: 0x4DD5C0 points (the colour DS:0x51EAE0 the
page sets, 7 × 7 at (0xAE + 2x, 0x4E + 2y) for hex (x, y), by turns with colour 0 every
0x85 ms), 0x4DD7E0 a frame (x1, y1)–(x2, y2) at (0xB0 + 2x, 0x50 + 2y), 0x4DD9D0 a SMAP
cell (8 + 24 cx, 0x20 + 24 cy), 0x4C7DD0 two frames by turns. The n‑th blink is the
page's n‑th wait in its lines; a page may blink once more after its last line. Each
page's windows, pictures and blinks, in order: `rules.PLAN_VIEWS` / `Plan.VIEWS`,
`verify_plan_pages` 88 / 88 (every page hook run, the windows, pictures and blinks
logged).

### 5.23 Undefined behaviours: what the game really does, and the play‑safe paths

The ports stop where Pd2.exe leaves something undefined (`rules.py` raises
NotImplementedError / ZeroDivisionError / AiUndefined, GDScript sets `w.fault`). This
pass (2026‑11‑12) classified every such guard by reachability in the shipped game: **U**
unreachable with the shipped data and scripts, **R** reachable only through rare random
rolls or unusual play, **N** reachable in normal play. Then:

- where the game's behaviour is defined in practice, the guard is replaced by it, read in
  the disassembly and emulated (fixtures, 0 mismatches);
- where the game itself crashes (a division by zero, a low‑memory read) or hangs (an
  endless loop), the guard stays in `rules.py` and the fixtures, and the **engine in
  play** takes a documented safe path instead (below). `Pd2World.play_safe` turns it on
  (the battle and the title set it; tests leave it off and fault as before); each time it
  is taken, `Pd2World.safe_hit` logs "[play‑safe ID] …" (a warning, and the battle log);
- a value the game takes from Windows (a window handle, a system call's stack) cannot be
  read from Pd2.exe: it is named here, and the engine's choice is stated.

**Made faithful (emulated):**
- **Order 10's first move result** (N; `ai_behaviour_10` 0x433020, from `ai_turn`
  0x42A950). Without a move in the first round, the switch reads the move result's slot
  [esp + 0x1C] before its first write. That slot is `ai_turn`'s [esp − 0x18] at the call,
  and the last write there is always one of:
  - `ai_progress`'s (0x42B360) `push esi`, run just before every unit's dispatch. It holds
    the loop's ESI: 0, except when alerted, where 0x42ABD9 sets it to the order of the
    pass for each unit it looks at and the dispatch result sets it back to 0. So it is 0
    after a dispatched unit, and the order otherwise (10, or 7 at a pass's start);
  - with option DS:0x551D29 bit 3 (the view follows the computer's units) in an alert,
    `scroll_to` (0x4F4730) runs between them. Its call of 0x40213A leaves its return
    address, 0x4F4790;
  - in the fire‑point loop, `PeekMessageA`'s call at 0x42ADF5 leaves its return address,
    0x42ADFB. This holds unless a window message is waiting for that unit; Translate /
    DispatchMessage then write there, which is Windows' code.

  0 runs the result‑0 branch (engage, support); every other value takes the default (the
  rounds end). `rules.AI_TURN_STALE`, `AiTurn.STALE_*`; `verify_ai_turn` now runs the real
  `ai_progress` and `scroll_to`, with order 10 and the follow option drawn: 80 / 80.
- **PC‑98 order 10's done flag and move result** (N; ovseg 11 0x5C4C from the AI turn
  0x6115, §6). Both are stack words the calls before it left. In the order loop the
  thinking bar (0x69) writes them last: the turn's SI and the unit's record pointer
  (watched under emulation, every dispatch). SI is the battle's `mov si, ax` at 1476:73,
  the `fopen` of the third debug file (DS:0x8829): 0 when the file is absent, otherwise
  a C runtime FILE pointer: the first free stream, DS:0x9700 (§6.4 "The debug word"). The
  port: 0, or 0x9700 when its disk has the file (`rules.AI_TURN_SI_PC98`, the loop hooks'
  `si`). DI, read only before the first unit, is the turn window's
  near‑heap record (5AC:954 at 1476:1A0), never 0–4; the stand‑in 0xD000 behaves the
  same. On the fire point the words are the previous member's (above); after orders 1–9
  they are those orders' locals, not modelled: the engine ends that unit's order and
  logs it (`AiTurn.run_pc98`, strict off).
- **A unit set down on (70, odd row)** (R; `drop_unit` 0x44B300). The drop's separate x
  and y picks can give that hex, which is off the map. The search from it (0x47F950,
  mode 0) reads only inside the 72‑wide layers (column 71 of a row and the like), so it
  is defined. Emulated: 120 / 120 agree with the port's own search. The guard is gone.
- **Unit −1's machine and round past their tables** (R; the sensors, 0x4806A0 /
  0x450A80). Unit −1's record is the 55 bytes before the unit table, which lie in the
  crews' combat records, so its machine and round numbers can be any byte after a long
  campaign. The game reads what lies at that address in the working record set
  (machines, then launchers, then ammunition); the ports now do the same (`_record_at`,
  `mem8`).

**OS‑dependent (not defined by Pd2.exe):**
- **Reinforcements entering from side 3** (N: PD2 mission 7's group 12, DASH mission 7's
  groups 12–14). The first member's x is 70 − (b & 1), with b read before it is set.
  That slot is last written inside `GetUpdateRect` (user32), which `mission_loop` calls
  just before 0x44F2E0. The engine passes b = 0 (x = 70). Later members take the
  previous member's b, as in the game.
- **Mission 7's groups 29 / 30, +0x1C** (N, at the alarm). These are two bytes of
  `mission_loop`'s saved EDI, which `game_mode_loop` (0x487D70) loaded with its window
  handle (an HWND). The battle leaves the field as loaded.

**Play‑safe handling** (the engine only, logged; `rules.py` and the fixtures keep the
guard). Every division by zero takes **a zero divisor as 1**:

| ID | Where | What the game does | Reach | Engine in play |
|---|---|---|---|---|
| C1 | bomb hooks of missions 7, 9, 10 (0x4A4520, 0x4A88F0, 0x4AA190) | a charge whose hook byte is no site (one laid off the sites through the generic fuse rule), past the first entry: the entry number is used as a table address in low memory, an access violation | N | nothing breaks (as for entry 0) |
| C2 | the support request's unit picker (0x4DFE70) | more than 80 rows (members of groups 0–19 of types 3–5): its arrays (local_190, local_140, the 0x140 B list) hold 80, so the 81st is written past them over its own stack, its result pointer included (an access violation at 0x4E041E in the emulator) | not counted per mission (groups 0–19 hold the player's units) | the first 80 are listed |
| D1 | the hit chance's range term (0x413250) | weapon range 0 (a cleared pocket reads ammo −1, range 0): idiv by 0 | R | range taken as 1 |
| D2 | the debrief's restock (`_refill`) | restock size 0: rand() % 0 | U | taken as 1 |
| D3 | the group flight's time | machine speed 0 (machine 31): idiv by 0 | U | taken as 1 |
| D4 | AP per turn (0x450690) | round capacity 0 | U | taken as 1 |
| D5 | the hand‑over AP (0x4507C0) | an emptied pocket reads ammo −1, capacity 0 | N | taken as 1 |
| D6 | melee damage (0x424290) | the defender's melee value 0 (machines 29–31 in DASH, 30 in PD2, all in mission data; a PLD loaded down to 0) | N | taken as 1 |
| D7 | mission 13's theft (0x4B22B0) | groups 21 / 22 are copied to two locals while the radar flashes; a member lost leaves a hole, the copy packs the rest and never writes the slots past them: stack leftovers become members of groups 17 / 18, and the units they name are taken off the map | R (every game: the theft comes once a group is under seven) | empty slots |
| H1 | the new campaign (0x421B90) | too few ground pilots to draw: it draws forever; an empty list divides by 0 | U | the rest are drafted / drafting ends |
| H3 | reinforcements (0x44F2E0) | a member that stays in its slot (destroyed but not dropped): the slot runs forever | U | next slot |
| H4 | transport control (0x44BAC0) | AP left and nowhere to go: it loops | R | the move ends |
| H5 | the airdrop (0x44AEA0) | a transport that stays in its slot: it loops | U | next slot |
| H6 | the air fight | no pair left while both groups live (or 1000 rounds) | R | the fight ends |
| H7 | the debrief's group dissolve | members that do not leave their group: it loops | U | the group is emptied |
| H8 | mission 8's first call (0x4A7154) | fewer than 6 unused target points: random draws forever | U | the rest stay off the map |
| H9 | mission 21's bombing (turn stage 0) | no unspent, uncharged gate left: random draws forever | R | the remaining charges are not laid |
| H10 | mission 22's first call (0x4DC0D0) | more than 12 captured: no empty cell, draws forever | R | that crew is not placed |
| H11 | mission 13's group 4 (0x4B74B0) | no free hex, or every member on the map: it loops | R | placing ends |
| H12 | the start check (0x45ED60) | a transport group with no pilot and no load (a ground crew kept without a machine reads the block's +0xE0, often 0, as its load), no pilot seen before: a stale stack word decides | R | the group passes |

**Kept as guards** (U: no shipped mission, save or table reaches them; the port faults
if one is ever met): reads past a table by an id outside the shipped data (launchers /
ammunition outside 0–95 and −1, the item damage class, the survey choice, the scenario
hooks, a sensor without a round); crew numbers whose group (+5) is 64–254 (sortie,
debrief, title, mission 10's init); records and windows the shipped files never produce
(a short SCN_MIS read, mission 0, the plan's list answers, the equipment list, the
pocket picker's state 3); `occupant_at` / `target_mark_at` / 0x46ECB0 / `height_at` / a
mine outside the layer (units at (−1, −1) or y off the layer); mission 13's rescue
crews, mission 8's landing table by a +0x1F outside 0–2, mission 7's opening
without groups 0 / 2 / 4, mission 1's speech past its landing table, mission 21's
explosive entry −1 (its count never exceeds the free entries), the title's unset locals
and DASH's new‑campaign draw (the list of crews 2–21 always gives 11 ground pilots).
Also left as they were: mission 8's group 31 +0x1C, a local never written, whose last
writer is somewhere in `mission_loop`'s earlier calls (not emulated whole; the battle
leaves the field), the row‑72 writes past the layers (skipped), and DASH's radio lines
and faces that read their missing arguments from the stack (display only).

**Advanced (PC‑98) play‑safe paths** (2026‑12‑09). Same rule: the original's crashes,
hangs and memory overwrites get a logged safe path; its gameplay slips stay faithful
(listed in §6, to be decided later). These are already in the rules model, behind its
play‑safe switch (off in the emulation tests), so the engine copies them as specified:

| ID | Where | What the game does | Reach | Engine in play |
|---|---|---|---|---|
| P1 | the armament screen's slot figure (BRIEF3 132A:164) and max AP (132A:C, a loaded pocket's round) | divides by the loading pocket's round capacity; an emptied pocket (round −1) reads the end of launcher 95, capacity 0 in the shipped data: a divide error | R | taken as 1 |
| P2 | the AI distance field (TACTICS ovseg 11 0x29C7) | its 513‑node pool runs out: `exit(1)` | R | Plus Dash's failure, passed up by the move |
| P3 | a radar fighter's nearest contact (ovseg 18 0x1AD6) | searches over the contacts' living count, reading past its list into the heap | N | the seen groups only |
| P4 | the flight grid's mark (ovseg 18 0x59E6) | y = 15 writes past the 225‑byte grid | R | the write is skipped |
| P5 | the sortie start (BRIEF3 615:15F7) | the sensor clear runs 42 entries; the last lands on the block's +1 | N | the clear stops at the list's end |
| P6 | the sortie start's transport split | a pilot the group drop does not find is appended again: endless | U | the pilot stays, the scan goes on |
| P8 | the plan screen's start check (615:F13) | as H12: an unset local decides | R | the group passes |
| P9 | the opening's merge and the start's split (615:8, 615:15F7) | a group past 29 members (the 35‑byte record) is written into the next group's record; a transport the merge skips (it needs +2 bit 0 on both groups) keeps its pilots, and each start adds more | R | the members past 29 stay in the transport; the pilot stays in its group |
| P10 | the air fight (ovseg 18 0x4D95) | as H6: no pair left while both groups live, it loops forever | R | the fight ends |
| P11 | the reinforcements (ovseg 20 0x704) | as H3: a member that stays in its slot runs it forever | U | next slot |
| P13 | the crew screen's rank line (BRIEF3 14CD:D4) | "%s%s" of the branch and rank (+0xE: BRIEF3's pointers DS:0x5D86 at & 0x1F, ranks 16 and up reading the branch table and the mission names after it) into a 16‑byte local: 16 bytes or more overwrite the frame | N (the shipped crews reach 14) | the text is shown whole |
| P12 | the support request's unit list (ovseg 22 0x734) | as C2: more than 92 rows (members of groups 0–22 of types 3–5); the 93rd overwrites its own state array and runs past its 92‑pointer heap block | not counted per mission | the first 92 are listed |
| P7 | Part 3 talks (missions 1–3); part 1's 1‑1 and 1‑2 (a group, or the squad, with nobody left to answer) | no caller (groups 0, 2, 4 dead, other player units on the map) or no second speaker: "crew 255", other memory, gives the name, rank, sign and portrait | R | the talk without them |
| P14 | the battle end (TACTICS 1420:339) | the sensor clear runs 42 entries; the last five bytes are the block's +0..+4 (the free pilots) | N (every end but 0xC0) | the clear stops at the list's end |
| P15 | the move entries' map (TACTICS ovseg 0 0x41A via 0x751) | a negative AP: the box no longer holds the unit; its start cell is written outside the block | R (a negative AP) | no map: the move entry does nothing |
| P17 | the secret shop's items row (TACTICS3 ovseg 2 0x1A2F via ovseg 7 0x249D) | a slot with a launcher fed from pocket 13–15 marks its 12‑word table past its end: 13 the unit's record pointer (the machine read from DS:0xD on), 14 the saved BP, 15 the return address (12 is the count, zeroed after: harmless) | N (needs the debug word's 0x20, never set; pocket numbers 0–11) | the mark skipped |
| P16 | the move map (TACTICS3 ovseg 0 0x41A / 0x3A) | its 256 nodes in use, the next push runs exit(1): the game ends to DOS | R? (256 hexes waiting at once; not met in the emulated maps) | no map: the move entry does nothing; the AI's move ends with 0 |
| P18 | the debrief's groups (REPORT3 main 0x46B, step 2) | a group whose count lists a member b71:2C1 cannot find (a unit whose +0xB is not its slot's number, a count above its members) is gone round for ever | N (a save the programs wrote keeps them in step) | that group left as it is |
| P20 | the area map's status list (TACTICS3 ovseg 18 0x3388) | a group 0–22 of type 5–7 (+2 bits 1–3): the type text runs past 歩陸砲空輸 into the formats after it, and the status text is a local never written (the 5-entry pointer table read past: the saved BP and the return address give the call sign's buffer) | N (the groups' types are 0–4) | the list stops at that row |
| P21 | part 3's radio text arguments (TACTICS3 ovseg 21 0x20D through 3E0:3) | a call sign past DS:0x10A's three entries (a crew's +5 / 2 above 2): the next words are other data read as string pointers; or a crew record the script reads as missing | reachable only through P7's crew 0xFF (mission 2's retreat call with groups 0, 2, 4 dead and other player units on the map): a sortie's crews keep +5 = their group, the speakers come from groups 0, 2, 4 (§3 part 3) | the argument printed empty |
| P22 | the strike fire (TACTICS ovseg 22 0x2D9 via 0x2266) | a type‑5 strike at a unit destroyed since its order aims at (−1, −1): the occupancy (10B2:49) and the F mine bits read before their blocks | R (a support order's target destroyed before the strike, side 3's turn) | the hex taken as empty (no hit, no mine) |
| P23 | part 1's 1‑2, the artillery lent (TACTICS1 ovseg 24 0xB59) | the list of four groups is cleared one word past its end, four times: the empty entries hold what the stack held, each takes two turns off and marks a byte 35 times as far (emulated with known words there) | R (fewer than four groups lent) | the eight turns (what lies there, return segments and registers, is not −1), no stray mark |
| P24 | part 1's 1‑3, the column's places at the start (TACTICS1 ovseg 25 0x2717) | the road has 15 columns, 15 − (+0x1C / 10); a group waiting at (9, 5) with +0x1C 0–9 (or 160 and up, which the data never gives) reads a stack byte past the "taken" list, then hexes past the file | R (a squad still landing while the column waits at (9, 5)) | as a column already taken: its units at (69, 13) |
| P25 | the plan editor's leaving in 1‑1 and 1‑3 (BRIEFING 3D5:537, 45B:3A9) | a pilot the group's drop does not find (a unit below 28 with another's crew) is met again for ever | U (in play the units below 27 carry their own crew) | the pilot stays, the scan goes on |
| P26 | part 2's 2‑7, a charge taken out (TACTICS2 ovseg 29 0x368A) | a site without a charge: the search goes on past the 15 entries until some byte is the site's number, and the byte three before it becomes 0xFF | R (a bulkhead has two sites; blown up with a charge on one only) | nothing is taken out |
| P27 | the shell's continue and scenario select (MAKEINIT 700:149, `exit(0x81)`) | a save whose CRC is wrong: CONTROL reads the code as "part 1, in a battle" and starts TACTICS1 on whatever hand‑over is left on the disk, a file of another part or none | R (a damaged save) | the title again |
| P19 | the melee window's strike (TACTICS3 ovseg 8 0x4D6 → 0x24) | the 100 path (an enemy defender with order nibble 0xF) passes a local never written as the bar's "before": the erase runs from a stack leftover | R | the erase from the condition before the strike |

Kept as guards for PC‑98 (unreachable): list answers outside the rows (the windows never
return them), ids past the tables, `MAP_CHG.PCK` entries past its index, sites past the
block, a plan type's time list of negative length (none in the 17 shipped missions). Made
faithful: a volley's round below 0 (a slot emptied on the armament screen keeps its
pocket's count with round −1, read from launcher 95's end, §6).

**The "Fix bugs" option.** The rules here are the original's, its bugs included ("quirk", "slip").
In play, the title's Options can correct the certain ones ("Fix bugs", off by default): the list
with ids B / M / A / D, and what stays and why, is in `notes/engine-choices.md`.

**The "Rules" option.** Each campaign plays by its own game's rules; the title's Options can swap
the AI and combat rules (Plus Dash / Advanced): `notes/rules-choice.md`.

### 5.24 The info panel's buttons: Emulated

The battle screen's COMMAND buttons that change the game (the player phase 0x4EF600's
regions), each run whole under emulation.

**一斉, all at once** (region 13, 0x429540; `rules.all_search` / `all_conceal_units` /
`all_conceal`, GDScript `Action`, `verify_all_orders`: search 100 / 100, conceal 100 / 100
at seed 1). A popup of two entries, 索敵 / 隠蔽 (exe 0x5142A4 / 0x5142B4), four columns at
the cursor less 0x10; a right click closes it.
- **索敵, all search** (0x4837A0 in mode 2):
  - with the campaign flag, the map's F bit 5 is cleared first (as the turn's recon pass);
  - then units 0–253 in order: active, status equal to the phase's side (status 0 in
    the player's phase; 1 and 2 are left out), with the search cost in AP (8, 4 with the
    recon skill);
  - each searches as the search command does (`step_search` mode 8), with its own
    "search here?" prompt (0x1C8): the first choice searches, a right click cancels, the
    second looks at the map and asks again. A window shows each enemy found;
  - the sensors are not run (mode 0 runs them, mode 2 does not).
- **隠蔽, all conceal**: units 0–39 in order, status 0, active, with the conceal cost in
  AP (6, 3 with crew +8 bit 3) and not concealed already. Each is asked 0x1B0 (the cost,
  its AP and its hex's cover) with the view on it. Yes: +0 bit 0x20 and the AP paid.
  A unit is checked at its turn, after the ones before it answered.

**The support request** (command menu entry 6, `cmd_support_request` 0x4DF680;
`rules.support_units` / `support_request`, GDScript `Strike`, `verify_support_request`:
365 / 365 at seed 5, the windows' order compared too). It costs 12 AP, 6 with crew +8
bit 2; short of that, "not enough AP" (0x1AE). Otherwise, while the unit has the AP:
1. **The unit picker** (0x4DFE70): the members of the player's groups 0–19 that have a
   position, +2 bits 4–5 = 2 and type 3, 4 or 5 (not destroyed, +0 bit 0). Each row shows
   a state:
   - the group's +2 bits 6–7 = 0: STAND BY, unless a computer group (20–63) of type 3 / 4
     shares its position (BUSY; checked for types 3 and 4 only) or the member already has
     a support order 1 or 2 (SUPPORT);
   - 0x40: SHIFT. A type-5 group's can be picked and asks first "stop the evasive move
     and fire?" (0x1C2): yes sets +2's high nibble to 2;
   - 0x80 / 0xC0: BUSY. A fighter group (type 4) that took a target (0x43D3E0 sets +2 to
     0xA_) reads BUSY until it fights it or loses it at its goal (0x43FC90).
   Only STAND BY and a type-5 SHIFT can be picked (the list opens again on another). No
   row at all: 0x1C3 and the end. Cancel: the end.
2. **The weapon picker** (0x4E0450 against the fire point, as the counter-battery's).
   Cancel: back to 1.
3. **The target**, a hex clicked on the map (a right click: back to 1):
   - a missile (launcher kind 2) needs an active computer unit there (status 3 up), else
     the click is asked again; then 0x201. Yes: the member's +7 = 0xFF, +8 = that unit,
     and the group's previous position (+24 / +25) = its position;
   - any other weapon asks 0x202. Yes: +7 / +8 = the hex; a type 3 / 4 group becomes
     type 3, heads for the fire point (`group_retarget` to DS:0x50AD95 / 0x50AD97) and
     its +2 high nibble becomes 2.
   A no asks the click again.
4. **Ordered:** the member's +6 = 1, +0x35 = the slot; the caller pays the AP; the blast
   area around the clicked hex is marked struck (F bit 4, 0x483C10). Back to 1.

The orders are then carried out by the strike executor (§5.13) at the phase's end.
The clicked hex of an empty cell gives "unit −1": its status and position are read from
the 55 bytes before the unit table, as the game does.

**マップ, the area map** (region 10, 0x43A3E0 entry 0 → 0x43A570; `rules.area_map`,
GDScript `Flight.area_map`, `verify_area_map`: 600 / 600 at seed 3 and 400 / 400 with the
grid compared). The flight window opens (0x43E510 in mode 1: its grid marks as at the
flight's start, §5.9). Until its close button:
- a click on one of the status list's rows 0–19 takes that group when it has a position
  and members alive, its +2 bits 4–5 are 2 (standing by), bits 6–7 are 0, bits 1–3 are not 1,
  and no member has a support order other than 0 and 3;
- a cell of the flight grid is then picked (any of its 15 × 15 but the fire point,
  DS:0x50AD95 / 0x50AD97; a right click gives it up). A cell other than the group's asks
  "%s's standby area will change to x-y" (0x5146F0, 実行 / 中止);
- 実行 retargets the group there (`group_retarget`) and sets its +2 to `+2 & 0xDF | 0x10`
  (moving).

Entry 1, the height map (0x43A900), and 指令書 (region 15: the mission's WMES 0x1A2 in
0x43BA20's window) only show things.

### 5.25 The animations' effects on the rules (option 0x10): Emulated

With the animations on (DS:0x551D29 bit 0x10 clear, the game's default) the attacks'
animation players run inside the rules, and three of their effects change the game.
`rules.FireHooks.anims` / `anim_frame` (and the same on `StepHooks`, `BombHooks`), GDScript
`AiHooks.anims` / `anim_frame`, `Action.anim_*`. Checked by `verify_fire_anims` (282 / 282
at seeds 1 and 9, 271 / 271 at seed 5), `verify_bombs` (300 / 300) and
`verify_mine_step_anims` (300 / 300), with every frame's wait scripted (a click or not).

**The panels' refresh.** 0x40F590's first call is ui_refresh_panels (0x4363D0): with the
radar flag DS:0x50DD44 at 1 the grid is freed and the flag goes to 0 (`refresh_panels`, in
fire_resolution, strike_fire, timed_explosives and item_throw at their start, the
interception after its round is spent, the mine blasts after their on-map test, and the
scripts' explosion window). mission_loop also refreshes after the turn script's stages,
command_loop after the マップ menu, unit_command_menu after the mission command, and
strike_executor after radio(8).

**The record.** Each shot builds one (0x40F590): its kind is the launcher's +9 high nibble
(0–9 in the data), and a 4-byte row of DS:0x512F40 by kind gives the ANIME.PCK entries of
the hit (+3) and the miss (+4); the kill's is 7, a bomb's 6.

**Random numbers.** The direct-fire and missile players draw `random(12)` then `random(3)`
before each frame's wait (the sprite's jitter): kind 0 hits (0x4200D0) and misses
(0x4203D0) 6 frames, kind 1 hits (0x4206D0) and kind 1 / 2 / 5 misses (0x4209D0) 12 frames.
They play only with a unit on the hex. So with the animations on, a hit's draws fall
between the hit roll and the damage roll.
- A click during a frame's wait ends the player there (its draws made). A skipped
  shooter's animation (0x40F730) or hit animation (0x4101A0) skips the later hits'
  animations of that shot; misses' (0x4102A0) and kills' (0x4103A0) still play.

**A kill empties the hex first.** When the damage would destroy the target (condition
less the damage below 1), the kill's animation (0x4103A0 → 0x420CD0, 8 frames) runs
before the kill credit and apply_hit. At its end, click or not, the unit's hex is emptied
(clear_hex). The same happens in the fire's mine blast, the mine step (0x474230) and the
timed explosives (0x480280). The explosives' mine branch plays it at the record's last
target hex (the bomb's own, or the last hex of this bomb where a unit was destroyed).
The fire's mine blast does the same: it plays at the hex the shot's record last aimed at
(0x40F710: the first target, then re-aimed on smoke, on an empty hex for kinds other than
0 / 3, and on each unit it engages). A mine on a hex whose unit was not engaged (an
unspotted or same-side unit for kind 0, a class the mode skips) so plays the kill at an
earlier hex: often an empty one, and then nothing plays and no hex is emptied. The strike
re-aims at every hex with a unit, so its mine kills play in place.

**anime_bomb** (0x417410, 14 frames): a mine set off by a shot (0x473330) or under a mover
plays it before its damage. At its end, click or not, a unit there at condition 0 loses
its hex (as the explosives' explosion already did, §5.15).

**The shooter turns to face its target.** 0x40F730 runs for a record whose +6 (the
shooter's hex) is not -1. That means a fire, a strike, the interception, the item throw and
mission 13's 0x2F; the records made for bombs, mines and mission hooks have no shooter and
return at once.
- The shooter (the record's +0x16; "unit -1" for the item throw, whose bytes are combat
  records) turns its facing (+5 bits 0-2) toward the target (ai_direction; nothing on the
  same hex). It turns step by step the shorter way round, with waits of 167 ms, then 67 ms
  a step and a last 67 ms. A click does not cut it short (0x40FFC0 / 0x410020).
- The facing is then left that way, so every shot of the animations-on game turns its shooter.
- The interceptor faces the missile shooter's hex when that shooter is on the map. Otherwise
  (and always for a strike, which clears its record's shooter hex before the interception)
  it faces a hex next to it toward the strike's side: 0x47E440 from the fire point to the
  striker's group, 1 / 5 two rows up / down, others a hex_step.
- Then the record kind's shooter player plays at the shooter's hex, unless the shooter is an
  unspotted computer unit:

| Kind | Player | Waits |
|---|---|---|
| 0 | 0x41EFF0 | 12 x 33 ms, a flash |
| 1 | 0x41FD60 | 24 x 17 ms |
| 2 / 4 | 0x418B20 | 4 x 33 ms |
| 3 | 0x41DB00 | 5 x 33 ms |
| 5 / 6 | 0x419870 | 12 x 17 ms |
| 7 | 0x41E850 (15 x 17 ms, its skip dropped), then 0x41A5B0 | 4 x 33 ms |
| 8 | 0x41A5B0 | 4 x 33 ms |
| 9 | none | - |

  0x41A5B0 alone also plays nothing when the shooter is not active (0x482FD0: on the
  map, condition, not destroyed), for instance an interceptor standing off the map.

  Its click skips the shot's later hit animations. The item throw's record has no player
  (+1 stays 0xFF).
- Checked by verify_fire_anims, verify_strike_anims and verify_items with 0x40F730 run
  for real (only its view framing 0x40F870 stubbed), wait by wait. 0x40FFC0 matches the
  port on 300 random turns. Mission 13's turn (0x2F toward 0x2E): verify_missions stubs
  the window chain whole (`windows_stubbed`); with `PD2_REAL_SHOOTER=1` it runs the
  record and 0x40F730 for real (the players' loads and blits stubbed), and the m13 turn
  script matches: 1,905 / 1,905 (seeds 5 and 7, 1,000 cases each; 95 skipped).
- The bombs' "start" (0x40F730) can never be skipped in the game: their record has no
  shooter.

**Display only:** the view framing (0x40F870), the missile's flight (0x410160 -> 0x41B320,
kind 8: no waits), the interception's explosion (0x41CA70), the other hit / miss players
(0x419BE0, 0x419E20, 0x4180C0).

**The same in the strike and the item throw.**
- The strike (0x4E1A90, `strike_fire`; `verify_strike_anims` 300 / 300) works as the fire
  resolution, except that a kill's animation plays only when the damage is not 0.
- The item throw (0x4ED380) records kind 4 with no miss entry (0x40F590(−1, 2)), so its
  hits play 0x419BE0 (no draws), misses play nothing, and every skip is ignored. Its kill's
  animation (hex emptied before the kill credit) and the mine's anime_bomb play with the
  animations only. Before, the port emptied the mine's wreck even with option 0x10 set;
  the game does not. `ItemHooks.anims` is on by default, as the item checks always ran
  with the option clear; `verify_items` now runs the real players.
- Mission 13's two uses (its explosions; unit 0x2F shooting 0x2E) need nothing more. The
  shot is animation kind 5 (no draws), and its kill's clear comes just before the
  unit's own removal.
- 0x4E5AA0 (another copy of the strike's fire) is dead code. Its only caller, 0x4E4CB0,
  is reached by a thunk (0x4013BB) that nothing calls, and no pointer to either is stored.

**PC‑98: the records' windows (TACTICS ovseg 12, the same code and offsets in parts 1 and 3;
read in the code; `rules.pc98_windows`, `pc98_record_kind`, `window_shooter_pc98`,
`window_hit_pc98` / `window_miss_pc98`; Godot `Action.window_*_pc98`).** Advanced has no
アニメ option: every shot's record opens its windows, which can't be skipped (the wait
5AC:8E5 is timed by the vertical sync and reads no click). Only the debug word's bit 4
(DS:0x9B2D part 1, DS:0x9ABF part 3, `w.adv_debug`) turns them off. Their state:
- **0x761(s, slot, rec)**, the start: the refresh (res 144E:21D) first, always; then the
  record. Its kind is the raw launcher's **+9 bits 1–4** (Plus Dash's is +9 >> 4, another
  field), its four window bytes from DS:0x8F48 (part 1: 0x8FDE). +6 is the shooter's x when
  it is in play (ovseg 2 0x928), else −1. Without a shooter (s = −1) arg 0 is kind 9 (the
  mine step), 1 kind 10, 2 kind 4 (the item area).
- **0x893**, the shooter: with +6 not −1 the record's unit +0xE turns to face the target
  (7E4:22FE, the same direction as Plus Dash's), one step at a time the shorter way, with
  waits. The facing is the **+4 word's bits 6–8** (Plus Dash: +5 bits 0–2). The item area
  writes its user's x into +6 but leaves +0xE at −1, so **unit −1 turns**: the 55 bytes
  before the unit table, the combat records (DS:0x762), take the facing bits.
- **0x983 hit / 0x9E3 miss** on the target hex: kinds 0 and 1 (hit) or 0, 1, 2, 5 (miss)
  with a unit on the hex (10B2:49) play 6 (kind 0) or 12 frames, each drawing **random(12)
  then random(3)** (13A8:6, the game's RNG). Other kinds up to 9 play frames that draw
  nothing; kinds past 9 nothing.
- **0xA43**, a kill at the target: the unit there has **its own** hex emptied (13 0xE9E).
  0x951 (the flight, kind 8) and 0xA80 (the end) change nothing.
Callers: the fire resolution (ovseg 5 0x1781: start, shooter, a hit on smoke, a hit and an
empty hex as Plus Dash's animations, the miss when not stopped or stopped and missed, the
kill before the credit, a mine's ground blast through ovseg 0 0x194B), the mine step (ovseg 0
0x19E4: 0x761(−1, 0), the blast window 14 0x278 before the damage, 0xA43 on a kill), the item
area (ovseg 9 0x613), mission 3's script and the timed explosives (§5.15), and the support
strike (ovseg 22 0x2D9, the PC-98 strike executor's fire: `strike_fire_pc98`, §5.13's PC-98
row; its interception 5:0x1221 turns the interceptor through its own record). Emulated with the windows running in the emulator (their drawing helpers
patched out): `verify_pc98 fire` / `steps` / the AI suites, `verify_pc98_p3 itemcmd` (295 /
0) and `steps` (77 / 0), with the debug bit at random. The Godot scene shows them with Plus
Dash's players (display), with no click skip.

### 5.26 The sounds and the music (display / audio): Code; the debrief's order Emulated

Every call to Pd2.exe's sound and music code, read in the decompilation and the
disassembly. The calls draw no random numbers and wait for nothing but one sound (the
title's title2.wav, below). The rules never depend on them. The only order that needed
emulating is the debrief's, which `verify_debrief` checks: 0x40AFA0 is logged, not
stubbed, and compared with `rules.debrief`'s `hooks.music` (1000 / 1000 at seed 3). The
fixtures (suite `debrief`) carry the same order among the screens. Engine:
`data/game_audio.gd` (the autoload `GameAudio`) and the call sites below.
Test: `tests/audio_cues.gd`.

**The waves.** 0x40D440(slot, how) calls PlaySoundA on a WAV held in memory: table
DS:0x5547A0, 12 B a slot, 24 slots. how = 1 plays it asynchronously (flags 0x2007),
2 synchronously (0x2006, which returns at the sound's end), and −1 loops it (0x200F;
nothing uses this). One sound plays at a time: a new one stops the last. It plays only
while DS:0x554902 has bits 1, 2 and 4 set. 0x40D410 sets all three and nothing clears
them, so no option turns the sound off. 0x40D5B0(slot, file) loads a slot and 0x40D550
frees one. 0x40AE40 (the game window's set-up) loads slots 1–5 with `Pd2_se1.wav` …
`Pd2_se5.wav` (DS:0x512758, the digit patched in).
- **0x40AFF0(n)** = 0x40D440(n + 1, 1): PD2_SE<n + 1>.WAV, from the animation players
  only (so only with the animations on, §5.25). Each plays it before its wait:

| Player | n (WAV) | When |
|---|---|---|
| 0x41EFF0 (kind 0 shot) | 0 (SE1) | before each of its 6 flashes (waits 0, 2, …, 10) |
| 0x41FD60 (kind 1 shot) | 0 (SE1) | before each of its 12 flashes |
| 0x418B20, 0x41DB00 (kinds 2–4 shots) | 3 (SE4) | once, before the first wait |
| 0x419870 (kinds 5, 6 shots) | 3 (SE4) | before each of its 3 rounds of 4 frames |
| 0x41E850 (kind 7 shot) | 3 (SE4) | before each of its 3 rounds of 5 frames |
| 0x41A5B0 (kinds 7, 8 shots) | 2 (SE3) | once |
| 0x4200D0, 0x4203D0 (kind 0 hit / miss) | 4 (SE5) | before each of the 6 frames |
| 0x4206D0, 0x4209D0 (kind 1 hit; kinds 1, 2, 5 miss) | 4 (SE5) | before each of the 12 frames |
| 0x419BE0, 0x419E20 (kinds 2–8 hit / miss), 0x4180C0 (kind 9) | 3 (SE4) | once |
| 0x420CD0 (a kill), 0x417410 (anime_bomb), 0x41CA70 (a missile shot down) | 1 (SE2) | once |

  A click that skips a player skips its later sounds. The missile's flight (0x41B320) and
  the turn (0x410020) play none.
- **The title** (game_mode_loop 0x487D70): slot 0 holds `title1.wav`, played (how 1)
  after each of the 5 rounds of the KOGADO / USAGI / DETACH logos' fade (a click ends
  the fade, after that round's title1.wav). Then the slot holds
  `title2.wav`, played once a run (DS:0x524094) after `pd2title.pac` has faded in, with
  how 2: the title waits for its end (1.76 s) before its menu and the music. The slot is
  freed after each.

**The music.** music_start(n) is 0x40AFA0. It accepts n = 1–13; any other n shows
"Select Error  music_start()" and returns 0x10000, with no change. It sends 0xC03C
with the name at DS:0x5127EC + 4n to the MIDI window (class "POWER DoLLS2 plus DASH MIDI",
proc 0x40A1B0). music_stop is 0x40AF80 (0xC03D).

| n | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| file | 08 | 09 | 06 | 02 | 04 | 05 | 10 | 14 | 07 | 11 | 03 | 13 | 12 |
| CD track | 9 | 8 | 3 | 4 | 13 | 5 | 7 | 6 | 2 | 10 | 12 | 11 | 6 |

(file NN is `Pd2_NNgm.mid`. The CD track is DS:0x512690 + NN, by the name's two
digits. `Pd2_12gm` and `Pd2_14gm` both play track 6.)

- **The window** (0x40A1B0). WM_CREATE looks for a MIDI out device (DS:0x554F7D) and a
  CD-ROM drive whose volume is "PD2". It opens that drive's cdaudio with the time format
  TMSF, then closes it; DS:0x50CE71 = 2 when that worked, else 0. On 0xC03C, the same
  name while it plays changes nothing. Otherwise it stores the name and stops what plays.
  With DS:0x50CE71 = 0 it opens cdaudio and plays the track from its start to its length
  (MCI_STATUS_LENGTH), with MCI_NOTIFY. Otherwise, with a MIDI device, it opens the
  game folder's file as a "sequencer" and plays it from the start, with MCI_NOTIFY. On
  MM_MCINOTIFY (successful) it plays the same tune again from the start, so every tune
  loops. No volume is set anywhere: there are no auxSetVolume, midiOutSetVolume or
  waveOutSetVolume calls.
- **CD or MIDI** (game_mode_loop): with DS:0x50CE71 = 2 (the CD is there) the title shows
  `blk.pac` and the list DS:0x518918 (ＣＤ－ＤＡ, ＭＩＤＩ) at (0x120, 0xD8). Its answer
  (0 CD, 1 MIDI) goes to DS:0x50CE71; −12 / −11 are the aborts (any other answer is
  not 0, so it plays MIDI). Without the CD,
  DS:0x50CE71 = 1 (MIDI). It is asked once a run, before the logos.

**The callers**

| Where | Call |
|---|---|
| the title, after title2.wav (first time) or the title picture, and after each menu entry that comes back to it | music_start(5) (`Pd2_04gm`) |
| the title's entry 2 (exit), confirmed | music_stop |
| the opening (0x4783A0, the title's entry 3) | music_start(12) |
| the mission start 0x416CF0, first thing (its loop of briefing, plan, sortie and armament plays on) | music_start(9) |
| the battle 0x436530, after load_messages, before mission_loop; also the title's resume (bit 0x80) and the sortie's load | music_start(dword at DS:0x50DDC5 + 4 × DS:0x50663D) |
| the battle's system menu 0x4847C0, after a load | the same |
| the debrief 0x48FA40 | below |

By the chunk + 1 (DS:0x50663D, 1–12), that dword is 3, 13, 7, 13, 6, 4, 4, 8, 2, 8, 2, 7.
Both campaigns use the same table. No code writes those bytes; 0x50DDC8 is a byte of
its own.

**The debrief** (`rules.debrief`, `hooks.music`):
- Mode 1, a clear: music_start(1), then the picture (M_CLR.pac). PD2's step 1 is the
  exception: no call before the picture, and music_start(5) after the results, before
  op2.pac's pictures and the texts 0x20–0x25.
- A failure: 10 (m_fail.pac, or gameover.pac at step 10). The end checks' game over: 10.
- PD2's last step cleared: 1, then the ending (end0.pac and its texts), then 11 just
  before the score screen 0x468490.
- DASH's step 10 cleared: the clear's 1, the results, 1 again, then 11 before the score
  screen.
- Mode 2: 1 for single.pac, 2 for gameover.pac.
- DASH mode 3: 1 for single.pac, 10 for m_fail.pac.
- Result 0xC0 and PD2's mode 3: none.

**In the engine** every caller above is hooked: the title is drawn as the game's
(`ui/title_view.gd`, 2026-11-15), so the logos' title1.wav after each of DETACH's rounds, the
opening's music_start(12) and the exit's music_stop play at their places
(`tests/audio_cues.gd`). It asks CD-DA or MIDI when the import has the CD's tracks.

## 6. Plus Dash vs Advanced (PC‑98): discrepancies found so far

| Area | Result |
|---|---|
| Melee damage, melee sequence, Yao 40 % rule, +4/+2 bonuses, per‑exchange +1/+1 | **Identical** (instruction by instruction), except the weapon pocket: PC‑98 reads 0x1A7's button 0 as yes and doesn't clear an emptied pocket (`melee(pc98=True)`, emulated 256 / 0, §6.4 "The melee") |
| Experience thresholds and level cap | **Identical** |
| Fire‑mode → experience mapping, defense +1 on a miss | Same structure. Plus Dash mode table not yet compared value by value |
| Record layouts | Launcher AP fields packed (PC‑98) vs unpacked; ammunition 11 vs 12 B (see `RE_NOTES.md`). Unit facing: PC‑98 keeps it in the word at +4, bits 6–8 (res 7DC:27C3), Plus Dash in +5 bits 0–2 (`move_unit(pc98=True)`). Crew combat records: PC‑98 at DS:0x6BB, 13 B (experience +0–3, kills at +4, shots +8, hits +10): Plus Dash's (DS:0x506B34, experience +0–4) one byte on, so the counters fall on the same bytes before the unit table — the models keep the records from their kills (PC‑98 DS:0x6BF / part 3 0x63F, Plus Dash 0x506B39) with Plus Dash's offsets for both |
| Mission records | Advanced adds start time and point tables (548 vs 454 B) |
| Hit chance (all 9 terms, aces, clamps, rolls) | **Identical**, except the move‑3 quirk: the evasion cost is the *target* unit index in Plus Dash and the *shooter* unit index on PC‑98. Both come from a leftover argument or register. Modelled with `hit_terms(..., pc98=True)` |
| Effectiveness table | **Identical** to the Plus Dash table with flag DS:0x554B10 = 0. Plus Dash adds a second table (warhead 13 → 2 for armours 0–2) |
| Fire damage (formula, cover divisor, low‑condition multipliers, easy mode) | **Same formula** (ovseg 5 0x961; ovseg 22 0x10F shares it). PC‑98 computes the non‑200 product in 32‑bit longs, with the same result. **Differs** for class 200 when the roll range is negative (crew defence above the attack): PC‑98 adds the three rolls in 16 bits and halves a signed word, so the damage is small or 1; Plus Dash adds them in 32 bits and deals huge damage (R22). Emulated 1000 / 1000 (`hit_damage`, `damage`) |
| Warheads 14–15 | Only PC‑98 has rounds with them: the L200E passive sensor (14) and the `.80W800` EMP round (15). PC‑98 damage classes are 0 / 100 (DS:0x8B96, `DAMAGE_CLASS_PC98`). Plus Dash dropped both rounds, and its tables give 1 / 10 through the effectiveness jump table |
| L200E passive sensor (R4) | **It is only the colour of the AP figure in the unit status line** (PC‑98 res C5F:7A9, Plus Dash 0x4F17F0 / 0x4F1A50). PC‑98 draws it red (colour 4, else white 7) when the unit is spotted (+0 bit 0x10) and it is an X‑4RR (machine type 4, the built‑in sensor), or one of its 12 pockets holds the L200E (ammunition 10) with the pocket not broken (state ≠ 2; C5F:76E, the count is not read), or the options word has bit 0x80. The spotted flag is the one the enemy's search sets and the turn's upkeep clears once a turn (`clear_spotted_all`, §5.7), so the figure stays red until the turn after the spotter is gone, as COMMENT.TXT says. The round's record gives AP load 0 and no attack. Bit 0x80 belongs to a hidden test mode (toggled by a key, only after bit 0x20 was switched on with the current unit's crew having a first byte of 0, 4, 6 or 7; neither bit is saved): it also shows every spotted unit's AP in red. **Plus Dash:** red only when spotted and bit 0x80, so in normal play never: the sensor and the X‑4RR's built‑in one are gone. The rest of the line is the same: an unspotted enemy is not drawn (unless options bit 0x40), the damage figure is 100 − condition (white below 50, bright below 75, else red), the marks are 2 concealed, 1 carrying; PC‑98 never draws an enemy's AP (Plus Dash does with options bit 8). `ap_colour`, `has_passive_sensor`, `status_line_pc98`; emulated 2000 cases (`verify_pc98 status_line`) |
| Missile interception (candidates, scoring, rolls, ace +30, decoys) | **Identical** (instruction by instruction). Only the ammo record layout differs |
| Applying a hit (spotting, criticals, part table, movement gear) | **Identical**, plus the **PC‑98‑only EMP effect** of warhead 15 (§4.5). With no shooter (a mine) both read "unit −1"'s crew byte for the ace test; it lands in the combat records in both, at byte 302 of the records from their kills in both (Plus Dash DS:0x506C67, PC‑98 DS:0x7ED) |
| Max AP | **Same formula**. PC‑98 uses 16‑bit arithmetic, which differs only for impossible pocket counts |
| Movement step costs and blocking | **Identical** (instruction by instruction). The PC‑98 outer search loop has not been compared |
| Reaction fire: computer roll percentages, order, stop rule, position memory | **Identical** (PC‑98 ovseg 0 0x163D; the reactors 0xF77, the shot 0x1538, the player's menu and the picker ovseg 6 0x0 too, emulated: §6.4 "The reaction fire"), except the start value used for a searching target: PC‑98 reads an uninitialised local ([bp − 0x10]), Plus Dash the target's index (R15). `ai_reactions(pc98=True, p0)`, **emulated** 300 / 300 with the real weapon choice (`verify_pc98 reactions`) |
| Reaction weapon choice | **Identical** (PC‑98 ovseg 0 0xDEA), emulated through the reaction fire above |
| Line of sight, short‑range trace, reaction candidates | **Identical** (PC‑98 res DDF:A, ovseg 0 0xF77), including the x‑parity quirk |
| Reinforcements (PC‑98 ovseg 20 0x704; Plus Dash 0x44F2E0, §5) | **Same steps** (entry roll ovseg 20 0x477, step 0x86, walk 0x2C8, seen test 0x0), with: the player's groups **0–22**; side 3's entry sets b before reading it (Plus Dash reads the previous b); one pair of locals holds the edge hex for arriving and leaving members; the path (res 7DC:388B) has **no stop at the target**: an edge target is clamped onto the map like any point, so a member walking out ends beside the edge, still on the map, and PC‑98's take_off_map sets down a unit it carries there; the reaction call is ovseg 0 0xF77 + 0x163D (flag 10); a member that stays in its slot loops forever (P11). The path's points are words (line ovseg 4 0x0): a member walking out along its own row to the right edge gets every further point clamped onto the edge hex until the doubled x wraps past 32,767 (some 32,000 steps, a pause on the machine), then (−16384, y) completes the list (and (−16383, y) on an odd row); the member steps there (x byte 0) and its writes to the occupancy layer land outside it (the port skips them, as row 72). **Emulated** (`verify_pc98 reinforcements`) |
| Support request list (PC‑98 ovseg 22 0x734; Plus Dash 0x4DFE70, §5.24) | **Same rows and states**, with: the player's groups **0–22**; the other group on the same point (BUSY) is sought among **23–63** and **for type‑5 groups too** (Plus Dash: 20–63, types 3 and 4 only); its arrays hold **92** rows (P12; Plus Dash 80, C2); only the first 46 states are cleared and a STAND BY row writes none, so from row 46 on its state is a leftover stack byte (U: the port takes 0). The rest of the PC‑98 command stands in (not read). **Emulated** (`verify_pc98 support_list`) |
| Area map (PC‑98 ovseg 18 0x1EC; Plus Dash 0x43A570, §5.24) | **Same test and retarget**, with: rows for the player's groups **0–22**, close is region 23; region 24 (a click on the grid) lists the groups on that cell (display only); PC‑98's group_alive (on the map too), grid_init and word‑form group_retarget; +2 & 0xCF \| 0x10 (the same result: bits 4–5 were 2). The cell picker (ovseg 18 0x49C5) takes 0–14 except the fire point, as 0x440670. **Read**, not emulated (a mouse‑driven window loop) |
| The radio (PC‑98 ovseg 21 0x7E1; Plus Dash 0x4896C0, §5.24) | **Same kinds 0–0x11, lines and picks**, with: the player's groups **0–22** speak (23 and up say nothing) and the counts run over 0–22; PC‑98's group_alive (on the map too); the speaker (ovseg 21 0x67F) takes the portrait by the member's **crew number** (unit +0xB; Plus Dash: the crew of the unit's own index) with its own table (0x400: name id 0: 0x16/0x17 by random(100) % 2; 2–0xF and 0x11–0x15: 0xD–0xF by random(100) % 3; 0x10: 0xC; 0x16–0x1C, 0x25, 0x26: id − 0x16; 0x1D–0x24: 5, 9, 6, 5, 6, 5, 6, 0x14; crew −1: a static 0x18), the voice as Plus Dash, the 0x10 flag from a table (DS:0x92CC: voices 12–16 **and 19–20**); an unset portrait or voice is a stale stack word (display; the port: none, flag 0); the window's third word is not read. **Kind 0x12** (PC‑98 only, the air fight's loss, ovseg 21 0x17FE): the voice redrawn 0x13–0x15; with enemy aircraft groups (23–63 flying, placed) alive, lines 0x9C or 0x9B + 0x9C; without, 0x9C and, with a group of ours out, 0x9D / 0x9E with both call signs. A closed radar opens with ovseg 18 0x3127. **Emulated** (`verify_pc98 radio`: 1500 / 1500, every kind) |
| Recon: sight levels, ring, search map, unit search, unit‑to‑unit sight | **Same structure and constants** (PC‑98 res DDF:44D / 878 / 97B / C55 / 1334 / 15BD); not compared value by value |
| End‑of‑phase upkeep | PC‑98 (ovseg 2 0xACC) is **identical to the Plus Dash flag‑0 version** (the DASH campaign). Flag 1 (the PD2 campaign) refills AP, repairs only +1, and drops Hardy from the training aces |
| Campaign flag DS:0x554B10 | **Plus Dash only**: 1 = the PD2 campaign, 0 = DASH (which plays by the PC‑98 rules). It also selects the second effectiveness table (§4.2) |
| AI move (PC‑98 ovseg 11 0x3885) | **Identical** structure, weights, movement‑mode table, reserve, choice, fallback and return codes. Modes above 9 are undefined in both: PC‑98 leaves all five weights uninitialised, Plus Dash the kind‑0 weight. **Differs through its parts:** the PC‑98 tactical field (R13); the threat direction (0x111) takes the nearest unit of status < 3 (R12); the mode‑5 charge (0x35BE, same targets, tests and results) pays with the unsigned AP spend; a distance field that runs out of nodes ends the program (below; the engine takes Plus Dash's failure, P2). The move map (ovseg 0 0x41A) and the players‑near count (0x37CA: status 0, spotted, units 0‑39) are as Plus Dash's. `ai_move(pc98=True)`, **emulated** 299 / 300 with the real move map, distance and tactical fields (1 case undefined in both), the steps (ovseg 0 0x1DDD path / 0x21FC walk), melee and destruction stubbed (`verify_pc98 move`) |
| AI distance field (PC‑98 ovseg 11 0x29C7) | **Same structure** (search limits, blocking of other enemies, −1 / 0 post‑pass), with 16‑bit cells. **Differs** when its 513‑node pool (far pointer DS:0xBDA2, from `farmalloc`, so at offset 4) runs out: PC‑98 calls `exit(1)`, Plus Dash returns a failure the move passes up. Read in the code; not reached in the tests. **Emulated** 300 / 300, every cell (`verify_pc98 distance`) |
| AI engage (PC‑98 ovseg 11 0x1BE8, pickers 0x18DE / 0x165B / 0x145E) | **Same structure**: order, choice, tie roll, threshold, shot limit, reload, and the anti‑air quirk (u's own spotted flag). **Differs:** PC‑98 takes any unit with status < 3 as a target and in the blast sums, where Plus Dash requires status 0 (so does the any‑player check, 0x1C9). PC‑98 scores are 16‑bit, and engage does not look at the shot's or the reload's result (Plus Dash passes UI aborts up). Each round first advances the "thinking" bar (0x69, display only). Modelled (`pc98=True`) and **emulated**: the three pickers and engage 300 / 300 each (`verify_pc98 direct indirect aa engage`) |
| AI conceal, search, reload (PC‑98 ovseg 11 0xC37 / 0xC8E / 0xA4A) | **Same structure and costs**; the reload also spends the reload AP. **Differs:** all three pay with the unsigned AP spend (res 7DC:1550), so a unit at negative AP that reloads goes further below 0 (Plus Dash: 0); conceal and reload return nothing (AX is left over), Plus Dash returns 0 or a UI abort. PC‑98 keeps the magazine flag at launcher +9 bit 0 and the reload AP at ammunition word +6 bits 5‑9. **Emulated** with the player‑within test (0xA3) and longest range (0xED3): 600 cases (`verify_pc98 blocks`) |
| AI destination (PC‑98 ovseg 11 0x2213, nearest spotted 0x1DB7 / unspotted 0x2141, waypoint 0x1EBB) | **Same** destination types and choices. **Differs:** the nearest spotted / unspotted unit and type 6 take any unit of status < 3 (R12); forgetting a remembered position clears its x, y only, where Plus Dash also sets the third byte to 0xFF. `ai_destination(pc98=True)`, **emulated** 1000 / 1000 (`verify_pc98 destination`) |
| AI behaviours 1 and 2 (PC‑98 ovseg 11 0x4136 / 0x483B) | **Same** block sequence, engage parameters (all 31 calls) and condition tests (55 / 60) |
| AI behaviours 5, 6 (PC‑98 ovseg 11 0x54F2 / 0x5690) | **Same** case tables, blocks, move modes and the 30 % search |
| AI behaviour 7 (PC‑98 ovseg 11 0x5983) | **Differs:** every round opens with a search (ending the order when u is destroyed) before the engage (R21); otherwise the same |
| AI behaviours 3, 4, 11 (PC‑98 ovseg 11 0x4BA2 / 0x4E87 / 0x6000) | **Same**, including order 4's dead case‑4 engage |
| AI behaviours 8, 10 (PC‑98 ovseg 11 0x5227 / 0x5C4C) | **Same**. Order 10's done flag ([bp−8]) and its first move result ([bp−0xA]) are uninitialised in both: Plus Dash reads the unit index for the flag, PC‑98 stack leftovers for both, which the AI turn's earlier calls left (next rows; §5.23). The flag is written only where the rounds end (AP gone, a result of −1 or outside 0–4, results 0–3); result 4 goes on unwritten. `ai_behaviour_10(pc98=True, stale)`: one word for both slots, or the pair (done, move) |
| AI behaviour dispatcher (PC‑98 ovseg 11 0x6095) | Orders 1‑11 by a jump table; others do nothing; returns nothing. All 11 orders **emulated** through it with every block above real (destination, move with its move map and fields, engage, support, search, conceal, reload) and, since 2026‑12‑05, the real shot (ovseg 5 0x1D6D with the fire resolution, interception, damage, hits, mines) and steps; only the melee, destruction, experience gains, reaction lists and displays stubbed: 299 / 299 (`verify_pc98 behaviours`) |
| AI turn (PC‑98 ovseg 11 0x6115, from the turn loop 1476:3A2) | **Same structure** as Plus Dash's `ai_turn`: the sight map, side 3's strike marks, the orders in AI_ORDER_PRIORITY (DS:0x8F30), the order nibble (high in an alert, DS:0x48F2 = the block's +0xF1), then the groups on the fire point and their entry, with the class read for the group's index (Plus Dash's quirk). **Differs:** units 0–253 of a side 3 or more (+0x36 signed) in play (ovseg 2 0x928), where Plus Dash takes active units of status above 2; the thinking bar (0x69, display) runs before every unit looked at; the dispatcher's results are ignored, so no UI code ends the turn; the sight map (0x3CC0 B), distance field (0x2882 B) and node pool (0x804 B) are allocated for the turn and freed after. **Order 10's two words:** the bar leaves the turn's SI and the unit's own record pointer; order 11 (0x6000) leaves its unit's index and record (its saved SI / DI); order 10 leaves its own final words; orders 1–9 leave their locals (not modelled: a fire‑point order 10 after one is undefined; the engine ends that unit's order and logs it). In the order loop the bar always comes last, so order 10 there reads (SI, its own record): SI is 0 (no third debug file, §5.23), the record is no result 0–4, so its rounds end after the first unless it moved. On the fire point a member reads the previous member's words. `ai_turn_pc98`, `pc98_turn_world` (test worlds), **emulated** 300 cases, 298 agree, 0 differ, 2 skipped where the model stops on an exception; order 10 run 423 times in the loop and 38 on the fire point (`verify_pc98 ai_turn`, in runs of 100 with `PC98_FROM`: a longer run crashes Unicorn itself; the real bar, behaviours, shots and steps; units in slots 64–253; fire‑point members back to back) |
| AI player sight map (PC‑98 ovseg 11 0x2FC8) | Plus Dash's map (3 B a hex) from units 0–24 in play of sides 0–2 (Plus Dash: side 0 only). Each first clears its bit on hexes 1–70 × 1–70 (0x2D76), then marks its sight cells (0x2D08, box and radius 14). **Original bug (kept):** for bits 16 and up the clear ANDs byte +2 with the bit itself, not its complement, so each of units 16–24 wipes the other units' bits of that byte everywhere (unit 24's mask is 0: the whole byte); only the last of them keeps its marks. `player_sight_map_pc98`, emulated inside the AI turn; fixtures `pc98_ai_sight` |
| Strike executor (PC‑98 ovseg 22 0x2266, fire 0x2D9) | **Differs** (§5.13): orders end at 3, not 5; no type‑5 group copy; a signed 16‑bit order‑2 damage; its own fire (the records' windows, occupant read for every warhead, no campaign flag, ovseg 22 0x10F damage, a striker not destroyed by its own strike); a different AI memory wipe (not its own position, 50 % for units in play, +2 untouched); the interceptor turns through its own record, with no animations. `strike_executor(pc98=True)`, **emulated** (`verify_pc98 strikes`); P22 |
| Support pass after a side's turn (PC‑98 ovseg 22 0x1666) | Plus Dash's 0x4E0BF0 (`support_fire`), but every group with +0x16 set is looked at, whatever its member count (+5) and support state (+0x21). `support_fire(pc98=True)`, **emulated** 500 / 500 (`verify_pc98 support_pass`) |
| AI behaviour 9 (PC‑98 ovseg 11 0x5EF2) | **Differs:** after conceal, support and search, PC‑98 takes u's longest range and, when a unit of status < 3 is within it (0xA3), fires once (engage (−1, 1, −1)); it returns when that returns 0 or u was destroyed, before the closing conceal, reload, support (2). Plus Dash only conceals, supports and searches. `ai_behaviour_9(pc98=True)`, **emulated** 300 / 300 without a move (destination stubbed), the search stubbed, the shot faked |
| Fire resolution, AI fire (PC‑98 ovseg 5 0x1781, 0x1D6D) | **Same rules**: interception before an always‑made hit roll, smoke, the 30‑level cut, warhead‑13 mines, kill credit, shot and hit counters, the player's interception prompt (0 = yes, then the weapon picker until it gives a slot ≤ 3). **Differs:** PC‑98 has no campaign flag, so the mine rules always apply; a reaction shot moves at −1 only with mode flag 0x80; the AI shot runs the reaction list with flag 1 and ignores its result; the damage (R22). **Emulated** 977 / 977 (`verify_pc98 fire`; 23 undefined cases skipped) |
| Movement steps (PC‑98 ovseg 0 0x21FC walk, 0x1DDD path, 0x19E4 mine blast) | **Same rules**: AP, the move, concealment lost, visibility, mines (careful clearing, the engineer, the blast), search, reaction fire. **Differs:** the unsigned AP spend (R18) and the facing's place in the record. **Emulated** 758 / 758 with the real move map, path, visibility, search and mines (`verify_pc98 steps`) |
| AI fire support (PC‑98 ovseg 11 0x641) | **Same rules and costs**, including the members paying the AP. **Differs:** PC‑98 takes groups **23**–63 as support groups and checks groups 0–22 for shadowing, where Plus Dash uses 20–63 and 1–19. The called point is at DS:0x4916 / 0x4918. A retargeted type 3 / 4 group keeps `group_retarget`'s change of +2 bits 4‑5 (0x20 → 0x10; Plus Dash restores them). The member's AP spend (res 7DC:1550) compares unsigned, so a member at negative AP pays in full and goes further below 0 (Plus Dash: 0). The target choice (0x286) takes units of status < 3 (missiles, blast areas, remembered positions; AI memory at image segment 0x1573, 3 B a unit) and scores blast areas with the PC‑98 damage function (ovseg 22 0x10F, with cover). Groups at DS:0x3EE2, 35 B, as Plus Dash. `ai_fire_support(pc98=True)`, **emulated** 300 / 300 (`verify_pc98 support`) |
| One hit's damage (PC‑98 ovseg 22 0x10F (s, slot, t, no_cover)) | Plus Dash's `fire_damage` in mode 9, but the fourth argument is a flag that skips the cover divisor; the PC‑98 damage classes (warheads 14 / 15 = 0 / 100, DS:0x8B96); no halving of class 201 without a shooter. Helpers ovseg 5 0x71C (armour), 0x74B (cover divisor), 0x7EC (attack), 0x8D2 (class) read as Plus Dash's. `fire_damage_pc98`, **emulated** 1000 / 1000 (`verify_pc98 damage`) |
| AI tactical field (PC‑98 ovseg 11 0x3001) | Same base, cover, flag, blocking, area pass and destination rule, with 16‑bit cells. **Exposure differs:** PC‑98 subtracts d × weight whenever d < R, with no R/2 fold. Its kind‑1 weapon finder (0x12F7) compares the best range with **itself**, so it never picks a weapon: on PC‑98 the kind‑1 term is always 0. Plus Dash fixed the finder and added the fold. The sight map (far pointer DS:0xBD88) and distance field (DS:0xBD90) are laid out as Plus Dash's. `ai_tactical_field(pc98=True)`, **emulated** 300 / 300, every cell (`verify_pc98 field`) |
| Flight engine (PC‑98 ovseg 18: the turn 0xFF5, §5.9) | **Same structure**: the turn's order, the fighters' seek (its last pass, at transports, the computer's only and odd groups only, as in Plus Dash: found here, RULES §5.9 corrected), the arrival time (0x0, R9: the arrival turn less ⌈distance / the slowest speed⌉, as Plus Dash), the move (0x153D: prices 140 / 100, carried speed, escort), follow, timeout, retarget, distance, the fighters' seek (0x204F), arriving (0x414A) and the radar sweep (0x1AD6). **Differs:** the player's groups are **0–22** (Plus Dash 0–19) everywhere; "alive" also needs unit +0 bit 2, on the map (0x5A1F); the grid is 15 × 15 bytes (DS:0x907A) and its mark test lets x or y = 15 through (y = 15 writes past it; the engine skips that write, P4); the leave points (DS:0x491A + 4 k) and the camera point (DS:0x4916 / 0x4918) are words, and the retarget compares words; a type‑4 group not following anyone holds at once (no support wait); a player fighter fights any computer fighter group (the test groups as (bits 1–3 = 3 and type 3) or type 4; Plus Dash needs bits 3 for both); a radar fighter's nearest‑contact search runs over the contacts' living count, not their number, and so reads past its list into the rest of the heap block (the engine: the seen groups only, P3); the turn's holding groups at their goal "arrive" for types 3–5 only (Plus Dash also 15). No window aborts: a missing speed prints an error and exits; the move's step with no price prints a debug line. The PC‑98 data block DS:0x4881–0x4975 is laid out as Plus Dash's DS:0x50AD00–0x50ADF4 (the RNG at +0x90, the fire point at +0x95). The air combat (engage 0x2569, the volley 0x288F with its message window, air_target 0x2B61, the missile shot 0x2C78, missile_target 0x3046, the set‑down team 0x53DE, aircraft_lost 0x55DF, group_drop 0x598D) is Plus Dash's with the 23 split; the shot's counters are the PC‑98 record's (shots +8, hits +10, air kills +7: Plus Dash's bytes). **The air fight (0x4D95) differs:** every single loss brings its radio call (a crash: event 9 before it, with t's record in pairs 1–3 when b falls and g's in pair 4, t's in pairs 1–2 when a falls and g's in 3–4; a drop: event 0x12 for the winner after it), "both down" calls none (and keeps Plus Dash's slips), there is no end‑of‑fight radio call, the panel is always drawn, and a group leaves the grid when nobody in it is alive (Plus Dash: when it has no members). An empty slot (launcher −1) reads the end of machine 31 as its launcher, its kind where PC‑98 keeps it; a slot emptied on the armament screen keeps its state and its pocket's count with round −1, which reads launcher 95's end (the rounds follow the launchers at DS:0x53B6). Emulated: the nine helpers 1500 cases (`verify_pc98 flight_small`), move / seek / arrive / radar 400 (`flight_routines`), the air‑combat routines 1425 (`flight_air`), the whole turn 1017 (`flight_turn`: every flight routine real; the melee ovseg 8 0x77A, destroy 7DC:2EE0, take_off_map 7DC:2E26 and the player's group drop 70A:2B5 stubbed, not compared yet) |

### 6.1 Advanced's mission scripts (PC‑98)

**The hook tables.** Each `TACTICSn.EXE` holds its own missions' event code, one overlay
segment per mission (segments 23 on), reached through **eight tables of far pointers** at
DS:0x8A, one entry per mission and entry 0 a default (it shows message 0x12D), indexed by the
mission number (DS:0x1C3; part 3: DS:0x143). Part 3's data segment is part 1's less 0x80 from
DS:0x10A on, because its tables are shorter (4 entries instead of 8).

| Hook | Called from | What it is |
|---|---|---|
| speech | the area map (ovseg 18 0x487B) | every mission's is the flight turn (ovseg 18 0xFF5) |
| menu (unit) | the unit menu (res 0x3A63) | the mission's own command: 0 = none, else 1 with its label formatted |
| command (unit) | the command dispatcher (ovseg 1 0x87E) | that command; −1 and 1 are passed on |
| turn (stage) | the turn loop | stage 2 at the start, 1 after the player's turn, 0 in the computer's, as in Plus Dash |
| over | the turn loop, when the system menu answers 0x82 | the player ends the operation: the script sets the end code |
| place (unit) | laying a charge (ovseg 7 0x1DD4) | 6 = a charge is laid, −2 = refused, −1 = not a place |
| redo | after the first turn script, and ovseg 2 0x17BF | map changes already made are applied again |
| blast (charge) | the timed explosives (res 0xB041) | the charge goes off |

The scripts use the same records and the same state block as Plus Dash (PC‑98 DS:0x4881 + k
is Plus Dash DS:0x50AD00 + k: the started bit +0x4E, the alert +0xF1, the end code +0xF2),
so the model runs them on the same world. Shared helpers (res 3A4): the player's units on
the map (0x342), a group's lowest crew number (0x2C2), the first alive of groups 0 / 2 / 4
(0x389), and the group scan (0xEC), which is Plus Dash's with the split at 23 and with an
escort (type 9) taking the drop point of the group it escorts, 2 (g − 12) + 1. The radio
window is ovseg 21 (portrait 0x400, open 0x0, a line 0x20D, key wait 0x34E). Each mission
overlay has its own copy of the **map‑patch routine** (`rules.adv_map_patch`; part 3: ovseg 23
0xC4B, ovseg 24 0x12AD, emulated with the hooks on the original MAP_CHG.PCK of the PD2DT archive).
Its arguments are an entry of MAP_CHG.PCK, "show" and "destroy". The entry is read as 4‑byte records
(x, y, tile, height). For each record, with "destroy", the unit on the hex (unit 67 excepted) is
destroyed (res 7E4:2EE1) with its condition set to 0, and so is the unit it carries (+0x34);
then the tile and height are set (res 10B2:E4: tile 0–255, height 0–128) and the hex is
redrawn. At the end the map view is redrawn (ovseg 3 0xD3). "Show" is cleared on entry, so the
explosion window it would open never runs (kept). An entry past the file's index stops the
program. The unit it carried was put down on the hex by the first destroy, so the second one
takes it off again.

**Destroy** (`rules.destroy_pc98`; TACTICS3 res 7E4:2EE1, TACTICS1 7DC:2EE0; emulated 3000
cases on its own, `verify_pc98_p3.py destroy`, everything it calls real) is Plus Dash's
(0x480140): destroyed bit, condition 0, off the map (res 7E4:2E27, Plus Dash take_off_map: the hex
emptied, a carried unit put down there with +0 bit 5 cleared, the status reset to the crew's
+2, x = y = 0xFF), a unit of status 0 loses its weapons and pockets (ovseg 18 0xFA7), and the
first group with members and +2 bits 4–5 set that lists it drops it: the player's drop (res
712:2B6) for a status below 3, else ovseg 18 0x598D, which hands groups below **23** (Plus
Dash: 20) to the player's drop and otherwise empties the slot and takes the unit off the map.
`tools/pc98_scripts.py` lists the tables.

**Part 3's radio calls** (read 2026-12-21). A talk whose speaker is a constant (0x15, 8, 0x12,
0x16, 1–3) pushes that portrait to ovseg 21 0x0 as it is; every talk whose speaker is a
variable (a crew number, the lowest crew of a group, the caller) goes through ovseg 21
0x400 first (`rules.adv_talk_face`, `AdvScripts.talk_face`): −1 gives 0, any other value is
taken as a **unit** number and gives that unit's crew's portrait (`_radio_face_pc98`), which
draws random(100) for name ids 0 and 2–0x15. The scripts pass crew numbers there as unit
numbers (the original's own mix-up, kept). Before 2026-12-21 the model and the emulation
both left 0x400 out (stubbed), so the random draws were missing; now emulated real (p3m1
command 32, turn 138, over 23; p3m2 / p3m3 likewise, 0 bad). In the battle scene the
windows are `battle.AdvMissionHooks`: ovseg 21 0x0 opens the radar first when DS:0x8FEE is
0 (ovseg 18 0x3127(0): `Flight.grid_init`), 0x20D prints and waits at its '@', 0x34E(−1)
closes every group (the model's "wait"), Plus Dash's radio windows standing in (the same
places by code); 5AC:5CE / 5F5 notes; ovseg 18 0xDFC(text, 2, 4, DS:0x5E3C 実行 / 中止) the
question (1: cancelled); CAE:A4A and 144E:21D through `Turn.center_pc98` / `refresh_pc98`;
the flight turn (ovseg 18 0xFF5) the PC‑98 engine (`Flight.flight_turn` on `w.pc98`, the
easy option `w.adv_easy`). The text arguments: `("sign", n)` DS:0x10A's **three** call
signs (ｼﾙﾊﾞｰﾌｫｯｸｽ, ｸﾞﾚｲﾊｳﾝﾄﾞ, ﾌﾞﾙｰｳﾙﾌ; n past 2 reads other data's words as pointers: P21),
`("name" / "name2", n)` DS:0x5756 / 0x57A2, `("rank", r)` DS:0x5DA8 (BRIEFn's ranks). The
turn loop's mission end hook (DS:0xCA, `over`) runs in the scene since then, and the timed
explosives are the PC‑98 routine (§5.15) with the blast hooks. The call sign past 2 (P21)
is only reached through crew 0xFF (P7): the sortie gives every crew its group in +5 (the
split moves a transport's pilots to the odd partner, +5 = g + 1) and the speakers come from
groups 0, 2 and 4, so a real crew's sign is 0–2; mission 2's "all retreat" call (+0x80
unset) takes the caller unchecked, 0xFF when groups 0, 2 and 4 are dead while other player
units stand on the map. The notes' other branch, 5AC:6A4, prints on the text screen
(escape codes, `\x1b[31;7m` …) when B84:19D answers 0: the PAL98 palette driver
("pal98 grb", B84:1ED) not resident, or its brightness 0 (a fade out: only the loads, which
run no note). The port always has the palette, so 5F5's window stands.

**Part 1, mission 1** (ランチ・ボックス, Lunch Box; TACTICS1 ovseg 23; `rules.p1m1_*`, `core/adv_part1.gd`;
emulated 9,000 cases, `verify_pc98_p12.py p1m1`; read in `notes/p1m1-reading.md`):
- **Two maps.** With a player group 0 / 2 / 4 of type 7 at the start (block +0x4E bit 6) the
  battle opens on mission 2's map (chunk 2), drop point (7, 8). It goes over to its own map
  (chunk 1, drop point (4, 4)) once the base has been contacted from (20, 30) or no player
  unit is left there; the computer's groups keep their losses.
- **The opening's hexes.** 30 AP at a hangar already blown up (tile 0xE6) trades the PLD for
  the prototype (unit 254's record); 10 / 20 AP at a depot (0xC9 rounds, 0xCA launchers) gives one of
  ten items at random. The four hangars take charges (places 4–7).
- **The report** (8 AP with the skill's bit 2, else 15): opening (20, 30), main map (34, 30),
  where it ends the mission (0x80 with nobody of the computer's left, else 0x83).
- **The end's code** (0x1A28): ten times the computer's units on the heights over the player's
  in play (the opening: all its units left): below 5 0x80, below 15 0x83, else 0x82, 0x83 when
  the enemy already falls back; the main map gives 0x83 for 0x80 when the units elsewhere still
  equal the player's.
- **Kept:** the transport's hit animation reuses the unit counter, so its fuel gains 20
  whatever stands there; a crew number passed where a unit number is taken.

**Part 1, mission 2** (ウッド・ペッカー, Wood Pecker; TACTICS1 ovseg 24; `rules.p1m2_*`, `core/adv_part1.gd`;
emulated 9,000 cases, `verify_pc98_p12.py p1m2`; read in `notes/p1m2-reading.md`):
- **The column.** The computer's type‑0xF groups go by (12, 12), (8, 8), (7, 8), (6, 8), (6, 7),
  (5, 5), (4, 4). A unit at x = 1 is through, and counted (the note 0xC1 each turn). During the
  assault 12 and 24 through are reported once; 36 through end the mission, 0x82, at any time.
- **The assault.** A group 57–63 at (4, 4): the 213th is there; 31 turns to go (23 when group 35
  was called: fewer than 10 units of groups 23–25 in play). At the last the fortress falls: 0x83.
  With 15 left the 213th or an artillery group (8–11 of type 5, in place) asks for its help; yes
  makes the groups busy and takes 8 turns off (below).
- **The withdrawal.** 24 units or fewer left in groups 23–35: they turn back, those at the drop
  point for the east edge; none left on the map wins, 0x80.
- **The alarm** (once): a unit of 55–207 hit, one of 0–27 hit or seen, or F bit 0 on any hex: the
  alert (+0xF1 = 2), groups 44–47 set out to (6, 6) / (5, 7).
- **The end's code.** Nobody of the player's in play: 0x82 when the turns left plus a fifth of
  units 55–207 make 20 or more, else 0x83. The over hook: 0x83 while the enemy withdraws or with
  fewer than 36 units left in groups 23–33, else 0x82.
- **The depots** are 1‑1's: the search and the charges (places 4–7).
- **Kept:** the assault should wear down groups 53–56; the test is the wrong way round, so
  nothing happens while one of a pair stands, and after that the player's group 0 loses a member
  one turn in two (fixed: M16). The lent groups' list is never cleared: its empty entries take
  two turns each too (P23; fixed: M17).

**The strike event** (part 1, missions 1 and 2, every turn right after the flight turn; TACTICS1 ovseg 2 0x214D;
`rules.strike_event_pc98`, `AdvPart1.strike_event`; emulated `verify_pc98_p12.py p1strike`, 3,640 cases agree, 180
skipped). It is off in a normal game: a hidden switch, the debug word's bit 3 (§6.4: the file ｼﾙﾊﾞｰﾅｲﾂ on the disk; in
the port also the Options' "Strike event (Adv.)").
- *When:* the first group 0-22 held (+2 bits 4-5 = 2, 6-7 = 2) at the fire point. Then each group 0-22 of type 3
  waiting (2, 0) with, at its own point, a group 23-63 on the move (1) or in contact (2, 1), type byte & 0x50 = 0x50, that has a
  member of class 0 or 1; and with a member that can strike before any member with an order 1 or 2 (+6).
- *A slot that can strike:* the first with a launcher, rounds left and either a warhead 8 or a launcher ground
  accuracy (+2) and a final ground attack that are not 0.
- *The talk:* the waiting group calls (0x21B), the held group answers (0x21C), two hits on the radar, then the
  question 0x21D with 許可する / 許可しない. Refused: 0x220, nothing else, asked again next turn.
- *Allowed* (0x21E, five hits on the radar): the targets are the members of class 0 and 1 of the groups 23-63 at the point with +2 bits
  4-5 = 1 or 2 and type 0xF0 or 0x50 exactly. Each member of the strike group makes (random(area / 3 + 1) + 1) × rounds hits
  with its slot, area = 1 + 3r(r + 1) hexes of the launcher's radius r, one target after the other, then the slot is
  empty. A hit: ATTACK experience and a shot counted; the strike's hit roll with a cover of 1, the damage without cover;
  ATTACK again when there is damage. A target left with no condition, no AP or a broken movement gear is destroyed.
- *Home:* when exactly two members have no round left in any slot: 0x21F, the group's point becomes (3-5, 0), +2 bits 4-5 = 3.
- Kept from the original: "exactly two" (one, or three and more, do not go home); the turn round the targets stops back at
  the group it began with, whose earlier members are not taken again; a target destroyed by the hit is credited twice (one kill with "Fix bugs", M33).

**Part 1, mission 3** (ランドスリップ, Landslip; TACTICS1 ovseg 25; `rules.p1m3_*`, `core/adv_part1.gd`;
emulated 6,000 cases, `verify_pc98_p12.py p1m3`; read in `notes/p1m3-reading.md`):
- **The column.** Groups 23–31 (12 units each) go by the 18 points of DS:0x943A from (4, 0) to
  (0, 11), turned back ones the other way; nobody leaves (9, 5) while a player group is landing. At
  the drop point a unit at x ≤ 2 is through (counted to 30, moved to group g + 10); one on the
  east edge has turned back.
- **The walls.** 15 charge sites in three walls (1–5, 6–10, 11–15; 21–35 as the place hook's
  answer: no fuse). With a wall's five laid: blow it up? Its ruin goes over the map, the units on
  the listed hexes are destroyed with what they carry. A wall blown up with a unit of the column
  before it cuts the column: the alert, the groups turn back, those between two walls halt. Site 16
  is a charge of its own.
- **The general** (unit 100). The command beside an enemy machine searches it, 4 AP with the
  skill's bit 0, else 8. A machine at a halt can be pushed to a free hex, 4 AP.
- **The truce.** Everyone of the enemy at a halt (order 2), the general among them and not found:
  call on them to surrender? It holds until the general is found, the relief is here (groups 42, 43:
  18 turns, 44, 45: 23) or one of them is destroyed.
- **Boarding.** A DoLL within 2 hexes of a helicopter (machine 7) or a carrier (12), 0 AP: the
  helicopter takes four with their machines; past that, and on a carrier, only the pilot goes, the
  machine blown up. The command then answers −1, which redraws the map (part 1's others answer 0,
  or 1 for the end).
- **The ends.** 25 through: 0x82. Nobody of the player's in play, or none of the enemy left: the
  grade (0x2421), the enemies past the canyon: 25 or more 0x82, else 0x80 with the general, 0x83
  without.
- **Kept:** the grade counts groups 33–40 twice; the turned‑back flag is +0x42 + 2 g, so for groups 32
  and up it reads other flags; a group turned back keeps its old +0x1A (0x17C2 writes +0x19 twice).

**Part 1, mission 4** (インセクト・ネット, Insect Net; TACTICS1 ovseg 26; `verify_pc98_p12.py p1m4`, notes/p1m4-reading.md)

- *Start.* The crews lent to the encirclement (status 0, +4 = 0xF; n of them) are the squad "Sugar": machines
  copied from units 253 (the first) and 254, twelve in group 6, the rest in 8, in shuttles 30 and 31 (from
  six) and 32 (from twelve). Each unit of groups 23–40 starts with n × n + random(10) condition less, 25 at most.
- *Computer's turn.* The turn counter and the flight turn; the helicopters (machines 0x1D, 0x1E) get their arms
  again, first and third launchers empty (one round after the player's turn, the third's one time in two). The first
  enemy of a group on the north bank (x ≥ 55, y 34–46) sets a charge on the first bridge, then the second: it goes
  off in the fourth computer's turn, that one counted, hex by hex; reported once if the player has no charge there.
- *After the player's turn.* The enemy's orders go 0 → 1 (x ≤ 18, y 28–32) → 2 (x 16–25, y 36–42) → 3, or 4 for groups 23–25
  (x 39–44, y 34–40). Past that bend, or ten turns after the start, Sugar calls and its shuttles leave
  for the drop point. An enemy at x ≥ 69 − (y & 1) or y ≥ 69 is through (group 41, then 42; counted to 20).
- *Ends.* More than ten through: 0x82. Nobody left in groups 22–39: 0x80. No unit of status 0 or 1 in play: 0x83 when those
  left and those through are ten at most, else 0x82; Sugar, on its last leg, turns back.
- *The command* (0 AP): how many are through. *Charge places*: the two bridges' seven hexes each (sites 7, 8).
- *Kept slips.* The enemies left are counted over groups 22–39, not 23–40: a player's escort group 22 holds the end
  back, group 40 does not. In the computer's turn the first launcher's arms go by the fourth launcher, after the
  player's by the fourth pocket's round.

**Part 1, mission 5** (スプリング・ストーム, Spring Storm; TACTICS1 ovseg 27; `verify_pc98_p12.py p1m5`, notes/p1m5-reading.md)

- *The tunnel.* In the computer's turn each unit 40–253 on (35–36, 19–20) leaves the map and counts as through (31 at
  most); the count is told every turn.
- *Ends.* Twenty through: 0x82. Eighteen turns after the start: 0x80. The tunnel blown up (site 8): 0x83 after the player's
  turn. No unit of status 0–2 in play: 0x82.
- *Once the tunnel is blown up* and the battle goes on into the computer's turn, the enemy's unit targets are cleared once,
  what reaches the east edge (x = 70 − (y & 1)) leaves, and the groups under way to the drop point turn back.
- *Calls* from the squad after the player's turns 3 and 12. There is no command.
- *Charge places.* Seven bridges and the exits (two hexes each), the tunnel (35, 19), (35, 20), and site 9 (46, 23). A
  charge laid at the tunnel gets headquarters' answer once: not authorised, but nothing stops it.
- *Kept slips.* A site already blown up can be mined again (the charge then does nothing). The third bridge's ruin spares
  the units on (33, 10) and (34, 10). Site 9's ruin is not put back when a battle is resumed.

**Part 1, mission 6** (Treasure Hunt; TACTICS1 ovseg 28; `verify_pc98_p12.py p1m6`, notes/p1m6-reading.md)

- *The search.* Thirteen places: a block of seven buildings and six others. A search costs 16 AP, 8 with crew +8 bit 0.
  The third place searched for the first time decides where the general is: in the other kind, at its last place
  searched. So he is never found before every place of that kind has been searched once.
- *The charge.* The first search starts a countdown of 6 turns (told as minutes, 5 a turn). A second search of a place
  of the block finds the charge. At 0 the block is destroyed, with everything in play between (13, 21) and (53, 46);
  what stands on a changed hex then loses 2–20 of its condition.
- *Found.* The report is made after the player's turn; the recovery flights (groups 18–22, units 29–38) set out from one of
  three points each.
- *Three turns left:* groups 24–31 set out for (5, 8) and the enemy's commander calls. Crew 38's +4 (0xFE) remembers the
  call: a second try has another talk. If the call was made, the enemy is alerted once the block is gone.
- *Two turns left:* units 40–55 make for an edge.
- *Leaving.* A unit on row 1 may leave the map while the general is not found; a machine beside a helicopter or
  carrier can be taken on board (without room: only its crew, the machine destroyed); a shuttle asks to take off.
- *Ends.* 0x82, but with the finder on board unit 29 or 30, neither lost: 0x80 with six crews lent or more, else 0x83.
  The battle ends with units 29 and 30 both on duty and off the map, or nobody left in play or to wait for.
- *Kept slip.* The near and the far edge are mixed up: units 40–55 run to the far one, across the blast.

**Part 1, mission 7** (Cross Road; TACTICS1 ovseg 29; `verify_pc98_p12.py p1m7`, notes/p1m7-reading.md)

- *The missions before.* 1-4's and 1-6's result codes are added (+0x46 + the mission; 0 = none yet): units 40–74 are
  destroyed at the start when they make 0x80, two of every three of them when 0x83.
- *The first map.* Two barriers can be blown up (the first needs four charges, the second five, in their own places; each
  asks when its charges are ready). The area is cleared once none of units 76–99 of the enemy is in play. By turn 16
  squad 1 is ordered on and its units on the south edge are asked to leave; later, or with some still there after
  turn 16, it stays.
- *The second map.* Everyone gone, squad 1 ordered on: the assault map (the maps' chunk 8), entered from the north. The
  charges, the sensors and the strikes under way are given up.
- *The airborne group.* When it is ready a unit can send for it (10 AP, 5 with crew +8 bit 2). On its way in, enemy
  groups within 2 areas fire on it, 10–19 a hit; the VTOL shot down leaves the trailer. Each of the two goes in at its own
  door; the mean of their turns inside is the assault's progress: calls at 2 and 4, won at 6. On the first map the
  group goes in by itself.
- *The enemy's commander* breaks out after the call at 2, for the west edge.
- *Ends.* 0x80 with the headquarters taken and the commander caught, 0x83 taken only, else 0x82.
- *Kept slips.* The call's AP are not checked; group 34's order is set in place of 55's; units 0–15 are asked for in
  place of a group's members; the question at the south edge uses the last name's number as its own counter; text 0xFF's
  call sign is left out in one talk. Nobody to answer, and one speaker alone at the assault's calls: play-safe P7.

**Part 2, mission 1** (TACTICS2 ovseg 23; `rules.p2m1_*`, `core/adv_part2.gd`; emulated 3,900 cases,
`verify_pc98_p12.py p2m1`; read in `notes/p2m1-reading.md`):
- **The convoy.** Twenty trailers (units 40–59) and four escorts go to the ship (unit 67). The start puts
  them, by its turn 1–6, on the places of DS:0x940A; from turn 4 the ship is already on its way (gone at 6).
- **Searching.** The command beside a trailer, 20 AP, once each (of several the one clicked).
- **The bridges.** Four, three charge sites each (DS:0x964A), one charge a bridge. With a player's unit on
  the map the blast takes the bridge down and gives the alarm.
- **The alarm.** Also when one of the player's units is seen, or another unit is hit: the trailers turn
  back to the pier (six hexes, where they are loaded, counted), groups 27–39 are called, and for four turns
  the mines of units 60–63 and 218–227 are laid.
- **The ship** leaves in three steps once the trailers are all gone, or after hour 0x87.
- **Leaving.** A unit of the player's at x < 2 may go (asked each turn).
- **The ends.** Nobody of the player's left on the map: 0x80 with ten trailers destroyed and one unit gone
  by the west edge, the achievement 3 × destroyed + 2 × searched %; else 0x82. At 0x80 a destroyed unit's
  crew is lost 60 times in 100, one left on the map 50 in 100.
- **Kept:** the charge's mark goes to the bridge's last flag + 2, the next bridge's first (bit 6, which
  nothing reads).

**Part 2, mission 2** (TACTICS2 ovseg 24; `rules.p2m2_*`, `core/adv_part2.gd`; emulated 2,600 cases,
`verify_pc98_p12.py p2m2`; read in `notes/p2m2-reading.md`):
- **The charges.** Five sites on the west dam, five on the east one (DS:0x96B4). The start lays them by the
  hour less 0x30: 2 to 6 on sites drawn at random for the hours 0–5, all ten after. Each turn one of units
  40–47, 50–57 … 90–97 on a free site lays one more (one turn's fuse).
- **Defusing.** The command costs 10 AP to look, and 10 more to defuse the charge under the unit.
- **A charge going off** sets off the others of its dam; the dam breaks and its units are lost. Groups 23–28
  are sent on, once for each dam.
- **The flood** rises in three steps, one every four turns (every two with a dam gone).
- **The ends.** 0x83 once more than 46 of the 48 are destroyed or broken with a squad alive: the achievement
  100 %, or 50 % with a dam gone. 0x82 with both dams gone, or nobody of the player's on the map. At 0x82 the
  crew of a unit destroyed or on the map is lost 85 times in 100, of one off it 75; at 0x83 of one destroyed 20.
- **Kept:** the 48 units' own places count though they are destroyed (a wreck lays charges); the east dam is
  drawn twice; a site's other charges are told from the first by the entry's number, not the site's.
- **Dead code:** the two ladders (sites 11, 12) can be blown up, but nothing ever lays a charge there.

**Part 2, mission 3** (TACTICS2 ovseg 25; `rules.p2m3_*`, `core/adv_part2.gd`; emulated 3,600 cases,
`verify_pc98_p12.py p2m3`; read in `notes/p2m3-reading.md`):
- **The stores.** Ten (DS:0x9700), six of them with machines to take (groups 23–31). The command, 20 AP,
  tells how many are left in the one under the unit.
- **The trucks** (units 189–202), in three convoys (groups 42–44). One that reaches its store with machines
  left is given up there, and the store's group gets its hour. A truck whose store is empty goes to (70, 52).
- **Taken away.** Machines (units 40–109) on the map's east or south edge leave and are counted; the count is
  told each turn.
- **Charges.** One in any of the ten stores. The blast takes the store down: the machines not yet manned are
  out of it; its trucks lose their orders, or are lost if not on duty.
- **The retreat.** Once no store group is still waiting alive, or exactly nine of the fourteen trucks are
  gone: all go home, and the edges let everyone out.
- **The ends.** Nothing of the enemy's left (or, in the retreat, none on the map), or the relief (groups
  60–62) at (10, 6): 0x83 with 35 machines taken or fewer, else 0x82; the achievement 100 − taken × 100 / 70.
  Nobody of the player's on the map: 0x82. A destroyed unit's crew is lost 85 times in 100 at 0x82, 10 at 0x83.
- **Kept:** the count can pass nine trucks without the retreat; without the relief the last radio talk calls
  the second squad by the third's sign; the south edge takes units not on duty, the east edge does not.

**Part 2, mission 4** (Conservation; TACTICS2 ovseg 26; `verify_pc98_p12.py p2m4`, notes/p2m4-reading.md)

- *The work.* Seven control rooms are closed for 30 AP each, three valves are turned a tenth at a time for 20 AP. Up to
  five of these are closed already at the start, at random. A tank whose rooms and valve are closed changes on the map.
- *Blowing up.* Twelve sites take charges: the rooms, the valves and two tank intakes. A valve blown up counts as closed, a
  room does not; valves and intakes blown up smoke each turn. Units 198–203, 248 and 249 survive the blasts.
- *Leaving.* A machine within 2 hexes of a helicopter or shuttle can be taken on board (0 AP; 1-3's rules). A helicopter
  group whose time has come asks to take off.
- *The state troops.* After hour 18 groups 37–42 set out for the drop point. The first of groups 27–36 there has the
  enemy's retreat told. All six of groups 58–63 at their places end the battle.
- *Ends.* 0x83 with everything closed and a machine away on board or the troops there, else 0x82; never 0x80. The score told:
  100, less 5 a site blown up and, without the troops, up to 20 for the time from turn 24 on.
- *Kept slips.* The count that would tell the retreat early reads the sites, not the valves, and never gets there; one
  of the start's draws can fall on a slot that is no room; a destroyed carrier's own crew is drawn for again for each
  machine on board; giving up spares the crews on duty and draws for all the others.

**Part 2, mission 5** (Purser; TACTICS2 ovseg 27; `verify_pc98_p12.py p2m5`, notes/p2m5-reading.md)

- *The launch.* No flight: the talk with the submarine, its route on the area map, and group 0 comes down at the drop point.
- *The trailers* (units 48–51) go from one bridge to the other. Beside one, 20 AP inspect it; the first inspected gives
  the alarm and adds the X4+ to the mission. At the next turn the trailers blow themselves up.
- *The X4+* (184–191). Once the enemy knows, each trailer in play lets two out beside it, and their group sets out.
- *The bridges.* Three sites each, no timer: with two charged, each turn asks whether to blow the bridge; the trailers
  turn round to the other. Blown up before the trailers have come (or a timed charge about to go off then), or
  the squad seen before that: the mission is lost at once.
- *The alarm* sends groups 31–36 and 42–45 to the drop point; groups 23–26 follow at hours 0xB7–0xBF, 37 at 0xD9.
- *Leaving* is by helicopter or shuttle (1-3's rules, 2-4's question). Trailers and X4+ on the east or west edge are gone.
- *Ends.* 0x83 with a trailer inspected and somebody away on board, else 0x82. The score told: 20, 10 a trailer inspected, 5 an
  X4+ destroyed or never let out of a destroyed trailer, less half of what is missing to 40 of units 68–161 still alive.
- *Kept slips.* A timed charge about to go off alarms six wrong groups (36–41) and looks for the trailers in group 0
  only, 64 times; the squad called off loses every other machine of group 0; killing the enemy costs points.

**Part 2, mission 6** (Lock-In; TACTICS2 ovseg 28; `verify_pc98_p12.py p2m6`, notes/p2m6-reading.md)

- *The buildings.* Fifteen sites (13 buildings, two bridges). Searching one costs 20 AP; the first five have a lift: the
  unit may go down (it leaves the map, no AP taken) and headquarters is told once. A charge blows a building or bridge up; one of the first
  five takes the reserves of its sector not come yet with it.
- *The five sectors* (units 40 i + 40.., groups 5 i + 23..) are roused by one of their first eight units hurt, any of the player's
  units seen, or any charge going off. Roused: four turns of mines under the layers, smoke over the sector's lists
  every third turn, and by turns a reserve group sent.
- *Headquarters* tells of the lifts at hour 0x8A if nobody has, and calls at 0x90, 0x96 and 0x9C; the last ends the mission.
- *Ends.* 0x83 with somebody gone down (group 42's members are destroyed), else 0x82.
- *Kept slips.* The first building, already a heap of rubble, also says "nothing in particular"; four sectors' smoke count is kept
  in four bits against a limit of 20: it never ends (sector 2's does).

**Part 2, mission 7** (Deadfall; TACTICS2 ovseg 29; `verify_pc98_p12.py p2m7`, notes/p2m7-reading.md)

- *No briefing, no mission data.* REPORT2 exits 0xE0 after 2‑6 and TACTICS2 starts on the same save: the units, groups,
  explosives and blown-up sites are 2‑6's (INIT2's seventh entry is never read there). A unit that took lift n in 2‑6 (+8) comes
  down beside it; each sector's reserves wait in its lift's room, or in the first lift room not blown up (none: they are gone).
- *The hexes.* Searching costs 20 AP. Eight switches change the map, once each. Three bulkheads, two controls each: shut at the
  start, opened or shut by a question; whoever stands in the groove is crushed; shut on a charge in the groove, it is gone.
  An enemy at a shut one's control opens it.
- *The charges* (12 sites): 1‑5 the lifts (the reserves in the room go too), 6 the water supply room, 7‑12 the grooves.
- *The water.* With site 6 gone it covers the hall and passes every bulkhead open or gone. With all three shut it rises each
  turn: at 2 every unit in it is lost.
- *Ends.* 0x80 with a target (units 252, 253) beside the unit that searches, or both dead; the score told is 8, 2 for each of the sites 1‑6
  still there, 40 for each target alive (caught only). 0x82 with nobody left on the map, or at hour 0x9C.
- *Kept slips.* The second bulkhead's picture when shut reads the water's height, not its own bit; the fifth lift's blast looks
  for the reserves one hex off, so none are lost; a groove once charged stays so; an empty member slot clears group 0's
  order bit; with groups 0, 2 and 4 gone headquarters calls the first by name.
- A bulkhead blown up with no charge for its second site makes the original search past the explosives' table (P26).

**The speech window, ovseg 18 0x4856** (Plus Dash 0x4403D0; `rules.speech_window_pc98`,
`AdvScripts.speech_window_pc98`; emulated 300 / 300, `verify_speechwin`). Missions 1 and 2's
turn scripts call it while the approach is not flown (block +0x4E bit 0): the radar opens
(0x3127(0)); then each pass: a 20-tick timer (11E3:349), the status list (0x3388), the
mission's speech hook (DS:0x8A by DS:0x143: the flight turn, ovseg 18 0xFF5), and a count of
groups 0, 2 and 4: flying (+5 set, +3 bit 0 clear) or landed (bit 0 set and its partner,
g + 1, has members). None of either: MES 0x1D, the end code 0x82 (DS:0x48F3) and the radar
closed (0x37A1); the return is an unset local. Otherwise the timer runs out (11E3:358(1)),
then the landing group 0x4912 (groups 1, 3, 5 in that order, `Flight.group_alive` on PC‑98):
one found closes the radar and returns it; else the mission turn counts one more and the
window goes round again. A new campaign's battle with no sortie so ends at once with 0x82.

**Part 3, mission 1** (ovseg 23; `MISSION_SCRIPTS_ADV[(3, 1)]`, emulated 4000 cases over
the eight hooks, `tools/verify_pc98_p3.py`; the map patches real, the windows stubbed).

- *Start.* The first turn script scans the groups, shows the area map and picks the computer
  units' deployment by the hour: with start time + turn = 266 units 40–71 take the positions
  of units 80–111, from 267 on those of units 120–151.
- *Computer's turn (stage 0).* The turn counter + 1, and a count of computer turns up to 10
  (+0x4E bits 1–5). Once the computer units were sent off (+0x52), one radio call says so
  (message 0xA4 with one player unit on the map, else 0xA5). From the 9th count, once, if the
  player has units on the map and a target group (type 0xF, groups 23–63) is alive: the
  device's call (messages 0xA6–0xAF, the speaker is the lowest crew of groups 0 / 2 / 4, a
  second speaker with more than one unit), which arms a countdown of 4 (+0x56 bits 1–5, bit 6)
  and gives the units the mission's command. Then the flight turn.
- *After the player's turn (stage 1).* A computer unit (40–71) standing on its destination or
  on one of its order's four waypoints (a table of 16 × 4 hexes) raises the alert, once. From
  the 4th count, if no alert was raised, units 40–71 get order 2 with order number
  5 + (k mod 3) and no destination, once. The countdown falls by 1 unless the device is
  disarmed; at 0 the view goes to (29, 28), the map change 0x8C destroys what stands on its
  hexes and the mission is lost (0x82).
- *Every stage.* Lost (0x82) with no player unit on the map after the start; lost (message
  0xB0) when a computer unit stands on the map's edge (row 1 or 70, column 1, column 69 / 70
  by the row's parity); with no target left: 0x83 (0xB1) before the device's call, won
  (0x80, 0xB2) once the device is disarmed.
- *The command.* Before the device is found: search for 4 AP (crew +8 bit 0) or 8; on hex
  (34, 32) it is found (0xA2), elsewhere nothing (0xA3). Then: disarm for 5 AP (crew +8 bit 1)
  or 10 (0xA1). Too few AP: message 0x1E.
- *Over.* With a target left the mission is lost (0xB0); else as above.
- *The charge.* It can be laid once on (12, 43) or (13, 43); when it blows, map change 0x8D
  with destruction; `redo` applies 0x8D again without it.
- *Kept slips.* The second speaker is searched in group 0 only when that group is alive, and
  in groups 2 and 4 only when one was already found (the test is the wrong way round); with
  group 0 dead the value is whatever the stack held. With no caller at all (groups 0, 2, 4
  dead) the talk reads "crew 255" (other memory); the engine shows it without (P7).

**Part 3, mission 2** (ovseg 24; `MISSION_SCRIPTS_ADV[(3, 2)]`, emulated 5000 cases,
`verify_pc98_p3.py p3m2`, with the group routines real: the player's group drop res 712:2B6,
the flight retarget, the occupancy write). No mission command.

- *State.* Three charge sites (state 2 = blown; a table of three hexes); a pursuit byte (which
  zone started it, a countdown, "second group sent"); a departure byte (started with a
  countdown of 12, gone); the call sign of the player's first group, kept at the start.
- *Computer's turn (stage 0).* The turn counter; the departure starts when 3 or more of groups
  25–29 are at (5, 10) with +2 bits 4–5 = 2 or have no position; two radio calls, each once
  (from the 8th turn while no pursuit runs; and once a pursuit runs with player units on the
  map); the flight turn.
- *After the player's turn (stage 1).*
  - The departure's countdown at 0 ends the mission with 0x83 (a call from headquarters).
  - With the three sites blown, the pursuit's countdown at 0, none of groups 25–29 alive on the
    groups' point and no computer unit alive on the map: won (0x80, the closing talk), or 0x83
    when the player has no unit on the map.
  - The pursuit: its countdown falls by 1. A player unit with x ≥ 26 and y ≤ 26 sends groups
    25–28 to the point (delays 20, 30, 40, 40) and arms a countdown of 4; a player unit with
    36 ≤ x ≤ 58 and 27 ≤ y ≤ 39 sends groups 25, 26 and 28 (delays 30, 40, 50) and arms 5. Once
    one zone started it, the other zone sends one more group (29 or 27) with delay
    (countdown + 1) × 10, once.
  - Come‑backs, while a site is untouched (state 0): for each of 18 entry points that no unit
    40–57 is bound for and no computer unit stands on, the first destroyed unit of 40–57 comes
    back on the first site that is not blown and empty: whole, armed from the template of its
    machine type, bound for the entry point, in group 23 (or 24).
  - The departure: its countdown falls by 1; at 3 the groups 25–38 standing at (5, 9), (6, 9) or
    (6, 10) are struck off (their units marked destroyed) and it is "gone" (one radio call).
    Before that, each turn with 4 chances in 5, one of groups 30–37 at random is struck off.
    When no departure runs, or after it is gone: each of the player's groups 14–22 with 9 or
    more members loses one member at random with 4 chances in 5 (the player's group drop).
- *Every stage.* With no player unit on the map after the start: 0x83 when the departure's
  countdown is 0, else 0x82. The start: the group scan, the area map, the call sign kept.
- *Over.* Lost (0x82) unless the three sites are blown; then won on the same conditions as above
  (groups 25–29 at (5, 10) or without a position count as still there; any alive target group
  member too).
- *The charges.* One per site while no live charge is on it; the blast sets the site to 2,
  moves the view there and applies map change 0x8D + site with destruction.
- *Kept slips.* The come‑back pass reuses its entry‑point counter for the template search, so
  after a come‑back it goes on from the template's number + 1 (points are skipped or tried
  again). Group 24 takes a unit only while group 23's count is below 16 (both tests read group
  23's). The random member of a group of more than 16 "members" reads past the member list.
  The player's group drop finds the slot by the crew number, not the unit number, for crews up
  to 27.

**Part 3, mission 3** (ovseg 25; `MISSION_SCRIPTS_ADV[(3, 3)]`, emulated 5000 cases,
`verify_pc98_p3.py p3m3`, with the work command, the water, its own map patch and the
computer's charge blast real, the blast's damage and hit routines included; the yes / no box
and the explosion window are stand‑ins).

- *State.* Ten sites from a table: 1–8 are the computer's charge sites, 9 (67, 60) and 10
  (10, 65) the player's work places. Per site: blown, running, a countdown (1–8) or the working
  unit (9, 10), work finished, turns of work left. The water: a level 25–31 and "rising". The
  alert (state +0xF1 = 2). Counters: sites blown, blasts by the computer, blasts announced.
- *The mission command* (hidden while the alert is on; its label says 15 for a crew with +8
  bit 1, 20 for the others). On a work place: refused when the site is blown (line 0x85) or
  finished (0x86); else a yes / no box (0x87, with the same 15 or 20), and on yes the unit works
  there for 3 turns (that crew bit) or 4, with unit status (+0x36) 2. Elsewhere: line 0x84.
- *The start* (first call): the group scan; group 0's count kept; the water level = (sum of
  group 0's first five member numbers) mod 4 + 28, rising unless 31; group 0 held (+2 bits 4–5
  = 2) with its three points on the groups' point, its first five members put on (2, 13); the
  opening talk; the turn counter + 1.
- *Computer's turn (stage 0)*, in this order:
  1. the turn counter + 1;
  2. each running work place: the work stops when its unit is no longer in play or the alert is
     on; else one turn less, and at 0 it is finished (line 0xDD with the crew's two names). The
     unit's status goes back to 0 in both cases;
  3. once, with both places finished and no alert: a radio call;
  4. with no alert: units 46–54 each get a destination drawn from the live timed charges on the
     map (x and y drawn separately, so the pair can mix two charges);
  5. each running charge site: countdown − 1; at 0 the blast (below), map change 0x91 + site,
     blown, both counters + 1;
  6. every 6th turn the water moves one level (up to 31, then down to 25, and so on), then the
     water rule (below);
  7. with both places finished and no alert: won (0x80, a closing talk that depends on the turn:
     up to 18, up to 24, later) when the count of group 0's members in play with x ≤ 10 and
     y ≤ 15, plus one more for each of them carrying a unit, equals the group's count;
  8. at turn 24 with no alert: a radio call (its lines by how many places are finished);
  9. the alarm call, once, when the alert is on;
  10. after it, whenever the computer's blasts differ from the number announced: a call (the
      first one says so; later ones give 8 − sites blown as "left"), and a key wait every turn;
  11. after the alarm call, 8 sites blown: lost (0x82);
  12. the flight turn.
- *After the player's turn (stage 1).* After the alarm call, for each charge site neither blown
  nor running: a computer unit on it starts its countdown (2); else the first unit of 46–102 in
  play whose order (+3 high nibble) is not 2 gets order 2 and the site as destination. From
  turn 30, with the alert and after the alarm call, once: groups 24–26 leave for the groups'
  point (delay 10) with a radio call.
- *Every stage*, once started: no player unit on the map: lost (0x82). With the alert, no
  computer unit of 40–103 in play: 0x83 when no site was blown, else 0x82. With no alert, a work
  place blown before it was finished: lost (0x82). With no alert, **the alert is raised** when a
  hex has flags bits 0 and 2 together, or group 0's count differs from the one kept, or a member
  of group 0 is spotted (+0 bit 4) or not at condition 100, or one of units 40–55 is not at
  condition 100.
- *Over.* Lost (0x82).
- *The charges* (the player's). Laid on any of the ten sites not blown (the first time a radio
  call). The blast: map change 0x91 + site, blown; sites 1–8 count as blown.
- *Redo.* The water rule, then map change 0x91 + site for each blown site.
- *The water rule.* When hex (1, 1)'s height differs from the level, every hex of rows 1–28 and
  columns 1–70 with tile 0xF3 or 0xC0 takes the level as height. From level 29: map change 0x9C
  when going down from 31 to 30; then map change 0x7F + level, with the "destroy" flag only
  when going up from 30 to 31.
- *Mission 3's map patch* (ovseg 25 0x19B4; entry, flag) sets the records' tiles and heights
  with no redraw. With the flag it would destroy the unit on a hex raised from 30 to 31, twice
  over, but it reads the height after writing it, so the test (30 then, 31 in the record)
  never holds: **nobody drowns** (kept).
- *The computer's charge blast.* The view goes to the site. For the site's hex, then its
  neighbours in directions 0–4, when on the map: the unit there takes a hit with no shooter
  (ovseg 5 0x961 with round 12 in mode 4: `fire_damage(pc98=True)` with s = −1), applied unless 0
  (ovseg 5 0xD88: `apply_hit(pc98=True)` with s = −1 and slot 12, so for classes 0–1 it also
  damages the movement gear, as a mine blast; a unit brought to 0 is destroyed); a hex with flags
  bit 6 or 7 loses both bits, and a unit in play there of class 0 or 1 takes a second hit
  (applied even when 0). TACTICS3's ovseg 5 is TACTICS1's instruction for instruction (only the
  addresses move: the easy flag DS:0x9ABF, the combat records DS:0x63B (the models' from 0x63F), the terrain table
  1582:30).
- *Kept slips.* The blast's loop stops before the sixth neighbour (direction 5). In the
  opening talk the second speaker is the lowest member number, other than the caller's CREW
  number, of groups 0, 1 and 2, read for the alive groups 0, 2 and 4 (the record pointer steps
  one group while the group number steps two). The turn‑24 call opens the caller's portrait
  without testing that a caller exists. The "left" line is skipped when the computer's blasts
  are 8, but the figure it gives is 8 − sites blown.

### 6.2 Advanced's plan screen (PC‑98, `BRIEFn`)

`BRIEF3.EXE` (part 3) is a plain program, no overlays. On entry it reads the mission's
SCN_MIS record (548 B) and calls the mission's init hook. Seven tables of far pointers sit at
DS:0x8C–0xEC, one entry per mission, entry 0 a default that stops the program ("bad story
level"): four plan pages (0x8C on entry, 0x9C / 0xAC / 0xBC from the page buttons), the start
check (0xCC), the init (0xDC, empty in all three missions) and the orders (0xEC).

**The start button** (615:F13; `rules.sortie_check_pc98`, emulated 2700 cases,
`verify_pc98_brief3.py sortie`, with the class routine FDC:138E and the mission hooks real, the
dialogs stand‑ins). It is Plus Dash's DASH check (§5.11) with PC‑98's bounds:

- no "crew 1 unassigned" check;
- transport groups 0, 2, …, 10: refused 2 when the pilots' capacity (machine +9) is below the
  ground units' load (+0xA); refused 4 when the group has carriers and no load, or one carrier
  more than it needs (capacity − load ≥ the last pilot's own capacity);
- refused 3 with no class‑0 machine in groups 0, 2, 4;
- the mission's own check: missions 1 and 2 accept; mission 3 wants **two members or more in
  group 0**, else message 0x129 and no start;
- escorts: each group 12–22 of type 0x60 with members whose start time is before the first
  of groups 0–5 shows message 0x1E2 with its sign (all of them are shown) and stops the start;
- requirements for groups 0–22 from the record's type table (3 entries a type, kinds 0–10 as on
  Windows; kind 5 compares with all 23 groups). The first unmet one shows (type × 3 + 0x11 + i)
  × 3 with the group's name and sign, and for groups 12–17 also the escorted group's
  (2 (g − 12)); then back to the screen.
- When everything passes, "start the operation?" (0x1C). A refusal with code −1 shows nothing
  more; 2–4 are explained.
- *Kept slip.* Kind 7's member scan (ten pockets of ammunition 12 or more) runs on the group
  counter, so after a group that has a kind‑7 requirement only the next six groups are
  checked, which reaches past group 22 when the group is 17 or later.

**The plan pages, init and orders** (`rules.PLAN_PAGES_PC98`, `plan_page_pc98`; all twelve
pages and the hooks run in `verify_pc98_brief3.py pages`, the drawing routines logged). The
pages only draw: a heading, the mission's MES lines, and on some the small map (`mmap3.ask`,
picture mission − 1) with boxes, blinking hexes (until a click or key), lines, and in mission 2
blinking cells of the plan grid. Mission 3's objective page blinks its two work places (67, 60)
and (10, 65), then the eight charge sites (TACTICS3's table, in another order). The init hook
is empty and the orders hook returns −1 in all three missions, so the plan editor's first
button never asks.

- *Kept slip.* Page D's heading is 敵兵力 ("enemy forces"), the same as page C's, in all
  three missions; the 味方兵力 ("friendly forces") string in the data is never used.

**Parts 1 and 2** (`BRIEFING.EXE`, `BRIEF2.EXE`; notes/brief12-hooks.md) have the same tables, with
hooks that do more (`rules.brief_start_hook_pc98`, `sortie_hook_pc98`, `plan_orders_hook_pc98`,
`PLAN_PAGES_PC98`; emulated by `verify_pc98_brief12.py`, 900 cases a suite and part, all 52 pages):

- **The start hook** sets the arms stock each time BRIEFn starts or comes back to its plan screen. "Held" is
  the stock plus what the crews 0–63 who are there carry, 255 at most. Part 1: launcher 0x15 and round
  0x5E are out of reach but in 1‑4 and 1‑5 (launcher 0x15 brought up to 20 held, one launcher 0x11 for
  who has none) and in 1‑7 with the block's +0x4C 0; round 0x4A: five in 1‑1, none after. Machines 4 and
  6 and launchers 0x11 and 0x4B are kept to one: with more held, the stock becomes 1 when nobody carries
  any, else 0 (1‑3: always 0, launcher 0x4B 1). 1‑7 also takes two launchers 0 from the stock, at each start:
a briefing saved and continued takes two more. Part 2: launcher
  0x15 to 6 held, rounds 0x5E and 0 to 24, round 0xA to 6, more cut and less filled; before that 2‑1 gives
  a stock of arms to a player with exactly one machine 6, 2‑2 takes every round 0xC away, 2‑3 fills it to 15.
- **The start check**: 1‑1 a squad in vehicles among the groups 0, 2 and 4 (not all empty or on foot,
  type 7x); 1‑3 a rescue group (type 6x); 1‑7 the three groups with six members or more, and five TX48
  (round 0xC) in the first six pockets of group 0's; 2‑4 and 2‑5 a machine 7 or 0xC in the groups 12–14;
  2‑6 16 ground crews at most in the groups 0, 2 and 4. The others accept.
- **The orders** (leaving the plan editor), 1‑1 and 1‑3: the pilots of the groups 0, 2 and 4 on foot go back
  to the pool, and the group's +3 bit 0 is cleared (set for the others). Nothing is asked anywhere.
- **The pages** also outline a cell of the plan grid (white and black by turns) and draw routes on the grid; page D
  has its own heading. 1‑4's first page counts the crews of status 0 with +4 not 0 and names the first.
- 2‑7 has no briefing: BRIEF2 exits 0x80 at once, so CONTROL goes on to TACTICS2. The port goes to the battle
  from there and from REPORT2's 0xE0 (`battle._adv_to_brief`).
- *Kept slips.* Launcher 0x11's count is compared with machine 6's stock, not its own. When a pilot is taken out by
  the orders, +0 bit 2 is cleared on the member that moves into the slot (none: group 0's name), and the scan goes on
  from slot 1. 1‑1's first map asks for a box of fill 4, which the drawing routine refuses: nothing blinks.

**The sortie start** (615:15F7 after "start the operation?"; `rules.sortie_start_pc98`,
emulated 2860 cases, `verify_pc98_brief3.py start`, the player's group drop 1729:2BA real) is
Plus Dash's (§5.11) over groups 0–22, with:

- the mission flags (block +0x4E–+0x8D) set to the word at DS:0x8919 instead of cleared: the
  bytes after a file name, 0 in the program, which nothing writes, so in practice cleared;
- the block's +0x94 cleared at the end (yes or no);
- *Original bugs.* The sensor list's clear runs 42 entries as on Windows, but PC‑98's list
  ends five bytes earlier, so the last entry's 0xFF lands on the block's +1 (the engine
  stops at the list's end: P5, §5.23). A pilot the group drop cannot find (a crew up to 27
  on another unit number) is appended to the transport again and the scan restarts without
  end; in play the player's units below 27 always carry their own crew (P6 all the same).

**The plan editor** (474:163, the plan screen's 作戦立案 button; `rules.plan_orders_pc98`,
emulated 1720 cases, `verify_pc98_brief3.py editor`, the panel 474:CD7 and the target picker
474:A5E real; the lists, the flash 474:158F and the yes / no box are stand‑ins) is Plus
Dash's plan orders (§5.22) with PC‑98's bounds and no abort codes: group 0 first; six
buttons — leave (the mission's orders hook: below 0 it leaves, else a box 0x20 + r; part 3
always leaves), the group (0–22 with +2 bit 0, the transports below 12 left out), the name (34),
the plan type (the record's masks; the new type sets the first time, the camera point and
the first site as on Windows), the time (first + the answer), and by the type's kind a
target, a direction (eight rows; an answer above 7 is stored without the arrow) or a site
(the list until cancelled or a "yes").

- *The panel* (474:CD7, `plan_show_pc98`): the group's sign, name and type name, its shown
  requirements (the group window's test; texts type × 9 + i × 3 + **0x31**, one below the
  group window's 0x32 + …), texts 0xC1 + type and 0xD1 + type, the time, and by the type's
  kind: 0 the target cell (+0x1A, +0x1B, 24‑pixel cells from (9, 0x21)) flashed four times
  and kept framed — not redrawn when the same group was drawn last; 1 the direction's
  name, 2–3 the site's; 4 a dash; then text 0xE1 + type. Kinds 1–3 and above 4 take the
  target frame away (4 leaves it). The game remembers the group drawn last and the frame
  (DS:0x844C, 0x8444; −1 at start); a new plan type, a target picked and leaving the editor
  forget the group, leaving also takes the frame away.
- *The target picker* (474:A5E, `plan_target_pc98`): the pointer is kept on the 15 × 15
  map (x 8–0x16F, y 0x20–0x187); the cell under it is framed; the right button cancels
  (the cell is still returned, unused), the left picks it — except on the block's own cell
  (+0x95, +0x97), where the left button does nothing.
- *The flash* (474:158F, read): two boxes (from (0xB0, 0x50)) XORed in colour 15 (filled)
  every 8 ticks until a click, erased if shown — Plus Dash's 0x445750; the direction's two
  bars are Plus Dash's (0x444730's table).
- *Its windows* (read, drawn in Plus Dash's frames): on entry plan_gb.gcp at (0x178, 0xF0)
  (plan_gc.gcp put back on leaving), the panel, the title DS:0x62C6 at (0x188, 0x18). The
  lists at Plus Dash's places: groups (0x1F8, 0xE0) 12 columns "%s%-12s%s" (%a7F for 0 2 4,
  %aEF for 6 8 10, %aCF the others), names (0x148, 0xE0) "%-15s", types (0x178, 0xE0)
  "%-28s", times (0x178, 0xE0) "%-5s" of FDC:13CE, directions DS:0x6298 (0x178, 0xE0) 4.
  A direction: a saving window (1, 0xA8, 0x48, 0x12 × 9 of 16 px), the camera's cell
  flashed (474:1522: XOR 15 four times, 3 ticks apart), MMAPq at (0xB0, 0x50), the list.
  A site (474:167B): the same window (8 px rows, flags 2), the site +0x1F marked (a colour‑7
  box (2x + 0xAE, 2y + 0x4E)–(2x + 0xB4, 2y + 0x54); **+0x1F out of 0–7 reads past the
  table**: the port marks nothing), the names' list (0x178, 0xE0) 8 kept up while asking;
  a pick takes the mark off, flashes the site, marks it and asks FDC:4A7(DS:0x8533 「この地点
  でよろしいですか」, 0): yes sets +0x1F, **no keeps the mark on the site picked** (Plus Dash
  puts it back on +0x1F) and lists again; −2 leaves. The target picker's frame is a filled
  XOR in colour 7 under the pointer; a pick draws 16 closing steps (outlines k shrunk, the
  ones 4 behind erased, a tick per two). The pointer shape changes (0x190 / 0x16C) are not
  copied.

**The formation part** (615:8 itself; `rules.sortie_screen_pc98`, emulated 1960 cases,
`verify_pc98_brief3.py screen`, the whole screen run with scripted buttons: the join, the drop,
the unequip routines, the start check, the roster 1436:D (`sortie_roster_pc98`) and the "who
uses what" lists (`sortie_search_pc98`) real; the list windows, the yes / no box, the
armament screen 9D4:0, the crew screen 14CD:C, the save slot picker and the load are
stand‑ins). Plus Dash's sortie screen (0x45ED60) is part
of the plan screen on PC‑98:

- *Opening.* Each transport group 1, 3, …, 11 hands its members to the group before it, but
  only when **both** groups have +2 bit 0 (Plus Dash DASH tests the transport's only); the
  free list is then rebuilt as on Windows. The selected group starts at 0, the layout at 1.
- *Layout.* Two of three panels are shown — 0: free list and group; 1: free list and
  members; 2: group and members (buttons 0x42–0x44). A wide panel shows eight rows, a narrow
  one four; changing the layout does not clamp the scrolls.
- *Free list and members.* Eight rows × three buttons each: join (the free list) or leave (the
  members), the armament screen (refused with "プレイヤーキャラクタ以外" for a crew whose +2 is
  not 0), the crew screen. The join is Plus Dash's (§5.11: the same classes and codes, the
  escorts still groups 12–19), its refusals shown as messages 0x1D8, 0x1D7, 0x1D6, 0x1D5,
  0x1D4, 0x1D3, 0x1DB, 0x1DC for codes 1–8; a member the drop does not find shows 0x1CE. The
  free list's row for button b is (b / 3 + 4) mod 8 (the region table lists rows 4–7 first).
- *Groups.* Buttons pick groups 0, 2, …, 10 and 12–19 (with +2 bit 0); **groups 20–22 cannot
  be selected on this screen**, though the start check and the plan editor cover them.
- *Scrolls.* Up / down one row, and a bar: (y − 0xB4) × n / 0xA8, at most n − 4 (n − 8 for a
  wide panel), no lower bound. After a join the free list's scroll goes back to 0 when it
  passes the new end; after a drop the members' scroll likewise.
- *Roster* (0x31, 1436:D). Plus Dash's roster (§5.11): the same rows (crews 0–63 with +4 ≤
  block +0x92, +2 ≤ 2, +6 bits 0–1 clear), the same twelve sort headers (the comparators at
  DS:0x9594 are Plus Dash's one for one, the sort 166E:9 the same exchange sort), the same
  answer twice in a row ignored, and on closing the free list and the members' lists
  rewritten in the rows' order with the counts unchanged. The last answer starts at −1, so a
  first −1 is ignored too; a later −1, or an answer below −2, picks a row before the list
  (garbage, not modelled). An empty roster shows 0x1CE. A pick returns its group (0x40 for a
  free pilot). A free pilot picked while the free list is hidden, or a member picked while
  the members are hidden, switches to layout 1; the list scrolls to show the pick (on the last
  page when it is near the end) and its row blinks four times.
- *Who uses what* (0x30; 615:33BD machines, 359F launchers, 37DC rounds). The users are the
  roster's crews whose unit has a machine (+0xC ≠ 0xFF). Each machine (unit +0xC), launcher
  (+0xF + 2s) or round (+0x1B + 2s, s < 6, −1 left out) they hold gets a row with its count,
  in item order; none: message 0x1DF / 0x1E0 / 0x1E1. Picking an item lists the crews holding
  it (615:3A19); picking a crew opens their crew screen, cancelling shows the items again.
  The counters are bytes (an item held 256 times would drop out of the rows; the empty test
  uses a separate count).
- *Sub‑screens left as stand‑ins.* The crew screen 14CD:C only draws (texts 0x1BA–0x1CA) and
  waits for a key. The save picker 154B:9 lists the `PD2RECmn.BIN` files (m = '1' + (part −
  1) / 7, n = '@' + slot), asks before overwriting, and writes an 8‑byte header `PD2DTRB`, the
  image DS:0x11C on (the part number in the flags word) with a checksum (1940:6), XOR‑ed with
  a key from the date; it returns slot + 1. The load 154B:9A picks, confirms, reads and checks
  the file — a bad file shows one of messages 6 / 0xC / 9 / 0xE and quits the game (exit
  0x81) — then sets block +0x94 = slot + 1. The armament screen 9D4:0 is read (below).
- *Armament screen* (9D4:0, `rules.equipment_screen_pc98`; emulated 1813 cases,
  `verify_pc98_brief3.py armament`, the screen run with scripted buttons and list answers,
  its drawing routines real, the windows, the template menu 36A4 and the debug menu 2DBC
  stand‑ins). Plus Dash's equipment screen (§5.12): the same stock, buttons, pickers (the
  same answer twice ignored, −2 closes, the sort headers, refusals 0x1B0 / 0x1B3 / 0x1B4),
  frees, close checks (0x1DA / 0x1A4, the group drop as above, unit +0 &= 0xFB) and undo
  (0x1A5), with these differences:
  - A question is "yes" on any non‑zero answer.
  - The lists read PC‑98's records: a launcher's AP cost is bits 5–9 of the word at +7
    (signed), its magazine flag +9 bit 0 (Windows bit 3); a round's flags are at +7 (kind
    bits 2–5), and the turn it comes in at +0xA. The slot sorts differ in column 7 (that AP
    cost), 8 (+8 bits 5–7, smallest first) and 10 (+9 bit 0); the item
    sort 5 reads bits 5–9 of the word at +6.
  - Pocket items: rounds with +8 = 0, +7 bit 6, in by now, and +7 bit 7 or a kind of
    10–**14** (Windows 10–13). A pocket's spare magazines are for the fitted launchers with
    +9 bit 0.
  - The right button's menu (登録 / 呼出 / 複写, templates, `st99.ask`) is always offered;
    button 0x12 opens the debug menu only with Ctrl + Alt held (BIOS 0:053A = 0x18).
  - *The lists' rows* (`rules.arm_machine_rows_pc98` / `arm_slot_rows_pc98` /
    `arm_item_rows_pc98`, emulated with BRIEF3's own sprintf 0:33F5: 1580 lists, 0 bad,
    `verify_pc98_brief3.py rows`). The lists sit where Pd2.exe's do (machines (0x78, 0x80)
    0x31 columns, slots (0, 0x80) 0x4B, items (0x90, 0x80) 0x2C, the pocket menu (0xC8, 0x80)
    0x1C). Names come from BRIEF3's name table (DS:0x57CC, TACTICSn's order: launchers +0,
    machines +288, rounds +352; part 2's TACTICS2 spells some differently).
    - Machines (9D4:196F): Pd2.exe's columns (DS:0x8F1E / 0x8F4D, %a4F for no stock).
    - Slots (9D4:1F4E, MES 0x1B5 `%s%-14s%3d%4s%%%3d%4s%%%3d %2d:%1d %3d:%2d %c%1d %2d %s
      %-20s%aFF`): range = launcher +4 + round +3; "**" accuracies for 0xFF; ground attack
      +3 + round +1; air attack +6 + round +2. **The next two columns read the launcher's
      first round (+0xA), not the row's.** Then −(s5(+7) + (round +6 & 0x1F)) (132A:269,
      a byte), the signed field bits 5–9 of the word +7, `"DRMS\0- +"`[(+8 >> 2) & 7]
      (DS:0x5E07; **index 4 is the string's end: the row stops there**), (+8 >> 5) & 7, the
      stock, ○ / × by +9 bit 0, the round ("%-20s" when its +0 < 0, "%-14sx%2d" when +0xB
      = 0xFF, else "%-14sx%2d %2d" with the round's stock). A slot holding a launcher has
      "%30s%-46s" of %a7F and 武器をはずす (DS:0x8B76) first.
    - Items (9D4:27B0, MES 0x1B7): the count "  --" (DS:0x8FB4) for +0 = 0xFF, else "%4d";
      +1, +2, +4, +5, −(+6 & 0x1F), bits 5–9 of the word +6, the stock.
    - Rows are buffers of 0x3A / 0x54 / 0x35 bytes written in order: a longer row runs into
      the next one, which then overwrites it (the port shows each row whole).
  - *BRIEFn's formatter* 1161:8 (`rules.fmt_1161`, emulated alone on 3000 random formats,
    0 bad, `verify_pc98_brief3.py fmt`) is not C's sprintf: `%[w]s` is **left‑justified and
    cut at w columns** (a Shift‑JIS pair is written while the columns so far are below w, so
    it may pass w by one; a "%aHH" in the string becomes the colour code), `%[w]d` / `l` /
    `x` (upper case, base 10 when negative) right‑justified, `%c` counts no column (0 ends
    the text), `%aHH` / `%b` colour codes, `\n` / `\r` CR / LF, byte 4 + n full‑width
    spaces, at most 80 for a width; a `-` flag or an unknown letter loops for ever, 0x800
    columns stop the program.
  - *The slot and pocket windows* (`rules.arm_slot_window_pc98` / `arm_pocket_window_pc98`,
    emulated 1000 + 1000, `windows`): at Pd2.exe's places (layout 0 9D4:AF9 slots 0–3, 5
    rows; layout 2 DCD slots 0–5 and layout 1 101D slots 0–2, 4 rows; pockets 122B). MES
    0x1A9 / 0x1AA / 0x1AB through 1161:8 of: the launcher's code (`%11s`), **the slot figure
    132A:164 under "AP‑"**, the signed bits 5–9 of the word +7, `"DRMS\0- +"`[(+8 >> 2) & 7],
    (+8 >> 5) & 7, range (launcher +4 + round +3), ground attack (+3 + round +1), the ground
    accuracy (C sprintf "%2s" of "**" / "%2d", then **cut to 2 by layout 0's `%2s`**: 100%
    shows "10"), range, air attack (+6 + round +2), air accuracy; the round is the loading
    pocket's. Layout 0 only then prints the round's code (names[448 + round]) when the
    launcher's +0xB is not 0xFF. A pocket window: "%a4FCan't use.%aFF" (DS:0x8EF4) at or
    past the machine's pocket count +0x17, else the round's code or a clear.
  - *The info window* (DS:0x8D6E, 0 on opening; buttons 0 / 1 as Plus Dash's regions 0 / 1,
    the machine's only with a machine; drawing only), at (8, 0xF6), 0x12 columns, 8 rows
    (`rules.arm_pilot_window_pc98` / `arm_machine_window_pc98`, emulated 1000 + 667, `info`):
    - Pilot (9D4:12EF, MES 0x1AC through 1161:8): given + " " + family name, per stat
      +0xA..+0xD its sign (`- +` at DS:0x5E0C), size (%1x) and the points to the next level
      (16AD:237 / 305 / 3D3 / 4A1: 1 with no record, 0 at 10, else the table DS:0x5EB1 at the
      stat (signed) less record +1..+4, a byte); crew +8 bits 0–3 as 有 / 無; the max AP
      (132A:C), crew +9, and 16AD:173 (DS:0x5E76 at +9 less record +0). The records are
      DS:0x618, 13 B (Plus Dash's 0x506B34).
    - Max AP (132A:C, unit k): no machine → its crew's +9; else crew +9 × machine +0x18 / 10
      (a byte) less the slots' launcher +7 (5 bits signed) and the pockets' loads (count ×
      200 / capacity unsigned, × round +6 & 0x1F, / 100, at most +6 & 0x1F), all in bytes.
      A capacity 0 divides by zero (P1, taken as 1).
    - Machine (9D4:14D8, MES 0x1AD): name, +4, +5, melee (132A:4A9: +6, less 3 × the slots'
      launcher +7 and pockets' round +6 loads when +0x1A = 6), +6, recon range / depth
      (132A:56B / 5AC: 2 when unit +1 & 3 = 2, else machine +7 / +8 plus the slots' loading
      rounds' +4 / +5 for slots whose state bits 4–5 are not 2), +7, +8; then for a class‑0
      machine " ポケット %3dカ所" (DS:0x8F0C) of +0x17.
- **The group window** (button 0x4E, 615:1DAF; Plus Dash region 0x4E): FDC:977(1, 0x98,
  0x90, 0x28, 5, 16, 1), then 1245:629 waits for a click (`rules.group_window_pc98`, emulated
  in `verify_pc98_brief3.py groupwin`: 615:8 driven to the pick and 0x4E, the formatter,
  sprintf and strcpy real; 500 cases × 3 missions' texts, 0 bad). MES 0xE1 + type of the
  type name (DS:0x5DB4[record +0], Plus Dash's 18 names), the group's name and sign, a place
  string and +0x20 × 5; per requirement held (BRIEF3's own test) "\n" and MES type × 9 +
  i × 3 + 0x32; then "@". The place by the type's +0x1A: 0 "%2d-%2d" of +0x1A / +0x1B; 1
  sprintf with the direction DS:0x6298[+0x1F] **as its format, spaces kept** (" 北 "); 2–3
  strcpy of the site DS:0x62DE[+0x1F]; **4 (real in every part) and above: the 32‑byte
  buffer in 615:8's frame as it is** (it overlaps the screen's locals: stale bytes; the port
  prints none). A +0x1F outside 0–7 copies other data, a long one past the buffer. **No
  shipped MES 0xE1 + type uses its arguments** (PC‑98 or Plus Dash): the place and the rest
  are never seen; the checks use a test format.
- **The plan screen** (BRIEF3 474:8, before the sortie screen; Plus Dash 0x443F60): BRIEFn's
  main loop (1940:3FA) runs the entry 36D:1, sets DS:0x4873 = 1, runs 474:8, then 615:8; the
  sortie screen's back (result 2) goes round the loop again (the entry re-reads the record:
  the block's +0x95 .. +0xF4 and DS:0x135 come back from it), its abort leaves (0x81). 474:8
  draws PLAN_G, the palette DS:0x854C, the mission's name (DS:0x5E79 by DS:0x121) at (0x38,
  0xA), SMAPq picture DS:0x121 − 1 at (8, 0x20), page A; then regions DS:0x83A4 (Plus Dash's
  places, plus a version corner): 0–3 the pages A–D, 4 the plan editor (474:163) then page A,
  5 the plans' list, 6 done, 7 the area maps (474:1955: AMAPq (mission − 1) × 4 + i at (0x30,
  0x48), next / back wrapping over four, close), 8 the version line (DS:0x8350, "…BRIEFING for
  **Canpaign1** Version 1.0 96/03/25…" in every part's BRIEF3), 9 "XMS : USE" / "XMS :
  unUSE" by DS:0x5E35 (the start's XMS check; the port has none: 0, unUSE).
  - *The pages* (`rules.plan_page_steps_pc98`, from the emulated PLAN_PAGES_PC98): the MES
    texts print into the body window, **each '@' in a text a click wait** (1245:3); the small
    map's window (1, 0xA8, 0x48, …) saves what is under it and 1245:629 puts it back (the map
    and its lines are gone at 'map_close'). Blinks, 8 ticks a phase until a click or key: the
    hexes (36D:290) 7 × 7 boxes black and DS:0x8A (always 15) by turns; the area (36D:3AC) a
    box with op 4 (XOR, fill by the item's last argument); mission 2's cell (401:3D9) an XOR
    outline; an odd count drawn once more. The lines (FDC:15FE, `rules.pc98_dotted_line`,
    emulated 1500 cases 0 bad `dots`): max(|dx|, |dy|) / step 2 × 2 dots in colour 7, the end
    left out, each at FDC:1438's Bresenham point i × step, a wait FDC:906(1, 1) between dots.
  - *The plans' list* (474:133B, `rules.plan_list_pc98`, emulated 1500 cases 0 bad `plist`):
    the groups 0, 2, …, 10, 12–19 **sorted by +0x1D with BRIEF3's exchange sort 166E:9 (each
    i against every later j, swapped on > 0: not stable; equal times come out in its order)**,
    then each with +2 bit 0: MES 0xF1 + (+0x21 & 0xF) through 1161:8 of the clock, the name,
    the sign, the place and +0x20 × 5. The place by the type's +0x1A: 0 "%d-%d" (not "%2d"),
    1 the direction pointer (spaces kept), 2–3 the site; **above 3 the pointer is not set:
    the last listed group's place, or an unset frame word before any** (the port: nothing).
  - *The clock* (FDC:13CE, `rules.pc98_clock`, emulated 3000 cases 0 bad `clock`): (t + d) ×
    5 minutes in 16 bits signed, hour trunc / 60 then mod 24 from 24 on, digits + '0' into a
    static "00:00" (a negative time writes other bytes, a 0 ending the text).
- **The crew screen** (BRIEF3 14CD:C; Plus Dash 0x46B040): display only, windows
  FDC:977(1, x, y, columns, rows, 16, 1) drawn in turn, a click (181C:1B1) closes them
  (`rules.crew_screen_pc98`, emulated 850 cases 0 bad, `verify_pc98_brief3.py crew`):
  - with a machine: for a class‑0 one the pockets ((0, 0x100) **0x29** × 7; Plus Dash 0x2A):
    MES 0x1BC, per pocket 0–5 "\n" and 0x1DD at or past machine +0x17, 0x1BB for none, else
    0x1BA with the last field **(word +6 >> 5) & 0x1F** (Plus Dash: +7 & 0x1F); the slots
    ((0, 0xA0) 0x47 × n + 1, n = 4 / 3 / 6 by class 0 / 1 / 2 (DS:0x9600); **class 3 reads the
    table's fourth word, a stale stack word, for the rows and the count, and prints no slot**;
    the port shows the title row); 0x1BE, per slot 0x1BB or 0x1BD as Plus Dash's (the round
    columns of the slot's loading pocket, round −1 reading launcher 95's end); the machine
    ((0xF8, 0) 0x12 × 6, MES 0x1BF as the armament's 0x1AD);
  - the pilot ((0, 0) 0x1D × 9): as Plus Dash's (0x1C8 … 0x1C0, ranks 16AD:237–4A1 and
    16AD:173, max AP 132A:C), the branch and rank from BRIEF3's pointer table DS:0x5D86 (32
    entries: ranks 0–15, the branches at 16–23, mission names after; P13); the face (crew +1)
    at (8, 8) (1629:D).
  The MES texts are Plus Dash's. Order: pockets, slots, machine, pilot.
  - *Layout.* On opening: no machine → 0 for a ground crew (+3 = 0), else 2; a machine → 2
    for +3 = 1, else 0 for class nibble 0, else 1. After a machine pick: its class (0–3).
    Layout 0 draws slots 0–3, 1 slots 0–2, 2 slots 0–5, 3 none.
  - *Undo needs the "changed" flag* (DS:0xA3D4), cleared after the opening draw and set by
    every slot or pocket drawing: a machine pick, remove all, a fit in a drawn slot, a round
    put in a pocket, a pocket emptied, and a slot emptied (also before a fit) when it is
    drawn under its **machine's** class (not the screen's layout) or loads from a pocket 0–5
    that held a round. Otherwise undo just closes.
  - *Slot figure* (132A:164, `slot_accuracy_pc98`, emulated 2000 cases, `accuracy`): 0 for an
    empty slot; else (the loading pocket's count, low 6 bits signed, × 200) / the round's
    capacity, × (round +6 & 0x1F) / 100 (its low byte), at most round +6 & 0x1F, plus the
    launcher's +7 low 5 bits (signed). It divides by the capacity, and an emptied pocket's
    round −1 reads the end of launcher 95 (capacity 0), so the game stops on a divide error
    there; the engine takes it as 1 (P1, §5.23).
- *Bulk menu* (0x32 ground, 0x33 air). Plus Dash's (§5.11): the same scopes and actions; a
  scope answer other than "everyone" / "the selected group" acts on the free list.
- *Group window* (0x4E). The group's type text (0xE1 + type) with its name, sign, target or
  place, and +0x20 × 5, then each requirement whose time window holds the group's time (kind
  1 inside, kind 2 not strictly inside, kind 3 equal; for a type with +0x1A = 1 also the
  requirement's bit 0x80 >> +0x1F).
- *System menu* (0x45). Abort (0x1D9, yes: the screen ends with 1); save: one file,
  `kemuriPS.dat` (P = '1' + (block +0x8E − 1) / 7, S = '@' + slot − 1), the image DS:0x11C–0xE3B
  (0xD20 B) — no member file as on Windows; a file that cannot be made ends the screen with 1
  (without freeing the screen's buffer). Load: 2, or 3 when the load changed DS:0x11E.
- *Back* (0x46) ends with 2; *start* (0x47) with 0 after "yes" (the sortie start above); "no"
  refits and stays.
- **Fixed in `rules.py`:** the player's group drop (TACTICS 712:2B6, BRIEF3 1729:2BA) scans
  the whole member count, past 16 too (groups merged at the opening can hold more); the model
  stopped at 16.

### 6.3 Advanced's new game and mission load (PC‑98: `MAKEINIT`, `BRIEFn`)

**The save image.** The programs hand the campaign over in `SAVEDATA.TMP`: an 8‑byte
signature `PD2DTRB\0`, then the data segment from DS:0x11C, 0x47B8 bytes (BRIEFn's offsets;
MAKEINIT keeps the same image 0x92 lower), XORed with one byte taken from the file's time
(seconds / 2 + minutes + hours; the writer stamps the file with that time). Its last word
DS:0x48D2 is a CRC‑16 (polynomial 0x1021, the first two bytes the initial register) over the
image with that word 0, stored high byte first; the reader's run over the whole image must
end at 0. The header word DS:0x11C: bit 15 for a `.TMP` file, its high byte the part
((DS:0x486D − 1) / 7 + 1). Emulated: MAKEINIT 700:379 writes, the file decodes to
`rules.adv_save_image_pc98` (`verify_pc98_brief3.py newgame`, 300 / 300).

**The new game** (PD2SHELL runs `MAKEINIT 0 <part>`; 34C:140 … 698,
`rules.adv_new_game_pc98`, emulated 300 / 300): `SAVEDATA.ORG` (the shipped default roster;
its CRC accepts one key, 48) is loaded; the header word 1; the campaign's mission
DS:0x486D = (part − 1) × 7 + 1; the counter DS:0x4871 = 1. `ADJUSTDT.DAT` is read if present,
but only `CONVERT.EXE` writes one, so a new game derives each crew's 13‑byte record
DS:0x618 + 13 × (+0xF) (crews with +0xF ≥ 0, signed): byte 0 = MAKEINIT's table DS:0x5DE4
[+9] − byte 0, bytes 1–4 = table DS:0x5E1F [+0xA … +0xD] − the byte (signed indices, bytes
wrap). The mission DS:0x121 = **3 for part 1**, 1 for parts 2 and 3 (part 1's campaign starts
with INIT1's third chunk). DS:0x4873 = 0.

**The scenario select** (PD2SHELL's fourth campaign entry: `MAKEINIT 2 3`, no question asked;
34C:3BB … 698, `rules.adv_scenario_pc98`, `Brief3.scenario_select`; main run whole on a stand‑in
disk, `verify_pc98_makeinit.py`, 2400 / 0). Part 3's missions one at a time (MAKEINIT's offsets):
- The list: the slots 1–7 of DS:0x5DDF whose flag DS:0x5FBB is set: Fox Hunt, Stronghold, Hidden
  Seek. Closed: back to the shell.
- With saves of part 3, "default data" or "saved data" (closed: the list again); without, the
  default. **The default is MAKEINIT's own copy of `SAVEDATA.ORG`'s bytes**: the file is not read,
  and the crews' 13‑byte records are *not* recomputed as a new campaign's are.
- Saved data is the load below. A save made in a battle is refused ("choose formation data").
- Fox Hunt and Stronghold need one pilot of aircraft (DS:0x5FB3: 1, 1, 0): a crew with +2 = 0,
  +4 ≤ the counter DS:0x47DF (signed) and +3 set. Fewer: two notes, the list again.
- **The original's slip:** "default data" reads nothing, so after a refused save it goes on with
  that save's data ("Fix bugs" D7 reads the default again).
- The start: the header word 2 (One Shot); the campaign's mission 14 + the slot, DS:0x8F the
  scenario; the crews i < 64 with +4 ≤ the slot and +2 ≤ 2 leave their groups (REPORTn's
  b71:2C1; one the group does not have: a note), unit i's +9 = 0xFF and +0 bit 2 cleared.
- After the battle REPORTn shows single / gameover and the result list, writes nothing and goes
  back to the shell (6.7's main).

**The continue** (the shell's button 1: a campaign's list, no question, `MAKEINIT 1 <part>`;
`rules.adv_continue_pc98`, `Brief3.continue_game`, the same check): BRIEFn's load over the part's
saves; the part goes on in BRIEFn, or in TACTICSn when the save was made in a battle (DS:0x8C). A
save whose CRC is wrong ends MAKEINIT with 0x81: P27.

**DS:0x140, "in a battle"** (TACTICS1 and 2 DS:0x1C0, BRIEFn DS:0x11E, MAKEINIT DS:0x8C): TACTICSn's main and its map load
set it to 1 (3 while loading), BRIEFn's mission load to 0. It tells the two kinds of save apart in
the lists and loads, and in a battle keeps the guests (crews above 27) from joining the free list.

**The mission load** (BRIEF3 1950:20A … 2EF and 1950:48A, after the save is read;
`rules.brief3_mission_load_pc98`, emulated 300 / 300, `verify_pc98_brief3.py load`). Only with
DS:0x4873 = 0 (no plan made yet): chunk DS:0x121 − 1 of `INITq.PCK` over DS:0xD44 (0x39BC
bytes: units 27–254 and the 64 groups) and of `NPCq.PCK` over DS:0x3C8 (0xA0 bytes: crews
27–36), q the digit '1' + (DS:0x486D − 1) / 7 (C strings: a digit byte 0 ends the name). On a
part's first mission ((DS:0x486D − 1) % 7 = 0) groups 0 and 2 keep their +5 … +0x15 across
the load; on the others each of groups 0–22 with +2 bit 0 gets +5 = 0 and its 16 members
0xFF, and each crew with +2 = 0 and +4 ≤ DS:0x4871 (signed) gets +5 = 0xFF. Then DS:0x11E = 0
and the word DS:0x11F = 0. The copy takes 0x39BC / 0xA0 bytes whatever the chunk's size (a
shorter chunk would copy what follows it: not reached with the shipped data).

**The entry** (BRIEF3 36D:1, `rules.brief3_entry_pc98`, emulated 264 / 264,
`verify_pc98_brief3.py entry`): the mission's SCN_MIS record (chunk DS:0x121 − 1, 0x224 bytes)
to DS:0x6072; the init hook (table DS:0xDC by DS:0x121: entry 0, mission 0, is "bad story
level" and ends the program; missions 1–3 have empty hooks; past 3 the next table's pointers
are read); then the record's tail into the block: +0x1C6 (a dword) to DS:0x4874, three dwords
+0x1CA / +0x1D6 to DS:0x4878 / 0x4884, eight dwords +0x1E2 / +0x202 to DS:0x4890 / 0x48B0, the
word +0x222 to DS:0x135: **the mission's start hour**, in turns of 5 minutes (TACTICSn DS:0x157;
Plus Dash's DS:0x506651). The clocks add it to the turn (DS:0x11F, TACTICSn DS:0x141), and so
do the scripts' appointments. 1‑1 0x48, 1‑2 0x48, 1‑3 0x5E, 1‑4 0x4E, 1‑5 0x90, 1‑6 0x36,
1‑7 0x30; 2‑1 0x84, 2‑2 0x2A, 2‑3 0, 2‑4 0x8D, 2‑5 0xB4, 2‑6 (and 2‑7) 0x60; 3‑1 0xFD, 3‑2 and
3‑3 0x3C.

**BRIEFn's data segment and Plus Dash's.** The save image lies as Plus Dash's from
DS:0x506638 (BRIEFn DS + 0x50651C: the head and stock 0x11C, crew 0x218, units 0x777, groups
0x3E40, timed explosives 0x4700, sensors 0x473C) but for the sensor list, **0xA3 bytes** on
PC‑98 (Plus Dash 0xA8), so the block (Plus Dash DS:0x50AD00, 0xF5 bytes) starts at DS:0x47DF
(DS:0x486D, the campaign's mission, is the block's +0x8E; DS:0x4871 its +0x92; DS:0x4873 its
+0x94). The record set follows at DS:0x48D4 (machines 31 B, launchers 17 B, rounds 11 B as
PC‑98 keeps them; BRIEF3's equal TACTICS3's). `rules.ADV_DS_FIELDS`, checked against the
plan-screen suites' layout (`verify_pc98_brief3.py entry`, its world part).

**BRIEFn's save and load** (the sortie screen's system menu, BRIEF3 154B:9 / 9A;
`rules.adv_save_pc98` / `adv_load_pc98`, emulated whole with the DOS calls on a stand-in
disk and the runtime's sprintf, sort, CRC and clock real: `verify_pc98_brief3.py saves`,
1500 cases 0 bad; GDScript `Brief3.save` / `load`, fixtures `adv_newgame` "saves").
- *The files:* PD2RECqs.BIN, q = '1' + (DS:0x486D − 1) / 7, s = '@' + slot. The writer
  154B:37A stamps the file with gettime / getdate, **the seconds put in the DOS field
  unhalved** (& 0x1F), and the key is that field + minutes + hours. Each save also writes
  kemuriqs.dat: DS:0x11C's 0xD20 bytes, plain.
- *The list* 154B:812 (FDC:A86 at (0x78, 0x70), 0x35 columns) holds the files findfirst
  "PD2RECq?.BIN" finds whose first 8 bytes are PD2DTRB\0. Each row is
  "%2d:%8s %-18s %-5s %02d/%02d/%02d %02d:%02d": the slot (name's 8th byte − 0x40),
  Campaign / One Shot (head +0 = 1), then the name at head +6. In this order, the name gives
  way to 古いデータです (head +0x1B below DS:0x137 = 2), 別のキャンペーン (head +1 & 0x7F not
  this part) or 非セーブデータ (head +1 bit 7). Then the clock (編成 when head +2 = 0) and the
  file's date. **The year is printed as year − 1900 (+0x50 on DOS's year − 1980): "126" in
  2026** (kept). Rows are sorted by slot, highest first (166E:9 with 154B:C05).
- *Stale reads:* a file shorter than its read leaves the last file's bytes in the 8-byte
  and 0x1C-byte buffers. A short file after a good one counts and lists again; the head is
  XOR-ed again with its own key. A short file first in the list reads stack bytes (no
  fixed value: the model refuses it).
- *The save:* "New File 新規セーブデータ" comes first when the free clusters hold the image
  and kemuri, (0x47B8 + c − 1) / c + (0xD20 + c − 1) / c, and fewer than 20 saves exist.
  With no saves and no room: MES 0xA. **New File takes slot count + 1, which can be a slot
  in use** (with saves A and C, New File is slot 3 = C, and its question asks to overwrite
  C). **Slot 21 ('U') can never be picked: the pickers return it as their cancel code
  0x15** (save and load).
- *The question* 154B:C24: a missing file or one without the header asks nothing (yes).
  Otherwise, in order: on a load, 古いデータです; any mode: 異なるキャンペーンのデータです
  (head +1 & 0x7F, not 0, not this part); セーブされたデータではありません (bit 7). Otherwise
  "%8s %-18s %-5sを%sします" with 上書き / ロード, and the answer decides.
- *A save* copies the mission's name (DS:0x5E79 by DS:0x121) to DS:0x122, writes the file
  and shows セーブ完了; the writer's failure is not checked.
- *A load* 154B:566 reads the file: 1–3 (no file, short header, not PD2DTRB) MES 6; 4 (not
  8 + 0x47B8 long) MES 0xC; both read nothing. **5: a CRC failure has already read the
  image over DS:0x11C: MES 9 and exit(0x81)**, back to the shell. 0: the mission's texts are
  read again (1145:7), DS:0x4873 = slot + 1. The sortie screen then returns 3 if DS:0x11E
  changed (a battle's save: the main loop saves and runs TACTICSn, not ported: the port
  goes to the title), else 2 (the entry and the plan screen).
- *The port* keeps the files in user://adv with the exact bytes. The DOS time and date
  words and the directory's order are kept in stamps.json, because a file's time cannot be
  set from Godot. A file not listed there takes its modified time. The free space is taken
  as plenty and setdisk is ignored (no drives).

**The hand-over to TACTICSn** (BRIEF3 1940:3FA, TACTICS3 14A0:171 / F4E:555 / F4E:36B;
`rules.brief3_loop_pc98`, `brief3_handover_pc98`, `tactics_load_pc98`,
`tactics_save_pc98`; emulated: BRIEF3's loop run from 1940:3FA with the entry and the
screens stubbed and the writer real, then TACTICS3's reader and writer on the file it left,
kept or damaged, `verify_pc98_brief3.py handover` 1500 + 300 cases 0 bad; GDScript
`Brief3.handover / tactics_load / tactics_save`, fixtures `adv_newgame` "handover").
- *BRIEFn's loop* sets DS:0x4873 = 1 each round, then runs the entry 36D:1, the plan
  screen and the sortie screen. On the start (0) it sets DS:0x4873 = 0 and the word
  DS:0x11F = 0. On the start or a battle's save loaded (3) it writes SAVEDATA.TMP (DS:0x5E36;
  the name main got, argv's or that) with 154B:37A, without checking the result, and exits
  0x80. Abort (1) exits 0x81; back (2) goes round again.
- *TACTICSn's main* reads userdisk.id first. **Without it, "インストールが正常に行われていません"
  and a jump-to-itself hang** (the port has no install disk: skipped, noted). The name is
  argv[1] (argc 2, unless it starts with '0') or argv[2] (argc 3), fnsplit / fnmerge'd,
  else SAVEDATA.TMP. F4E:555 is 154B:566 with the image at **DS:0x13E** (every offset 0x22
  higher: the part word DS:0x488F, the CRC word DS:0x48F4). **main compares its code with 5
  and goes on whatever it is.** A missing, short, foreign or wrong-sized file leaves
  TACTICSn's own data at DS:0x13E. A CRC failure keeps the image read, with the register at
  DS:0x48F4. The .TMP bit is cleared before the read, so **the image keeps bit 15** (0x8301
  for part 3).
- *The battle* (14A0:B0) follows. When it returns anything but 0x81, F4E:36B (BRIEFn's
  writer at DS:0x13E) writes the file back. TACTICS3's F4E also holds BRIEFn's save list,
  question and pickers, for the saves during a battle (§6.4, the battle's saves).
- *The port* writes SAVEDATA.TMP to user://adv and reads it over TACTICSn's data segment
  from the import (`GameData.adv_tactics_ds`), then runs the battle's start (§6.4). The
  turn loop is not ported, so it then goes to the title.

**The debrief REPORTn** (REPORT3.EXE: no overlays, DGROUP 0x1081; its map
`notes/report3-map.md`; `rules.report_*_pc98`, emulated by `tools/verify_pc98_report3.py`;
GDScript `Report3`, fixtures `adv_newgame` "report_*"). CONTROL runs it after a TACTICSn code
with bit 0x80 but 0xC0 / 0x81, its one argument the byte code + 0xB0; main 356:C takes
argv[1][0] + 0x50 back (no argument: returns 0).
- *Main* 356:C (`report_main_pc98`, `report_clear_flag_pc98`, `Report3.main /
  clear_flag`; run whole from 356:C with argc 2 on a stand-in disk, the screens stubbed and
  recorded in order, `verify_pc98_report3.py main`; fixtures `adv_newgame` "report_main"):
  - The code is argv[1]'s first byte (signed) + 0x50. The mission byte DS:0x8F = 0 and
    SAVEDATA.TMP is read (not 0: the box "temp file data error.", exit 1). userdisk.id
    must open (the port has no install disk: skipped, as TACTICSn's). DS:0x8370 = 0, DS:0x8C
    = 1, RMES is loaded again (778:A: RMESn.SLD with n = (DS:0x47DB − 1) / 7 + 1, the
    campaign mission word's part; the first load, before the save, has the static word 1:
    RMES1.SLD), DS:0x8C = 2.
  - The header's low byte not 1: 2 (One Shot) shows single.gcp for 0x80 / 0x83 (music 0xA)
    or gameover.gcp (0xB), a click, the result list, and exits 0x81 **without writing the
    save**; any other value writes it and exits 0x80.
  - Else the advance is checked (356:1AC5 without advance), msg = mission × 6. Cleared
    (0x80 / 0x83): on an HDD install (DS:0x5D50, the port's case) the clear flag, then the
    result byte DS:0x4793 + mission = the code; unless it is game over: music 0xA,
    single.gcp (missions 0–2) or M_CLR3.GCP (3), a click, the RMES lines 0x20 + msg and 0x21
    + msg (+2 for 0x83), a click, the result list (356:185A). Failed (0x82) unless game
    over: the result byte 0x82, music 0xB, m_fail.gcp, the lines + 4, the list. **Any other
    code shows nothing and goes on.**
  - Then the advance: the part's end (0x80) sets DS:0x8C = 3, music 9, the score screens
    (c74:3) and the ending (c3d:3 with 0), exit 0x81; game over (0x81) music 0xB,
    gameover.gcp, a click, exit 0x81; else kabe0.gcp, the pass below, the save written
    (not 0: "Data write error.", exit 1), exit 0x80. **0xE0 is never returned** (REPORT2's
    mission 6 returns it, below).
  - *The clear flag*: clearinf.bin (0x22 B: "CLEAR FLAG", flags, a CRC word big-endian;
    the saves' CRC) is read to DS:0x5FAA; missing, 356:1A6F writes the blank (DS:0x5FCC's
    template) and it is read again; a CRC not 0: the blank. The byte DS:0x5FB4 + the
    campaign mission word (unchecked) = 1, the file written back.
- *Parts 1 and 2* (REPORT.EXE, DGROUP 0x108F; REPORT2.EXE, 0x1091: `rules.set_report_part`,
  `Report3.part`; `verify_pc98_report3.py --part 1|2`, all suites (main 150 / 0, 200 / 0);
  fixtures "report_p"; planted bugs 19 / 20, the one missed Report3.addr3, the
  translation lookup's inverse, not under a fixture):
  **the same build as REPORT3 but for main** (356:C and its advance). The other 32 code
  segments are REPORT3's instruction for instruction, at shifted offsets; the data addresses
  move (`rules.REPORT_DS_SHIFTS` / `Report3.SHIFTS`: part 1 +18 from 0x5D50, +438 / +427 /
  +439 in the strings from 0x7F09, +440 from 0x8370; part 2 +6 from 0x7F15, −5 from 0x7F73,
  −4 from 0x8370); main's locals sit 2 lower (part 1) / 8 higher (part 2). Their strings,
  tables, roll colours and patterns are REPORT3's, byte for byte. Main's own rules:
  - **The advance.** REPORT2 356:1BBA: without advance 0 (no game over before the screens);
    with it mission 6 failed 0x81, mission 7 0x80 for 0x80 / 0x83 and 0x81 for any other
    code, mission 2 failed skips to 4, else + 1; the campaign word = mission + 7. REPORT
    356:1B14 is part 1's mission tree (it starts at 3): without advance 0x81 for 0x82 at
    missions 2, 5, 7; with it 3 → 1 (cleared) / 2 (failed); 1 → 4 if mission 3's result
    byte DS:0x4796 is 0x80, else 6, 5 if failed; 2 → 5 (failed: game over); 4, 6 → 7; 5, 7
    → the end (0x80; failed: game over); other missions stay. The word = the mission.
  - **The cleared picture** is M_CLR1.GCP / M_CLR2.GCP, its entry the byte DS:0x5DCD +
    mission less 1 (the table holds 0-7: the mission's entry − 1; 0 gives −1, the file).
  - REPORT: the clear flag's index is the mission byte (REPORT2 / 3: the campaign word);
    the game over (no fade first) adds below mission 7 one RMES line, 0x24 + msg, and a
    click (missions 2 and 5: 0x30, 0x42).
  - REPORT2: **the code 0x84** (the title's ViewEnding runs REPORT2 "4") reads clearinf.bin
    before the save (missing: the blank written, read again): a CRC not 0 exits 0x81, else
    music 9, the ending (1), 0x81. **Mission 6 cleared** clears the save's DS:0x479B bit 0,
    advances to 7, sets DS:0x47DF = (word − 1) % 7 + 1 and DS:0x47E1 = 0, writes the save
    and exits **0xE0** (CONTROL: TACTICS2 again, no briefing) with no screen. Cleared
    otherwise: the list only below mission 7; failed: the screens only below mission 6.
    After the advance, the end (0x80) — **or the PC-98 key status byte 0:0538 exactly 8
    (GRPH held, none of SHIFT / CAPS / KANA / CTRL)**, whatever the advance gave — shows
    (the end only: music 9, the score screens) the ending with k = 1 (ad_end 0-4: "The
    end.") and exits 0x81, the save not written; DS:0x8C is not set to 3. The port reads
    GRPH as Alt alone when the report starts (the original reads it after the result
    screens' click; the port's main runs before its screens are drawn).
- *The result cards* 356:1B1C(n, list) (`report_cards_pc98`, `Report3.cards`; emulated
  with its calls recorded, `verify_pc98_report3.py cards` 2000 / 0; fixtures
  "report_cards"; drawn by DebriefView "adv_cards"):
  - **Only n == 0 shows nothing** (a negative n fades and draws kabe0.gcp, no card). Fade
    0, kabe0.gcp at (0, 0), fade 100. x = (0xB8 / n) / 8 × 8 + 8, y = 0x88 / n + 8; each
    card steps x by ((0x270 − 2(x − 8) − 0x100) / max(n − 1, 1)) / 8 × 8 and y by
    (0x180 − 2y − 0x70) / max(n − 1, 1) (C division): the cards overlap, each new one over
    the last one's lower rows.
  - A card for list byte u (the unit U = DS:0x6E5 + 0x37u, its crew C = DS:0x186 + 16 ×
    (signed) U+0xB): a framed window 0x1D × 6 of 16 px at (x, y), cleared; face.ask entry
    (signed) C+1 at (x + 8, y + 8); an unframed 0x10 × 5 window (12 px font) at (x + 0x70,
    y + 0x10): "%s\n  %s\n" given and family names (DS:0x56A2 / 0x56EE by (signed) C+0);
    at (8, 2) C+6 bit 0 "%aEF行方不明", else bit 1 "%a4F  負傷  ", else U+0xD ≠ 0 "  帰還   "
    else "  救出   "; at (0, 3) "%a7F" and the machine (DS:0x597A by (signed) U+0xC); at
    (8, 4) U+0xD ≠ 0 and U+0 bit 0 clear: "  帰還" if C+6 bits 0–1 are clear else
    "%aEF行方不明", else "%a4F  破壊"; a click.
  - Both windows are filled with DS:0x5D51's pattern (rows 0 6 0 6… / 6 0 6 0…, kabe0's
    colours). A crew byte U+0xB of 0x80–0xE7 puts C at DS:0xF986–0xFFF6 (0xE0–0xE7 the
    stack's top: undefined); a listed unit's crew byte is its own number.
  - *The windows* (60F:97A(frame, x, y, cols, rows, line px, font)): Plus Dash's
    ui_window_create record (code 0x70 | font << 2 | 1; +0x12 the fill pattern, DS:0x5D59's
    zeros by default); a frame prints from +8 px and draws the frame at its first print,
    an unframed one fills itself with its pattern (e59:18E).
  - *The pictures* (8FC:9(name, index, x, y, …)): a .gcp name with index −1 is the file,
    another index that entry of the same name's .pck (M_CLR3.GCP 2: M_CLR3.PCK's only
    picture, mission 3's "CAMPAIGN COMPLETE."); a .ask name its .pck's sprite (FACE.PCK,
    96 × 96, drawn in kabe0's palette).
  - *The RMES lines* after the mission's picture go to the text layer over the picture
    dimmed to 50 (ESC* clears only that layer): RMESn ids 0x20 + 6 × mission + 0 / 2 / 4
    (part 3: 0x26–0x36) and the next one (empty in part 3), as written (7 CRs, a 5-space
    full-width indent).
- *The unlock lists* (main 0x51C / 0x6E9 / 0xA31 / 0xC34, after the pass's state changes in
  `report_next_pc98`; rows `report_rows_pc98`, `Report3.rows`; compared inside the emulated
  pass, `verify_pc98_report3.py next` / `main` 300 / 0 each with the record tables and crews'
  columns drawn; fixtures "report_rows", 14 / 14 planted bugs; drawn by DebriefView
  "adv_list"). On kabe0.gcp (fade 0 at the pass's start), each list that has entries: fade
  100, its title 60F:60F (a framed window of the text's length at ((0x50 − (len + 2)) / 2 ×
  8, 0xAA), 12 px font, DS:0x5D51's pattern, a click), a framed header window (60F:97A(1, x,
  y, columns, rows, 16, 1)) and 60F:A89's list at (x, 0x80), the same columns, looping until
  −2. Machines 次のミッションより次の兵器が使用可能です at (0x98, 0x60) 0x2C × 1; launchers
  (…武器…) (0x20, 0x60) 0x47 × 1; rounds (…装備…) (0xB0, 0x60) 0x2C × 1; crews (…隊員が編成
  可能です) (0x78, 0x50) 0x2F × 2. **These titles, headers and words are Pd2.exe's byte for
  byte** (its debrief's lists, 0x519728 on), so the port uses their translations.
  - Rows: machines "%-17s%4d %4d %4d %2d:%1d  %4d0%%" (name, +4 .. +8, +0x18); launchers
    REPORT3's own (not Plus Dash's: "DRMS"[(+8 >> 2) & 7] and (+8 >> 5) & 7 for the type, ○ /
    × by +9 bit 0) with the launcher's first round (signed +0xA, not checked: −1 reads the
    record before the table); rounds "%-14s  %2s%5d%5d%4d:%1d %3d:%2d"; crews BRIEF3's roster
    row without the machine ("%-14s %s %s%s %2d " + four "%2X " ("%2d " below 0) + 有 / 無 ×
    4), the name strcpy'd as "given family".
  - **The rows share one block** (60F:24 of n × (2 + size): the pointers, then n rows of 0x2D
    / 0x48 / 0x2B / 0x38 bytes). A row as long as its size runs into the next: its NUL is
    overwritten and it reads as its first size bytes and the next row (and so on). **Every
    launcher row of the game's data is 72 bytes or more**, so each one carries the next ones;
    the list prints a row through 792:0 with "%NNs" of its columns (A89 builds the format
    from DS:0x83F0 "%01s"), which cuts it at 0x47 columns: nothing shows (kept). The last
    row's tail goes past the block (heap after it; play's values keep the other kinds inside).
  - A row is 792:0's %s argument: its %aHH (the crews' colour) take effect, other '%' print.
  - The pass's crews list also sets each listed crew's unit +0xB to its number and +0x36 to 0.
- *The pass's boxes* (after the lists, on kabe0): the note 解除できましぇーん (DS:0x825B, a
  crew the drop could not release) through 60F:5E8, which shows 60F:60F(text, 1) (%a4F
  first) once graphics are up (532:1A1) and prints in text mode (60F:6C0) before; the return
  messages 0x8274 (負傷中の%sが全快、原隊へ復帰しました) / 0x8299 (行方不明になっていた%sが救出さ
  れ、原隊へ復帰しました) formatted by 792:0 with "given family" and shown by 60F:60F(text, 0).
  All three are Pd2.exe's (0x517560, its debrief's 0x519A5C / 0x519A84). DebriefView
  "adv_box".
- *The save's name* is read from DS:0x5D92 ("SAVEDATA.TMP") at main's read (0xBF) and its
  write (0x17A0). A group drop on a crew whose +5 is past the 12 groups (b71:2C1 on a record
  past the table: only with a damaged save) shifts the bytes up to there, and the game saves
  under the name the shift left ("AVEDATA.TMP" in a drawn case): the model reads the name the
  same way.
- *The score screens* c74:3 (main's score(), after the pass; `report_score_pc98`,
  `Report3.score`; `verify_pc98_report3.py score` 300 / 0 with the formatter 792:0, sprintf,
  the long math and the record helpers run as they are): fade 0 and score_g.gcp (its palette
  the screen's), then for each crew i 0–63 (C = DS:0x186 + 16i) with C+4 at most the signed
  word DS:0x47DB and C+2 = 0:
  - fade 0; the five fields filled in colour 0xB (e17:E: (0xF8, 0x68)–(0x24F, 0x80),
    (0x100, 0xCE)–(0x207, 0xFF), (0xF8, 0x10C)–(0x23F, 0x126), (0xF8, 0x134)–(0x23F, 0x14C),
    (0xF8, 0x159)–(0x23F, 0x17A), corners in); chara.ask and score_n.ask entry (signed) C+1
    at (0x50, 0x76) and (0xF8, 0x68) (sprites drawn whole, no see-through colour); fade 100.
  - Eight windows (60F:97A flags 0, font 1, filled with DS:0x8986's pattern: solid colour
    0xB), one text each from 792:0 (BRIEFn's formatter, `fmt_1161`, same code): the ratings
    C+0xA (0x190, 0x80), +0xB (0x190, 0x90), +0xD (0x238, 0x80), +0xC (0x238, 0x90), 2 × 1
    cells of 16 px, "%2x" of the signed byte (" 0" by "%2d" for 0); the shots, hits and the
    four kills' sum at x 0x118 / 0x160 / 0x1B0, y 0xB0, 5 × 1 of 12 px, "%5l"; the hit rate
    at (0x210, 0xB0), 7 × 1 of 12 px: hits × 10000 / shots in 32 bits (0 with no shot),
    sprintf "%3ld" of rate / 100 and "%02ld" of the rest, then "%3s.%2s%%" (past 999.99 %
    only the first 3 digits).
  - The combat record is (signed) C+0xF's 13 B at DS:0x58B (bc1:5CB–62E the kills by kind,
    bytes; 68D / 6EC the shots and hits, words); a negative index gives zeros.
  - The kills' marks (score_p.ask; `score_marks_pc98`): each count splits into 100s / 50s /
    10s / 5s / ones. Row 0 from x 0x100: 100s entry 0, 50s 1, 10s 2 (0x20 on, y 0xD6), 5s 3
    and ones 4 (0x18 on, y 0xD9; from 3 ones on alternating y 0xCE / 0xE8, moving on after
    each lower one). Rows 1–3 from x 0xF8 (100s entry e = 5 / 0xD / 0x15 at y 0x110 / 0x137
    / 0x160): 100s e and 50s e + 1 (0x40 on), one 10s picture e + 6 − tens, the 5s e + 6
    (0x28 on) at y + 3 / + 4 / + 3, the ones e + 7: up to 2 after 8 px, 0x30 on at the 5s'
    y; from 3 on alternating (0x10C / 0x119, 0x134 / 0x141, 0x159 / 0x16A), 0x28 on after
    each lower one. Pd2.exe 0x468490 has the same rows (Plus Dash's score cards now use
    `Report3.score_marks`: rows 2–3 had row 1's offsets).
  - A click; the next crew.
  - **Original bug, copied**: "%3ld" goes into 4 bytes at bp−0xE, so from a rate of 1000 %
    on (one shot counts once and every unit an area shot hits counts a hit: an area shot
    hitting 10+ units) its 5th byte on runs into the "chara.ask" copy at bp−0xA. Every later
    crew's face name is then "" / "5" / "56" / "567": neither .ask nor .gcp, 8FC:9 draws
    nothing and the last face drawn stays.
  - The eight windows a crew are never freed (60F:24, 26 B each in the near heap from
    DS:0xB49A to 0x200 below the stack, about 18 KB). The game's 27 player crews take 5.6
    KB; past about 55 passing crews (not in play) 60F:24 would print "memory empty" and
    exit 1.
- *The ending* c3d:3(k) (main's ending(0) at the part's end, after the score screens;
  `report_ending_pc98`, `Report3.ending`; `verify_pc98_report3.py ending` k 0 / 1 / 2 /
  0xFFFF: 0 bad): fade 0 and the graphic planes cleared (d4f:1C7); apd_stf0, apd_stf1,
  apd_stf2, apd_stf3.gcp, each faded in (532:9A: steps of 5 a vsync), held 0xF0 vsyncs
  (60F:909(0xF0, 0): no skip), faded out and cleared; then DS:0x88A4's 16 colours (532:F
  at brightness 0; colours 0-3 black, 6, 10, 15 grey levels), fade 100 and the staff roll:
  S_ROLL.ASK (579:0: its LZSS stream after the 4-byte size, 0x22 bytes of plane B then 0x22
  of R a line, 272 px wide, 1600 lines) moves up one line a vsync (c3d:342 shifts planes B
  and R up 80 bytes), the stream's next line written at byte column 0x17 (x 0xB8) of the
  bottom line, 0x608 times (its last 56 lines never show); fade 0, ad_end.pck entry 5
  ("Please try the next campaign."), fade 100, 0xF0 vsyncs, a click, fade 200 (white: a
  level above 100 moves each colour c to c + (15 − c) × (level − 100) / 100) and a clear.
  k ≠ 0 would put ad_end entries 0 / 1 / 2 after apd_stf1 / 2 / 3, 3 after the roll and 4
  ("The end.") last, but c3d:3's one caller passes 0, so part 3 ends on "next campaign".
- *The save* a09:561 / a09:375 is 154B:566 / 37A with the image at **DS:0x8A** (BRIEFn's
  less 0x92, as MAKEINIT's): `verify_pc98_report3.py saves` 1000 cases 0 bad, every read
  code met.
- *The advance* 356:1AC5(code, advance) (`report_advance_pc98`, `Report3.advance`; 5000
  cases 0 bad, 7 of 8 planted bugs caught, the eighth, the code's 16-bit mask, unseen):
  the image's mission byte (+5: DS:0x8F, BRIEFn 0x121) at 2 or more with code 0x82 (failed)
  gives 0x81, game over. Main first calls it without advance, as a check. With advance the
  byte goes up by one (a byte: 0xFF wraps); from 3 it returns 0x80, the part's end (the
  score screens and the ending), else the campaign word (+0x4751: DS:0x47DB, BRIEFn 0x486D)
  becomes the new number + 0xE, and 0. **A failed first mission still goes on to the
  second.**
- *The result list and the missing / wounded counters* 356:185A (`report_counters_pc98`,
  `Report3.counters`; 2000 cases 0 bad, 10 of 10 planted bugs caught). Crew i < 64
  (DS:0x186 + 16 i) is listed when its +4 is at most the signed word DS:0x47DF (the
  mission within the part), its +2 is 0 and bit 2 of the first byte of the **unit record
  with the crew's number** (DS:0x6E5 + 0x37 i) is set. A listed crew missing (+6 bit 0)
  gets the counter +7 = 1 if it is crew 1 or 0x16, a wounded one (bit 1) = 1 if crew 0 or
  0x16; any other missing or wounded crew gets random(2) + 1. The generator ea7:C is
  TACTICSn's (R17) on the saved word DS:0x47DD. The list goes to the result screen 356:1B1C.
- *The pass to the next mission* main 0x46B–0x173E (`report_next_pc98`, `report_drop_pc98`,
  `Report3.next_mission / drop`; run from 0x46B on REPORT3's whole data segment with the
  windows stubbed, `verify_pc98_report3.py next` 400 + 300 cases 0 bad, 83 of them the hang;
  fixtures `adv_newgame` "report_next"; 20 of 21 planted bugs caught, the 21st (the rounds'
  minimum read unsigned) unseen: no round's minimum reaches 0x80). It works on REPORT3's
  data segment, not only the image: its record tables (machines DS:0x4842, launchers
  0x4C22, rounds 0x5282), Borland's rand (DS:0x90F8, 1 at the start: srand is never called)
  and a scratch DS:0x92CA. L = (DS:0x47DB − 1) % 7 + 1 (C) goes to DS:0x47DF.
  1. *Unlocks*: every machine's stock DS:0xA6 + i is raised to its +0x1D (launchers DS:0xC6,
     +0xF; rounds DS:0x126, +9), listed when +0x1C is 0 and +0x1E is L (launchers +0xE /
     +0x10, rounds +8 / +0xA); crews with +4 = L and +2 = 0 are listed, their unit's +0xB =
     the crew, +0x36 = 0. Each list shows when not empty.
  2. *Groups 0–11 are emptied*: while a group's +5 is not 0, every slot not 0xFF is dropped
     (b71:2C1, TACTICSn's drop: crews up to 0x1B found by the crew number go back to the
     free list, units above 0x1B by the unit, given back only while the image's DS:0x8C is
     0) and its unit loses bit 2. **A group whose count lists a member the drop cannot find
     never empties: the original hangs (P18).**
  3. *Crews out*: each crew with +4 ≤ L (L recomputed from DS:0x47DB for every crew) and +2
     ≤ 2 still naming a group (+5, taken unchecked: up to 0xFE, past the 64 records) is
     dropped from it; not found with +2 = 0: the box 解除できましぇーん (a crew step 2 did not
     give back, its unit's +0xB naming another crew or a unit above 0x1B). The free
     list's count is not bounded: **a give-back past DS:0x4754 + 0x8A writes over the
     image's own words** (DS:0x47DB on: kept).
  4. *Returns*: the missing or wounded crews (+7 not 0xFF) count +7 down; at 0, or **crews 0,
     1 and 0x12 at once**, the message 負傷中の%sが全快、原隊へ復帰しました (bit 1) or 行方不明になって
     いた%sが救出され、原隊へ復帰しました ("%s %s" of crew +0's names), bits 0–1 of +6 cleared and
     the unit's weapon and ammo ids 0xFF.
  5. *Units reset* (crews with +4 ≤ DS:0x47DF, +2 = 0): byte 0 loses bits 3–6, +1 = 0, +2 &=
     0xF0. With bit 0 or 1 left: every id 0xFF, both bits cleared, the machine +0xC = 0xFF.
     Else the weapons lose +0x10's bits 4–5; for each ammo slot j fed by a weapon (the first
     k whose nibble is j) **slot k, the weapon's number, is refilled from its own round**
     (the original's slip, kept: slot j keeps its count); then each weapon's magazine (its
     nibble's slot, read past the 12 into the next unit too) moves to slot 6 + k, slots 0–5
     emptied.
  6. *Stock top-up* of the machines, launchers and rounds open by DS:0x47DF (+0x1C / +0xE /
     +8 = 0, +0x1E / +0x10 / +0xA ≤ it): with n the stock plus the units holding it (crews
     with +4 ≤ DS:0x47DF, +2 ≤ 2; 255 at most) and m the minimum (+0x1D / +0xF / +9, the
     rounds' signed), m above n adds m, else rand() × m / 0x8000 + 1, at most 255 − stock;
     then a count above 3 m gives the excess back.
  7. Units 0–0xFD with a machine and bit 0 lose their ids and machine; DS:0x47E1 = 0, the
     image's header word = 1.

### 6.4 Advanced's battle start (PC‑98: `TACTICSn` 1476:0)

TACTICS3's main calls the battle 1476:0 (its code segment's frame is 1420:560, whose
helpers it calls near). It is Plus Dash's mission_loop (0x436690), step for step, with these
differences (`rules.tactics_debug_pc98`, `tactics_map_load_pc98`, `battle_start_pc98`,
`turn_start_pc98`; emulated from 1476:0 to the turn loop's first date window,
`verify_pc98_p3.py start`, 300 cases: 242 agree, 0 differ, 58 skipped (a short `tac_sys.bin` read keeps a stack word, not drawn); GDScript `Turn.tactics_debug / map_load_pc98 /
battle_start_pc98 / turn_start_pc98`, fixtures `adv_start` 200, 7 of 8 planted bugs caught,
the eighth unreachable):
- *The debug word* DS:0x9ABF: `tac_sys.bin`'s first word & 0xE111 (no file: 0), | 8 if the
  half-width kana file "ｼﾙﾊﾞｰﾅｲﾂ" opens (part 1's strike event, "The strike event"), | 0x800 if "お店" opens. Plus Dash's bits 1 (easy),
  5 and 7 (the whole map seen) are masked out: **the PC-98 battle never has them**. The port
  reads the three on its disk user://adv (`battle._adv_debug_files`): `TAC_SYS.BIN`, and the
  files named by DS:0x61FE (half-width kana) and DS:0x8829 (お店, SJIS 82 A8 93 58). A
  `TAC_SYS.BIN` shorter than 2 bytes leaves fread's local as it was (stack, 5.23): the engine
  takes the missing bytes as 0. Each file is closed again (0:23B1), so the third fopen's
  pointer, kept in SI for the AI turn, is the first free stream of Turbo C's table DS:0x96B0
  (16 B a FILE, slots 0–4 the standard streams): **DS:0x9700 with お店**, 0 without (assuming
  no stream is left open before 1476:0: TACTICS' start before it is not read for this).
- *The map load* (ovseg 2 0x134): the chunk k = (DS:0x488F − 1) / 7 · 7 + DS:0x143 picks
  MISSON?D.PCK's chunks through five 19-byte tables (C 0x8929, P 0x893C, M and H 0x894F,
  S 0x8962). S's 0x3D0 bytes are copied over the terrain record, M is the tiles, H the
  heights. The occupancy is a new zeroed block. **The flags layer is a new heap block with
  every bit but bit 5 cleared**: bit 5 is whatever the heap held (OS-dependent, logged in
  notes/undefined-pass.md; the engine takes 0). For part 3 the tables pick the import's
  mission chunk DS:0x143 − 1 (checked for its three missions), which the port loads.
- *The start* (DS:0x4895 = 0): start_units (units 0-253), the turn hook's stage 2, the
  flight window closed if DS:0x8FEE is 1, the end code DS:0x48F3 (block +0xF2) ends it, else
  the occupancy, the redo hook, the mission window, the player's upkeep (all 255 units, the
  max AP as a byte) and AP (0-253), then the turn start.
- *The turn start* (1476:172, every turn): **the EMP countdown first** (ovseg 2 0x2A53,
  Plus Dash has none), smoke, spotted flags (0-253), side 3's view and recon; **the turn
  window (MES 0x1FE) comes during side 3's recon** (Plus Dash: after the player's), then the
  AI's memory of spotted DoLLS, the player's view and recon, the airdrop, side 0's strikes
  and marks, the reinforcements, the sensors, the timed explosives, the reacted flags
  (0-253).
- *Units 0-253:* the aircraft part of the spotting (7E4:2B1C, both the recon's and the
  sensors') stops at unit 253 where Plus Dash's runs all 255 (`rules._spot_units`).
- *The sensor list* (DS:0x475E, 0xA3 bytes) is scanned for 42 entries: the 42nd is the
  block's +1 .. +4, read and (by the turn start's tick 7E4:3301) written as a sensor.
- *Unit −1* (the sensors' searcher: the combat-record bytes before the unit table) reads its
  recon range through TACTICS' own tables (4F0:55C / 59D, slots 4F0:3C0 / 42D): machines at
  DS:0x48F6 (31 B), launchers 0x4CD6 (17 B), **rounds 0x5336 of 11 bytes**, one after
  another, and past the rounds TACTICS' own data (`rules._pc98_table_byte`). Its ids are any
  byte, so the PC-98 reads differ from Plus Dash's. A sensor whose round id is past the
  table reads its range the same way (7E4:322E). These reads take **the PC-98 records as
  they are** (`w.pc98_raw`), not the converted ones the battle rules read
  (`rules.pc98_launcher_rec` / `pc98_ammo_rec`: Plus Dash's places for the AP cost, kind,
  blast, magazine flag, warhead and reload AP); a negative round id lands in the launchers'
  raw bytes 8–9, where the two differ. The port's TACTICS world converts the records and
  keeps the raw ones (`Brief3.world_from_tactics`).
- *The airborne searcher's climb* (10B2:E4, the height + 6 during the aircraft check) is
  written only if it is at most 0x80: higher hexes give no climb. An off-grid searcher's
  write lands outside the layer and is put back after the check, which reads only the layer.
- *The random state* is DS:0x4891, the block's +0x90: TACTICS rolls on from the save's
  state.
- *p3m1's turn script* reads a stale stack word; at the start's call it is 0xFD (start_units'
  last unit, read in the emulator: `TACTICS_START_STACK`).
- The resume (DS:0x4895 set): below, the battle's saves. Not ported yet: the windows
  (mission, turn, date).

**The turn loop** (1476:233 = 1420:793, `rules.battle_turns_pc98`, `Turn.battle_turns_pc98`;
the whole battle `battle_pc98`). Each turn: the date window (1420:41E), the redraw; the
first player unit 0–253 on the map and active (1420:4AF, the map scrolls to it). With none
and neither button word of 11E3:1AF held, one beep (115C:19A) and the player's turn is
skipped (code 0); else three beeps, MES 0x1E1's line and the player's turn (ovseg 1 0x913).
Its code:
- **0xC0** ends the battle at once (no cleanup);
- **0x82** runs the mission's over hook (DS:0xCA table), then ends with DS:0x48F3;
- **0x99** ends with 0x82; any other non-zero code ends with itself;
- **0** goes on: with DS:0x5E16 set (the game runs from a hard disk: 115C:142 at the start,
  the drive's type byte from INT DCh) the **autosave** `PD2REC_?.bin` (DS:0x8806, the 7th
  letter 'A' + (part − 1) / 7: 'C' for part 3) through the save writer F4E:36B, then the
  battle state ovseg 2 0x14F7(−1, 0); side 0's support fire (ovseg 22 0x1666); the turn hook
  (stage 1); the flight check (1420:4FD: with DS:0x8FEE = 1 the flight window closes, the unit
  panel deselects (DS:0x8E7D = −1), the mission and date windows come back); DS:0x48F3 ends.
  Then the player's spotted flags, view and recon; with DS:0x9AC1 = 3 the computer's upkeep
  and AP, its view and recon, the redraw, side 3's strikes (ovseg 22 0x2266), the AI's memory
  forgets (7E4:3775), the reacted flags, **the AI turn** (ovseg 11 0x6115), side 3's support;
  with DS:0x9AC1 = 0 the player's upkeep and AP; the turn hook (stage 0), the flight check,
  DS:0x48F3 ends; else the next turn start (1476:172) and round again.

**The end** (1476:3E8) for any code but 0xC0: units 0–253 leave the map (1420:339: +4 bits
4–5, +0 bits 5–6, +2 bits 4–7 cleared, +0x34 = 0xFF, +6 = 0, +9 / +0xA = 0xFF), the 15 timed
explosives and the **42 sensor entries** zeroed — the last five bytes are the block's +0..+4
(the free-pilot count and the list's start: play safe **P14** keeps them); then units 0–39
whose machine has +0x1C set (TACTICS' table) are marked destroyed (1420:BFF). The frees
(ovseg 2 0x305 / 0x826) and the code returned. Emulated (`verify_pc98_p3 loop`: the whole
battle from the entry to the return, the player's turns scripted (their codes, the flight
and selection words, +0 bits 5–6 set for the cleanup), the AI turn and support logged; 300
cases: 244 agree, 0 differ, 56 skipped as for the start). GDScript `Turn.battle_pc98`,
fixtures `adv_start` (a quarter of the cases run the loop).
- *The AI's memory forget* (7E4:3775) clears only x and y of an entry: **the third byte is
  kept** (Plus Dash clears all three).
- *p3m1's stale stack word* by stage: 2 → 0xFD, 1 → 0x94A, 0 → 0xE800 (read in the
  emulator, `TACTICS_TURN_STACK`).
- Not compared with Plus Dash yet: the AI turn (ovseg 11 0x6115) and support fire (ovseg 22
  0x1666); the player's turn (ovseg 1 0x913) is the port's battle UI, not ported for PC-98.

**The battle's saves** (TACTICS3 ovseg 2 0x14F7 / 0x165E, F4E; `rules.battle_state_pc98`,
`tactics_menu_pc98`, `battle_resume_pc98`, `tactics_image_put` / `get`; GDScript
`Brief3.battle_state_pc98` / `tactics_menu_pc98`, `Turn.battle_resume_pc98`).
- *F4E is BRIEFn's 154B* (save 2, load 91, picker 183, list 7FD, question BF1, writer 36B,
  reader 555): the same code on the image at DS:0x13E, every offset 0x22 higher (DS:0x159,
  0x140, 0x143 / 0x144, 0x488F, 0x4895, 0x5E16), the mission names DS:0x5E60 by DS:0x143,
  the list in the menu's window 5AC:A61, and the load's reload 7C9:1 (BRIEF 1145:7). The
  model runs BRIEFn's on the data segment shifted by 0x22.
- *The state file* (0x14F7(slot, mode)): `KEMURInn.dat` (DS:0x8975), byte 6 '1' + (DS:0x488F
  − 1) / 7 and byte 7 '@' + slot — slot −1 (the autosave) 'A' + … and '0' (`KEMURIC0.dat`
  in part 3). DASH's pack whatever the part (0x10EB / 0x11E6 / 0x13FA / 0x1239: the F
  layer's pairs, the AI's memory (the far segment's 0x78 B), bit 7 of every F byte: 0xD20
  B). The write (5AC:40F: on a floppy, DS:0x5E16 = 0, to drive A:, else the name's drive;
  the directory dropped): no file, the note "KEMURI open error"; fewer than 0xD20 B written,
  "KEMURI write error" (the bytes stay). The read: no file "KEMURI open error", short
  "KEMURI read error", printed with puts (the text screen); nothing unpacked.
- *The system menu* (0x165E; Plus Dash 0x4847C0): the same eight entries (labels DS:0x8982:
  ＳＡＶＥ, ＬＯＡＤ, アニメ, ローダー, HP・AP, 範囲内表, 命中率, 地雷; a ninth, 勝利！！, is
  not shown).
  - **SAVE:** F4E:2, then the state file for slot s − 1 (its result unchecked; F4E:2 gives
    the question's answer when it is not 1, but the yes / no box 5AC:492 answers only 0
    or 1, so a "no" writes nothing). The
    writer leaves the header word and the CRC (the block's +0xF3..+0xF4) in the image. No
    MEMBER file (Plus Dash writes MEMBERnn.DAT).
  - **LOAD:** F4E:91. A save whose DS:0x140 (the mode: 編成 or in a battle) differs from the
    battle's sets DS:0x48F3 = 0xC0 and returns it: **the battle ends at once** and TACTICS
    hands the loaded image back to BRIEF. Else the music stops, the unit panel resets, the
    layers are freed and the map loaded again (0x134; a failure returns at once), the state
    file read — **unchecked: a missing KEMURI file prints an error and the battle goes on
    with the map's fresh layers** (Plus Dash ends the game) —, the redo hook (DS:0xEA), the
    occupancy, the strike marks, the mission and date windows, the music (DS:0x879C by
    (DS:0x488F − 1) / 7; the fourth when that is 1 and the mission is 7), the view on the
    first unit 0–253 of side 0. Plus Dash also reads MEMBERnn.DAT and runs the load and
    start scripts. DS:0x4895 stays slot + 1.
  - **2–7:** the debug word's bits 0x10, 0x100, 0x1000, 0x2000, 0x4000, 0x8000 with Plus
    Dash's questions and answers (2–4 flip on 1, 5–7 on any answer but 0); no redraw.
  - At the end, a debug word that changed is written to `tac_sys.bin` (& 0xE111: the
    HP・AP bit 0x1000 is not kept).
- *The resume* (1476:0 with DS:0x4895 = slot + 1, after the map load): the state file read
  (unchecked) in place of start_units, the turn hook's stage 2 and the flight window's
  close; the end code (zeroed at the entry, so never set); the occupancy, the redo hook,
  the mission window; DS:0x4895 = 0, the strike marks, and the turn loop at once — no
  upkeep, AP nor turn start, as in Plus Dash.
- *The autosave* (the turn loop, on a hard disk): F4E:36B writes `PD2RECC0.bin`, then the
  state file `KEMURIC0.dat`. Neither appears in the save list (`PD2REC3?.BIN`).
- Emulated: `verify_pc98_p3 menu` (0x165E whole with F4E, 0x14F7, the occupancy, strike
  marks and the unit search real, the DOS calls on a stand-in disk with write faults; 300
  cases: 288 agree, 0 differ, 12 skipped — a list pick past its rows, or a short save first
  in the list, whose bytes come from the stack; a third of the later cases call 0x14F7
  alone, the autosave's slot −1 among them: 98 agree, 0 differ); the resume in
  `verify_pc98_p3 loop` (a third of the cases; 300 cases: 252 agree, 0 differ, 48 skipped,
  72 resumes). Fixtures `adv_start` "menu" (the menu and
  0x14F7 alone) and the loop's resume cases: 13 of 15 planted bugs caught (the music's
  fourth piece needs mission 7, the block's mirror a load that changes it).

**The map's unit cells** (TACTICS3 res CAE:33A / CAE:4; `rules.unit_cell_pc98` /
`unit_sprite_pc98`, `Turn.unit_cell_pc98` / `unit_sprite_pc98`; emulated `verify_pc98_p3
cell` 800 / 0 and `sprite` 780 / 0 (no EMS); fixtures `adv_start` "unit_cell"; planted bugs 11 / 11
in the ports; drawn by `battle._draw_unit_pc98`, probe `tests/adv_map_shot.gd`). The hex
(CAE's cell draw) is Plus Dash's 48 × 36 cell at the same origin: VRAM row (y − view y) ×
0xB40, column (x − view x) × 6 bytes, odd rows 3 bytes (24 px) further. CAE:33A(cell, u) is
part 1's C5F:7A9 (`status_line_pc98`, above) with the sprite: **nothing** for a computer's
unit (+0x36 ≥ 3) not spotted unless debug 0x40; else the sprite at (8, 4), the damage at (8,
8), and for the player's side the AP at (8, 28) and the marks at (32, 28) (CAE:C76's digits
unsigned; debug 0x1000 the large ones). Its bitmaps are Pd2.exe's byte for byte (digits
DS:0x8424, large 0x83DE, marks 0x8456, the hex mark 0x845B, the mine / strike marks 0x857B).
*The sprite* CAE:4(u): the set is the machine record's +0x1A, the frame **(+4 >> 6) & 7**
(Plus Dash: +5 & 7); MUNIT.PCK's entry below 8, TUNIT.PCK's (s − 8) below 0x19, else
HUNIT.SLD's 0xC00-byte block s − 0x19 (as Plus Dash DASH; PD2 changes at 0x18); a set is six
0x200-byte frames (32 × 32: a mask plane, cleared to colour 0 through the GRCG, then planes
for bits 0-2), so frames 6 and 7 read past it (undefined; the port draws none). The packs
are read once a set changes (DS:0xAD08 / 0xAD0A); with EMS (DS:0x5E57) they are copied there
first and read back the same. With debug bit 1, EMS of 0x6D pages or more and the crew's +2
= 0 the crew's KUNIT picture (0x280 B) is drawn instead (1267:8D8): not ported (no EMS in the
port). The colours are HEX_G.GCP's 16 (the import's adv<n>/units.json). The files are the
same as Plus Dash's but for one TUNIT entry.

**The player's turn** (TACTICS3 ovseg 1 0x913, from the turn loop after MES 0x1E1 "user
turn starts"; `rules.player_turn_pc98`, `Turn.player_turn_pc98`). A loop over the battle
screen's commands, each from res 7E4:4D8 (the screen's hit areas: map, scroll strips and
buttons; it scrolls the view itself and turns a map click into a hex). Its jump table
(0xBA8) knows 13 of the codes −2 … 0x1E; the others do nothing. After every command res
5AC:7D9 runs, then the next one is read.
- −2: a unit picked (ovseg 10 0x0, MES 0x1C1's panel); in play (ovseg 2 0x928) and of
  side 0 (res 7E4:15F0): its command session (ovseg 1 0x38B(u, 0)).
- 9: the unit on the clicked hex (res 10B2:49: the occupancy byte − 1, no bounds); of side
  0: its command session. **No in‑play test** here, unlike −2.
- 0xD: the unit list (ovseg 1 0x344, below); 0xE: ovseg 6 0x1544. These four return 0 when
  the end code (DS:0x48F3, the block's +0xF2) is set after them; no other command looks.
- 0xF: ovseg 18 0x186, then res 144E:21D. 0x12: ovseg 7 0x2235 (search / conceal all, below). 0x14: the operation's
  briefing (WMES 0x1A2, through 3E0:3) in ovseg 18 0xDFC's message window (`message_window_pc98`,
  emulated: `verify_pc98_p3 msgwin` 500 / 0; fixtures `adv_start` "msg_window"; planted bugs
  3 / 3). 0xDFC(text, 0), no choices: a framed window 5AC:954(1, x, 0x90, 40, 5, 0x10, 1),
  x = (0x50 − 42) / 2 × 8 = 0x98 (with choices 40 + their width + 4 in place of 42, and
  5AC:A61's list beside it), filled with DS:0x5E17's pattern; the text printed (45D:D), then
  "@" (DS:0x913B: the printer's click) unless the text's last character is a one-byte '@'
  (a Shift-JIS pair ending in 0x40 does not count), closed (45D:62D); it returns −2. Plus
  Dash's 0x4DD390 is the same window with 12 px lines.
- 0x10 / 0x11 / 0x13: a yes / no box (5AC:492) on WMES 0x1DE "withdraw from the
  battlefield", 0x1DF "quit the game" (default no) and 0x1E0 "end the turn" (default yes);
  yes returns 0x82, 0x81 and 0 (the turn's end).
- 0x15: the system menu (ovseg 2 0x165E, "The battle's saves"); a code other than 0 is
  returned.
- 0x1D: a unit picked, in play: of side 0 ovseg 7 0x1FF7(u, 0), then the view to (0, 0)
  (res CAE:678); otherwise its information window (ovseg 10 0x957, WMES 0x1E2: AP, the
  attack and defence corrections, the skills). 0x1E: the information window for a unit of
  side 0 only.
- *The unit list* (ovseg 1 0x0): units 0–39 in play of side 0, sorted by AP (+0xE, signed,
  highest first: for each place every later unit with more AP is swapped in, so equal AP
  keep no fixed order), one WMES 0x1BC line each in a list window (5AC:A61 at (0x30,
  0x14), 0x36 columns); none: the view to (0, 0) and no unit. A right click gives none.
  *The lines* (`rules.unit_list_rows_pc98`, `Turn.unit_list_rows_pc98`; emulated with the
  formatter real, `verify_pc98_p3 unitrows` 279 / 0; fixtures `adv_start` "unit_rows";
  planted bugs 9 / 9):
  "%b%12s %8s DP:%b%3d %bAP:%3d %b%5s %b%5s %b%5s%a70" through 3E0:3, **BRIEFn's
  formatter 1161:8 instruction for instruction** (`fmt_1161`: %s left-justified and cut
  at its width), with 0x70, **the machine's code first** (the name table's 320 + machine
  +0xC, signed: DS:0x5A6E) and **the crew's given name second** (DS:0x5756 by the crew
  record's +0, signed; crew −1 reads the stock's last 16 bytes; past 37 the family names
  and then the name table follow); Plus Dash's 0x4EFD10 has the given name first and the
  code second, right-justified. Then CAE:2D9's colour << 4 | 0xF (100 − condition below
  50: 7, below 75: 0xF, else 4), 100 − condition, 0x7F and the AP, then 0x7F "Cover"
  (+0 bit 5), 0x4F "Stack" (+1 bits 2-3 or 4-5 equal to 2; else 0x7F), 0x7F "Carry"
  (+0x34 not 0xFF), each else " --- " (DS:0x88FC-0x890E; one space shorter than Plus
  Dash's "  --- "). A crew name index below 0 reads a word before the table (the game's
  crews are 0-37: not modelled; the port shows nothing). *Its
  cycle* (0x344): each unit picked is centred (res CAE:A4A) and gets its command session,
  until a right click or the end code. A line whose copy fails (res 0:3767, out of memory)
  ends the list with res 5AC:2 and unit 0 (not reached in the tests).
- Not read yet: ovseg 6 0x1544, ovseg 18 0x186.
- Emulated: `verify_pc98_p3 player` (0x913, 0x344 and 0x0 real; the screen's command, the
  pick, the command session and the other handlers scripted, each able to set the end
  code; 300 cases: 290 agree, 0 differ, 10 skipped where a scripted list answer points past
  the list and the game reads the heap). Fixtures `adv_start` "player" (150 cases): 10 of
  10 planted bugs caught.

**The unit's command session** (TACTICS3 ovseg 1 0x38B(u, mode), from the player's turn;
`rules.command_session_pc98`, `Turn.command_session_pc98`). Plus Dash's `unit_command_menu`
(0x4EE8D0) on PC‑98. Mode 0 or −1 draws the unit's panel first (ovseg 10 0x64A); then, until
the session ends: the menu (res 3A4:F, then 5AC:A61 at the cursor; a mode other than 0 is
taken as the first entry, once) and its entry.
- *The menu* (3A4:F, as Plus Dash's 0x4DDF70): its texts (DS:0x602A, byte for byte Plus
  Dash's 0x517EF0: 高速 / 通常 / 警戒移動, 通常 / 精密 / 対空射撃, 支援要請, 機体状況, 索敵,
  隠蔽, 搬送 or 放棄 when carrying) get their AP digits from the skills (+8) of the crew record
  **at the unit's number** (DS:0x23A + 16 u), not of the unit's crew (+0xB): bit 0 search 4 /
  8, bit 2 support 6 / 12, bit 3 conceal 3 / 6, bit 1 carry 4 / 8. The entries are 11 plus
  the mission's menu hook's answer (DS:0x9A table). Plus Dash's port read the unit's own crew
  for these digits; corrected (its labels only). Entry 11 is the pointer DS:0x6040, which the
  hook sets (read 2026-12-20): part 3's mission 1 (ovseg 23 0xA) sprintf's "爆薬捜索 %2dAP"
  (DS:0x9350, before the device is found) or "爆薬解除 %2dAP" (DS:0x935F) with its AP into
  DS:0x9342; mission 3 (ovseg 25 0xA) writes "15" or "20" at bytes 9–10 of "リンク     分"
  (DS:0x956C, the buffer kept); mission 2's hook answers 0.
- *The menu's place* (ovseg 1 0x3EA, each time round, before 3A4:F): the mouse's x (res
  11E3:1AF) & 0xFFF8 less 0x10, at least 0; 0x208 when x + 0x78 passes 0x280 (a signed word:
  an x from 0x7F88 wraps and is kept); y 0x60 (`session_menu_x_pc98`). The window: 5AC:A61
  with the n entries of DS:0x602A, 13 columns. 5AC:A61 shows 12 rows when DS:0x5E27 is set
  (TACTICS main 14A0:25F sets it at start) and the list has 12 or fewer, else 10 with the
  scroll bar.
- −2 (a right click): with the debug word's 0x20 or 0x800 and the unit on tile 0xFE, WMES
  0x1FD (default no), yes: ovseg 7 0x249D (the secret shop, below). The session ends.
- 0–2, the moves: manipulators broken (7E4:14EF = 2) while carrying: note 0x1DA; movement
  gear broken: note 0x1DB (both as Plus Dash's `move_refusal`). Else the move map (ovseg 0
  0x751) and a hex (7E4:4D8 mode 1: its first 0xD regions, a marked hex its unit or −1,
  `input_pc98`; a right click clears the marks and the view).
  One hex away (7E4:19AE) and not, for class 0 / 1 (7E4:1538), two or more heights apart:
  no unit there, one without +0 bit 4, or class 3: the step (ovseg 0 0x21FC); else WMES
  0x1E4 with the hex's cost and the melee (ovseg 8 0x77A): 0 the other destroyed (7E4:2EE1)
  and the step, 1 the cost paid (7E4:1551, unsigned: a unit below 0 AP pays in full), 2 the
  unit destroyed, 3 both. Farther (or the heights): a unit there with bit 4 nothing; else
  WMES 0x1DC (cost, AP, the cover of the unit's class on that tile) and the path (ovseg 0
  0x1DDD). Again from the gear check while the unit can move (7E4:186E = `can_move`) unless
  the hex was a right click; the map freed (0x7B0); a destroyed unit (+0xD = 0) ends the
  session.
- 3 / 4 / 5 fire normal / aimed / anti‑air (ovseg 7 0x7AF / 0x7C0 / 0x7D1), 6 the support
  request (ovseg 22 0x12D5), 7 the machine status (ovseg 7 0x1FF7(u, 1)) then the view (0,
  0), 8 search (0x807), 9 conceal (0x8B0(u, 0)), 10 carry (0xBC0; manipulators broken:
  note 0x1DD) or release (0x98F) by +0x34, 11 the mission's command (DS:0xAA table): −1 ends
  the session, 1 returns at once (no redraw, no view).
- After each entry: the unit's hex and panel redrawn; the session goes on unless it was −2,
  the unit is out (+0 bit 0) or is not side 0 (+0x36); then the view to (0, 0).
- Emulated: `verify_pc98_p3 session` (0x38B, 3A4:F, the class, manipulators, distance,
  heights, tiles, cover, 7E4:1020's move-map read, the AP spend and 186E real; the menu
  window, the move map, the hex, the boxes, melee, walk, path, the handlers and the
  mission's two hooks scripted; 300 cases: 289 agree, 0 differ, 11 skipped where a test
  unit's machine is past the table; since 2026-12-20 the mouse scripted and the window's
  place compared: 291 / 0, 9 skipped). Fixtures `adv_start` "session" (150 cases): 10 of 10
  planted bugs caught (the place: 4 of 4).

**The move entries' map** (TACTICS3 ovseg 0 0x751(u, c, &mm), from the session's moves; the
free 0x7B0(&mm)):
- A map still held (the struct's far pointer not null) is freed first (0x7B0: the marks
  cleared by 7E4:1727 = `clear_target_marks`, the block freed, the pointer zeroed). Then the
  marks cleared again and the move map built for mode c (0x41A: Plus Dash's `move_map`, its
  result always 0), and its destinations marked (7E4:1600(mm, 1) = `move_destinations`, each
  with F bit 1: 10B2:15D = `set_target_mark`). One or more: the view redrawn (CAE:678(0, 0))
  and the map drawn with its marks (CAE:A7F(u, &mm)), 1; none: 0 (the session frees it).
- Two PC-98 readings differ from Plus Dash's: the class of a tile and its move cost are read
  as signed bytes (7E4:157C, cwde), so a cost of 0x80 or more is negative and passes the AP
  bound; and 7E4:1600 reads the occupancy on every hex of the box (10B2:49, no bounds check),
  so an own unit on the map's edge off the map (x 70, odd rows) hides its hex too.
- The start is written by its offset in the block (sx + width × sy). With a negative AP the
  box no longer holds the unit and that write falls outside the block: the model raises (play
  safe **P15**: no map, 0).
- CAE:678(x, y) redraws the map from origin (x, y); a 0 keeps the view's own (DS:0x9ABA /
  0x9ABC), a negative one is 1.
- Emulated: `verify_pc98_p3 movemap` (0x751, 0x41A, 0x3A, 7E4:1600, 1727, 157C, 15F0 real;
  the view and draw logged; 300 cases: 251 agree, 0 differ, 49 skipped: 38 with a negative
  AP, 11 a test machine past the table); the map's box and cells, the result, the calls and
  every layer compared. `verify_pc98 move` / `steps` (the AI on the same map, now with the
  signed costs) still agree (150 / 0, 112 / 0). Fixtures `adv_start` "movemap" (150 cases): 6 of
  6 planted bugs caught.
- The search's nodes come from a pool of 0x404 bytes (farmalloc, 0x0 links 256 of its 257
  nodes; the last one's link is 0). A node is taken for each hex pushed and given back when
  popped; with 256 in the buckets the next push finds the link 0 and runs exit(1) (res
  0:0x3FC): the game ends to DOS. The model raises (play safe **P16**: no map, 0; the AI's move
  ends with 0). Plus Dash's own pool is not looked at here.
- (2026-12-14) The first emulation's far allocator handed out offset 0, which the bucket lists
  (linked by offset) read as their end; Borland's farmalloc returns seg:0004. With the stub
  fixed, the map on uneven ground (heights 1-5, walkable costs) agrees: 327 of 400, 0 differ
  (61 negative AP, 12 test machines).

**The steps** (TACTICS3 ovseg 0 0x21FC(x, y, mode, &mm) the walk into a neighbouring hex,
0x1DDD the path along the map; the unit is the map's +0x14; rules `ai_walk` / `ai_path` pc98,
the computer's same routines, §5): what the player's phase (DS:0x9AC1 = 0) adds.
- A player's mover (status below 3) clears the marks first (7E4:1727), then pays, moves and
  searches as the computer's does.
- The units the search spots (7E4:2BFA's list, ovseg 0 0x1D6E): each at status 3 or more gets
  MES 0x1C7's window at its hex (7E4:2589: the hex marked, the view centred, the window, a
  wait; the mark restored). The result's bit 0 as before (the path: only on an empty hex).
- A mine in careful mode: in the player's phase MES 0x1A6 at the hex first. The walk then runs
  0x1AF3: outside the player's phase cleared for 4 AP (2). In it, with 4 AP or more and the
  engineering skill (7E4:FC4: crew +8 bit 1), MES 0x1A3 (5AC:492, default no): yes clears it
  for 4 AP (2). Otherwise, or declined, MES 0x1A4: only 1 goes on, to the weapon picker
  (ovseg 6 0x0(u, 3, 0)), asked again until a result or -2 (0):
  - a slot 0-3: its launcher's AP paid (unsigned), a round used, the mine flipped, MES 0x1A5,
    2;
  - an item k (4+): both manipulators broken (+1 bits 6-7 and +2 bits 0-1 at 2) MES 0x1B9;
    else ovseg 7 0xDFE(u, k-4, &ap, 1): AP below ap and not -2, ovseg 7 0x7E2(ap) (too few
    AP); kind 0 / 1: ovseg 7 0x1430 / 0x1469(u, k-4), not 0: ap paid.
  Unlike Plus Dash's (0x4756A0), a declined clearing still asks 0x1A4, and the picker loops.
  The path's careful mine (4 AP and the skill) is asked with MES 0x1C9 (yes: 4 AP, result 1),
  as Plus Dash's.
- The AP spends are PC-98's unsigned one (7E4:1551) throughout.
- A spotted mover that has not reacted draws the computer's reaction fire: 0xF77(u) lists the
  reactors, 0x163D(list, u, 0) fires (§5, R15), the list freed. 0xF77 and the shot 0x1538: "The
  reaction fire" below.
- After the path, a result and a player's mover: the view (0, 0); with DS:0x9ABE set and a
  player's mover, ovseg 3 0xD3 (the panel's redraw).
- Emulated: `verify_pc98_p3 steps` (0x21FC, 0x1DDD, 0x1AF3, the path 0x7DC, the map 0x41A,
  the blast 0x19E4, the damage and hit, the visibility, the search real; the boxes, notes,
  picker, ovseg 7's item routines, the spotted windows, the reaction fire, the destruction and
  the mine's animation scripted and logged; the displays stubbed): 800 cases, 197 agree, 0
  differ (603 skipped: 204 no hex reached, 64 test worlds whose units read past the tables,
  the rest no unit to move); the result, the log, units / groups / block / crew / layers, the
  AI's memory and the RNG compared. Every dialog is met (0x1A3 14, 0x1A4 17, 0x1C9 13, the
  picker 10, the items 3). Fixtures `adv_start` "steps" (146 cases; GD `Action.ai_walk` /
  `ai_path` with `w.pc98`, `step_mine_found_pc98`, AiHooks' PC-98 hooks): 7 of 8 planted bugs
  caught; the eighth, a pool of 300 nodes, is met by no case (no map in the emulations, nor in
  60 built for it with AP 127 and costs 1-60, came near 256 nodes, so P16 may never be met).
- In the battle scene (`battle.AdvSessionHooks.walk` / `path`, `AdvStepHooks`): the step runs
  on the session's thread with the boxes and notes in Plus Dash's frames, the weapon picker and
  the reaction fire ("The reaction fire" below).

**The melee** (TACTICS3 ovseg 8 0x77A(a, b), one strike 0x4D6(x, y, window); `rules.melee` /
`melee_strike` with pc98, `Melee.melee` on a PC-98 world). §3's sequence and strike, read
instruction by instruction, with three differences from Plus Dash:
- **The weapon pocket:** the warhead is the round's PC-98 record +7 bits 2-5 (DS:0x533D +
  11 × id, 7E4:13E5); an empty pocket's id −1 reads 4 bytes before the table (launcher 95's
  +13). A player attacker is asked MES 0x1A7 with two buttons (7E4:2672, the cursor on
  "no"): only button 0 ("yes") uses the weapon; any other answer, a cancel included, keeps it.
- **An emptied pocket stays:** 7E4:148A only sets the count; Plus Dash's clear to 0xFF is
  missing, so the pocket holds its round with 0 left. 7E4:148A (and the round-id setter
  7E4:1455) also write nothing for a unit outside 0–253: unit 254, which TACTICS never puts
  in play, would keep its count (the getters and the id clear 7E4:1439 have no bound;
  `rules._pocket_count_set_pc98`, `Action.pocket_count_set_pc98`; found by `verify_pc98_p3
  melee` 800, now 658 / 0).
- **Easy mode** is the debug word's bit 1 (DS:0x9ABF), the alert the block's +0xF1
  (DS:0x48F2), the kill records DS:0x63F (7E4:3717: the same columns as KILL_COLUMN) and
  the experience 758:33B / 409, saturating at 255.

The windows: ovseg 8 0x0 opens the melee window (its images; a failed load exits), 0x24
redraws it after each strike, 45D:62D closes it and 5AC:7D9 waits. A unit whose melee value
is 0 makes a strike on it divide by zero (int 0: the program stops), as Plus Dash's D6.
Result 3 (both destroyed) can't happen between two units: one strike at a time and the
rounds stop as soon as one falls (only a unit fighting itself would get it). The window: §3
"The melee window" (the same drawing, 16-bit bars, the wait 5AC:8E5(0x1E, 1)).
Emulated (`verify_pc98_p3 melee`): 256 / 300 agree, 0 differ (44 skipped: a melee value
0); Plus Dash's melee on the same cases differs in 56. Fixtures `adv_start` "melee" (252).
In the battle scene (`battle.adv_melee`): the session's melee (0x1E4's "yes") and the
computer's charges (`AdvAiHooks.melee`) fight it on the worker thread, 0x1A7 asked in a Plus
Dash box; the window drawn as the game's (§3 "The melee window", audit A11 closed).

**The reaction fire** (TACTICS3 ovseg 0 0xF77(t) the reactors, 0x163D(list, t, flag) the loop,
0x1538(b, slot, t, flag) the shot; ovseg 6 0x0(u, mode, dist) the weapon picker). The step
(0x21FC / 0x1DDD) builds the list and, when there is one, runs the loop with flag 0.
- **The reactors** (`reaction_candidates(w, t, alert, 254)`): Plus Dash's 0x472410 over units
  0-253: the other side, its order nibble (by the alert, a player unit's taken as 0) not 0xF,
  active (ovseg 2 0x928), a reaction weapon (0xDEA), t's hex less than 30 above, then an
  aircraft t, near sight within 2 hexes (the line_point traces), else the two lines of sight
  (DE7:B, summed). A near-malloc'd list ended by −1; none: freed, NULL. Emulated 800 / 0.
- **The loop** (`reactions_pc98`): a player's t (status < 3), the computer reacts as §5
  (`ai_reactions` pc98, R15's uninitialised chance). A computer t, the player: the menu of the
  reactors not yet reacted (0x12A1 lists them after "ignore" and "wait", 0x145A asks): −2 looks
  at the map (7E4:4D8) and asks again, 0 marks t as reacted and ends, 1 ends, k ≥ 2 the reactor
  menu[k − 2] (past the list: −1, its distance from "unit −1", the bytes before the unit
  table); the picker for it (mode 5, 10 at an aircraft, at its distance): a slot 0-3 fires,
  a magazine item 4-7 asks it again (nothing is swapped), −2 back to the menu. The menu again
  after each, until empty, ended, or t destroyed (result ≥ 4). No AI memory on this side.
- **The shot** (`reaction_shot(pc98=True)`): Plus Dash's 0x4731F0 with the PC-98 fire
  resolution (ovseg 5 0x1781, one hex) and AP spend (unsigned).
- **The picker** (`weapon_choices`): Plus Dash's 0x4E7EE0 rules, check for check (range,
  hands, AA / ground values, smoke, radius, AP, kind, rounds, pockets, the slot's state; the
  magazine items); the menu (5AC:A61) is asked again until −2 or an enabled item. Mode 3
  (the mine) has no rules of its own: its items 4-7 are the magazines too (0x1AF3's ovseg 7
  0xDFE on slot k − 4). Emulated 400 / 0.
- **The magazine items** (ovseg 7 0xDFE(u, s, &ap, 1): Plus Dash's slot menu 0x427530 as the
  picker calls it, `slot_menu(picker=True)`: a magazine launcher and manipulators not broken,
  with rounds 0 (swap, 2 × the round's reload AP), always 1 (reload, the launcher's first
  round's); a select window (5AC:A61), −2 none. Not enough AP: ovseg 7 0x7E2, MES 0x1AE with
  the AP. Then 0x1430 (swap) / 0x1469 (reload): the pocket picker ovseg 6 0x1124 (Plus Dash's
  0x4E95C0: `reload_pockets`, MES 0x1D9 when none), `pick_magazine` (the reload clears the old
  pocket, 7E4:1439); 1 when taken and the caller pays. `verify_pc98_p3 items` (the menu's
  rows, AP and answer, the pockets offered, the state): 938 / 0.
- **An empty pocket** (round id −1) reads the 11 bytes before the round table, the last of
  launcher 95 as TACTICS holds it (`rules._Pc98AmmoTable`, `Pd2World.ammo` on a PC-98 world),
  not Plus Dash's 12 (they agree on +0-+8 here; Plus Dash's +9 is launcher 95's +16).
Emulated (`verify_pc98_p3 reactions`): 342 / 0 (165 with the computer reacting, 177 the
player; the fire resolution logged, emulated on its own); 16 skipped for R15. Fixtures
`adv_start` "picker", "reactors", "reactions"; every PC-98 suite regenerated for the empty
pocket's reading.
- **The callers and their flags**: the steps (ovseg 0 0x21FC, the player's and the computer's
  walk: 0x2187 / 0x2413) 0; the shot (ovseg 5 0x1E5A), a search's climb (ovseg 11 0xE74) and
  ovseg 7 0x709 1; the strikes and reinforcements (ovseg 19 0x7B2, 20 0x295, 22 0x196E) 10,
  their lists also 0xF77's (units 0-253: `Strike` and `rules.strike_move` / `reinf_move` on a
  PC-98 world). `AiHooks.react_flag` carries 1 at the shot and the search.
- **In the battle scene** (`battle.adv_react`): every caller above; ovseg 7 0x709 (the fire
  command) runs the loop itself (`fire_command_pc98`). The menu (0x145A) is Plus Dash's reaction window with TACTICSn's texts
  (DS:0x88C2 / 0x88C4 / 0x88EC, the same as Pd2.exe's 0x517838 / 0x517850 / 0x517860: the
  import's exe_text), placed as 0x145A places it, t marked and centred (10B2:15D, CAE:A4A; the
  beep 115C:19A not played: no sounds yet); a right click looks at the map until a click
  (7E4:4D8 mode 6); the picker is Plus Dash's window (its messages WMES 0x1CD-0x1D3 are
  TACTICS3's own, the same), its answers `weapon_choices`; the mine's picker is mode 3 at
  distance 0. R15 ends a loop there, logged.

**The fire command** (TACTICS3 ovseg 7 0x4D(u, mode): 0x7AF / 0x7C0 / 0x7D1 give modes 0 / 1 /
6, the session's entries 3 / 4 / 5; `fire_command_pc98`, `Action.fire_command_pc98`). Plus
Dash's cmd_fire (0x425AF0) in one routine, check for check:
- **The picker** (ovseg 6 0x0(u, mode, 0)) until −2 (the view, 1 returned) or u gone (+0 bit
  0). A magazine item: both manipulators broken, MES 0x1B9; else ovseg 7 0xDFE / 0x7E2 / 0x1430
  / 0x1469 as the mine's picker. A hand slot (2-3) with the manipulators at 2 (7E4:14EF): MES
  0x1A8. Both go back to the picker.
- **A slot**: its kind (7E4:E9E), blast radius (EB3; 0 in modes 6 / 7 / 10), AP (E89, ×2 in
  mode 1) and **the target map** (res DE7:D6E: `fire_target_map(pc98=True)`, Plus Dash's
  0x4118C0 cell for cell; the aircraft's +6 goes through 10B2:E4, so nothing past height 0x80
  — no climb then). Debug bit 0x2000: MES 0x1EE (5AC:492) asks for the target list. No map: the
  picker again.
- **The target loop**: the map's hexes marked (7E4:1600(map, 0)); none: MES 0x1EF. The view
  (CAE:678(0, 0)); the list (ovseg 6 0x138F: (x, y, unit byte) per marked hex with a unit, the
  rows y then x) when asked and not empty; the click (7E4:4D8 mode 2; a cancel ends the loop).
  **The list** (`target_list_pc98`, read and emulated: `verify_pc98_p3 targetlist` 400 / 0;
  fixtures `adv_start` "target_list"; planted bugs 5 / 5; Plus Dash's 0x4E9AC0 the same): a
  row for each entry whose unit is at status 3+ (7E4:15F0, signed) and spotted (+0 bit 4),
  so any spotted computer unit whatever its side, through 3E0:3 on DS:0x8B88 "%b%12s DP:%2d"
  with 0x70, the machine's **short** name (DS:0x5A6E, signed index; −1 reads the long
  table's last entry, empty) and 100 − condition (negative past 100). No row: MES 0x1EF in
  a note (5AC:5F5). Otherwise 5AC:A61 at (0x1B8, 0x14), 0x12 columns, kept open: a row
  scrolls the map to its hex (CAE:A4A) and the list asks again, a right click closes it
  (5AC:1101). A failed copy of a row (0:3767) exits (5AC:2).
  The marks cleared, the blast preview marked (7E4:1DF9 = `blast_area`): direct fire only
  spotted units of the other side on the ground, indirect fire and missiles every hex; radius
  0 the clicked hex. The clicked unit counts as none when it is an unspotted enemy.
- **The decision** as `fire_check`: direct fire — debug bit 0x4000 first shows the hit chance
  (ovseg 7 0x0: WMES 0x211, min(100, ovseg 5 0x613)) — smoke fires, an enemy on the ground (or
  in mode 6) fires (mode 6 only at armour 4, else 0x1AB), an aircraft outside mode 6 is refused
  (0x1AA at armour 4), no enemy 0x1A9; indirect fire waits 10 vertical syncs (5AC:8E5(10, 1):
  not a beep; it beeps only if the vsync count runs past twice that) and asks (7E4:2672,
  0 fires: 0x1AC within the blast radius, else 0x1AD with the AP, the AP left, the distance);
  a missile asks 0x1AD at an enemy on the ground (or in mode 6), else 0x1A9. Another launcher
  kind reads a stale local (undefined; the picker never offers kind 3).
- **The shot**: `fire_area` (7E4:1FDA), the PC-98 fire resolution (ovseg 5 0x1781), the AP
  (7E4:1551, unsigned), a round; a missile whose hex is empty afterwards takes the hex off the
  map (0xFF); a spotted u that has not reacted draws the reaction fire (0xF77, 0x163D flag 1).
- **Again** at once (no picker) while u has the AP (signed), is not gone and the slot has
  rounds; else the map freed (ovseg 3 0xD3) and the picker again.
Emulated (`verify_pc98_p3 firecmd`, the windows scripted, the fire resolution logged, the
marks compared at each view): 800 / 0; the target map alone (`firemap`, aircraft on high
ground) 349 / 0 (without the 0x80 limit 2 cases differ). Fixtures `adv_start` "firecmd" (the
resolution and reaction fire real) and "firemap"; 4 of 7 planted bugs caught — the climb
limit (it changes a map only on ground near 0x80), a missile's hex taken off the map, and the
0x1AC / 0x1AD radius edge are left to the emulation. In the battle scene (`battle.adv_fire`): the picker, the boxes and notes,
the click on the marked hexes, the debug line, the magazine items (`adv_item_check` /
`adv_item_use`, the mine's picker too); the list is Plus Dash's in-range list (A13).

**The search, conceal, carry and release commands** (TACTICS3 ovseg 7 0x807 / 0x8B0 /
0x98F / 0xBC0; the session's entries 8, 9 (0x8B0(u, 0)) and 10; `search_command_pc98`,
`conceal_command_pc98`, `release_command_pc98`, `carry_command_pc98`, Action's): Plus Dash's
cmd_search / cmd_conceal / cmd_release / cmd_carry, with:
- **Search**: short of search_cost (signed), ovseg 7 0x7E2 (MES 0x1AE with the AP). Else
  7E4:2BFA(u, 8): an aircraft (class 2+) climbs 6 levels through 10B2:E4, **refused past
  0x80** (as the fire command's map); the search map's hexes marked, the view, MES 0x1C8 by
  7E4:2672 until 0 (the marks cleared, the hexes into the side's view, spot_in_map mode 8,
  the AP unsigned, +4 bits 4-5 = 3, ovseg 3 0xD3) or −2 (the marks cleared); the second
  choice looks at the map (7E4:4D8 mode 5) and asks again; the view, the height back. With
  units spotted (7E4:2875 gives no list for none) each at status 3+ gets MES 0x1C7's window
  (7E4:2589), then the view.
- **Conceal**: concealed already, MES 0x1AF (none with the second argument set); the cost 6,
  3 with crew +8 bit 3; short, 0x7E2; MES 0x1B0 (cost, AP, the hex's cover 7E4:15B6) by
  7E4:2672: 0 conceals and pays (unsigned).
- **Release**: below 2 AP, 0x7E2(2); the empty, enterable neighbours at most a level away
  marked (none: MES 0x1B1, no view); the view scrolled to u (CAE:A4A); the click (4D8 mode 2
  answers only marked hexes) until a right click (marks cleared) or MES 0x1B2 (5AC:492,
  default yes) answered 1: Plus Dash's player_release (in side 3's view 10B2:261), the marks
  cleared, 2 AP (unsigned); the view.
- **Carry**: short of carry_cost, 0x7E2; class 2+, MES 0x212; the neighbours holding a class-0
  status-0 unit at most a level away marked (none: MES 0x1B3); the manipulators' check (MES
  0x1DD) is the session's. The click until a right click or a hex off the marks (both clear
  the marks; the second cannot happen, the click answers only marked hexes); a unit carrying
  one, MES 0x1B4; MES 0x1B5 answered 1: carried (its hex cleared, x = y = −1), the marks
  cleared, carry_cost (unsigned); the view.
Emulated (`verify_pc98_p3 cmds`, the boxes and clicks scripted, the marks at each view):
1500 / 0 (search, conceal, release), 800 / 0 with carry; without the 0x80 limit 1 of 800
searches differs. Fixtures `adv_start` "cmds" (a state digest at the end: the fixtures keep
no world); 7 of 8 planted bugs caught (the climb limit is left to the emulation). In the
battle scene (`battle.AdvCmdHooks`): the prompt with its three answers as Plus Dash's
0x47EBE0, the box, the click on the marks, the look (any hex until a right click).

**Search all and conceal all** (TACTICS3 ovseg 7 0x2235, the player turn's code 0x12;
`all_command_pc98`, `search_all_pc98`, `conceal_all_pc98`, Action's): a two-row window at the
mouse (5AC:A61 on DS:0x8BCE's rows "search" and "conceal"); row 0 runs ovseg 2 0xBFE(2), row 1
the conceal pass, any other answer nothing.
- **Search all** (ovseg 2 0xBFE with mode 1 or 2; mode 0 is the turn's recon pass): units
  0–253 in order whose side equals the phase byte DS:0x9AC1 — mode 2 takes the status +0x36
  (signed) with 3 and up as 3, so sides 1–2 never match a phase of 0 or 3; mode 1 takes 0 or
  3 — in play (ovseg 2 0x928) with search_cost AP (signed, 7E4:FA8): the hex flashed
  (10B2:15D mark, CAE:A4A centre, 10B2:18C clear: a mark already on that hex is gone too),
  then 7E4:2BFA mode 8, the search command's own search with its MES 0x1C8 box; when it spots
  units, each of status 3+ gets MES 0x1C7's window (7E4:2589) and the view is redrawn. No
  0x7E2 for a short unit: it is passed over.
- **Conceal all**: units 0–39 of status 0 exactly (7E4:15F0), in play, with the cost (6, 3 with
  crew +8 bit 3) in AP (signed) and not concealed: the hex flashed, MES 0x1B0 (cost, AP, cover)
  by 7E4:2672, 0 conceals (C67:8E) and pays (unsigned). Short or concealed units are passed
  over without MES 0x1AE / 0x1AF. Then the view (CAE:678(0, 0)).
Emulated (`verify_pc98_p3 all`, the window and boxes scripted, the marks at each view):
300 cases, 252 agree, 0 differ, 48 skipped (the random worlds' pockets past the 12 slots stop
the model's recon range). Fixtures `adv_start` "all"; 6 of 7 planted bugs caught (a friend in
the spotted list cannot happen: the spotting lists the other side). In the battle scene
(`battle.AdvCmdHooks.menu`, the turn's `ov7_2235`): the two rows as UI_SEARCH / UI_CONCEAL, a
right click nothing.

**The item command** (TACTICS3 ovseg 9 0x91B(u, p, ap), the status window's "use" entry 0x16A9;
`item_command_pc98`, `Item.command_pc98`): Plus Dash's 0x4ECC60 with its own target click.
- The target map fire_target_map(u, 0x80 + p) (res DE7:D6E: the spiral of the round's range
  with clear arcs); none: nothing. Its hexes marked (7E4:1600(map, 0)), the view; none marked
  (not seen: the spiral starts at u's own hex) or the click (7E4:4D8 mode 2) cancelled: the
  end, **no MES** (the fire command says 0x1EF).
- The distance (7E4:19AE), the marks cleared. A **sensor** round (warhead 9): Plus Dash's list
  (DS:0x475E: the first free entry, then every free entry from 22 on, 4 turns and the round).
  The list is 0xA3 bytes, so **entries 40 and 41 write the block DS:0x4801's first five
  bytes** (the 42nd sensor's x is block +1). Then the search with the announcement (7E4:322E(x,
  y, round, 1): each spotted unit at status 3+ gets MES 0x1C7's window (7E4:2589), then the
  view), u pays ap (unsigned, 7E4:1551) and the pocket loses one (7E4:148A).
- Others: radius 0 for a mine round (13), else 1; the area strike_area (7E4:217C: the hex,
  then its ring shuffled) or the hex, each marked (10B2:15D), the view; **MES 0x1CB** when the
  round is warhead 1 and the target within the radius, else **MES 0x1CC (ap, u's AP, the
  distance)**, by 7E4:2672; 0 throws it (0x613), u pays ap and the pocket loses one. The
  caller clears an empty pocket.
- The throw (0x613): Plus Dash's 0x4ED380 (smoke laid; an empty hex gets a mine of u's side
  from a mine round; the 98 % hit roll 0x0, never on an aircraft, a miss gives DEFENSE +1;
  the damage 0x19E and hit 0x352 as Plus Dash's 0x4EDA00 / 0x4EDEB0, the class table DS:0x8E32
  the same; a self-hit destroys u after the hexes). Differences: **no campaign flag** (the
  mine rules always apply); a mine set off hurts a unit there of **class below 2** (Plus Dash:
  3), with the PC-98 damage (ovseg 5 0x961) and hit (0xD88); the damage in 16-bit words
  (class 200's product by 100 − armour, the others' quotient and the condition factors keep
  their low word); easy mode is the debug word's bit 1. The record's windows (ovseg 12, kind 4,
  §5.25's PC-98 paragraph) draw no random number, but unit −1 (the combat records) turns to
  the first hex, and a kill's (0xA43) empties that unit's hex.
Emulated (`verify_pc98_p3 itemcmd`, the click and question scripted, the animations and
growth logged, the marks at each view): 600 cases, 592 agree, 0 differ, 8 skipped (kill
credits for crew records past the test world's 26). Unit −1 off the grid (the sensor search's
searcher, from the combat records) made the game read a stale heap block; the harness zeroes
the heaps before each case. A thrower weaker than the target's DEFENSE gives class 200 a
negative range: random() of it, the three rolls summed in 16 bits (as ovseg 5 0x961). Fixtures
`adv_start` "itemcmd" (392). In the
battle scene (`battle.AdvStatusHooks.use` with `AdvItemHooks`): the click, the question, the
redraws and spotted windows as the status window's; the animations are not drawn.

**The support request** (TACTICS3 ovseg 22 0x12D5(u), the command session's entry 6;
`support_request_pc98`, `Strike.support_request_pc98`): Plus Dash's cmd_support_request
(5.24) with these differences.
- Short of the cost (12, 6 with crew +8 bit 2: 7E4:FE2): ovseg 7 0x7E2(cost), MES 0x1AE.
- The unit list (ovseg 22 0x734: groups 0–22, PC-98's states; none: line 0x1C3) gives the
  member, its group (7E4:1088) and its state. A refused row opens the list again; state 2
  asks 0x1C2 by 7E4:2672 (0 = yes: the group's +2 bits 4–7 = 2); a no goes back to the list.
- The weapon list (ovseg 22 0xD44(k, g, 0): MES 0x1C5's header, a row per slot from MES
  0x200 / 0x1C6, MES 0x1D0 for an empty slot): its refusals are Plus Dash's 0x4E0450 against
  the fire point (DS:0x4896 / 0x4898; empty, out of range for a type-5 group or a missile,
  no accuracy or no ground attack unless warhead 8, no rounds, broken). A refused slot opens
  it again; a cancel goes back to the unit list.
- The marks (7E4:1727 clears them): a missile (launcher kind 2) marks the hexes of units at
  status 3+ (7E4:15F0, signed) that are spotted (+0 bit 4) and of class 0 / 1 (7E4:1538);
  other weapons mark every hex. The view; the click (7E4:4D8 mode 2) on a marked hex. A
  right click: the marks cleared, the view, back to the unit list.
- The marks cleared, the blast area (7E4:1F27: spiral, the launcher's radius) marked and the
  map scrolled there (CAE:A4A). A missile needs the clicked hex's unit (occupant − 1; an
  empty hex: unit −1, the bytes before the table) at status 3+ and in play (ovseg 2 0x928),
  then a yes to 0x201 (5AC:492): +7 = 0xFF, +8 = that unit, the group's +24 / +25 = +22 /
  +23. Other weapons: a yes to 0x202 sets +7 / +8 = the hex and retargets a type 3 / 4
  group to the fire point (ovseg 18 0x4D0D). **Unlike Plus Dash, the group keeps its type
  and +2** (Plus Dash makes it type 3 and sets +2's high nibble to 2).
- Not ordered: the marks redone and the click again. Ordered: +0x35 = the slot, +6 = 1, u
  pays the cost (7E4:1551, unsigned), the blast area struck (ovseg 2 0xE4A: F bit 4 on the
  map), the marks cleared, the view. Back to the unit list while u has the cost.
Emulated (`verify_pc98_p3 support`; 0x734, 0xD44, the marks, area, retarget, AP and strike
marks real; the lists, prompt, boxes and clicks scripted and logged with the list states and
slot refusals): 600 / 600. Fixtures `adv_start` "support" (300). In the battle scene
(`battle.AdvCmdHooks.support` with `AdvSupportHooks`): Plus Dash's list windows, the session's
prompt, click, scroll and redraws.

**The 武装 menu** (TACTICS3 ovseg 6 0x1544, the player turn's code 0xE; `arms_menu_pc98`,
`Turn.arms_menu_pc98`): Plus Dash's 武装 (0x4E9D90) with the same lists, but a different loop.
- The menu: 機体一覧 / 武器一覧 / 備品一覧 (DS:0x8B5A), 8 columns at the cursor (res 11E3:1AF):
  ((x & ~7) − 0x18, y − 0x18), not below 0; x = 0x230 when x + 0x50 passes 0x280, y = 0x150
  when y + 0x40 passes 0x190. −2 closes it; −1 (or another negative) opens it again.
- The units counted: crew c = unit c (c < 64) with +4 at most block +0x92, +2 = 0, +6 bits
  0–1 clear, the unit's +0x36 = 0, a machine and in play (ovseg 2 0x928): Plus Dash's.
- The lists (0x1682 / 0x187F / 0x1AF8): the machine (+0xC); each slot's launcher (+0xF + 2s
  not −1, +0x10 bits 4–5 not 2); each pocket's round (+0x1B + 2p not −1, +0x1C bits 6–7 not
  2, a count in its low six bits). Byte counters (an item held 256 times drops out: not
  reachable with 64 units for machines, possible in principle for launchers and rounds);
  rows "%-18s%2d" in id order, 0x14 columns at (0xE8, 0x60). A name longer than 18 bytes
  runs into the next row's 0x15 bytes (its NUL overwritten: that row's text shows after it;
  a display slip, kept). The window keeps its scroll while the list loops.
- No rows: back to the menu (Plus Dash's 武装 ends). A cancel: back to the menu (Plus
  Dash's ends).
- A row: its holders (0x1D8B, by 0x1863 / 0x1ABD / 0x1D3F: the launcher's state is not
  checked there, the round's count is), "%-14s" of the crew's given and family names, 0xE
  columns at (0xF8, 0x68). A cancel: the list again.
- A holder: the map scrolled to it (CAE:A4A), its command session (ovseg 1 0x38B(u, 0)),
  then **back to the menu** (Plus Dash goes back to the holders), unless the battle has
  ended (DS:0x48F3).
- A menu pick of 3 or more (not given by a three-row window) would be taken as a unit.
- The lists' row texts and the holders' row texts (5AC:18) are never freed (the holders'
  unit bytes are, 5AC:99): a leak each time one opens.
Emulated (`verify_pc98_p3 arms`; the lists, holders and their tests real; the cursor, windows
and session scripted, the windows logged with the ids and the stack's counters): 600 / 600.
Fixtures `adv_start` "arms" (300). In the battle scene (`battle.AdvArmsHooks` from the panel's
武装, region 9): the menu at the cursor, the lists and holders at the game's positions.

**The マップ menu** (TACTICS3 ovseg 18 0x186, the player turn's code 0xF; `map_menu_pc98`,
`Flight.map_menu_pc98`): エリアマップ / 高低差マップ (DS:0x8FD8), 0xC columns at (0x1D8,
0x110); 0 the area map, 1 the height map, anything else nothing. The player turn then calls
res 144E:21D, PC-98's refresh_panels: with the radar open (DS:0x8FEE = 1) it closes it.
- The area map (0x1EC) is Plus Dash's (§5.24, `area_map` with pc98): the grid opened
  (0x3127, grid_init in mode 1: a new 225-byte grid when DS:0x8FEE is 0, then every group
  but the even ones below 12 still waiting marks its cell when it has members counted by
  0x5A1F: condition, not destroyed, +0 bit 2; no on-map test there), rows 0–22, close 23.
  A row's group needs a cell, members, +2 bits 4–5 = 2, bits 6–7 = 0, bits 1–3 ≠ 1 and no
  member with a support order (+6) other than 0 / 3. The cell picker (0x49C5) keeps the
  cursor on the grid ((x − 8) / 24, (y − 0x20) / 24); a left click on the fire point
  (DS:0x4896 / 0x4898) is ignored, a right click gives up (also on the fire point). The
  group's own cell does nothing; another asks "%sの待機エリアを %d-%d に変更します"
  (0x90B4, ovseg 18 0xDFC: 0 = yes): the group retargeted (ovseg 18 0x4D0D, words), +2 =
  +2 & 0xCF | 0x10, the status list drawn again (0x3388).
- Region 24, a click on the grid (`area_cell_info_pc98`): the cell under the cursor and a
  window of the groups there with members (0x5A1F): groups 0–22 and computer groups of
  type 0–2 as rows "%12s %2d " (call sign, count; a lone line break after an odd number),
  the other computer groups counted as air (+2 bits 1–3 at least 3) or ground groups:
  "Enemy air group  = %d / Enemy brigade gruop = %d" (the typo is the game's) when
  anything is there. Display only.
- The height map (0x5A2): a direction window (南東 / 北東 / 北西 / 南西, DS:0x8FD0; −2 ends
  it), then the relief drawn from the heights and the units. Display only (it writes no
  state).
Emulated (`verify_pc98_p3 areamap`; 0x186, the area map, 0x3127, 0x5A1F, the grid marks,
the cell picker and the retarget real; windows, regions, cursor, question, drawing and the
height map stubbed; the formats logged with the call signs by index; the radar flag and
grid compared): 600 / 600. Fixtures `adv_start` "mapmenu" (300).

The drawing (read 2026-12-20, notes/areamap-draw.md; `area_screen_pc98` / `area_status_pc98` /
`area_cells_pc98` / `area_cell_window_pc98` / `height_map_pc98`, Flight's of the same names,
events: windows, prints, pictures, glyphs, 11A1:8 draws):
- 0x3127(arg): when the map is not open, a fade to 0, the palette DS:0x8F70, ido_g.gcp at
  (0, 0) and SMAPn's picture (n = '1' + (DS:0x488F − 1) / 7, entry DS:0x143 − 1) at (8, 0x20),
  the 64 cell windows' records cleared; then unframed one-line windows: the mission's name
  (DS:0x5E60 by DS:0x143) at (0x38, 0xA), 18 columns, the clock 5AC:13A5(DS:0x141, DS:0x157)
  at (0xF0, 0xA) and 5AC:13A5(DS:0x141, 0) at (0x140, 0xA); ido_gb.gcp (the close button) at
  (0x238, 0x180) when arg; the fade back.
- 0x3388, the status list: the two clocks again, then for each group 0–22 (not the even ones
  still waiting, a cell, members) at y = 16 g + 0x10 five one-line windows filled solid with
  colour 0xA: +4 "%2d" (0x178), the call sign (0x190, 12 columns), the type 歩陸砲空輸 by +2
  bits 1–3 (0x1F8), the members "%2d" (0x210) and the status (0x228, 10 columns): "  MOVE",
  "  BUSY", "STAND BY", "  SHIFT", " RETURN" or a clear, by the type, +2 bits 4–5 and 6–7
  (type 0: MOVE when moving, BUSY when waiting with sub 2; types 2–3: MOVE, then waiting with
  sub 0 BUSY if a member has a support order other than 0 / 3 else STAND BY, sub 1 SHIFT, else
  BUSY, returning RETURN; type 4: MOVE, STAND BY, RETURN; type 1 none). A type 5–7 reads past
  the type and status tables (P20).
- 0x3849, the cells: a cell's window (24 × 24, unframed, 8 px font) closed when the cell
  holds no mark 1 and nobody; opened (its background saved) on a marked cell without 0x80
  with someone there and no window; on the cells marked 0x81 with a window: a clear, the
  "occupied" glyph 0x1C at its corner, then the player's groups (row 1) and the computer's
  of kind > 0x20 (row 2): one to three, each group's glyph (+4); four or more, one glyph (0x17
  for mixed types; one type: 0x18 + type below 3, else 0x1B) and the count "%02d". The type
  scan of the computer's groups writes the friends' variable (the game's slip: with
  computer groups on the cell, the friends' glyph follows the highest computer type). The
  marks are cleared after. Glyphs are KOMA.DAT's 8 × 8 tiles at (8 + 24 x + 8 col, 0x20 +
  24 y + 8 row), straight into the screen (x or y up to 15 accepted).
- 0x1EC's regions: rows 0–22 (0x190, 16 i + 0x10)–(0x1EF, + 0xB) and the close button
  (0x24A, 0x181)–(0x277, 0x18D) light their box (XOR 0xF) under the cursor; the grid (8,
  0x20)–(0x16F, 0x187) does not; a right click is asked again. The regions 23 / 24 are
  written 20 bytes past the 230-byte block allocated for them (the heap's slack). Region
  24's window: framed, 32 × 7 at (0x168, 0x108), 16 px lines, the pattern DS:0x5E17 (a
  checkerboard of 0 and 6) only when it prints anything, the rows above and the "Enemy …"
  lines with their click; closed (its background back).
- 0x5A2, the height map (direction from 5AC:A61 at (0x218, 0x110)): a framed window 55 × 15
  at (0x60, 0x40), pattern DS:0x5E17, cleared; heights h from 60 count 30 less, lifted (h −
  20) · 3 px from the base (0x140, 0xA8). Two passes of lines (11A1:8 kind 0, the tile's
  colour: the S chunk's byte 0x100 + tile, signed: a byte from 0x80 draws nothing) along the
  map's two axes from the direction's corner, a height below 20 giving "%d %dの高さが変"
  (a message line; red at a line's first hex); a click and a clear on row 14; then the
  diagonals back to front, each hex of height not 0 a 6 × 2 top in the tile's colour, a 2 ×
  5 post in colour 7 on a player's unit or 4 on a spotted status-3 unit, and its body down
  to the line in colour 0 (the second half 0xB on the map's edge rows and columns); "最高
  地点は%d@" with the highest scaled height on row 14, the window closed. 11A1:8 draws
  nothing when a coordinate leaves the screen.
Emulated (`verify_pc98_p3 areadraw`: 0x1EC with its regions and region 24 clicks, then 0x5A2
by direction, the screen primitives logged): 300 / 300. Fixtures `adv_start` "areadraw"
(150). In the battle scene (`battle.AdvAreaMapHooks` from the panel's マップ, region 10): the
menu, then the area map's own screen (ui/area_screen.gd playing the events: pictures,
unframed windows that stay drawn, glyphs, the regions' highlight), Plus Dash's question,
and the height map over the battle map; 144E:21D then closes the screen.

**The unit information** (TACTICS3 ovseg 10 0x957(u), the player turn's codes 0x1D / 0x1E;
`info_window_pc98`, `Turn.info_window_pc98`): Plus Dash's 0x467880 with three windows (5AC:954)
at TACTICS' own places: the picture (0x8A, 0x10; 14 x 10: machine +0x19's face, 0 from 8 up,
and the damage diagram ovseg 10 0x497), the pilot (0, 0; 15 x 11: WMES 0x1E2) and the machine
(0x108, 0x40; 16 x 7: WMES 0x1E3); then a click (5AC:159D) and they close. Display only.
- 0x1E2: the given and family names (DS:0x5756 / 0x57A2 by 7E4:EE6, crew +0 or 1 without a
  crew) for a unit of status (+0x36) below 3, else empty strings (with the debug word's 0x40
  the game passes two locals it never sets: not modelled); max AP (res 4F0:5, a byte); crew
  +9 to +0xD each with the points to its next level (res 758:172 .. 4A0: 1 without a record,
  0 at level 10 but for AP, else the threshold, DS:0x5E5D for AP and 0x5E98 for the others,
  less the record's byte, as a byte: shown unsigned where Plus Dash shows it signed); the four
  skills (crew +8 bits 0–3, DS:0x5E32 / 0x5E35).
- 0x1E3: the machine's name (DS:0x5A2E), the damage 100 − condition coloured 0x70 below 50,
  0xF0 below 75, else 0x40; machine +4, +5; the melee value (4F0:49A: Plus Dash's
  `machine_melee_of`) and +6; the recon range and penetration (4F0:55C / 59D: `recon_range`,
  2 / 2 with the sensor broken) and +7 / +8.
- *The pick* (ovseg 10 0x0) only returns DS:0x8E7D, the unit the panel (ovseg 10 0x64A) shows
  (below).

**The battle screen's input** (TACTICS3 res 7E4:4D8(&x, &y, mode), the panel ovseg 10 0x64A;
`input_pc98` / `panel_pc98`, `Turn.input_pc98` / `Turn.panel_pc98`): 7E4:35 lays 31 regions
(0xD in modes other than 0), 5AC:A61 answers one (the window's pixel less (0x18, 0x14)), by
code:
- −2 (a right click): over the panel's picture (0x1B8, 0x30)–(0x207, 0x8F) the units cycle
  back (below), else −2 is returned (the player turn: the command session of the pick).
  −1, 0xD–0x15 (the buttons) and above 0x1C (0x1D the panel's lower box, 0x1E its right box)
  are returned with x = y = 0.
- 0 the minimap (DS:0x9ABE set, ovseg 3 0xD3 the first time, then 0x200 at the click);
  1–8 the edges: CAE:A4A (centre: 144E:21D, then CAE:678 at x − 3, y − 4, at least 1) at
  the view (1), x + 7 (3), y + 9 (6) or both (8); CAE:678 at y − 5 (2), x − 4 (4), x + 4 (5),
  y + 5 (7). CAE:678 does nothing with the radar open; 0 keeps the view's coordinate (1 if
  it is 0), below 0 is 1, y + 10 ≥ 0x48 is 0x3D, x + 8 ≥ 0x48 is 0x3F; it stores
  DS:0x9ABA / 0x9ABC and redraws the minimap's marks when it is open.
- 9 the map: row int(py / 0x24), column (px − ((row + view y) & 1) · 0x18) / 0x30 (−1 when
  negative); column ≤ 0, ≥ 7, row ≤ 0 or ≥ 9 scroll by one (CAE:678) while the view can
  move; else the hex (7E4:1AB2) and its unit (occupancy − 1; 7E4:363 marks it). Mode 6
  returns nothing; modes other than 0 / 5 return a hex with bit 1 of its flags (the marks)
  with its unit. No unit: again. Mode 0 returns 9 for an own unit (status +0x36 0); status
  below 3: the panel; status 3 in modes other than 0 / 5: again; else spotted (+0 bit 4) or
  debug 0x40: the panel (debug 0x40: its weapons' window too).
- 10 the picture: no panel unit or one out of play: 144E:1CF's first own unit in play
  (0–253, status 0) centred and on the panel (on a right click not when none). Else, unless
  mode 0 and the view is already the unit's centring, it is centred; else the next own unit
  in play after it (status 3 or more: from 0) centred and on the panel, none: 144E:1CF; a
  right click the one before it (from 0x28 when none, twice).
- 11 / 12 / 26 with debug 0x20: debug ^ 0x100 / 2 / 0x80; 22: the panel unit's crew +0 in
  {0, 4, 6, 7}: debug ^ 0x20 (no panel unit: unit −1 read, the model stops); 24 the help
  (5AC:5F5(DS:0x8878)); 27 with debug 0x20 and a panel unit: +0xE max AP, +0xD 100, +1 0,
  +2 &= 0xF0; 23 / 25 / 28 nothing. Then 5AC:7D9 (not after code 0) and the window again.
- *The panel* 0x64A(u, 0): u outside 0–0xFD returns. The state is 0x24 for status ≥ 3, else
  the crew's +1 (1 without a crew); box 1 for class 0, else 2; the text (ovseg 10 0x8). The
  picture is skipped when the face (machine +0x19) is DS:0x8E79's, the state 0x8E7B's and the
  local [bp−8] is 0; it is set to 1 only when 0x8E7F and the debug word's 0x100 disagree,
  else it holds **what earlier calls left** (measured: never 0 from the input routine, the
  session's start or the unit cycle; at the session's end CAE:48B's occupant − 1 of the
  unit's hex when in the view; outside the view not set, taken as not 0:
  `session_panel_slot_pc98`). Skipped, DS:0x8E7D keeps the old unit. Else it draws (box 1:
  0x327 with the face or −1 when unchanged and the state or −1 when unchanged (0x24 kept),
  with debug 0x100 for status below 3 and a face below 7 the face drawn alone, 0x8E7F = 1;
  box 2: 0x3DF) and stores box, face, state and u. 0x64A(u, −1) clears it (0xFF, −1, −1, −1).
- In the port the scene's clicks are the window's answers: the map's hex (region 9 inside the
  edges), Plus Dash's panel regions 4 / 22 / 23 for 10 / 0x1D / 0x1E (at PC-98's places,
  0x1B0 to the left), the buttons, a right click (−2; on the picture or not) and the hidden
  spots. The scene's view is DS:0x9ABA's (A3).
Emulated (`verify_pc98_p3 info`; 0x957 and its getters real, the windows, picture, diagram and
format stubbed; the names compared as string pointers, as machines share names): 600 / 600.
Fixtures `adv_start` "info" (304; planted bugs 12 / 12). In the battle scene `battle.AdvPlayerHooks.info` opens the three
windows until a click; no input code reaches it yet (A3).

**The secret shop** (秘密の店; TACTICS3 ovseg 7 0x249D(u), from the command session's right
click on tile 0xFE with the debug word's 0x20 or 0x800; `shop_pc98`, Action's). A window
(5AC:954) with WMES 0x1BA, then a list at the cursor (5AC:A61) of **8 rows with 0x20, 4 with
0x800** (0x800 wins): AP15 / AP20 / AP 0 / 顔 / AP15 / AP20 / AP35 / "" (DS:0x8BFE). 0x20 is
never set (tac_sys.bin's mask, the system menu's toggles), so **rows 4–7 are dead code**. AP
checks are signed (short: ovseg 7 0x7E2), payments 7E4:1551.
- **0 refill** (15): every pocket holding a round (not −1) gets the round's +0 as its count
  (& 0x3F, 7E4:148A); paid; no message.
- **1 repair** (20): paid, +0xD = 100, the damage cleared (ovseg 7 0x243F: +1 = 0, +2's low
  nibble, slots' +0x10 + 2k bits 4–5 for k 0–5, pockets' +0x1C + 2p bits 6–7), the window's
  text cleared (0x2420) and WMES 0x1BE.
- **2 music** (0): WMES 0x216, then the 11 tunes (DS:0x8BD2, ids DS:0x8BE8: 1–8, 0xB, 0xA, 9)
  until a right click; a tune other than the one playing stops the music (1029:6CB) and plays
  it (1029:521). Then the battle's tune (DS:0x879C at (DS:0x488F − 1) / 7) again if it is not
  the last played. **Slip:** for mission 7 with that index 1 the shop takes index 4 (0) as
  the one playing when it opens but restores index 3 (the tune the battle plays), so any
  pick there restarts the music.
- **3 face**: MES 0x1FB ("loaders", debug bit 0 set) or 0x1FC ("characters") by 5AC:492; 1
  flips the debug word's bit 0.
- **4 items** (15): the rounds 0–95 with +7 bit 7, or bit 6 and a kind (bits 2–5) of 10–14,
  then the rounds (+0xA–0xC, not 0xFF) of the launchers in slots 0–3 that take magazines
  (+9 bit 0), repeats kept ("%14s" rows). One picked: ovseg 2 0x1A2F(u, round, 1): the
  pockets fed by a slot with a launcher (7E4:121F) are skipped and the other loaded pockets
  counted; at the machine's +0x17 or more: 1 (nothing paid); else the first pocket 0–11 with
  round −1, fed or not, gets the round, its +0 as count and state 0, and it is paid. **P17**
  for a feed number 13–15.
- **5 weapons** (20): the mounts 右肩 / 左肩 / 右腕 / 左腕 (DS:0x8C0E), then every launcher whose
  +0 word shares a bit with the machine's mount word (+0xB + 2k; read for −2 too, before the
  test) with each of its rounds (+0xA–0xC, not 0xFF, the second not when it equals the
  first; "%14s %14s"). One picked into an empty slot (7E4:D7A = −1; else nothing): ovseg 2
  0x1B2F: the slot gets the launcher and state 0, the first pocket with round −1 becomes its
  feed with the round, state 0 and the round's +0 as count (none: the old feed number stays);
  paid. A right click or an empty list frees nothing (the rows' strings leak).
- **6 machines** (35): machines 0–30 of class 0 or 6–9 ("%16s"). One picked: the damage
  cleared, +0xC = it, +0xD = 100, paid, slots 0–3 emptied (launcher 0xFF, state 0) and every
  pocket emptied (round 0xFF, byte +0x1C + 2p = 0).
- **7 skills** (free): WMES 0x217, then 索敵 / 隠蔽 / 工兵 / 通信 (DS:0x8C16) for the crew at
  +0xB (DS:0x23A + 16c; −1 the stock's last 16 bytes): a skill it lacks (+8 bit 0 / 3 / 1 / 2)
  is set; then WMES 0x218 and, for a crew whose +0 is 0, 4, 6 or 7 (DS:0x5756's ﾊｰﾃﾞｨ, ﾌｧﾝ,
  ｱﾘｽ, ｾﾙﾏ), WMES 0x219 with the name and nothing taken; else (crew −1 counts as 1) one of
  +0xA–0xD by random(4) is halved (C's / 2, toward 0). A skill it has: WMES 0x21A.
- Every row ends with the text cleared, WMES 0x1BF and the window closed (45d:62D).
Emulated (`verify_pc98_p3 shop`, the window, lists and box scripted, the rows' numbers read
from the far blocks, the state, stock, debug word and RNG compared): 300 cases, 291 agree, 0
differ, 9 skipped (crew numbers past the table, P17's feeds). Fixtures `adv_start` "shop".
In the battle scene (`battle.AdvShopHooks`): texts ending in "@" in a box with OK, the others
head the next list; the rows as the original's, the tunes, mounts and skills translated
(UI_SHOP_MUSIC_n, UI_MOUNT_n, UI_SKILL_*); the shop's music is not played (no PC-98 music in
the port yet). The debug word it returns is kept for the battle.

**The machine status window** (TACTICS3 ovseg 7 0x1FF7(u, arg): the session's entry 7 with
arg 1, the player turn's own-unit pick 0x1D with 0; `status_window_pc98`, Action's): Plus
Dash's 0x4279F0 with its menus, until the window (ovseg 6 0x924) closes (−2):
- **A slot** (0-3): both manipulators broken (+1 bits 6-7 and +2 bits 0-1 at 2), MES 0x1B9;
  else the slot menu (0xDFE, not the picker) in a select window (5AC:A61).
- **A pocket** (10+): the manipulators at 2 (7E4:14EF), MES 0x1B9; else the pocket menu
  (0x1102).
- **The entry**: short of its AP (signed), 0x7E2; else 0 swap / 1 reload (0x1430 / 0x1469,
  the pocket picker), 3 discard / 4 unequip (0x14BB / 0x1575: MES 0x1B6 / 0x1B7 with the
  launcher's name (DS:0x57EE) or the round's (DS:0x5AAE), 5AC:492 default no; a slot loses
  the pocket it fed from and its launcher), 2 hand over (0x1715: Plus Dash's 0x4287A0 marks,
  none MES 0x1E7 with no view; the click until a right click or MES 0x1E8 (AP, default yes)
  answered 1; u and the receiver both pay), 5 use (0x16A9: a broken pocket MES 0x1B8, else
  the item command ovseg 9 0x91B, then a pocket left empty is cleared; no payment here), 6
  recon (0x162F: 7E4:2BFA mode 12 with the pocket's round's range and penetration (ammo +4 /
  +5), no climb and no AP inside; answered 0, the AP and a round), 7 set (0x1CCF: Plus Dash's
  lay_explosive: MES 0x1E9 short; a mine round MES 0x1BD by 7E4:2672 and 10B2:48E; else the
  mission's bomb rule through the far table DS:0xDA: −1 MES 0x1EA and the fuse list ovseg 7
  0x1BC1(0x1EB, 1), −2 nothing, above 0x14 no fuse; the bomb list DS:0x4722). Each done pays
  its AP (unsigned).
- **The usable / mine flag** is PC-98 round byte +7 bit 7 (0x1102 / 0x1CCF read DS:0x533D):
  `pc98_ammo_rec` now carries it to +8 bit 5, where Plus Dash keeps it (the pocket menu's
  use / set rows).
Emulated (`verify_pc98_p3 status`, the window, menus, boxes, clicks, fuse list, item command
and bomb rule scripted): 383 / 0. Fixtures `adv_start` "status" (the state digest and the
bomb list at the end); 7 of 9 planted bugs caught (the recon's range / penetration order and
the loader's flag are left to the emulation: the marks rarely differ, the fixtures carry
converted tables). In the battle scene (`battle.AdvStatusHooks`): Plus Dash's status window
and menus, the pocket picker, the fuse list; the item command is not read (A15).

## 7. Next steps

1. Still to name:
   - slots 4–5 and flags 0x02 / 0x80;
   - unit status value 1 (always blocks movement);
   - tile 0xFE (the supply tile) on each map, and the turn‑length / time rules.
2. Check the conditions under which the fire routine calls interception (it also
   looks at sides and the spotted flag), and the Data Book's "missile intercept
   %" values against §4.4.
3. **The computer side** (§5.8):
   - The tactical rules are ported end to end (§4, §5): the computer's whole
     turn and every piece the player's commands use (fire, reaction shot, steps,
     search, conceal, reload). Left for the Godot engine, written from the
     decompiled C: the event scripts (the player's dialogs — reaction menu, mine
     clearing, "enemy discovered" — are ported);
   - the event scripts mission by mission (226 KB in all): all ten PD2 missions and
     all twelve DASH scripts (11-22) are ported and emulated (MissionScripts.PORTED 1-22),
     as is the approach loop 0x4403D0 (2026-11-16, §5.8; the operation plan and its pages, §5.22).
   Also the per‑step recon while moving (0x474090 / `step_visibility` (0x474E20) call `sees_unit` (0x412190)), and
   the search command for movement mode 3.
4. The remaining action costs: conceal, lay mines, throw, reload and item use.
5. ~~Confirm that PC‑98 `random()` is the same generator~~: it is not (§1, R17).
