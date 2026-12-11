---
name: "tangoshell"
description: "Build, restyle or lint anything in the tangoSHELL design system (theory v2): web pages and artifacts, terminal scripts, films, copy. Use whenever tangoSHELL, t▸, ember, soot or the tango look is mentioned."
---

# t▸ TANGOSHELL · theory v2

tangoSHELL is not a terminal skin. It is a surface you can audit: every mark is backed, at its true resolution, with its age, in a grammar the reader can predict, under one declared colour.

**Thesis.** A surface is a replayable function of real state. It shows only what the machine knows, at the resolution it knows it, with the age at which it knew it, in a grammar the reader can predict, and any mark can say why it is there.

The premise: in a terminal, display, log and input are the same text. tangoSHELL keeps the web's reach (touch, colour, sound, phones) and imports that property: the surface is the record. A progress bar that eases, a skeleton loader and a spinner with nothing behind it all perform state instead of reporting it. Do not build those.

Every rule below traces to a law. A choice that traces to no law is taste: allowed, but declare it as taste.

## The four laws

**L1 · TRUTH.** Every mark is exactly one of: a reading (real state), a label (names a reading), a frame (scopes readings), a control (offers an action).
- Test: point at any mark, say which kind it is and what backs it. No answer: `✕ fake`.
- Runtime form: any reading can answer `why` with `source ..... age ..... precision`.
- Selection: a reading appears only if a decision depends on it. The rest goes behind `--json`.
- Real data only. Use what the host really reports (viewport columns and rows, devicePixelRatio, hardwareConcurrency, timezone, clock, storage, real counts). Never invent a meter, counter or timestamp.

**L2 · RESOLUTION.** Displayed precision equals measured precision, never more and never less.
- Value: exact counts in digits. Estimates and ratios on a dither meter `░▒▓█` (five levels with the empty cell). A meter over a known exact count is as wrong as `91.374%` over a guess.
- Time: motion is stepped. Each frame is a state the system actually held, and the step cadence equals the sampling rate. No easing, no CSS transitions, no tweening.
- Unknown is `--`, never zero. Bounded is `±n`. A held value always shows its age.
- Test: every digit and frame could be logged as true at its timestamp. No: `✕ smooth` or `✕ precision`.

**L3 · GRAMMAR.** Few forms, one meaning each, identical everywhere.

| form | meaning |
|---|---|
| `t▸` | this is a tangoSHELL surface |
| `── TX label ──` | a section begins |
| `⌜ ⌝ ⌞ ⌟` | the extent of a group (corner ticks, never a full box) |
| `key ..... value` | a reading with its name (leaders computed from measured width) |
| `░▒▓█` | a quantity at five-level resolution |
| `[ OK ]` `[WARN]` `[FAIL]` | the outcome of a check |
| `✕ word` | an error of category word |
| `[ verb ]` | a control |
| `▸ you` / `◂ shell` | who is speaking |
| `exit n` | how the last action closed |

- Projection rule: the structure is the object `--json` prints. The visual surface, `--plain`, plain text and screen-reader speech are projections, and meaning survives each. Colour, motion and glyph shape only add reading speed.
- Every meter carries a text equivalent (`buffer 6 of 8`). Frames are marked as presentation for screen readers.
- Redundancy across channels (colour plus form plus text) is required. Redundancy within a channel (box plus corner ticks) is noise.
- Test: render plain, as text, through a screen reader. Same facts each time. No: `✕ usage`.

**L4 · AFFORDANCE.** A control states what it will do.
- Label is a verb and, where needed, a target: `[ restore score ]`, not `[ ok ]` or a bare icon.
- After it acts, the surface reports how it closed: `0 ok · 1 warn · 2 usage · 3 failed · 4 crashed`.
- An irreversible action says so before it is pressed.
- Touch target at least 44 px both ways, whatever the glyph width.
- Test: before pressing, the reader can say what will happen; after, how it ended. No: `✕ silent`.

## KEY: the one declared taste

