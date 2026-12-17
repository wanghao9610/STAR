# Source Policy — where bib records come from, and what may be changed

Every field in `metds/refs/reference.bib` traces to a fetched record — whichever run fetched it, the entry's `% src:` line and its index row name the record URL and the fetch date — or to a hand-added entry marked `% src: user-supplied`. This file fixes where records may come from, in what order, how candidates are discovered, how a record is matched to a paper, the closed list of edits allowed afterwards, how impact scores are computed, how figures are fetched, and what reading collectors return. Read it before the first fetch.

## The one hard rule

A bib field is legal only if it appears in a machine-fetched record from a source below. Never write a field from model memory. Never "correct" a field the record got wrong. Never fill a missing field by inference — not the year, not the pages, not the publisher. A paper whose record cannot be fetched **never becomes an entry**: it is a comment line in the file's `%% Needs manual check` block, detailed in the index's §6. An entry that is 90% transcribed and 10% remembered is a fabricated entry.

Google Scholar is not a source here: it has no API, blocks automated queries behind CAPTCHAs, and its exported bibtex is itself machine-generated — frequently missing pages, using abbreviated venue strings, and preferring the preprint over the published record. A human may read it; this skill never scrapes it. The databases below are what a Scholar bibtex is generated *from*: fetchable, and closer to the source.

## Search order

Per paper, stop at the first source that yields a matching record:

1. **DBLP** — authoritative for CS venues.
   - search: `https://dblp.org/search/publ/api?q=<query>&format=json&h=10`
   - bibtex: `https://dblp.org/rec/<key>.bib?param=1` (condensed form; `param=0` emits crossref-style entries — do not use)
   - When both a CoRR (arXiv) record and a conference/journal record exist for one title, take the published one.
2. **Crossref** — DOI-backed; journals and many proceedings.
   - `https://api.crossref.org/works/<doi>`, or `https://api.crossref.org/works?query.bibliographic=<title>&rows=5`
   - bibtex via content negotiation: `curl -LH "Accept: application/x-bibtex" https://doi.org/<doi>`
3. **Semantic Scholar** — best for coverage, reference lists, and citation counts. Use its `externalIds` (DOI, DBLP) to hop **back up** to sources 1–2 rather than treating it as a bib source.
   - search: `https://api.semanticscholar.org/graph/v1/paper/search?query=<q>&fields=title,year,venue,authors,externalIds,citationCount`
   - references: `https://api.semanticscholar.org/graph/v1/paper/<id>/references?fields=title,year,venue,externalIds,citationCount&limit=100`
   - citations: same shape with `/citations`
4. **arXiv** — only for work with no published version.
   - `https://export.arxiv.org/api/query?id_list=<id>` (Atom; fetch with `curl -L`)
   - becomes `@misc` with `eprint`, `archivePrefix = {arXiv}`, `primaryClass`, `year`

Cache every fetched record under `wkdrs/refs_<date>/raw/<citekey>.<source>.<ext>` **before** using it. The cache holds the payload's own bytes, fetched through the shell as the endpoints above are written (`curl`); a web tool that hands back a model's rendering of a page may help locate a record, but its output is never cached as one, transcribed into `reference.bib`, or quoted as paper evidence. `wkdrs/` non-Markdown files are regenerable and git-ignored (conventions §1.6), so the cache makes the run's own self-audit and a same-day resume cheap, while `% src:` in `reference.bib` and the entry's row in `metds/refs/refs_index.md` are tracked.

**A batch of three or more resolves its ids first.** One Semantic Scholar batch call — `POST https://api.semanticscholar.org/graph/v1/paper/batch?fields=externalIds,title,year,venue,authors,citationCount`, up to 500 ids in the body, the same endpoint `score` uses — over every input that already carries an arXiv id or a DOI, and the `externalIds` it returns take each paper straight to its DBLP key or DOI at sources 1–2 (while `citationCount` comes back in the same call for scoring). Nothing about where a field comes from changes: the entry is still transcribed from the DBLP or Crossref record and still matched on all three fields. What goes away is the per-paper title search that produced most of the requests, and with them most of the backoff — a ten-paper `add` of arXiv ids costs one batch call and ten keyed lookups instead of ten searches. An input that is a title has no id to batch and resolves by its title (Resolving a title, below).

## Discovery — finding candidates by topic

Everything above answers "what is the authoritative record for *this* paper". This section answers the question before it — which papers are worth looking at at all, when searching a topic or expanding a pool — and the record rules do not loosen for it: a candidate becomes an entry only by going back through the search order above.

