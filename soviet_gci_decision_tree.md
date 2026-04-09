# SOVIET GCI SCRIPT — DECISION TREE

### PVO / Voyska Protivovozdushnoy Oborony

### MiG-29 | 1970s–1980s Doctrine | DCS World

\---

# 1\. INTERCEPT STATE MACHINE

Every interceptor moves through phases in order. GCI only speaks when something meaningful changes — not on a fixed timer.

**Phase sequence:**
IDLE → SCRAMBLE → CLIMB → VECTOR → FINAL → ATTACK → POTENTIAL DEFENSE → RTB

Sub-states that can interrupt any phase: THREAT\_WARNING, CONTACT\_LOST, NEW\_CONTACT, ABORT

\---

## Phase 0 — IDLE

*Interceptor on ground, waiting for assignment.*

* IF player requests auto-assign
→ GCI assigns highest priority target (see Section 2)
→ Transmit scramble order → go to SCRAMBLE
* IF player selects target manually
→ Show contact list → player picks → GCI acknowledges → go to SCRAMBLE
→ NOTE: manual selection breaks doctrine, GCI should own assignment, so this shouldn't be the rule.

\---

## Phase 1 — SCRAMBLE

*One-time transmission. GCI gives heading, altitude, afterburner.*

* IF phase == SCRAMBLE AND aircraft on ground
→ Calculate: intercept heading, target altitude (round to nearest 500m), afterburner needed (target speed > 600 km/h), if target in range for intercept even.
→ Transmit: "\[Callsign], Vzlyot po trevoge. Kurs \[HDG]. Nabor \[ALT] metrov. \[Forsazh / Bez forsazha]."
→ Go to CLIMB

\---

## Phase 2 — CLIMB

*Monitor altitude. Only speak if something needs correcting.*

* IF current altitude < (target altitude × 0.85) AND heading is fine
→ No transmission
* IF heading deviation > 15° from intercept course
→ Transmit: "Povorot \[vlevo/vpravo] kurs \[HDG]."
* IF current altitude >= (target altitude × 0.85)
→ Transmit: "Nabor zakончen. Tsel na \[bearing], udaleniye \[range] km."
→ Go to VECTOR

\---

## Phase 3 — VECTOR

*Main vectoring phase. Continuous intercept course updates. Only transmit if something changed.*

Transmit only if: heading correction > 10°, OR range crosses a bracket (50/25/15/10/5 km), OR altitude delta changes significantly.

* IF range > 25 km
→ Transmit: "Kurs \[HDG]. Tsel \[vyshe/nizhe/na eshelone]. Udaleniye \[range] km."
→ Recalculate intercept course every 5 seconds
* IF range <= 25 km
→ Transmit: "Perekhodi na finalny. Tsel pryamo, udaleniye \[range] km."
→ Go to FINAL
* IF EMCON\_ON AND player activates radar AND range > clearance range
→ Transmit: "Vyklyuchi lokator! Narusheniye rezhima!"
* IF EMCON\_ON AND range reaches radar clearance range (see Section 4)
→ Transmit: "Lokator vklyuchit, tsel na \[azimuth]."
→ Set EMCON = RADAR\_FREE
* IF target altitude is 1500m+ higher than interceptor
→ Transmit: "Nabor do \[alt] metrov."
* IF target altitude is 1500m+ lower than interceptor
→ Transmit: "Snizheniye do \[alt] metrov."

\---

## Phase 4 — FINAL

*Range 8–25 km. Precise updates. Prepare pilot for attack.*

* IF range <= 25 km AND range > 8 km
→ Transmit every \~10 seconds: "Tsel \[bearing], udaleniye \[range] km. Prigotovitsya k atake."
* IF EMCON\_ON when entering FINAL
→ Immediately clear radar: "Lokator vklyuchit."
* IF range <= 8 km
→ Transmit: "Kontakt. Ataka razreshayu."
→ Go to ATTACK

note: this would depend on what missile you're bringing, with some missiles you could shoot beyind that, but i have to check what did soviets usually decide about when to order to shoot, if well in range or at the Edge. Accoring to my knowledge soviet doctrine prefered shooting first even if not optimal, so if posible and if fits the situation it should be the goal.

note 2: Before clearing the radar, GCI should often order IRST on. E.g., "Включи теплопеленгатор" (Turn on IRST). This allows the MiG-29 to find the target passively, and only flick the radar on to to guide an R-27R, or just use an R-27T passively.



\---

## Phase 5 — ATTACK

