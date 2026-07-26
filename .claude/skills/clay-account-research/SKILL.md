---
name: clay-account-research
description: Turns a raw target-account CSV (company names/domains, possibly missing revenue, tech stack, or country columns) into a scored, tiered ABM account list using Clay MCP enrichment and this project's finalized scoring model from CLAUDE.md. Use this whenever the user shares or references a target-account list, prospect list, or company CSV and wants it researched, enriched, scored, tiered, or validated against the ICP — even if they just say "score this list," "run these accounts through Clay," "tier these companies," or paste/attach a CSV of company names. Also use it when the user asks to re-score or re-tier an already-enriched list, or asks what data Clay can provide for a given account list.
---

# Clay Account Research & Scoring

Turns a raw account list into an auditable, tiered output by combining Clay MCP enrichment with the scoring model this project has already finalized. Read [CLAUDE.md](../../../CLAUDE.md) and [Memory.md](../../../Memory.md) first — they hold the current ICP, point values, normalization bands, and tier cutoffs, plus a running log of decisions and known gaps (like Clay Audiences being disabled). Don't re-derive the model from scratch; this skill packages *how to run* the workflow, not the model itself.

## Before starting: scope check

Ask the user (don't assume):
- **How many companies, and full list or a test batch first?** Clay enrichment is slow (each batch of 10 needs ~3 tool calls plus an async wait) and consumes Clay credits. For anything over ~20 companies, offer a small test batch first to confirm the pipeline still works before committing to the full run.
- **Where should the final file go?** This user's convention has been Desktop, named `Claude Agent File - <description>.csv` — not left inside the project folder. Confirm rather than assume it's still current.

## Step 1 — Intake and sanity-check the source CSV

Read the raw CSV and identify what's actually available: company name, domain, industry, size, city/state/country. Missing columns (revenue, tech stack, country, intent data) aren't a blocker — Clay fills some of these in; the scoring step handles what's still missing.

Before trusting the file at scale:
- Check for structurally broken rows (shifted columns, a date or employee-count string landing in the wrong field). A single corrupted row can silently poison one company's score — fix or flag it before scoring, don't average around it.
- If you'll need to infer geography from City/State (e.g. because a Country column is blank or unreliable), **strip diacritics from both the data and your comparison list before matching**. Accented place names ("Île-de-France", "Zürich", "Rhône-Alpes") will silently fail an exact-string match otherwise and get miscategorized as unresolved or secondary — this happened for a large chunk of a real list once, so spot-check a handful of known accented-location rows after building the lookup, before trusting it across the whole file.

## Step 2 — Research via Clay MCP

Clay's tool responses are almost always too large for a single conversational turn (single companies alone commonly exceed 90K characters) — this isn't a failure, the harness auto-saves the full result to a local file. **Never try to read that raw file directly or dump it into the conversation.** Instead, parse it with the bundled script.

Per batch of up to 10 domains:
1. Call `search-contacts` with `companyIdentifiers` = the batch's domains (`limitPerCompany: 1` is enough — you don't need actual contacts, just the company record). This returns, natively, without any extra enrichment call: `entityId`, `industry`, `employee_count` (exact, more reliable than any bucketed size label), `annual_revenue`, `country` (ISO code, more reliable than city/state text). Extract the `taskId` from the response (or the saved file if it overflowed).
2. Call `add-company-data-points` with that `taskId` and all the batch's `entityIds`, requesting `Tech Stack`, `Open Jobs`, `Website Traffic`, `Recent News`. This kicks off async enrichment — the immediate response will show `state: in-progress`.
3. Wait ~15-20 seconds, then call `get-task-context` with the same `taskId` (no `entityIds` filter — grab the whole batch in one call, it's more efficient than one call per company even though the result will overflow and save to file).
4. Run `scripts/extract_clay_batch.ps1` against the saved JSON file to pull out the compact fields needed for scoring (see script header for exact fields). This keeps every subsequent step working with small, clean data instead of the giant raw payload.

Repeat per batch until the requested scope is enriched. Combine each batch's extracted CSV before scoring.

## Step 3 — Score using the model in CLAUDE.md

Run `scripts/score_and_tier.ps1` against the combined enriched data (plus the original source CSV, to recover company names and any fields Clay didn't return). The script implements the current finalized model: Strategic Fit (40%), Buying Intent (30%), Stakeholder Engagement (30%), the hard disqualifier (employees < 50), and the **adjusted-tiering logic** for permanently-unscoreable criteria — see the "Handling permanently-unscoreable criteria" section of CLAUDE.md for the reasoning: a dead sub-rule or dimension is excluded from its normalization denominator (not scored 0 *and* left in the denominator, which would silently cap the 1-5 band below 5), and if a whole dimension is dead, the Tier 1/2/3 cutoffs scale down proportionally to the achievable ceiling, keeping the same 80%/60%/40% cut points.

**Before running the script, check it still matches CLAUDE.md.** The scoring model is described there as "finalized," but if the user has changed a weight, point value, or the ICP definition since this skill was last used, update `scripts/score_and_tier.ps1` to match before trusting its output — the script is a snapshot of the model, not the source of truth.

If a genuinely new gap shows up (a sub-rule or dimension that's unscoreable for a reason not already covered), apply the same principle rather than inventing a one-off fix: exclude it from the denominator, state clearly in the output that it was excluded and why, and log it in Memory.md.

## Step 4 — Output

Produce a single CSV with, per company: every raw enriched field (industry, employee count, revenue, country, tech stack, traffic, jobs, news snippet), every sub-rule's point value (marking unscoreable ones as N/A rather than blank), each dimension's raw total / available max / final 1-5 score, the composite, the actual tier cutoffs used (so an adjusted threshold is visible, not hidden), and the final tier.

Save it where the user asked (confirm if unsure — see "Before starting" above). Don't leave a redundant copy inside the project folder unless asked to.

## After the run

Summarize plainly: how many landed in each tier, which sub-rules/dimensions were unscoreable and why, and anything structurally blocking a company from ever reaching Tier 1 (e.g. a still-undefined tech-stack competitor list, or Clay Audiences still being disabled). Log any new decisions, corrections, or gaps in Memory.md per this project's memory rule — don't just leave them in the conversation.
