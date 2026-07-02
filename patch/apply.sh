#!/bin/bash
# Apply the openai-ads-mcp enhancements to an installed copy of the package.
#
# Usage:
#   DIST="$(npm root -g)/openai-ads-mcp/dist" ./patch/apply.sh
#   # or point DIST at any install's dist/ directory
#
# Re-run after any reinstall/upgrade of openai-ads-mcp, then restart your MCP client.
set -euo pipefail

DIST="${DIST:-$(npm root -g)/openai-ads-mcp/dist}"
HERE="$(cd "$(dirname "$0")" && pwd)"

if [ ! -d "$DIST" ]; then
  echo "openai-ads-mcp dist not found at: $DIST"
  echo "Install it first (e.g. 'npm install -g openai-ads-mcp@0.1.6') or set DIST=..."
  exit 1
fi

cp "$HERE/dist/tools/campaigns.js" "$DIST/tools/campaigns.js"
cp "$HERE/dist/core.js"            "$DIST/core.js"
echo "Enhancements applied to: $DIST"
echo "Restart your MCP client (e.g. Claude Desktop) to reload the server."
