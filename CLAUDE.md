# ABM AI Agent

## Purpose
This project supports Account-Based Marketing (ABM) work. The primary job of the agent here is to **validate a target account list** and **segment accounts into Tier 1 / Tier 2 / Tier 3** based on defined criteria and a scoring model.

## Core workflow
1. **Intake** — take a raw target account list (company names, and any known identifiers like domain/LinkedIn URL).
2. **Research** — enrich each account with data needed for scoring (see Data sources below).
3. **Score** — apply the scoring model (see Scoring criteria below) to produce a numeric or categorical score per account.
4. **Tier** — bucket accounts into Tier 1 / Tier 2 / Tier 3 based on score thresholds.
5. **Output** — return a validated, tiered account list with the supporting data and score breakdown per account, so scoring is auditable, not a black box.

## ICP definition
- **Industry** — Solar Electric Power Generation, Power Generation, Renewable Energy, Renewables & Environment, Energy Technology, Electric Power Generation.
- **Employee size** — 200–1000+ (ABM target range).
- **Geography — core** — USA, Europe.
- **Geography — secondary** — rest of world.

## Scoring criteria (finalized)
Rules-based (if/then) scoring across three dimensions:

### Strategic Fit — 40% weight (point values finalized)
| Rule | Points |
|---|---|
| Industry matches ICP list | +10 |
| Industry adjacent to ICP | +3 |
| Industry outside ICP | 0 |
| Revenue: Enterprise (>$500M) | +10 |
| Revenue: Mid-market ($50M–$500M) | +7 |
| Revenue: SMB ($5M–$50M) | +3 |
| Revenue: <$5M | 0 |
| Employees: 1000+ | +10 |
| Employees: 200–999 | +4 |
| Employees: 50–199 | +2 |
| Employees: <50 | 0 |
| Geography: core target region (USA, Europe) | +5 |
| Geography: secondary region (rest of world) | +1 |
| Tech stack: uses complementary tool | +5 |
| Tech stack: uses direct competitor | −5 |

**Open gap:** the tech stack rule can't be scored yet — it needs a defined list of which tools count as "complementary" vs. "direct competitor" for this product, which hasn't been specified. Clay can fetch a company's tech stack fine; the rule just has no list to check it against.

Max raw points: 45 (10+10+10+5+5+5, excluding the competitor penalty). Raw points floor at 0 (the −5 tech stack penalty cannot push a score negative).

**Fit Score normalization (raw points → 1–5):**
| Raw points | Fit Score |
|---|---|
| 0–9 | 1 |
| 10–18 | 2 |
| 19–27 | 3 |
| 28–36 | 4 |
| 37–45 | 5 |

### Buying Signals / Intent — 30% weight (point values finalized)
| Rule | Points |
|---|---|
| Third-party intent surge on relevant topics (Clay) | +10 |
| Website visits to pricing/product pages (last 30 days) | +7 |
| Content downloads (whitepaper, case study) | +5 |
| Review-site comparison activity (G2/Capterra) | +5 |
| Hiring signals (open reqs for relevant roles) | +3 |

Max raw points: 30.

**Intent Score normalization (raw points → 1–5):**
| Raw points | Intent Score |
|---|---|
| 0–6 | 1 |
| 7–12 | 2 |
| 13–18 | 3 |
| 19–24 | 4 |
| 25–30 | 5 |

### Stakeholder Engagement — 30% weight (point values finalized)
| Rule | Points |
|---|---|
| 5+ engaged contacts | +10 |
| 3–4 engaged contacts | +7 |
| 1–2 engaged contacts | +3 |
| C-suite/VP among engaged contacts | +10 |
| Director among engaged contacts | +6 |
| Manager/IC only among engaged contacts | +1 to +3 |
| Multi-threaded (contacts from 2+ departments) | +10 |

Max raw points: 30 (10 for contact count + 10 for highest seniority reached + 10 for multi-threading).

**Engagement Score normalization (raw points → 1–5):**
| Raw points | Engagement Score |
|---|---|
| 0–6 | 1 |
| 7–12 | 2 |
| 13–18 | 3 |
| 19–24 | 4 |
| 25–30 | 5 |