Key hue = 38° OKLCH, ember. Orange, because tango. The rest of the palette is computed from it. Soot, the typefaces and warmth are declared taste, not derived.

## HEAT: age is mandatory

Every reading has a validity period `v` (a clock: 1 s; a ping: about 10 s; a boot check: the session).

| state | age | ink |
|---|---|---|
| hot | `< v/4` | ember |
| warm | `< v` | bone |
| held | `≥ v`, still shown | plum |
| expired | not shown | `--` |

- Heat steps only at threshold crossings, so a cooling surface is not idle animation.
- Age also has a text form: `ping 42 ms · 18 s ago`.
- Residue: when a mark moves or is removed, its old cell keeps a plum trace for a fixed tick count. This replaces tweening and keeps object constancy.

## Colour (measured, on soot)

**chroma is temperature · hue is role · lightness is priority.**

| ink | hex | use |
|---|---|---|
| soot | `#0E0B0A` | ground |
| soot2 | `#15110F` | raised ground, sparingly |
| dim | `#5C4A42` | frames and leader dots only, never text (2.35:1) |
| ash | `#8A7C73` | secondary text |
| bone | `#E8DED6` | primary text |
| ember | `#D0623F` | key · live heat · the only accent |
| auburn | `#B5452A` | marks: `t▸`, corners, active |
| plum | `#8E5C95` | held heat · memory · residue marks |
| plum-text | `#9D6BA4` | whenever plum carries text (4.74:1) |
| verdigris | `#5FA48F` | the cold instrument · measurement |
| ok / warn / fail | `#6B9E78` / `#D9A441` / `#C94A4A` | only inside status tags or on `✕` |

- Three inks, three jobs. Ember is live heat and the only ink that means "look here, now". Plum is heat held as memory. Verdigris has no red in it: it is the instrument that measures and does not take part. Never use plum or verdigris as decoration or as a second accent.

## The three roles (colour roles v3)

Green (verdigris, hue ~145) and purple (plum, hue ~295) are orange's split-complements: they sit on either side of orange's opposite (~218), so they close on orange from both sides, and all three mixed settle toward neutral. Orange explodes with ideas; green and purple mould it into something good.

| ink | question | role | apex | impression |
|---|---|---|---|---|
| orange (ember) | what if? | heat, ideas, abundance; formless alone | abundance that holds: growth along structure, pruned | joy |
| green (verdigris) | does it work? | structure, use, care for the person on the other end: grid, 44 px, the passing test | the click: two parts lock, a line finds level and bears weight | relief, trust |
| purple (plum) | is it right? | taste, judgement, restraint: knowing what to cut and remembering why | the cut that reveals: most is removed, a ghost of the cut stays | calm, clarity |

- Green without purple is functional and soulless. Purple without green is beautiful and useless. Orange alone is an explosion. Good work is orange that has passed through both.
- In UI these roles stay consistent with the inks above: verdigris measures and checks (does it work), plum holds residue and history (why it was cut or kept).
- Orange stays home and the only accent; green and purple appear when something is being made to work or made right, never as decoration.
- tangoSHELL is a family, not one look: pixel, text, cyber-classical engraving, plain mundane surfaces. Retro is one dialect. What stays fixed: the t▸ mark's shape, key hue 38, the three roles, the grammar. Each project may open with its own version of the logo.
- The neutrals are ember with the chroma removed. Keep new neutrals in that hue family at chroma under .03.
- A new ink must place its chroma consistently with its temperature, or it is `✕ hue`.
- Verdigris sits near status ok, ember near status fail. Form separates them: status colour lives only in a bracketed tag or on `✕`.
- No shadows, no gradients, no rounded pills, no solid fills where dither can carry it.

## Sound (when a piece has sound)

- The colour wheel maps to the circle of fifths with the key on D. Ember D, verdigris F♯, plum B♭ (an augmented triad). The complement is the tritone.
- Ember plays a tango 3-3-2 pulse only while something is hot. Plum is a low pad that grows with residue. Verdigris is short sine ticks for measurements.
- Sound events land on the same clock ticks as the picture. Sound is off until the person turns it on. Silence when idle.

