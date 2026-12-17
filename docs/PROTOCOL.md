# Bike protocol: the 5500 / N112 family

Working notes for the protocol the Apache RTR 200 4V cluster speaks. The first on-bike trial (Kestrel 0.12.1, build 16) and the automatic opening sequence trial (Kestrel 0.15.0, build 19) settled part of it; the section "On-bike findings" below lists what those captures showed and how sure each item is. Everything else is still a working hypothesis until a capture or a bike trial confirms it.

How to read the tables:

- **Evidence** is one of: official app code (our static analysis of the official TVS Connect app's N112 sender and parser), our nRF scan (the owner's GATT scan of 27 Sep 2026), community code claim (a community driver implements it), community hardware claim (a community author says they saw it on a bike, with no published capture).
- Rows marked **[community only]** have no support from the official app's code or from our own scan.
- **Status** is "unverified on the RTR 200 4V" unless our own scan proves the row.

The official app does not hardcode the N112 service and characteristic UUIDs; it loads them from server-provided settings. The app's code therefore proves the record format, but not on its own that this bike uses it. The link to the owner's bike is our scan, which matches the 5500 layout used by two community drivers. The owner expects the RTR 160 4V and RTR 200 4V clusters to behave almost identically; that is plausible but unverified.

The 20-byte `5B ... FF` frames with a checksum, modelled by `Packet` and `ClusterMessages` in BikeProtocol and used by the Developer screen, belong to a different protocol family and are not described here.

## On-bike findings

From the first successful write trial (one connection, the five trial steps sent by hand about 13 s apart, then about 80 s of stream with the engine started, first gear, a short roll and neutral) and the automatic opening sequence trial (two connections, the sequence sent by Kestrel with 500 ms gaps, then 62 and 76 s of stream each, ended by switching the ignition off). Confidence labels:

- **Fact**: shown directly by the captured bytes or timestamps.
- **Confirmed**: matches what the owner read on the cluster, or what the owner did on the bike.
- **Plausible**: consistent with the docs and with how the bike behaved, but not read off the cluster.
- **Hypothesis**: an inference the capture does not prove.
- **Unknown**: not settled.

No identifier, name or reading from the owner's bike is recorded here.

### Record table

Every byte received split cleanly into the tags and lengths below (Fact). Lengths include the tag byte.

| Tag | Name | Length | Layout and scale | Rate seen | Confidence |
| --- | --- | --- | --- | --- | --- |
| `41` | speed | 3 | byte 1 km/h; byte 2 unit flag, always 0 (km). No direction: pushing the bike backwards reads as a positive speed | every 300 ms, with `52` | plausible |
| `52` | rpm | 3 | bytes 1-2 big-endian, 1:1 | every 300 ms, with `41` | plausible |
| `50` | gear | 2 | byte 1; 0 = neutral | once in the snapshot after start, then on every change | confirmed |
| `4F` | odometer | 5 | bytes 1-3 big-endian, tenths of a km; byte 4 unit flag, always 0 (km) | once per connection, in the snapshot after start | confirmed |
| `46` | fuel | 2 | byte 1 = bars on the gauge, no offset; 1 to 8, 8 = full | in the snapshot after start, and again during the connection when the bar count changes | confirmed for full; 7 plausible |
| `49` | top speed | 3 | byte 1 km/h; byte 2 always 0 | once, in the snapshot | confirmed |
| `5A` | average speed | 3 | byte 1 km/h; byte 2 unit flag, always 0. The current ride's average; an ignition off and on does not start a new ride | once in the snapshot after start, then about every 1.1 s while the average changes | confirmed |
| `43` | distance to empty | 3 | bytes 1-2 big-endian | never | confirmed absent: the bike neither shows nor calculates range |
| `45` | warning | 2 | byte 1 raw; alternates `00` and `02` about 4 times a second, engine on or off | about every 260 ms | unknown |
| `56` | riding mode (heartbeat) | 2 | byte 1 = the riding mode: `01` Urban, `02` Sport, `03` Rain (see Riding mode). It changes within a connection when the rider changes mode. Not the outbound `V` record, though both use 0x56 | about 10 times a second | confirmed for `01` and `02`; `03` by elimination |
| `54` | TL/TR | 2 | byte 1 raw | once, in the snapshot | unknown |
| `44` | service reminder | 3 | bytes 1-2 raw | once, in the snapshot | unknown |
| `53` | service due | 2 | byte 1 raw | once, in the snapshot | unknown |
| `51` | best 0-60 | 3 | byte 1 raw (tenths of a second per the official app); byte 2 raw | once, just after the snapshot | unknown |
| `57` | cluster event | 2 | byte 1 raw; values `F7`, `F0` and `30` seen | in the two chunks after start, and once alone about 6 s after start | unknown |
| `55` | unique ID | 9 | 8 identifying bytes. Kestrel masks them before logging or exporting | once, just after the snapshot | unknown |
| `42`, `59`, `4C`, `4A`, `4B` | location, handlebar button, lean, text J, text K | as in Inbound records | | never seen | unknown |