*Weapons free. Monitor launch and result.*

* IF aspect angle favorable AND range within weapon envelope
→ Transmit: "Pusk razreshen. Ogon!"
* IF attack pass complete (range now increasing, was < 3 km)
→ Check: is target still active?

  * IF target still active AND fuel OK
→ Turn to (indictation) for re-attack
→ Transmit: "Povorot na \[bearing]. Povtornaya ataka."
  * IF target destroyed OR leaving area
→ Transmit: "Tsel porazhena. Vozvrat na bazu." (unless further needs)
→ Go to RTB
  * IF fuel < bingo threshold
→ Override re-attack, force RTB
→ Transmit: "Toplivo kriticheskoye. Vozvrat na bazu nemedlenno."---

## Phase 6 — RTB

* IF phase == RTB
→ Transmit: "Kurs \[HDG]. Snizheniye. Posadka na \[base]."
→ Deregister interceptor from active tracking

\---

\---

# 2\. TARGET PRIORITIZATION

When multiple contacts exist, GCI calculates a priority score for each and assigns the highest.

**Scoring (add points per condition, highest total = assigned target):**

|Condition|Points|
|-|-|
|Heading within 30° of high-value asset (airfield, SAM, command node)|+100|
|Altitude < 1500m AND speed > 600 km/h (low-level high-speed penetrator)|+80|
|Speed > Mach 1.5 (supersonic)|+70|
|Identified as bomber (large, slow, high)|+60|
|Formation of 4+ aircraft|+50|
|Emitting jamming or ELINT signature|+40|
|Slow recon aircraft (speed < 400 km/h, non-threatening heading)|+20|
|Maneuvering fighter not heading toward assets|+10|
|Small fast mover heading aggressively towards you and Range < 25km|Trigger Phase 5 automatically if the player has an advantage, or defensive measures likefleeting to SAM coverage if possible close, the momento the merge is inminent (< 6-8km and high closure GCi has to set to work autonomously and shut up)|

**Assignment logic:**

* IF auto-assign requested
→ Score all contacts → assign highest → Transmit: "Tsel naznachena. Azimut \[bearing], vysota \[alt], udaleniye \[range]."
* IF two contacts tie
→ Tiebreak: assign the closer one (shorter time to intercept)

\---

\---

# 3\. INTERCEPT PROFILES BY TARGET TYPE

Target type is inferred from speed and altitude behavior. GCI adjusts the intercept accordingly.

\---

## 3A — High Altitude Bomber

*Altitude > 8000m, speed < Mach 1.2, large and slow. e.g. B-52 equivalent.*

* Send interceptor to target altitude +1500m (look-down position)
* Frontal collision intercept course
* EMCON: radar off until 35 km
* Attack geometry: frontal or slight offset BVR
* Transmit: "Bombardirovshhik. Nabor \[alt+1500] metrov. Frontalny zakhvat."

**Notes / things to add:**
*\[ your notes here ]*

\---

## 3B — Low Level High Speed Penetrator

*Altitude < 1500m, speed > 600 km/h. Highest priority threat. e.g. F-111 style.*

* Keep interceptor at 3000–5000m above target, do NOT send to ground level
* 90-degree cut-off geometry to box target into SAM envelope
* EMCON: radar off until 20 km (tighter — surprise is critical)
* Warn pilot: GCI picture degrades below 500m, expect contact loss
* Transmit: "Tseli na maloy vysote. Derzhis 3000 metrov. Bud gotov k poterye kontakta."

**Notes / things to add:**
*\[ your notes here ]*

\---

## 3C — Supersonic Target

*Speed > Mach 1.5. Short reaction window. e.g. SR-71 style.*

* Immediate full afterburner on scramble
* Aggressive lead pursuit — collision course calculated hard
* Match or slightly exceed target altitude
* EMCON: clear radar early at 40 km (needs longer lock time)
* Warn: one attack window only
* Transmit: "Tseli sverkhzvukovaya. Forsazh. Kurs \[HDG]. Odno okno dlya ataki."

**Notes / things to add:**
*\[ your notes here ]*

\---

## 3D — Slow Reconnaissance Aircraft

*Speed < 400 km/h, non-threatening. No rush, strict stealth.*

* Moderate intercept speed, no afterburner needed
* Vector to co-altitude or slightly above
* EMCON: strictly off until 15 km — must not tip off target
* Approach from rear quarter for visual ID
* Transmit: "Razvedchik. Skrytnost maksimalnaya. Lokator vyklyuchit do 15 km."

