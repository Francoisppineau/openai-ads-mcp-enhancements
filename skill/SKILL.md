---
name: openai-ads
description: >
  Operate the OpenAI Ads (ChatGPT Ads) MCP server to read, create, clone and analyze
  advertising campaigns. Use whenever the user mentions OpenAI Ads, ChatGPT Ads, ad
  campaigns / ad groups / ads / creatives, audiences, geo targeting, conversions/pixels,
  ad insights, cloning a campaign, or budgets in the OpenAI Ads context. Covers the
  Account → Campaign → Ad Group → Ad hierarchy, the paused-by-default safety model, the
  CPC/CPM matching rule, and the full 27-tool reference.
---

# OpenAI Ads MCP — Operating Guide

MCP server that drives the **OpenAI Ads Advertiser API** (`api.ads.openai.com`) for buying
placements inside ChatGPT. This guide tells you how to use it safely and correctly.

## 0. Mental model — the hierarchy

```
Account (1, fixed)                       get_account
└─ Campaign        budget + bidding type (CPC/CPM) + geo targeting + dates + conversions
   └─ Ad Group     bid (max_bid_usd) + billing_event + context_hints (audience targeting)
      └─ Ad        creative: title + body + image (file_id) + target_url
```
Cross-cutting: **Creatives** (images → file_id), **Audiences** (custom lists), **Conversions**
(pixels/events), **Insights** (performance at any scope).

## 1. Always start here

1. Call **`get_account`** first — confirms the API key works and returns account id, currency,
   timezone, and the **`account_integrity_review`** status. If that review is not `approved`,
   activation/delivery may be blocked by OpenAI regardless of what the tools do.
2. Then **read before you write**: `list_campaigns`, `get_campaign`, `list_ad_groups`,
   `list_ads`, `get_insights`. Never change spend before reading current state.

## 2. Safety model (know these before any write)

- **Everything is created PAUSED.** `create_campaign`, `create_ad_group`, `create_ad`,
  `build_campaign`, `bulk_ab_test_hints` all force `status: paused`. Nothing spends until you
  explicitly activate it.
- **Activate layer by layer, top matters last.** Use `set_campaign_state` / `set_ad_group_state`
  / `set_ad_state` with `state: activate`. Real spend only happens when a campaign AND its child
  ad group AND its child ad are all active. Activate children first, review, then the campaign.
- **Budget ceiling guard.** Env `OPENAI_ADS_BUDGET_CEILING_USD` (currently **100**). Any
  `budget_usd` above it is rejected unless you pass `confirm_budget: true`. This is a guard, not
  a spend — but treat crossing it as a deliberate, user-approved act.
- **Readonly mode.** Env `OPENAI_ADS_MCP_READONLY=1` hides every write tool (12 read tools only).
  Currently **0** (writes enabled).
- **Upstream timeout.** Env `OPENAI_ADS_MCP_UPSTREAM_TIMEOUT_MS=30000` caps every API call so a
  slow endpoint can't freeze the whole server. (Without it, a stalled call hangs everything.)
- **No delete.** The API has **no DELETE** for campaigns/ad groups/ads (returns 405). To "remove"
  something, **pause + archive** it (`set_*_state` → `archive`) — from the tools or the web UI.

## 3. The rules that will bite you (read twice)

### 3.1 CPC vs CPM MUST match between campaign and ad group
This is the #1 failure. A campaign's `bidding_type` and its ad groups' `billing_event` must agree:

| Campaign `bidding_type` | Ad group `billing_event` |
|---|---|
| `clicks` (CPC) | `click` |
| `impressions` (CPM) | `impression` |

Mismatch → API error `400: Campaign bidding_type=impressions requires bidding_config.billing_event_type=impression`.
`create_campaign` **defaults to `impressions`** if you omit `bidding_type` — so to build a CPC
campaign you must pass `bidding_type: "clicks"` AND use `billing_event: "click"` on every ad group.

### 3.2 Budget: type + units + ceiling
- `budget_usd` is a **number in USD**. `budget_type: "daily"` → daily cap; `"lifetime"` (default)
  → whole-campaign cap. Match the source when cloning (daily vs lifetime are very different).