## Voice

- Every declarative sentence is a claim that could be false. If it cannot be false, cut it.
- Facts joined with ` · `. Lowercase prose, UPPER only for labels and app names. Literals keep their case.
- Errors: `✕ word`, then `why .....` and `try .....`. Words from a closed list: `overflow usage unreachable fake smooth precision hype contrast silent stale idle hue`.
- No apology, no exclamation, no hype, no emoji.
- No poetic language for its own sake. A metaphor is allowed only when it names something the system actually does (heat, residue, ember) and the mapping is defined.
- before: `Oops!! Sorry, we couldn't connect to the server` · after: `✕ unreachable · host did not answer · try again or check the route`

## The feel: benevolently alien

The vocabulary is strange (heat, dither, corners, soot). The grammar never varies, so it is learned in minutes. Comfort is the absence of the need to verify. Aim for work that is complex, abstract and industrial, and that still welcomes the person in: show what can be touched and what the touch did. A fake count in dither looks more credible than the same fake in a glossy UI, so lint the work, do not just style it.

## Web surfaces and artifacts

- Phone first. Design for a narrow iPhone in portrait, touch only, no typing required. A command line may sit alongside as an option.
- Measure the real column count and compute layout from it. Dot leaders and ledgers are recomputed per width. A line wider than the screen is `✕ overflow`.
- Monospace cells. VT323 for titles, IBM Plex Mono for the rest (taste, declared). Choose single-width glyphs. For anything that must not drift on iPhone, draw glyphs per cell on a canvas instead of trusting the font.
- Motion only on a real clock tick and only when state changes. Honour `prefers-reduced-motion`.
- A boot (POST) screen is allowed only if every line is a real check of the host, and it is skippable.
- Untried controls may blink on the beat. Every touch gets a visible answer.
- Offer the projections where they make sense: plain, no-anim, json.

## Films and self-playing pieces

- One clock drives picture and score. Scenes cut, they do not fade.
- Show the theory with real material: the device's real numbers, real captured script output.
- Captions follow the voice rules. Slow, no flashing.

## Scripts (PowerShell first, Python alongside)

- Width from the real terminal (`$Host.UI.RawUI.WindowSize.Width`, then `[Console]::WindowWidth`, then 80; `$COLUMNS` in Python). Ledgers never overflow.
- Source stays ASCII. Glyphs from code points (`[char]0x25B8` for `▸`, `0x2591`..`0x2588` for dither, `0x2715` for `✕`). Set console output encoding to UTF-8.
- Corner ticks need a font with single-width `U+231C`–`U+231F` (Cascadia Mono). Fall back to `┌ ┐ └ ┘` at corners only.
- 24-bit ANSI colour. Honour `NO_COLOR`. Flags: `-Plain -NoAnim -Json -Strict` (`--plain --no-anim --json` in Python).
- Progress only from real counts. No spinner without a counter. Redraw only when a counter changes. One line per fact.
- Exit codes `0 ok · 1 warn · 2 usage · 3 failed · 4 crashed`, with a try/catch wrapper so a crash exits 4. Known seam: shells and CI treat non-zero as failure. Theory v2 says scripts exit 0 on warn unless `-Strict`; the existing toolkit exits 1 on warn. Match the toolkit already in use and state which rule applies.

## Lint before delivering

Check the work against each mark and fix what you find:

`full-box` closed border · `smooth` easing or tween · `fake` unbacked reading · `precision` more digits than measured · `hype` · `apology` · `emoji` · `shout` uppercase outside labels · `overflow` wider than measured columns · `hue` status colour outside a tag, or a second accent · `idle` animation with no state change · `silent` action with no outcome · `contrast` text under 4.5:1 on soot · `stale` held value with no age.

When a piece bends a rule on purpose (for example more than one ink, or sound), say which rule and why.