**Notes / things to add:**
*\[ your notes here ]*

\---

## 3E — Maneuvering Fighter

*High agility. GCI hands off to pilot earlier than other profiles.*

* Vector to co-altitude +1500m for energy advantage
* Attempt BVR first if geometry allows
* If merge occurs: go AUTONOMOUS earlier than other profiles
* Transmit: "Istrebitel. Energeticheskoye preimushchestvo. Bud gotov k samostoyatelnomu resheniyu."

**Notes / things to add:**
*\[ Eventually i want to make the coordination system between multiple aircraft allow for calculating wether another airraft can handle your threat, or if not possible then the GCI should prioritize somehow thta a fighter coming towards you is more dangerous and start the defensive phase, however i still need to study when or how or if or why they would decide to change priority and engage the fighter]*

\---

\---

# 4\. EMCON MANAGEMENT

Default state on target assignment = EMCON\_ON. GCI has the full picture, pilot radar stays off until cleared.

* IF EMCON\_ON AND player activates radar
→ Transmit: "Vyklyuchi lokator! Narusheniye rezhima!"
* IF EMCON\_ON AND range reaches clearance threshold
→ Transmit: "Lokator vklyuchit, tsel na \[azimuth]."
→ Set state = RADAR\_FREE

**Clearance ranges by target type:**

|Target Type|Clear Radar At|
|-|-|
|High altitude bomber|35 km|
|Low level penetrator|20 km|
|Supersonic|40 km|
|Recon|15 km|
|Fighter|25 km (potentally more if situation coming HOT and carrying r27ER)|

\---

\---

# 5\. THREAT WARNINGS \& DEFENSIVE SITUATIONS

Interceptor survival is priority over mission completion.

* IF new contact detected within 30 km of interceptor AND heading toward interceptor
→ Transmit: "Ugrozhayem! Novaya tsel na \[bearing], udaleniye \[range] km!"
→ Set state = THREATENED
* IF THREATENED AND threat range < 15 km (potentially more)
→ Transmit: "Ukhod \[vlevo/vpravo]! Kurs \[HDG]! Snizheniye!"
→ First priority would be to Vector toward nearest friendly SAM coverage if close enough.
* IF THREATENED AND missile launch detected
→ Transmit: "Raketa! Manyovr! Ukhod na \[bearing]!"
→ Set state = ABORT, abort current intercept (have to ressearch defensive actions by GCI)
* IF threat disengages (range increasing, heading away)
→ Clear THREATENED flag
→ Transmit: "Ugroza ustranena. Vozvraschaysya na kurs."
→ Resume previous phase if fuel OK or engage next main threat, else RTB

\---

\---

# 6\. NEW CONTACT MID-INTERCEPT

GCI scans continuously. Higher priority contact = re-task the interceptor.

* IF new contact priority score > current target score + 20
→ Abort current intercept
→ Reassign to new contact
→ Transmit: "Otboy! Novaya tsel. Azimut \[bearing], udaleniye \[range]. Pereklyuchaysya."
* IF new contact priority score <= current target score + 20
→ Continue current intercept
→ Log new contact for after
→ Transmit: "Vnimaniye, novyy kontakt na \[bearing]. Prodolzhayte tekushchuyu zadachu."
* IF new contact is low-level penetrator heading toward asset AND interceptor is in VECTOR phase or earlier
→ ALWAYS abort and reassign — absolute priority, no score check needed
→ Transmit: "Perekhod na prioritetnuyu tsel! Tseli na maloy vysote, ugroza aktivam!"

\---

\---

# 7\. TERRAIN \& LOW ALTITUDE TACTICS

GCI only orders low altitude for specific situations. Flying low degrades GCI radar picture.

* IF target is low-level penetrator
→ Keep interceptor at 3000–5000m — look-down is correct, NOT matching target altitude
* IF interceptor threatened by enemy SAM
→ Transmit: "Snizheniye do predel'no maloy vysoty. Relef maskirovka."
→ Warn: "GCI kontakt mozhet byt poteryan na maloy vysote."
* IF interceptor altitude < 500m AND GCI loses radar contact
→ Go to CONTACT\_LOST
→ Transmit: "Kontakt poteryan. Rabotaite samostoyatelno do vosstanovleniya."
* IF interceptor climbs back above 1000m AND contact restored
→ Resume VECTOR
→ Transmit: "Kontakt vosstanovlen. Kurs \[HDG]. Tsel na \[bearing]."