**Endpoints.** Relevance search, not record lookup:

- **Semantic Scholar relevance search** — `https://api.semanticscholar.org/graph/v1/paper/search?query=<q>&limit=20&fields=title,abstract,year,venue,authors,externalIds,citationCount` — the primary. Its `externalIds` hop straight back up to DBLP or Crossref when a candidate is taken in, and its `citationCount` gives the provisional score without a second call.
- **Citation-graph expansion**, once core candidates are in hand — `https://api.semanticscholar.org/graph/v1/paper/<id>/references` and `/citations?fields=title,year,venue,externalIds,citationCount&limit=100` — what a close paper builds on, and what answered it. This reaches work no keyword query would surface, and it is how a thin pool is grown: more synonyms invent coverage, the citation graph finds it. **Expansion never enlarges its own input**: it runs over the closed frontier of core papers (or sweep candidates), never over a paper expansion itself turned up. Expand the candidates that overlap the profile most, never the ones cited most.
- **DBLP publication search** — `https://dblp.org/search/publ/api?q=<q>&format=json&h=20` — better recall on venue- and author-shaped queries.
- **arXiv full-text query** — `https://export.arxiv.org/api/query?search_query=all:<q>&max_results=20` (fetch with `curl -L`) — reaches work too recent for the others to have indexed.

**Queries and saturation.** Build queries from the search profile across distinct kinds — the task's own terms, the mechanism's terms, the synonyms the field actually uses (a query in only your vocabulary finds only the papers that share it), benchmark and dataset names, and the "X for Y" phrasing papers title themselves with — one query per kind that applies, none dropped for looking unpromising. Past that floor, each further query is a new instance of a kind rather than a rewording; stop the sweep once a query comes back entirely already-seen. Log every query in `refs_index.md` §1 with the number of hits it returned — zero-hit queries included, because "we looked and found nothing" and "we never looked" are different states.

**Termination.** Each discovery mechanism carries an observable stopping condition — sweep gone dry past the floor, closed citation frontier walked, or host refusing — never an invisible retry loop and never topped up from memory.

**A search hit is a lead, not a fact.** Nothing from a search payload is transcribed into `reference.bib`: the title in a hit is often the preprint's, the venue field is often empty or wrong, and the author list is often truncated. Every survivor is re-fetched from the top of the search order and matched on all three fields like any other paper, and one whose authoritative record then fails to resolve does not become an entry. Absence is symmetrical — nothing returned is a fetch outcome, never evidence that no such work exists.

## Matching a record to the paper

A record matches only when all three agree:

- **title** — case- and punctuation-insensitive, subtitle included;
- **first-author surname**;
- **year** — ±1, to absorb the arXiv-to-proceedings gap.

One or two fields agreeing is not a match — near-duplicate titles across a workshop paper, its extension, and a survey are common. Ambiguous → do not guess: list the candidates with their URLs in the index's §6, and name the paper in the bib's `%% Needs manual check` block.

## Resolving a title

`add` may name a paper by title alone, so the title is all there is to match on. Resolution uses the search endpoints above (DBLP search, Crossref `query.bibliographic`, Semantic Scholar search) and the matching rule's normalization: case- and punctuation-insensitive. The input resolves when exactly one paper's record title equals it — the full title, or the main title before a subtitle's colon. Several distinct papers matching, or best hits that only nearly match → ask, one direct question listing each candidate's title, venue, year, and URL; found nowhere → the `%% Needs manual check` block and the index's §6. A resolved title is then just a paper: its record goes through the search order, the three-field matching rule, and published-over-preprint like any other.

## Published over preprint

Prefer the published record whenever one exists; the arXiv id survives only if the fetched record already carries it. arXiv-only work is legitimate and included — marked `preprint` (‡) in the index, typed `@misc`.

## Citekey

`<Year>_<Method>_<FirstAuthorSurname>` — e.g. `2021_CLIP_Radford`, `2023_SAM_Kirillov`.

- **Year** — the year of the record being cited (the published year when the published record won).
- **Method** — the paper's own abbreviation, as the paper writes it (`CLIP`, `DETR`, `SAM`). None → coin a compact CamelCase handle from the title (`MaskDistill`) and mark it coined (†) in the index.
- **FirstAuthorSurname** — ASCII, no diacritics, no spaces: `Müller` → `Mueller`, `van den Berg` → `vandenBerg`.
- Collision → append a lowercase letter (`2021_CLIP_Radforda`). Keys are unique across the file.