- Stay ≤ the ceiling or pass `confirm_budget: true`.

### 3.3 Creatives: upload first, then reference
- An image lives as a **`file_id`**. Get one with **`upload_creative`** (pass `image_url` OR a
  local `file_path` — exactly one). Then pass that `file_id` to `create_ad`.
- `create_ad.creative_type` is an enum: **`chat_card`** or **`product_ad_template`** (NOT "image").
  `chat_card` requires `title`, `body`, `target_url`, and `file_id`.

### 3.4 context_hints = audience targeting
Ad groups carry **`context_hints`** — short natural-language statements describing who to reach
(and who to exclude). They are the audience-targeting substance of an ad group; don't drop them
when cloning. Generate good ones with **`draft_context_hints`** (product/audience/intent/keywords).

### 3.5 Errors
API errors come back as a body `{"error": true, "message": ...}` and now set `isError`. Always
check for both — a create that "returned" is not necessarily a success.

## 4. Golden workflows (recipes)

### Create a CPC campaign from scratch
1. `get_account` → confirm access.
2. `search_geo` with a place name → get location ids for targeting.
3. `create_campaign` { name, budget_usd, budget_type, bidding_type: "clicks", locations: [ids],
   start_time?, end_time?, conversion_event_setting_ids? } → paused.
4. `draft_context_hints` → then `create_ad_group` { campaign_id, name, billing_event: "click",
   max_bid_usd, context_hints } → paused.
5. `upload_creative` { image_url | file_path } → file_id.
6. `create_ad` { ad_group_id, name, creative_type: "chat_card", title, body, target_url,
   file_id } → paused.
7. Review with `get_campaign` / `get_ad_group` / `get_ad`, then activate with `set_*_state`
   bottom-up when the user confirms.

Shortcut: **`build_campaign`** creates campaign + one ad group + several ads in one paused call.