note: This needs ressearch to see how soviets handled with this, i assume sam threat needing low level might or might not override other engagement profiles depending on the situation.

\---

\---

# 8\. AUTONOMOUS OPERATION — "РАБОТАЙТЕ САМОСТОЯТЕЛЬНО"

The rarest command in PVO doctrine. Full handoff to the pilot. GCI has lost its picture or the situation is beyond centralized control.

**Conditions that trigger autonomous handoff:**

* IF GCI loses target track > 15 seconds
→ Transmit: "Kontakt poteryan. Rabotaite samostoyatelno."
→ Set state = AUTONOMOUS
* IF sustained jamming > 30 seconds (since EW isn't really nicely implemented in DCS i asume this wouldn't be needed)
→ Transmit: "Silnyye pomekhi. Rabotaite samostoyatelno."
→ Set state = AUTONOMOUS
* IF intercept range < 2 km AND high angular rate (dogfight merge)
→ Transmit: "Blizhniy boy. Rabotaite samostoyatelno."
→ Set state = AUTONOMOUS
* IF target goes below 500m AGL and contact lost
→ Transmit: "Tsel ushla na malye vysoty. GCI poteryalo kontakt. Rabotaite samostoyatelno."
→ Set state = AUTONOMOUS

**Recovery from autonomous:**

* IF GCI reacquires target while AUTONOMOUS
→ Transmit: "Kontakt vosstanovlen. Peredayu upravleniye. Kurs \[HDG], tsel na \[bearing]."
→ Return to NEW ORDERS
* IF AUTONOMOUS AND fuel < bingo
→ Transmit: "Vnimaniye. Toplivo minimum. Vozvrat na bazu."

\---

\---

# 9\. FUEL STATE MANAGEMENT

MiG-29 has short legs. GCI tracks fuel and initiates RTB before the pilot runs dry.

* IF internal fuel < 30% AND phase is not RTB
→ Transmit once: "Vnimaniye, toplivo 30%. Ogranicheno vremya v zone."
* IF internal fuel < 20% AND phase is VECTOR or earlier
→ Abort intercept → go RTB
→ Transmit: "Toplivo kriticheskoye. Otboy. Vozvrat na bazu."
* IF fuel < 15% at any phase
→ Emergency RTB
→ Transmit: "Avariynyy zapas topliva! Nemedlennyy vozvrat!"

NOTE: Fuel thresholds are percentages — verify DCS API method for reading fuel state.

\---

\---

# 10\. CONTACT LOST MID-INTERCEPT

* IF target last seen > 15 seconds ago AND no new radar return
→ Set state = CONTACT\_LOST
→ Transmit: "Kontakt poteryan. Posednee izvestnoye polozheniye: azimut \[bearing], udaleniye \[range]."
* IF CONTACT\_LOST AND < 30 seconds since loss
→ Vector toward last known position
→ Transmit: "Dvigaytes k posledney pozitsii. Kurs \[HDG]."
* IF CONTACT\_LOST AND > 30 seconds since loss
→ Go to AUTONOMOUS
→ Transmit: "Kontakt ne vosstanovlen. Rabotaite samostoyatelno."
* IF contact reappears at any point
→ Immediately resume VECTOR
→ Transmit: "Kontakt vosstanovlen! Tsel na \[bearing], udaleniye \[range] km. Kurs \[HDG]."

\---

\---

# 11\. ABORT LOGIC

* IF player selects Abort from comms menu
→ Transmit: "Otboy ponyato. Vozvrat na bazu. Kurs \[HDG]."
→ Go to RTB
* IF GCI-initiated abort (threat, fuel, new priority target, ordered to flee an area)
→ Transmit specific reason (see relevant section)
→ Go to RTB or re-vector depending on cause

\---

\---

# 12\. R/T PHRASEOLOGY REFERENCE

All phrases used verbatim by GCI. Numbers spoken as individual digits in Russian.
Format of every transmission: "\[Callsign], \[phrase]."

I asume first versions of the script Will be in English to simplify, maybe i add future versions, additionally it will be eventually important to make varied sentences all saying the samee messageto make it feel more human.

\---

## Scramble \& Initial Orders

|Russian|Transliteration|English|
|-|-|-|
|Взлёт по тревоге!|Vzlyot po trevoge!|Scramble! Takeoff on alert!|
|Воздух!|Vozdukh!|Air! (general threat alert)|
|Скрембл!|Skrembl!|Scramble! (alternative)|
|Курс \[XXX]. Набор \[XXXX] метров.|Kurs \[XXX]. Nabor \[XXXX] metrov.|Heading \[XXX]. Climb to \[XXXX] meters.|
|Форсаж.|Forsazh.|Afterburner.|
|Без форсажа.|Bez forsazha.|No afterburner.|