The citekey is the only field you author. Everything else is transcribed.

## Provenance comment — `% src:`

One line directly above each entry, carrying the same origin the index's Provenance table logs:

- A fetched record: `% src: <record URL> (fetched YYYY-MM-DD)` — the URL and the date identical to that entry's index row.
- An entry the user added by hand, with no fetched record: `% src: user-supplied`.

Strip any `mailto` parameter from the URL before writing it: no comment in this file may contain `@`. BibTeX scans for that character outside entries too, reading `@article` inside a `%` line as the start of a new record and silently swallowing the entry beneath it — the bib parses, the key vanishes, and the failure surfaces as an undefined citation far from its cause. Name a type as "an article-type entry", never as the literal.

The comment belongs to the entry, not to its place in the file: reclassifying moves the two together, and an entry copied out of here — the writing-side companions STAGE and STORY merge these byte for byte — arrives with its origin attached.

## Needs-manual-check block — `%% Needs manual check`

A paper with no fetchable authoritative record is a comment line in this block, not an entry. The block is last in the file, after every category block:

```text
%% Needs manual check — 2 papers, no authoritative record as of 2026-08-05
% "Learning to Segment Everything with Less" — no matching record in DBLP / Crossref / Semantic Scholar / arXiv; see refs_index.md section 6
% "Prompt Tuning for Dense Prediction" — three near-identical candidate titles, undecidable; candidates and URLs in refs_index.md section 6
```

One line per paper: the title, plus what was tried or what it is stuck on. Never a commented-out entry — a `%` line holding a record's opening brace is exactly the character the section above warns about. Keep URLs out for the same reason; the detail lives in the index's §6 and the line points there.

Once a record is fetched the paper becomes a real entry and its line leaves the block. It is never in both places.

## Normalization — the closed list

Permitted, and nothing beyond:

- Replace the source's key with the citekey.
- Drop noise fields: `bibsource`, `biburl`, `timestamp`, `abstract`, `keywords`, `url` when it merely restates the DOI, `month` when the venue already fixes it.
- Brace-protect capitals BibTeX would lowercase: `{CLIP}`, `{ImageNet}`, `{T}ransformer`. This changes rendering, not content.
- Expand a venue abbreviation **using the name already present in the fetched record**: DBLP's `booktitle` normally spells out `IEEE/CVF Conference on Computer Vision and Pattern Recognition (CVPR)`, so writing that is transcription. Inventing a full name the record never contained is not.

Not permitted: adding pages, editors, publishers, volumes, DOIs, or a year the record lacks; "fixing" author initials or name order; merging fields from two records for one paper (pick one record; the index says which).

## Entry types and fields

- `@inproceedings` — proceedings: `author`, `title`, `booktitle`, `year`, plus `pages` / `publisher` when present.
- `@article` — journal: `author`, `title`, `journal`, `year`, plus `volume` / `number` / `pages` when present.
- `@misc` — arXiv-only: `author`, `title`, `year`, `eprint`, `archivePrefix`, `primaryClass`.
- `@book`, `@incollection` — as the record states.

These literals are safe here: the rule against `@` binds comments inside `reference.bib`, where BibTeX is scanning, not a policy document nothing parses.

AI-conference templates (NeurIPS / CVPR / ICML / ICLR / ACL) render author, title, booktitle/journal, year, pages, volume, publisher. Keep those when the record has them; do not pad the rest.

## Impact score (0–10) — an index signal, never a bib field

The second axis beside closeness: how much attention the field has paid a work. It sets emphasis — what the candidate table surfaces, what related-work prose leads with, how survey tiers fill — and never decides what is core; survey tiering alone weighs it into selection. Every input is a metric fetched and cached during a run and logged in `metds/refs/refs_index.md` with its fetch date; the synthesis is the fixed arithmetic below and nothing else. No impression enters a score, no component ever enters `reference.bib`, and no collector computes or fetches GitHub stars: the GitHub call and the arithmetic belong to the main agent that writes the index.

**score = 0.40 × citation + 0.25 × venue + 0.35 × code**, one decimal, log-stepped bins per component:

