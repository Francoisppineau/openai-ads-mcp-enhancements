# openai-ads-mcp-enhancements

Enhancements and an operating guide for the **OpenAI Ads (ChatGPT Ads) MCP server** — the
Model Context Protocol (MCP) server that lets AI assistants like **Claude** manage ChatGPT ad
campaigns via the OpenAI Advertiser API.

This repository is **not** the MCP server itself. It is a small set of drop-in improvements
plus documentation for the upstream project
[`trakkr-aisearch/openai-ads-mcp`](https://github.com/trakkr-aisearch/openai-ads-mcp)
(MIT). It exists because, while using the server to **clone an existing campaign**, I hit a
few gaps and rough edges — this fixes them and documents how to drive the server safely.

> Not affiliated with OpenAI or Trakkr. "OpenAI Ads" / "ChatGPT Ads" are properties of OpenAI.

## What's improved

Applied to `create_campaign` and the tool-result wrapper (upstream **v0.1.6**):

| # | Enhancement | Why it matters |
|---|---|---|
| 1 | `create_campaign` accepts **`bidding_type`** (`clicks` \| `impressions`) | Stock version always created **impressions/CPM** campaigns. You could not create — or clone — a **CPC (`clicks`)** campaign, and its click-billed ad groups were rejected with `400: Campaign bidding_type=impressions requires bidding_config.billing_event_type=impression`. |
| 2 | `create_campaign` accepts **`budget_type`** (`daily` \| `lifetime`) | Stock version hard-coded a **lifetime** budget. Daily-budget campaigns could not be reproduced. |
| 3 | `create_campaign` accepts **`conversion_event_setting_ids`** (`string[]`) | Conversion tracking settings could not be attached at creation. |
| 4 | Tool wrapper now sets the MCP **`isError`** flag | Upstream returned API errors as a `{"error":true,…}` body **without** the `isError` flag, so clients (and MCP-aware apps) silently treated failed writes as successes. |

Together these make it possible to **faithfully clone a campaign** (CPC bidding, daily budget,
geo targeting, dates, conversions, ad-group `context_hints`, and creatives), which the stock
tool could not do.

See the exact changes in [`patch/campaigns.js.patch`](patch/campaigns.js.patch) and
[`patch/core.js.patch`](patch/core.js.patch).

## How to apply

The upstream package ships compiled JavaScript in `dist/`. These patches target that compiled
output, so they work on a normal `npm`/`uvx` install without a build step.

```bash
# 1. Install the upstream server (pinned)
npm install -g openai-ads-mcp@0.1.6

# 2. Apply the enhancements (copies the patched files into the installed package)
#    Set DIST to your install's dist dir, then run apply.sh
DIST="$(npm root -g)/openai-ads-mcp/dist" ./patch/apply.sh

# 3. Restart your MCP client (e.g. Claude Desktop) so it reloads the server
```

`apply.sh` simply copies the two patched files from `patch/dist/` over the installed ones.
Re-run it after any reinstall/upgrade of the package.

> Prefer contributing upstream? The `.patch` files map cleanly onto the corresponding
> TypeScript source (`typescript/src/tools/campaigns.ts`, `typescript/src/core.ts`) — a PR is
> welcome there too.

## Documentation

- **[`docs/guide.html`](docs/guide.html)** — a navigable operating guide (open in a browser).
- **[`skill/SKILL.md`](skill/SKILL.md)** — the same guide as a Claude skill you can drop into
  `~/.claude/skills/openai-ads/`.

### The one rule that trips everyone up

A campaign's `bidding_type` and its ad groups' `billing_event` **must match**:

| Campaign `bidding_type` | Ad group `billing_event` | Model |
|---|---|---|
| `clicks` | `click` | CPC |
| `impressions` | `impression` | CPM |

`create_campaign` **defaults to `impressions`** — so to build a CPC campaign, pass
`bidding_type: "clicks"` *and* use `billing_event: "click"` on every ad group.

The rest — the Account → Campaign → Ad Group → Ad hierarchy, the paused-by-default safety
model, creatives/`upload_creative`, `context_hints`, insights, conversions, and the full
27-tool reference — is in the guide.

## Credits & license

- Upstream MCP server: **[trakkr-aisearch/openai-ads-mcp](https://github.com/trakkr-aisearch/openai-ads-mcp)** © Trakkr, MIT.
- Enhancements & guide in this repo: © 2026 François Pineau, released under the **MIT License**
  (see [`LICENSE`](LICENSE)). The patched files in `patch/dist/` are derivative works of the
  upstream MIT-licensed code; see [`NOTICE`](NOTICE).

---

<sub>Keywords: OpenAI Ads · ChatGPT Ads · MCP · Model Context Protocol · Claude · Claude Desktop ·
OpenAI Advertiser API · ad campaign automation · clone campaign · CPC / CPM · ads MCP server.</sub>