\---

## Vectoring

|Russian|Transliteration|English|
|-|-|-|
|Поворот влево, курс \[XXX].|Povorot vlevo, kurs \[XXX].|Turn left, heading \[XXX].|
|Поворот вправо, курс \[XXX].|Povorot vpravo, kurs \[XXX].|Turn right, heading \[XXX].|
|Набор до \[XXXX] метров.|Nabor do \[XXXX] metrov.|Climb to \[XXXX] meters.|
|Снижение до \[XXXX] метров.|Snizheniye do \[XXXX] metrov.|Descend to \[XXXX] meters.|
|Цель на \[XXX], удаление \[XX] км.|Tsel na \[XXX], udaleniye \[XX] km.|Target at \[XXX], range \[XX] km.|
|Цель выше.|Tsel vyshe.|Target is higher.|
|Цель ниже.|Tsel nizhe.|Target is lower.|
|Цель на эшелоне.|Tsel na eshelone.|Target at same altitude.|
|Увеличь скорость.|Uvelich skorost.|Increase speed.|

\---

## EMCON / Radar

|Russian|Transliteration|English|
|-|-|-|
|Локатор выключить!|Lokator vyklyuchit!|Radar off! (order)|
|Выключи локатор! Нарушение режима!|Vyklyuchi lokator! Narusheniye rezhima!|Turn off radar! Emissions violation!|
|Локатор включить, цель на \[XXX].|Lokator vklyuchit, tsel na \[XXX].|Radar on, target at \[XXX].|
|Режим скрытности. Локатор выключен.|Rezhim skrytnosti. Lokator vyklyuchen.|Stealth mode. Radar off.|

\---

## Final Approach \& Attack

|Russian|Transliteration|English|
|-|-|-|
|Контакт. Приготовиться к атаке.|Kontakt. Prigotovitsya k atake.|Contact. Prepare for attack.|
|Атака разрешаю.|Ataka razreshayu.|Attack authorized.|
|Пуск разрешён.|Pusk razreshen.|Launch permitted.|
|Огонь!|Ogon!|Fire!|
|Повторная атака. Поворот на \[XXX].|Povtornaya ataka. Povorot na \[XXX].|Re-attack. Turn to \[XXX].|
|Цель поражена.|Tsel porazhena.|Target destroyed.|

\---

## Warnings \& Defensive

|Russian|Transliteration|English|
|-|-|-|
|Угрожаем! Новая цель на \[XXX]!|Ugrozhayem! Novaya tsel na \[XXX]!|Threat! New contact at \[XXX]!|
|Ракета! Манёвр!|Raketa! Manyovr!|Missile! Maneuver!|
|Уход на \[XXX]! Снижение!|Ukhod na \[XXX]! Snizheniye!|Break to \[XXX]! Descend!|
|Угроза устранена. Возврат на курс.|Ugroza ustranena. Vozvrat na kurs.|Threat cleared. Return to heading.|

\---

## Contact Loss \& Autonomous

|Russian|Transliteration|English|
|-|-|-|
|Контакт потерян.|Kontakt poteryan.|Contact lost.|
|Контакт восстановлен.|Kontakt vosstanovlen.|Contact reacquired.|
|Работайте самостоятельно.|Rabotaite samostoyatelno.|Work independently. (full handoff)|
|Сильные помехи. Работайте самостоятельно.|Silnyye pomekhi. Rabotaite samostoyatelno.|Heavy jamming. Work independently.|
|Переключаюсь на новую цель.|Pereklyuchayus na novuyu tsel.|Switching to new target.|

\---

## Fuel \& RTB

|Russian|Transliteration|English|
|-|-|-|
|Топливо 30%. Ограничено время в зоне.|Toplivo 30%. Ogranicheno vremya v zone.|Fuel 30%. Limited time on station.|
|Топливо критическое. Отбой. Возврат.|Toplivo kriticheskoye. Otboy. Vozvrat.|Fuel critical. Abort. RTB.|
|Аварийный запас! Немедленный возврат!|Avariynyy zapas! Nemedlennyy vozvrat!|Emergency fuel! Immediate RTB!|
|Возврат на базу. Курс \[XXX].|Vozvrat na bazu. Kurs \[XXX].|Return to base. Heading \[XXX].|
|Отбой!|Otboy!|Abort! / Cancel!|
|Посадка на \[база].|Posadka na \[baza].|Land at \[base].|