- **Citation** — cites per year, `c = citationCount ÷ max(1, current year − publication year + 1)`, from the Semantic Scholar record already in hand: `c ≥ 1000 → 10`, `≥ 300 → 9`, `≥ 100 → 8`, `≥ 30 → 6`, `≥ 10 → 4`, `≥ 3 → 2`, else `1`. Lifetime counts favor old papers; the per-year rate lets a 2024 paper stand beside a 2017 one, and `max(1, ...)` guards against division by zero or negative age for next-year proceedings.
- **Venue** — the tier table in `references/venue-tiers.md`, matched against the fetched record's venue field: flagship `10`, second tier `7`, other published `4`, preprint-only `2`.
- **Code** — no official repo → `0`. An official repo — one the paper's own page names; a repo found anywhere else is logged `unofficial` and scores nothing — starts at `4`, plus stars `≥ 10k → +5`, `≥ 3k → +4`, `≥ 1k → +3`, `≥ 300 → +2`, else `+1`, plus `+1` if pushed within 12 months; capped at `10`.

Three rules ride every score:

- **Partial, never guessed.** A component with no fetched metric is dropped and the remaining weights renormalize; the total carries `*` (`6.4*`). Candidate-table scores and note-less entries are partial by construction — code signals arrive only with the paper pages.
- **Dated, because metrics drift.** Every sub-signal carries its fetch date in the index; `score` mode re-fetches the metrics and rebuilds the table.
- **`new` is a flag, not a verdict.** A paper ≤ 18 months old is marked `new` beside its score: its citation rate is not settled, and prose treats a low-scored `new` paper as unproven, not ignorable.

The bins and weights are calibrated for CS/AI literature and live here so a project in another field can retune them — in the STAR upstream or the fork `STAR_REPOSITORY` names, then synced, since `execs/update.sh` replaces this file; the no-impressions rule is not editable.

### Where the metrics come from

- **Citation counts** ride the Semantic Scholar calls already listed — `citationCount` is in the search, `/references`, `/citations`, and batch field lists, so the full pass pays nothing extra. `score` mode refreshes the whole bib in one call: `POST https://api.semanticscholar.org/graph/v1/paper/batch?fields=citationCount,year,externalIds`, up to 500 ids in the body (`{"ids": ["DOI:…", "ARXIV:…", …]}`), resolving each entry's DOI or arXiv id from `metds/refs/reference.bib` (its `doi` and `eprint` fields) as well as `refs_index.md` §4's provenance URLs — this handles DBLP-sourced entries gracefully. An entry with neither a DOI nor an arXiv id, or one the batch cannot resolve, keeps its old value and date.
- **Venue tier** is offline: the fetched record's venue field against `references/venue-tiers.md`.
- **Stars and last push** — `https://api.github.com/repos/<owner>/<repo>` → `stargazers_count`, `pushed_at`. Cache the response as `<citekey>.github.json` before use. Unauthenticated GitHub allows **60 requests/hour** — the binding cap, still several times the ≤15 repos a run should need (core papers, survey deep tier); serialize ~1/s like every host. A 403/429 here usually *is* the hourly cap: back off once, then record the failure and mark the component unfetched — a partial score, never a retry loop, never a number from memory.

**Official repos only.** A repo qualifies only when the paper's own page names it: the arXiv abs page, the project page, or the paper's PDF/HTML itself. Discovery order: the paper page Step 3 reads anyway → the arXiv abs page → the paper's Hugging Face papers page (`https://huggingface.co/papers/<arxiv-id>`). Papers with Code shut down in July 2025 — do not fetch it. A repo surfaced any other way (code search, a citing repo's README) is logged `unofficial` in the index and never scored.

## Figures — the figures a note carries

A note may carry up to three images: the figures its own paper uses to show what the note's prose cannot. Step 3 decides which, from the captions and from what the paper is; this section fixes where they may come from and what happens to them after.

- **One source.** The paper's arXiv HTML rendering, `https://arxiv.org/html/<arxiv-id>` — the page Step 3 already reads where it exists. arXiv renders roughly 2024 onward, and only where the submitted LaTeX converted, so many papers have none: that is a fact the note states, never a reason to look elsewhere. The PDF is not rendered here, and no image is ever taken from a project page, a repository README, a blog, or a search result.
- **Fetched as bytes, kept as fetched.** Download each chosen figure's `<img>`, resolved against the page's own URL, to `metds/refs/figs/<ABBREV>_fig<N>.<ext>` — `<ABBREV>` the note's, `<N>` the paper's figure number, the extension the file's own. Never re-encode, crop, rescale, or merge two images into one. The file is its own cache: no second copy goes under `raw/`.
- **Provenance travels with it.** The line under each image carries the figure number, the caption's first sentence verbatim, the image URL, and the fetch date — the same origin-beside-the-artifact rule the `% src:` line follows. An image with no such line is a figure from nowhere: delete it rather than explain it.
- **The description is sourced too.** The sentences under a figure come from the caption in full and from that same fetched page's passages citing the figure by number — nothing else turns a figure into words here, and what neither states is marked `[unverified]`. A figure whose description cannot be written from them is dropped rather than shipped unreadable.
- **One arXiv request per figure kept.** Each is fetched right after the page it was chosen from, under the ~1 per 3 seconds arXiv asks for — three requests at most. A download that fails is recorded and the note goes out without that figure — never a retry loop, and never another paper's figure in its place.