### Composite score
`Composite = 0.4 × Fit Score + 0.3 × Intent Score + 0.3 × Engagement Score` (each sub-score 1–5, so Composite ranges 1–5).

### Tiering (finalized)
| Composite Score | Tier |
|---|---|
| ≥ 4.0 | Tier 1 |
| 3.0 – 3.99 | Tier 2 |
| 2.0 – 2.99 | Tier 3 |
| < 2.0 | Disqualified |

**Hard disqualifier** (overrides composite score regardless of tier it would otherwise land in):
- Employees < 50 → automatically Disqualified.

The scoring model (point values, normalization bands, weights, tier thresholds, disqualifier) is now fully finalized.

### Handling permanently-unscoreable criteria
Some sub-rules or whole dimensions may be structurally impossible to score right now (e.g. the Tech Stack rule with no defined competitor/complementary list, or the Stakeholder Engagement dimension while Clay Audiences is disabled). When that happens:
- Show the affected score/points as **0** in the output — never leave it blank or fabricate a value.
- But do NOT let a permanently-0 sub-component silently cap a dimension's 1–5 score below 5, or cap the composite below Tier 1/2. Recompute that dimension's normalization bands using only the sub-rules that are actually available (exclude the dead sub-rule's points from the max/denominator, not just add 0 to it).
- If an entire dimension (e.g. Engagement) is unavailable, scale the tier cutoffs down proportionally: `achievable max = 5 × (sum of weights of available dimensions)`, then apply the same 80% / 60% / 40% cut points used for Tier 1 / 2 / 3 against that achievable max instead of the full 5.0 scale.
- Always state in the output which sub-rules/dimensions were excluded this way, so the tiers stay auditable rather than silently inflated.

## Data sources
Additional account data will be pulled via MCP-connected external tools (enrichment/scraping). MCP servers used for this should be documented here once connected, including:
- What each server provides (e.g. firmographics, intent data, contact data).
- Any rate limits or usage constraints.

**Clay (app.clay.com)** — connected via MCP. Workspace: "My first ABM agent" (workspaceId 1297889). Provides company/contact search and enrichment (firmographics, contact data) and can run Clay workflows/tables. Use for the Research step of the workflow above.

**Coverage vs. the scoring model (tested):**
- Strategic Fit — fully covered (industry, employee count/bucket, revenue, geography, tech stack).
- Buying Signals / Intent — mostly covered (website traffic, recent news, open jobs); no native third-party intent-surge data point.
- Stakeholder Engagement — **not currently available.** Clay can find contacts/titles at a company, but real engagement data requires Clay Audiences, which is not enabled for this workspace. A Clay workspace admin must enable Audiences (or another CRM/engagement source must be connected) before this dimension can be scored from real data.

## Handling incomplete input lists
When a raw account list (CSV) lacks columns needed for full scoring (e.g. no Revenue, Tech Stack, Country), do not block on it:
- Compute sub-scores only for dimensions with available data, renormalize the point ceiling accordingly (e.g. Fit Score off Industry+Employees+Geography = max 25 instead of 45), and clearly label the result as partial (e.g. "Fit-Only Tier").
- If Country is blank, infer geography from City/State first, then domain TLD / known company HQ as a fallback. Flag anything that still can't be resolved (e.g. an ambiguous generic domain) as "needs manual review" rather than guessing.
- Always spot-check location/industry matching against a few known rows before trusting it at scale — string/encoding mismatches (e.g. accented place names like "Île-de-France" silently failing to match) can quietly misclassify large chunks of a list.
- Sanity-check the raw CSV for structural issues (shifted/corrupted columns) before scoring; don't silently score garbage rows.

## Memory rule
When the user shares new information, asks me to remember something, or gives a correction/feedback, log it in [Memory.md](Memory.md) instead of only holding it in conversation. Check Memory.md at the start of relevant work so past corrections and context aren't lost between sessions.

## Notes for future work in this repo
- Keep the scoring logic and its rationale explicit and inspectable — update this file if the scoring model is ever revised.