\---

\---

# 13\. TRANSMISSION THROTTLE RULES

GCI does not talk constantly. Silence is correct when nothing has changed.

* Transmit on every phase transition (always)
* Transmit heading correction only if deviation > 10°
* Transmit altitude correction only if delta > 1500m
* Transmit range updates only when crossing brackets: 50 km / 25 km / 15 km / 10 km / 5 km
* Never repeat the same message within 30 seconds unless asked to
* Warnings always override throttle — always immediate, never delayed
* Fuel warnings: once per threshold only (30%, 20%, 15%), never repeated

\---

\---

# 14\. GEOMETRY CALCULATIONS NEEDED

These are the math functions the Lua script must implement. All inputs from DCS API (getPoint, getVelocity).

* Bearing from interceptor to target (degrees, 0–360)
* Range between interceptor and target (meters → convert to km for display)
* Collision intercept course (lead angle using target speed vector)
* Closure rate (m/s — positive = closing, negative = opening)
* Altitude delta (target.y minus interceptor.y, in meters)
* Aspect angle (angle between target heading and line to interceptor)
* Target speed (magnitude of velocity vector)
* Interceptor speed (magnitude of velocity vector)

Notes:

* All display angles in degrees. atan2 returns radians — always convert.
* Collision course formula: bearing - asin(targetSpeed / interceptorSpeed × sin(bearing)) mod 360
* Run all calculations max once per 5 seconds using timer.scheduleFunction

\---

\---

# 15\. COMMS MENU STRUCTURE

```
F10 → ГКП / GCI
  ├── Запросить перехват        (Request Intercept — auto-assigns highest priority target)
  ├── Выбрать цель вручную      (Select Target Manually — shows contact list)
  ├── Повторить                 (Say Again — repeats last transmission)
  ├── Статус                    (Request Status — range and bearing on demand)
  └── Отбой                     (Abort Intercept — RTB)
```

After assignment: menu collapses to Say Again, Status, and Abort only. GCI takes over.

\---

\---

# NOTES / SCRATCH SPACE

*Here i will add things as you research more or think of new situations.*

**Things still to figure out:**

* \[ ] Exact DCS API call for reading player fuel level
* \[ ] How to detect if player has fired a missile (for post-attack check)
* \[ ] How to detect jamming in DCS scripting environment
* \[ ] Fuel bingo value in DCS units for MiG-29
* \[ ] Whether DCS exposes RWR state via scripting API or if ground radar can see missile launches on you.
* \[ ] Formation intercept procedures (for V2, this Will be in the future and not the prority right now, but design should allow for future formation instructions addition and large scale coordination of players)
* \[ ] Sector handoff if target crosses radar zone boundary
* \[ ] Audio file format and radioTransmission() implementation
* \[ ] I might have to correct specific values to see if the Soviets used anything specific for ranges of engagement etc.
* \[ ] Have to think if this entire thing is even possible performance wise.



**Open doctrine questions:**

* \[ ] Exact phraseology for second interceptor being assigned to same target
* \[ ] What GCI says when interceptor goes Winchester (no weapons remaining)
* \[ ] Cold war Soviet IFF procedures in GCI context
* \[ ] I have to study what was really the difference in role of the r27t and r27r, like how did they decide when to use each.
* A bomber at 200 km ≠ bomber at 40 km
* A fighter near you ≠ fighter far away, we have to fix this in priority of targets
* Currently the script things where will the target be, not where will the
* pottentially maybe add a GCI saturation mode where if too many aircraft want it at once, responses are slower
* We have to differentiate a target which was shot down or crashed or destroyed from one which went missing from radar, and then we have to think on wether a target lost from radar and you were ordered to go independently suddenly is less important than a fighter at X distance to decide wether you keep looking for it.

\---



The intercept course should be calculated assuming it gives you a designated speed, not grabbing your speed constantly to avoid it changing all the time, it should however correct itself, gonna have to ressearch the mig speeds at altitudes with air to air loadout so the code implements it.It Will also need to choose precise factors to decide wether you get Afterburner or not, if target is very close to important target, or flying away from you Cold, if you have enough fuel, it should then do the math and decide what speed you grab for your intercept vector, wether you do AB, all that.

*Decision Tree Document — V1 Scope —*