- The fuel gauge shows 1 bar at its lowest and blinks that bar when fuel is very low (owner report). The raw values below full, and while the bar blinks, have not been captured. Kestrel treats 0 or anything above 8 as unknown and logs it as an anomaly.
- Kestrel converts the odometer only when its unit flag is 0. Any other flag is kept raw, because no other flag has been seen.
- The speed no-reading value `FF` was never seen; stationary speed is `00` (Fact).
- No record changes with the side stand: raising or lowering it changed nothing in the stream (Fact, with the owner's report of when it moved).
- Fuel is sent after START and resent when the bar count changes: in one connection the bike sent 8, then 7 with the bike upright, then 8 again (Fact, with the owner's report that the bike was upright for the 7). An earlier connection showed a change on the dash with no record; that change probably happened outside the streamed time (Hypothesis). Kestrel applies every `46` and shows when the bike last sent it.
- The headlight is not reported: the headlight button was switched on and off during a recording and no record changed apart from the mode, gear, fuel and RPM (owner report, Fact).
- No record was split across notifications in any capture (Fact). Kestrel's buffering of split records is tested with synthetic splits only.

### Riding mode

Heartbeat `56` byte 1 is the riding mode (owner answer, R.3). In one connection it changed six times, in the order Sport, Rain, Urban, Sport, twice, with the engine idling. No other record changed at those moments.

| Byte 1 | Mode | Confidence |
| --- | --- | --- |
| `01` | Urban | confirmed (owner) |
| `02` | Sport | confirmed (owner) |
| `03` | Rain | by elimination: the bike has three modes and `03` is the only value left. Not yet confirmed on the dash |
| anything else | unknown | never seen. Kestrel keeps the raw value, shows no mode and logs it once |

- Idle RPM follows the mode: Rain and Urban idle at 1500, Sport at 1750 (owner report, consistent with the data). The idle changes slowly, so the RPM shows a mode change late, sometimes by several seconds. RPM readings of 1000 and above came in steps of 250 in every capture (Fact). The heartbeat is the only immediate signal; Kestrel never infers the mode from RPM.
- The mode was only changed with the engine running. Whether it can be changed, and is reported, with the engine off is unknown.
- Kestrel never writes the mode. There is no known record for it, and none is sent.

### Stream shape

- Fact: one notification every 75 ms (median). Every fourth carries `41` and `52`; the others carry `56`, often led by `45`, and occasionally by `5A` or `50`.
- Fact: right after start, one notification carries a snapshot (`54`, `4F`, `46`, `44`, `53`, `45`, `49`), and the next carries `51`, `50`, `55`, `5A` and `57`.
- Fact: gear and average speed arrive in that second chunk, so the gear is known about 0.2 s after start. After that, gear comes on every change and average speed while it changes. Kestrel publishes telemetry as soon as speed and RPM arrive.

### Opening sequence facts

- Fact: nothing arrived on 5501 before `57 11` (START), including the 26.8 s after `V` and the 13.2 s after `X` in the manual trial.
- Fact: START triggers the stream within about 0.1 s: the first notification came 97, 127 and 105 ms after it in three connections.
- Fact: `V`, `X` (network class 0), `H` and `M` produced no change in the stream.
- Fact: gaps of 500 ms between records, with 200 ms between the three `X` repeats, started the stream in two connections out of two. Gaps of 250 ms and 100 ms are untested.
- Fact: no keep-alive is needed for the longest link seen so far: 89 s from link up, 77 s of it after the last write. Kestrel sent none and the bike sent none.
- Fact: no idle pattern was seen before START. The community `0F 5B 04` idle loop did not appear on this bike.
- Fact: M is never part of Kestrel's automatic sequence.
- Owner report: a connection message, a greeting, a Bluetooth icon and a battery indicator appear on the cluster during the sequence. Which step draws each is unknown: the automatic sequence sends every step within about 2 s.
- Confirmed (owner): M is stored persistently in the cluster. The greeting showed the M text Kestrel had sent the day before, after an overnight gap and an ignition cycle, in a sequence with no M. Sending M again changes what the cluster greets with from then on.
- Confirmed (owner): the greeting appears without M. Which step draws it is unknown.
- Owner report (2026-12-10): the Bluetooth icon appears after START, not after the connection, V or X. With `X` = `58 00 04 00 00 00` the cell signal area of the dash shows nothing: no network type and no bars.

### Ignition off

- Fact, with the owner's confirmation: when the ignition is switched off, the notifications stop in the middle of their normal 75 ms cadence, with no record announcing it, and the link ends with CBError 6 (connection timeout) about 2 s later (2.03 s both times).
- Fact: after the ignition came back on, a connection to the bonded bike enabled notify in about 60 ms, with no pairing pop-up.

### Open questions

| Question | How to settle it |
| --- | --- |
| Which step makes the connection message, greeting, Bluetooth icon and battery indicator appear | the gap set to 1000 ms with the owner's notes, or the manual write trial |
| Whether the dash shows signal bars and a network type from `X` values other than 0, and what class 3 shows on a 5G phone | the Developer phone status test (see Phone status) |
| The dash name for `56` value `03` (Rain by elimination) | change to each mode while connected, with an owner marker at each switch |
| Whether the mode can be changed, and is reported, with the engine off or while riding | the same, with the engine off, and a ride capture |
| What `57` and the warning byte (`45`) mean | owner markers next to the bytes; no lamp is linked to them yet |
| Whether any step but START is needed | a trial that leaves V, X or H out (needs the owner's approval of the order) |
| Whether 250 ms or 100 ms gaps still start the stream and the cluster items | one connection each with the gap set, and the notes filled in |
| The raw fuel value at each bar below 7, and while the last bar blinks; whether `46` is resent for every bar change while riding | the snapshot at each connection over a tank, and a ride capture |
| Whether the link or the stream ever stops without a keep-alive | stay connected 10 minutes or more with no writes |
| Whether `5A`, `50` and `4F` repeat during a ride, and speed above walking pace | a ride capture |
| Whether the cluster takes the `H` time | check the dash clock against the phone before and after connecting, with a marker |
| How long typing the pairing number takes against the setup limit, and what iOS reports when the bike has dropped its bond | pair from Kestrel after removing the bike from the phone |

## Link

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Service | `00005500-d102-11e1-9b23-000240198212` | our nRF scan | seen in our scan |
| Bike to phone | 5501, notify | our nRF scan | seen in our scan |
| Phone to bike | 5502, write without response | our nRF scan; the app's N112 writer passes write type 1 (no response) | properties seen in our scan; role unverified on the RTR 200 4V |
| 5503 | indicate and write; not used by the app's N112 code. A community driver says it rejects data writes. **[community only for the rejection]** | our nRF scan; community hardware claim | properties seen in our scan; role unknown |
| 5504 | read; not used by the app's N112 code | our nRF scan | properties seen in our scan; role unknown |
| Bonding | passkey pairing, once per bond. Notify on 5501 works only on a paired link. iOS shows its pairing pop-up, the bike shows a number on its display, and the owner types it into the phone. The bond survives ignition cycles. A bare iOS connection (for example from the Bluetooth settings) shows nothing on the cluster: the cluster reacts only to an app enabling notify and sending the opening sequence. The earlier scan connected without pairing because it never enabled notify | on-bike trials, with the owner's report | confirmed on the RTR 200 4V |
| First-connection delay | 7 to 10 s from discovery to notify enabled on the first connection after the bike was removed from the phone: this was the pairing pop-up. Later connections take about 60 ms | on-bike trials, with the owner's report | confirmed on the RTR 200 4V |
| Handshake | none. The N112 sender and parser contain no challenge, key exchange or session setup | official app code | unverified on the RTR 200 4V |
| Checksum | none. Records are written and parsed as they are | official app code | unverified on the RTR 200 4V |
| Encryption | none in the N112 path. The app's AES and XOR code belongs to other families | official app code | unverified on the RTR 200 4V |
| MTU | not requested by the app's N112 path. The longest outbound record is 20 bytes (caller name), so the default MTU is enough for everything in this document | official app code | unverified on the RTR 200 4V |

## Opening sequence

Sent on 5502 after notifications are enabled on 5501. The app waits about 100 ms after most writes.

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| 1. Device name | `V`, name, `$` | official app code | unverified on the RTR 200 4V |
| 2. Phone status, three times | `X` record (see Outbound) | official app code | unverified on the RTR 200 4V |
| 3. Start | `57 11` | official app code | unverified on the RTR 200 4V |
| 4. Time, rider name | `H`, `H`, `M`, `H`, `M` | official app code | unverified on the RTR 200 4V |
| Cluster is silent until start | the bike sends nothing before `57 11` | community hardware claim; first on-bike trial | confirmed on the RTR 200 4V (Fact) |
| Idle loop before start | the cluster repeats a short `0F 5B 04` pattern before start. **[community only]** | community code claim | not seen on the RTR 200 4V: it sent nothing at all before start |

## Periodic writes

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Keep-alive | `4C 5B` every 2 s | official app code | unverified on the RTR 200 4V |
| What the keep-alive is | In the app it is the lean-angle record: `L` and one byte, sent by the 2 s cyclic timer. Below 6 km/h the byte is always 91 (`5B`). Above that, the app sends 90 minus the phone's tilt from its resting angle. Community drivers send `4C 5B` at every speed. Open question: does the cluster show or use the byte, or treat any `L` record as a keep-alive? | official app code; community code claim | unverified on the RTR 200 4V |
| Phone status refresh | the app resends `X` when the phone's battery or signal changes. Kestrel never resends `X` | official app code | unverified on the RTR 200 4V |
| Time refresh | `H` once a minute. **[community only]** The app sends time only in the opening sequence | community code claim | unverified on the RTR 200 4V |

## Outbound records

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Device name | `V` (0x56), up to 16 characters, `$` (0x24). An empty name becomes `APACHE` | official app code | unverified on the RTR 200 4V |
| Rider name | `M` (0x4D), the text in ASCII, `$` (0x24). The cluster stores the text persistently and greets the rider with it from then on, replacing the name the official app stored. Kestrel sends it only from the owner's explicit action in Settings (see Rider name setting) | official app code; on-bike trials, with the owner's report | stored and shown: confirmed on the RTR 200 4V |
| Phone status | six bytes: `X` (0x58), signal bars, battery bars, missed calls, unread messages, network class. Kestrel's layout is `58 SS BB 00 00 CC` (see Phone status) | official app code | unverified on the RTR 200 4V |
| Signal bars | the phone's signal level, 0 to 4. iOS has no public API for the bar count, so Kestrel can only send a fixed value chosen by the owner, or 0 | official app code | unverified on the RTR 200 4V |
| Missed calls, unread messages | one byte each. Kestrel always sends 00 | official app code | unverified on the RTR 200 4V |
| Battery bars | 0 to 5. Percent 0-9 gives 0, 10-19 gives 1, 20-39 gives 2, 40-59 gives 3, 60-79 gives 4, 80 and above gives 5 | official app code | unverified on the RTR 200 4V |
| Start | `57 11` | official app code | unverified on the RTR 200 4V |
| Time | `H` (0x48), hour on a 12-hour clock, minute, PM flag (1 for PM). Midnight is 12 with flag 0 and noon is 12 with flag 1. The decompiled branches are partly garbled, so this is our reconstruction of the intent | official app code; community code claim agrees | unverified on the RTR 200 4V |
| Keep-alive | `4C 5B` | official app code | unverified on the RTR 200 4V |
| Not built yet | navigation (`N`, `O`), caller name (`C`), SMS (`I`), clear caller (`44 01`), missed calls (`P`), disconnect (`57 FF`), crash (`52 01`), alert text (`J`), low-fuel distance (`E 51`). Navigation is for the navigation milestone; the rest are not needed yet | official app code | unverified on the RTR 200 4V |

## Rider name setting (Kestrel, owner action only)

Prompt 3.7: Settings, Cluster greeting. The owner types a name; Kestrel sends it to the cluster only when the owner taps Send to bike and confirms a dialog that shows the text, the exact bytes and that the name stored on the cluster will be replaced.

| Item | Value |
| --- | --- |
| Record | `4D`, the name's ASCII bytes, `24`. For example the text `Rider` is `4D 52 69 64 65 72 24` |
| Accepted text | ASCII letters, digits and single spaces, trimmed, repeated spaces collapsed, 1 to 16 characters (the limit the official app applies; see Text limits for what the cluster is known to accept). `$`, control characters and everything else are refused, not replaced. An empty name is refused; there is no clear action |
| When it is sent | exactly one write to 5502, without response, per confirmed tap, and only while the stream is live. Never in the opening sequence, never on connect, reconnect, restore or launch, never queued, repeated or retried. The button is off while sending and for 10 s after a send |
| Storage | the typed name and the time of the last send stay in this phone's UserDefaults. Not in SwiftData or iCloud. The cluster's stored name cannot be read back |
| Logs and exports | the name never appears. The write is logged and exported as "M record sent (rider name, N characters)" with the bytes masked: `4D`, `XX` per character, `24` |
| Demo data | the same screen works against the mock, which logs the same masked line and writes nothing |

## Phone-status network byte

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| No service or unknown | 0 | official app code | unverified on the RTR 200 4V |
| 2G | 1 | official app code | unverified on the RTR 200 4V |
| 3G | 2 | official app code | unverified on the RTR 200 4V |
| LTE | 3 | official app code | unverified on the RTR 200 4V |
| 5G, official path | 0. The app's N112 helper has no case for 5G (NR), so it falls through to 0 | official app code | unverified on the RTR 200 4V |
| 5G, community choice | 3. One community driver sends 3 for LTE and 5G after seeing an empty signal indicator on a 5G phone. **[community only]** | community hardware claim | unverified on the RTR 200 4V |
| What Kestrel sends | class 0 unless the owner sets Network type to Automatic. Then 2G, 3G and LTE map as above and 5G follows the owner's 5G setting: Show 5G as 4G (class 3, the default) or Show nothing on 5G (class 0, as the official app). See Phone status | n/a | class 3 for 5G unverified on the RTR 200 4V |

## Phone status (Kestrel, prompt 3.8)

Settings, Cluster phone status, decides what the opening sequence's three `X` writes carry. With both settings Off, `X` is `58 00 04 00 00 00`, as every connection has sent so far.

| Item | Value |
| --- | --- |
| Record | `58 SS BB 00 00 CC`. SS is signal bars 0 to 4, BB is battery bars 0 to 5 (Kestrel keeps 4), the two bytes after BB are always 00, CC is the network class 0 to 3. Values outside these ranges cannot be built |
| Signal bars | Off (0, the default) or Fixed 1 to 4. iOS gives apps no signal strength, so the value never follows the phone |
| Battery bars | always 4. The phone's battery is not read |
| Network type | Off (class 0, the default) or Automatic. Automatic reads the phone's radio access technology (CoreTelephony `serviceCurrentRadioAccessTechnology`, the data service's entry when there are several SIMs, otherwise the first) once, when the sequence's records are built |
| Class from the radio access technology | GPRS, Edge, CDMA1x: 1. WCDMA, HSDPA, HSUPA, CDMA EV-DO Rev 0, A and B, eHRPD: 2. LTE: 3. NR and NRNSA: the 5G setting (3 by default, or 0). None or unknown: 0 |
| When it is sent | only in the opening sequence, three times 200 ms apart, once per connection, and once per tap of the Developer screen's phone status test (while the stream is live, at least 1.5 s between taps). Never refreshed when the signal, battery or network changes, never resent on reconnect beyond the opening sequence, never retried |
| Privacy | only the radio access technology is read, and only the mapped class is logged or exported. No carrier, SIM, phone number or subscriber information is read |
| Logs and exports | the log has "Opening sequence phone status: signal S, battery B, class C" with the sources, then each `X` write with its bytes. A Developer send is logged as "Phone status sent: signal S, battery B, class C". The export adds the resolved values to the session's opening sequence (`phoneStatus`), each Developer send (`phoneStatusTests`), and the owner's notes: signal bars on the dash, network type on the dash, and the step after which the Bluetooth icon appeared |

**Pending on the RTR 200 4V:** no signal value other than 0 and no class other than 0 has been sent to this bike yet (the captures to date hold only `58 00 04 00 00 00`). Whether the dash draws bars or a network type from these values, whether it needs them inside the opening sequence rather than later in the connection, and what class 3 shows on a 5G phone are all untested. The defaults stay Off until the Developer test has been run on the bike.

## Text limits

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Character set | the app writes UTF-8. Kestrel writes printable ASCII only and replaces anything else, including `$`, with `?` so that the terminator cannot appear inside the text | official app code | unverified on the RTR 200 4V |
| Terminator | `$` (0x24) ends every text record | official app code | unverified on the RTR 200 4V |
| Device name, rider name | 16 characters | official app code | unverified on the RTR 200 4V |
| Rider name accepted by the cluster | at least 11 characters: the name the official app stored was 11 characters long. The true maximum is unknown. Kestrel's setting allows 16, the official app's limit | owner report; official app code | 11 confirmed; 12 to 16 untested on the bike |
| Caller name | 18 characters | official app code | unverified on the RTR 200 4V |
| Inbound `J`, `K` text | 18 bytes after the tag, fixed length | official app code | unverified on the RTR 200 4V |

## Inbound records

Each notification carries one or more records. A record is an ASCII tag byte followed by a fixed number of bytes. Lengths include the tag byte.

The lengths come from how many bytes each of the app's parse helpers takes after the tag. The app's loop increments, as decompiled, add up to different lengths for several tags; the decompiler appears to have merged shared tail code, so we do not rely on them. The helper lengths agree with the community table for every tag the app handles.

| Tag | Length | Meaning | Evidence | Status |
| --- | --- | --- | --- | --- |
| `A` | 3 | speed, unit flag | official app code | unverified on the RTR 200 4V |
| `T` | 2 | one raw byte; the app labels it a TL/TR status | official app code | unverified on the RTR 200 4V |
| `O` | 5 | odometer (3 bytes), unit flag | official app code | unverified on the RTR 200 4V |
| `F` | 2 | fuel bars | official app code | unverified on the RTR 200 4V |
| `D` | 3 | two raw bytes; the app labels them a service reminder | official app code | unverified on the RTR 200 4V |
| `E` | 2 | warning byte; the app labels it a malfunction lamp with values 0 to 3 and FF. A community driver saw it alternate 00/02 at idle. Meaning unconfirmed | official app code; community hardware claim | unverified on the RTR 200 4V |
| `R` | 3 | RPM (2 bytes) | official app code | unverified on the RTR 200 4V |
| `Z` | 3 | average speed, unit flag | official app code | unverified on the RTR 200 4V |
| `I` | 3 | top speed, one byte the app ignores | official app code | unverified on the RTR 200 4V |
| `Q` | 3 | best 0-60 time in tenths of a second, one unused byte | official app code | unverified on the RTR 200 4V |
| `P` | 2 | gear | official app code | unverified on the RTR 200 4V |
| `B` | 2 | location tag; the app answers a positive value with `57 01` ten times | official app code | unverified on the RTR 200 4V |
| `Y` | 2 | handlebar call button; 1 makes the app reject the incoming call | official app code; community code claim | unverified on the RTR 200 4V |
| `L` | 2 | lean byte, ignored by the app when 0 or FF | official app code | unverified on the RTR 200 4V |
| `W` | 2 | cluster event byte (for example fuel-station prompt accepted or rejected, crash alert cancelled) | official app code | unverified on the RTR 200 4V |
| `J` | 19 | 18-byte text | official app code | unverified on the RTR 200 4V |
| `K` | 19 | 18-byte text | official app code | unverified on the RTR 200 4V |
| `S` | 2 | service-due byte | official app code | unverified on the RTR 200 4V |
| `U` | 9 | vehicle id, software id, then a 6-byte hardware address. Kestrel keeps it raw and never logs it in docs | official app code | unverified on the RTR 200 4V |
| `C` | 3 | distance to empty (2 bytes) | official app code | unverified on the RTR 200 4V |
| `V` | 2 | heartbeat, about every 75 ms. Not in the app's parser. **[community only]** Kestrel accepts it as a raw record so that it does not break parsing of the records after it | community hardware claim | unverified on the RTR 200 4V |
| `G` | unknown | the app recognises the tag but reads nothing from it. One community driver decodes a 2-byte mileage value it marks unverified. Kestrel treats `G` as unknown | official app code; community code claim | unverified on the RTR 200 4V |

Differences between the app's parser and Kestrel's:

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Records split across notifications | the app parses each notification on its own and reads zeros past the end. Kestrel buffers the incomplete record and finishes it with the next notification | official app code | unverified on the RTR 200 4V |
| Unknown lead byte | the app skips one byte and tries again. Kestrel does not guess: it reports the remaining bytes as unparsed, clears its buffer and starts fresh with the next notification, so the packet log shows exactly what arrived | official app code | unverified on the RTR 200 4V |
| Tag case | the app also matches lowercase tags. Kestrel matches uppercase only, so a lowercase lead byte shows up as unparsed | official app code | unverified on the RTR 200 4V |

## Field decoding

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Speed | byte 1, unsigned. FF means no reading (the app shows 0; Kestrel keeps the last known speed). Byte 2 is the unit: 0 km/h, 1 mph | official app code; community code claim agrees | unverified on the RTR 200 4V |
| Miles to kilometres | divide by 0.621371. The app truncates to whole numbers; Kestrel keeps fractions | official app code | unverified on the RTR 200 4V |
| RPM | bytes 1 and 2, big-endian. The app reads them as signed, which only matters above 32767 | official app code; community code claim agrees | unverified on the RTR 200 4V |
| Gear | byte 1, unsigned. 0 is neutral, otherwise the gear number | official app code; community code claim agrees | unverified on the RTR 200 4V |
| Odometer | bytes 1 to 3, big-endian, in tenths of a km. Byte 4 is the unit flag: 0 km. The app reads 1 as miles; Kestrel leaves any flag other than 0 unconverted | official app code; community code claim agrees; first on-bike trial | confirmed on the RTR 200 4V for flag 0 |
| Fuel | byte 1 is the bar count on the gauge, no offset: 1 to 8, 8 = full. The community "value minus 1" reading with 9 for full does not fit this bike. Kestrel shows 0, FF or anything above 8 as unknown | official app code; first on-bike trial | confirmed for a full tank; lower values not yet captured |
| Distance to empty | bytes 1 and 2, big-endian. No unit flag; assumed km. The RTR 200 4V never sends it | official app code; first on-bike trial | confirmed absent on the RTR 200 4V |
| Top speed | byte 1, unsigned, km/h. Byte 2 is not read by the app | official app code; first on-bike trial | confirmed on the RTR 200 4V |
| Average speed | byte 1, unsigned. Byte 2 is the unit, as for speed. A per-ride figure | official app code; first on-bike trial | confirmed on the RTR 200 4V |
| Warning byte | raw, meaning unconfirmed | official app code | unverified on the RTR 200 4V |
| Handlebar button | raw | official app code | unverified on the RTR 200 4V |

## Odometer scale

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| Tenths of a km (Kestrel) | raw value divided by 10 gives km, shown with one decimal as the cluster does. `N112Odometer.rawUnitsPerKilometre` is 10 | official app code; community code claim agrees; first on-bike trial | confirmed on the RTR 200 4V: the decoded value matched the cluster to the tenth |
| Whole-kilometre reading (alternative) | raw value is whole km. **[community only]** | community code claim | ruled out on the RTR 200 4V |

## Do not touch

| Item | Working value | Evidence | Status |
| --- | --- | --- | --- |
| 5503 | never write data to it | our nRF scan; community hardware claim | rule |
| TI maintenance service `f000ffd0`, characteristic `ffd1` | never write to it. It is likely a firmware or maintenance channel | our nRF scan | rule |
| Generic Access | never write to it | our nRF scan | rule |

## Verification still needed

A passive capture of the official app connecting to the bike should confirm:

- Which handles the app subscribes to and writes, and that the writes go to 5502 without response.
- The opening order: `V`, three `X`, `57 11`, then `H` and `M`, and the delays between them.
- That no challenge, checksum or encrypted frame appears at any point.
- The keep-alive bytes and period, and whether the lean byte changes with speed.
- What the network byte is on a 5G phone and what the cluster shows for it.
- Whether the official app sends signal bars other than 0 on iOS, where no bar count is available.
- Which inbound tags arrive, how they are packed into notifications, and whether `V` heartbeats and `G` records appear.

The bike trials (prompts 3.2 and 3.3) should then confirm:

- Speed, RPM and gear against the cluster's display while riding.
- The odometer scale against the cluster's displayed odometer.
- The fuel bar scale against the gauge, from full to low.
- Distance to empty, top speed and average speed against the cluster's trip screens.
- What the warning byte and handlebar button values mean.
- That the cluster accepts the rider name, device name, time and phone status, and shows them correctly.

## First connection trial

Prompt 3.2, read-only: Kestrel connects, enables notify on 5501 and reads Device Information and 5504 once. It writes nothing. The owner fills these tables in after testing; the rows filled in below come from the on-bike captures.

Date, bike state (ignition, engine) and iOS version: 2026-12-09, ignition on, engine off. iOS version not recorded.

What arrived on 5501 without any write:

| Time after notify | Bytes | Notes |
| --- | --- | --- |
| 0 to 58 s | none | nothing arrives on 5501 until START is written |

Device information:

| Characteristic | Raw bytes | ASCII |
| --- | --- | --- |
| Model number (2A24) | | |
| Serial number (2A25) | redacted | redacted |
| Hardware revision (2A27) | | |
| Firmware revision (2A26) | | |
| Software revision (2A28) | | |
| 5504 | | |

Idle pattern:

| Pattern | Repeat interval | Changes with ignition or engine |
| --- | --- | --- |
| none | | the bike sends nothing before START |

Notify behaviour:

| Question | Observed |
| --- | --- |
| Notify on 5501 enabled without pairing | no: it needs passkey pairing, once per bond |
| Time from connect to notify enabled | 7 to 10 s on the first connection after the bike was removed from the phone (the pairing pop-up), then about 60 ms |
| Disconnects without a write, and after how long | two read-only connections ended with CBError 6 after 39 s and 58 s; whether the ignition was switched off was not recorded |
| Anything iOS asked for (pairing, permission) | the iOS pairing pop-up, with a number shown on the bike's display, on the first connection after the bike was removed from the phone |

## Write trial

Prompt 3.3: the first writes to the bike. Each step is sent by hand from the Developer screen after a confirmation that shows the bytes, to 5502 without response and nowhere else, followed by a 10 second listening window. The owner fills these tables in after testing.

Date, bike state (ignition, engine), iOS version and network class byte used: 2026-12-09, ignition on, engine started after the last step. iOS version not recorded. Network class 0.

Send V (`56 4B 65 73 74 72 65 6C 24`, "Kestrel"):

| Bytes sent | What came back on 5501 | Cluster behaviour |
| --- | --- | --- |
| `56 4B 65 73 74 72 65 6C 24` | nothing | no Bluetooth icon after V alone (owner note) |

Send X, three times 200 ms apart (`58 00 04 00 00 00`, or `58 00 04 00 00 03` with network class 3):

| Bytes sent | What came back on 5501 | Cluster behaviour |
| --- | --- | --- |
| `58 00 04 00 00 00` three times, 213 and 204 ms apart | nothing | the connection message, greeting, Bluetooth icon and battery indicator appeared after X or START (owner, from memory) |

Send START (`57 11`):

| Bytes sent | What came back on 5501 | Cluster behaviour |
| --- | --- | --- |
| `57 11` | the stream, 97 ms later: the snapshot, then a notification every 75 ms | see X |

Send H (`48`, 12-hour hour, minute, PM flag, from the phone clock when the confirmation opens):

| Bytes sent | What came back on 5501 | Cluster behaviour |
| --- | --- | --- |
| `48`, hour, minute, `01` (PM) | no change in the stream | whether the clock took it is not known |

Send M (`4D 52 69 64 65 72 24`, "Rider"):

| Bytes sent | What came back on 5501 | Cluster behaviour |
| --- | --- | --- |
| `4D 52 69 64 65 72 24` | no change in the stream | nothing seen at the time. The cluster stored the text: the next day's greeting showed it, with no M sent |

## Opening sequence (Kestrel, automatic)

Prompt 3.5: the already approved write-trial records, sent by Kestrel on its own once per connection. It is behind a Developer toggle ("Run the opening sequence after connecting", off by default), and a button sends it once after a confirmation that shows every byte. Everything goes to 5502, without response, through the same guarded write as the write trial.

| Order | Record | Bytes | Wait before it |
| --- | --- | --- | --- |
| 1 | V | `56 4B 65 73 74 72 65 6C 24` ("Kestrel") | 500 ms after notify on 5501 is confirmed |
| 2 | X 1 of 3 | `58 00 04 00 00 00` (network class 0) | the gap |
| 3 | X 2 of 3 | `58 00 04 00 00 00` | 200 ms |
| 4 | X 3 of 3 | `58 00 04 00 00 00` | 200 ms |
| 5 | START | `57 11` | the gap |
| 6 | H | `48`, 12-hour hour, minute, PM flag, from the phone clock | the gap |

- The gap is 500 ms by default, the value proven on the bike, and can be set from 100 to 1000 ms in the Developer screen. Shorter gaps are untested. A gap the owner set is kept.
- It runs at most once per connection. A failed or refused write, a link drop, Disconnect, Stop or a source switch stops it, and nothing more is sent. Nothing is retried. On a manual Developer connection Kestrel does not reconnect; automatic connections are described under Connection manager.
- M is not part of it. The cluster stores the M text persistently and greets with it, so any M write needs the owner's approval of the exact text and is never automatic.
- Which of these records the stream, the connection message, the Bluetooth icon and the battery indicator strictly need is not yet known. On the first trial, data started only after START.
- After START, the Developer screen shows the time to the first record, records per second over the last 5 s, and a stall notice after 3 s without a record. A stall is only noted: nothing is resent.

The owner fills these tables in after testing; the rows below come from the first automatic trial.

Date, bike state (ignition, engine), iOS version and gap used: 2026-12-10, ignition on, engine started and stopped in the first of two connections. iOS version not recorded. Gap 500 ms, X repeats 200 ms.

| Record | Sent at (s after notify, two connections) | What came back on 5501 |
| --- | --- | --- |
| V | 0.535, 0.504 | nothing |
| X 1 of 3 | 1.066, 1.033 | nothing |
| X 2 of 3 | 1.280, 1.248 | nothing |
| X 3 of 3 | 1.494, 1.462 | nothing |
| START | 2.028, 1.996 | the stream, 127 and 105 ms later |
| H | 2.553, 2.530 | no change in the stream |

| Cluster | Seen | When, relative to START |
| --- | --- | --- |
| Connection message | yes | unknown |
| Greeting | yes, with the M text stored from an earlier connection | unknown |
| Greeting without M | yes | unknown |
| Bluetooth icon | yes | unknown |
| Battery indicator | yes | unknown |
| Clock matches the phone after H | consistent, not proven: the dash may already have been right | |

| Stream health | Value |
| --- | --- |
| START to first record | 127 and 105 ms |
| Records per second | 20.4 to 21.6 |
| Stalls | none |
| How the link ended at ignition off | the stream stopped, then CBError 6 about 2.03 s later |

## Connection manager (Kestrel, automatic)

Prompt 4.1: once a bike is paired, `BikeConnectionManager` (BikeKit) connects to it on its own. Everything it does goes through `BLEBikeService` and the same guarded write to 5502; there is no second central manager and no second write path.

**Pairing.** Settings, My bike, Pair bike. Bluetooth permission is asked for only here. The scan has no service filter and keeps names starting with TVS (shown masked). The owner picks one; Kestrel connects, enables notify on 5501 and sends the opening sequence once, so the cluster reacts. On a new bond iOS shows its own passkey pop-up while notify is being enabled; Kestrel adds no pairing screen and only shows "Complete the pairing process" in the pairing sheet, Settings and Home, from the moment the app goes inactive during setup or 3 s after notify was requested without a confirmation, until notify is confirmed or setup ends. Only when the sequence has gone out is the peripheral identifier stored, on this phone only (UserDefaults, never synced or exported), and the source set to Real bike. Re-pairing replaces it. Two TVS-named devices can be in range, so the bike is always found by its stored identifier, never by name.

**States**, exposed as one value: unpaired, demo data, connect automatically off, Bluetooth off, Bluetooth not allowed, Bluetooth unavailable, waiting for the bike, linking (pairing only: iOS reports nothing between a pending request and the link), discovering, enabling notify, starting the stream, connected with no data, live, bike off, failed (reason and step), paused by the owner.

**The single pending request.** When the bike is paired, Connect automatically is on, the source is Real bike and Bluetooth is on, Kestrel asks iOS for the remembered peripheral and calls connect with no timeout. iOS completes it when the bike appears. There is never more than one outstanding, and Kestrel never scans for it.

- On the link: discover services, then enable notify on 5501 within 20 s of the link coming up. The limit becomes 60 s from link up once the app has been inactive during setup or the pairing line has been shown, and is always 60 s when pairing: the pairing pop-up took 9.5 s from link up on the bike. Past the limit setup stops with a plain message. A notify failure that iOS reports as insufficient authentication or encryption stops with "The bike needs to be paired. Enter the number shown on the bike's display when iOS asks." Neither is retried. Then the opening sequence, once per connection, whatever the Developer toggle says. The Developer toggle still governs manual Developer connections only.
- Live when the first record arrives. No record within 5 s of START shows "connected, no data"; nothing is resent. On a manual Developer connection with the sequence off, the state stays "starting the stream" until START is written, and the no-data timer starts at that write; the cause says the opening sequence was not run on this link. A restored link whose sequence already ran times from notify.
- A stall (3 s without a record) is shown in the status text only.

**Ignition off.** When the link ends after notify was confirmed, the state is bike off and the last-known values are kept. A CBError 6 timeout is treated as the expected ignition-off ending, not an error; any other cause takes the same path and shows its own wording. Consumers see one disconnect per ignition cycle: while the request is pending the published status stays disconnected. The pending request is issued again only after the disconnect and no sooner than 5 s after it.

**Stops, no retries.** A connect that iOS refuses or fails, a failed discovery, a failed or late notify, a link that ends before notify is confirmed, and a refused sequence write each stop the manager with the reason and the step. It does nothing more until the owner presses Retry in Settings or turns Connect automatically off and on. A sequence write failure also ends the link.

**Owner control.** Disconnect or Stop in the Developer screen pauses automatic connecting until the owner presses Reconnect in Settings or turns Connect automatically off and on. Switching to demo data, turning Connect automatically off, forgetting the bike and starting a pairing each cancel the pending request or end the link, with their own wording in the log.

**Background and restoration.** Kestrel declares the `bluetooth-central` background mode (no other mode was added) and gives its central manager a restoration identifier, created at launch whenever the source is Real bike. When iOS relaunches Kestrel for the bike:

- a restored connected link is treated as unverified: services are discovered and notify enabled again, and the opening sequence is sent only if it did not already run on that link (a device-local flag set when the sequence starts and cleared on every disconnect);
- a restored pending request is kept as the one request;
- with no link, the request is issued again;
- anything restored that is not the paired bike, or while automatic connecting is not active, is cancelled.

Bluetooth never starts location updates. Ride recording, the parked spot and the Live Activity keep their own triggers on the connection state.

**Logged and exported.** Every state change with its cause, each request issued or cancelled, restoration events, the sequence start, every scan stop with its reason, owner markers, and changes of the riding mode (heartbeat, with the mode names), cluster event and gear values go into the real bike's traffic log. A heartbeat is not logged on its own; its bytes stay in the session's chunks. The log takes the source's entries in batches a few times a second, and the traffic stream holds 4,000 entries per consumer; if a consumer ever falls further behind, a line says how many entries were dropped. The capture export sorts the log by time and keeps the original order as a sequence number. Its `connectionManager` section has the state history and, per connection, manual ones included, the request, link, discovery, notify, START, first and last record times, the seconds connected and the seconds from the last record to the disconnect. No identifiers appear in either.

**Proven on the bike:** ignition off ends the link with CBError 6 about 2 s after the stream stops (two connections, owner confirmed).

**Not yet proven on the bike:** how long iOS takes to complete the pending request after the ignition comes on; whether iOS relaunches Kestrel for the bike after it was suspended or ended by the system (a force-quit cancels the request); whether a restored link still streams; whether the link holds for 10 minutes or more without a keep-alive; and the battery cost of a pending request.

The owner fills these tables in after field testing.

Date, iOS version, phone state (foreground, background, locked):

| Check | Result |
| --- | --- |
| Pairing: the cluster reacted to the bike picked | |
| Home matches the cluster (odometer, fuel) | |
| Ignition off: how the link ended (exact cause text) | |
| Ignition off: parked spot set once | |
| Ignition on, app in the foreground: reconnected, seconds to live | |
| Ignition on, app in the background or locked: reconnected, seconds to live | |
| After a force-quit: did iOS relaunch Kestrel | |
| Connected 10 minutes or more: did the link or the stream stop | |
| Bluetooth off and on: reconnected | |

| Connection | Request to link (s) | Link to discovery (s) | Discovery to notify (s) | START to first record (s) | How it ended |
| --- | --- | --- | --- | --- | --- |
| 1 | | | | | |
| 2 | | | | | |
| 3 | | | | | |

## Community references

- https://github.com/Pavanayi1/tvs-dash (MIT)
- https://github.com/anas43950/TVSRideCompanion (CC BY-NC 4.0; the N112 material is on its `apache-rtr-160-4v-support` branch)
- https://github.com/athulkrishna2015/TVSRideCompanion (CC BY-NC 4.0)
- https://github.com/rohit-adak/revtale (GPL-3.0; a different protocol family)

Kestrel is MIT. Only facts are taken from these sources. No code, tables or prose are copied.