### Clone an existing campaign faithfully
1. Read source: `get_campaign`, `list_ad_groups`, per group `list_ads` (capture creative
   title/body/target_url/file_id/type and each group's bidding_config + context_hints).
2. `create_campaign` copying **bidding_type, budget (amount + daily/lifetime), locations,
   start/end times, conversion_event_setting_ids**, status paused.
3. For each source ad group → `create_ad_group` with the SAME `billing_event`, `max_bid_usd`,
   and **context_hints**.
4. For each source ad → `create_ad` reusing the existing **`file_id`** (no re-upload needed),
   same title/body/target_url/creative_type, paused.
5. Verify field-by-field against the source before activating anything.

### Analyze performance
`get_insights` with `scope` (account|campaign|ad_group|ad) + `entity_id`, `time_granularity`,
`time_range`, `segments`, `fields`, `filters`, `sort`. Start `response_format: "concise"`.

### A/B test ad copy
`bulk_ab_test_hints` { ad_group_id, variants } → multiple paused chat_card variants in one call.

### Conversions
`manage_conversions` (create_pixel / create_api_key / get|set_event_settings / get_insights) to
set up tracking; `send_conversions` { pixel_id, events } to ingest events (validated locally;
max 1000/call, timestamps within 7 days).

## 5. Full tool reference (27) — exact params

Legend: **!** = required · `{a|b}` = allowed values · `[]` = array.

### Account & read
- **get_account** — (no params) — verify key; account id/currency/timezone/review status.
- **list_campaigns** — limit=20, after, before, order{asc|desc}=desc
- **get_campaign** — campaign_id!
- **list_ad_groups** — campaign_id, limit=20, after, before, order
- **get_ad_group** — ad_group_id!
- **list_ads** — ad_group_id!, limit=20, after, before, order
- **get_ad** — ad_id! (includes review_status + creative metadata)
- **list_audiences** — limit=20, after, before, order
- **get_audience** — audience_id!
- **search_geo** — query! → returns location ids for targeting.locations.include

### Campaigns (write)
- **create_campaign** — name!, budget_usd!, status{paused|active}=paused, description,
  start_time, end_time, mode{product_feed}, **bidding_type{impressions|clicks}**,
  **budget_type{lifetime|daily}**, **conversion_event_setting_ids[]**, locations, confirm_budget=false
- **update_campaign** — campaign_id!, name, budget_usd, status{active|paused|archived},
  description, start_time, end_time, mode, locations, confirm_budget
- **set_campaign_state** — campaign_id!, state!{activate|pause|archive}

### Ad groups (write)
- **create_ad_group** — campaign_id!, name!, billing_event!{impression|click}, max_bid_usd!,
  status{paused|active}=paused, context_hints
- **update_ad_group** — ad_group_id!, name, billing_event{impression|click}, max_bid_usd,
  status{active|paused|archived}, context_hints
- **set_ad_group_state** — ad_group_id!, state!{activate|pause|archive}

### Ads & creatives (write)
- **upload_creative** — image_url, file_path (exactly one) → file_id
- **create_ad** — ad_group_id!, name!, creative_type!{chat_card|product_ad_template}, title!,
  body!, target_url, file_id, price, status{paused|active}=paused
- **update_ad** — ad_id!, name, creative_type, title, body, target_url, file_id, price,
  status{active|paused|archived}
- **set_ad_state** — ad_id!, state!{activate|pause|archive}
- **bulk_ab_test_hints** — ad_group_id!, variants → several paused chat_card variants
- **draft_context_hints** — product!, audience, intent, keywords → deterministic context_hints

### Insights, audiences, conversions
- **get_insights** — scope!{account|campaign|ad_group|ad}, entity_id,
  time_granularity{hourly|daily|monthly|none}=daily, time_range, segments, fields, filters,
  sort, limit=20, after, before, response_format{concise|detailed}=concise
- **manage_audience** — action!{create|upload|archive}, name, description, members, audience_id,
  file_id, identifier_type{email|phone|email_sha256|phone_number_sha256}, filename, mimetype, file_size
- **manage_conversions** — action!{create_pixel|create_api_key|get_event_settings|set_event_settings|get_insights},
  name, client_type{web}=web, event_type, custom_event_name, attribution_window_days, source_ids,
  aggregation_level, time_ranges, entity_ids, limit, after, before, order
- **send_conversions** — pixel_id!, events

### Composite
- **build_campaign** — name!, budget_usd!, ad_group, ads, confirm_budget=false → full paused tree

### Resource
- `openai-ads://trakkr-visibility` — a marketing briefing (paid vs organic AI visibility). Static
  text only; safe to ignore for ad operations.

## 6. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `400 ... requires billing_event_type=impression/click` | CPC/CPM mismatch → align campaign `bidding_type` with ad group `billing_event` (§3.1). |
| Ad group/ad "succeeds" but nothing appears | Old bug: API errors weren't flagged. Check the body for `{"error":true}`; ensure the patched server is loaded (restart the app). |
| Server hangs for minutes / everything "dead" | Missing upstream timeout → set `OPENAI_ADS_MCP_UPSTREAM_TIMEOUT_MS` (already 30000 here). |
| `401 Invalid or expired OPENAI_ADS_API_KEY` | Bad/rotated key. |
| Can't delete a campaign (405) | No delete API — `archive` it instead. |
| Created but won't deliver | Check `account_integrity_review` (get_account) and that every layer is `active`. |
| `create_ad` rejects creative_type "image" | Use `chat_card` or `product_ad_template`. |

## 7. Environment / config reference

Set in the MCP client config `env` for the `openai-ads` server:
- `OPENAI_ADS_API_KEY` (required) — sent only to `api.ads.openai.com` / `bzr.openai.com`.
- `OPENAI_ADS_MCP_READONLY` — `1` = read-only (hides write tools); `0` = writes enabled.
- `OPENAI_ADS_BUDGET_CEILING_USD` — max `budget_usd` without `confirm_budget` (default 100).
- `OPENAI_ADS_MCP_UPSTREAM_TIMEOUT_MS` — per-call API timeout in ms (recommend 30000).
- `OPENAI_ADS_API_BASE_URL` — override endpoint (must be https); for tests/proxies only.

> Note: `bidding_type`, `budget_type`, `conversion_event_setting_ids` on `create_campaign` and
> proper `isError` flagging come from the enhancements in this repo (see README). Re-apply with
> `./patch/apply.sh` after any reinstall/upgrade of the `openai-ads-mcp` package.