## Rate limits and failure

- Serialize per host: ~1 request/second to DBLP and Semantic Scholar, ~3/second to Crossref (add a `mailto` for its polite pool, and strip it again before the URL is written into a `% src:` line). The budget belongs to the whole session against each host; it is not one budget per agent (conventions §6.9).
- Paper pages fetched at Step 3 — arXiv abs/HTML, ACL Anthology, CVF open access, project pages — follow the same polite default: ~1 request/second, and ~1 per 3 seconds to arXiv, which asks for that.
- **A reading fan-out divides the rate, not the quota** (conventions §6.9). Each delegate's brief states, as a number of seconds, how long it waits between its own requests to a host: the interval above multiplied by the most delegates this fan-out runs at once, a width fixed before the first reader goes out. Three readers of arXiv pages at once each wait 9 seconds, so the run as a whole still asks arXiv for one page every 3. Every fetch other than a delegate's own assigned paper pages stays with the main agent.
- HTTP 429 / 503 → exponential backoff (2s, 4s, 8s), at most 3 retries, then move on and record the failure. A rate limit is never a reason to fill the gap from memory.
- A source returning nothing is logged as "not found in `<source>`" — that is a fetch outcome, not evidence the paper does not exist.

## Reading collector contract

When Step 3's reading fans out to read-only delegates (one paper each), each delegate fetches only that paper's own pages, waiting between requests the seconds its brief states and caching every payload under the `wkdrs/refs_<date>/raw/` prefix its brief names before reading it (conventions §6.4, §6.9). It opens no bibliographic record, no search endpoint, and no GitHub API call — all of those stay with the main agent.

**The main agent remains the sole writer of `metds/refs/<ABBREV>.md`, `metds/refs/figs/`, `metds/refs/reference.bib`, and `metds/refs/refs_index.md`.** A collector returns the closed `Note collector format` in `references/refs-rubric.md` (plus `pages_fetched: [{url, cache_path, status}]` and `failures: [{host, error, retries}]`) — never frontmatter provenance (`read_on`, `model_id`, `model_trail`), never `category`, never §5 (Relation to This Project), and never downloaded figures. The main agent verifies `depth_evidence` (accepting `depth: full` only when a real table caption and row are quoted verbatim, otherwise downgrading `depth:` or re-reading the paper locally if a return contradicts its cached pages, per conventions §6.3), runs any GitHub API call for an official repo named on the paper's own page, chooses and fetches up to three figures per the Figures section above, writes `metds/refs/<ABBREV>.md` with its own `model_id` / `model_trail` (conventions §8), and records the index row and impact score in `refs_index.md`.

## Self-audit before finishing

1. Every fetched entry, whichever run fetched it, has a provenance row in `refs_index.md` **and** a `% src:` line above the entry carrying that row's URL and date; one this run fetched also has its record cached under this run's `wkdrs/refs_<date>/raw/`. A user-supplied entry carries `% src: user-supplied` and a row with source `user-supplied` and neither URL nor date.
2. Sample 5 of the entries this run fetched, at random (all of them when fewer), and diff each entry field-by-field against its cached payload in `wkdrs/refs_<date>/raw/` first — re-fetching live when the cached payload is missing or unreadable (in `verify` mode, check every entry against its live source). Any mismatch → correct the file to match the source (in `verify` mode only after the user has seen the diff and agreed), then re-check that entry's whole batch.
3. Parse the file with `bibtexparser` through `.env`'s interpreter (conventions §3) **if it is already installed** (never install it — that is `star-env-builder`'s job); otherwise check brace balance and key uniqueness mechanically.
4. No entry has an empty required field; no key appears twice; 3 impact scores recomputed from their logged §5 sub-signals match their totals.
5. No paper in the `%% Needs manual check` block also appears as an entry; no line in that block contains `@`.
