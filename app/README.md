# Cumulus for Mac and iPhone

The Apple clients share [KonturCore](Sources/KonturCore/). **Kontur** survives in the Swift package, executable, Xcode scheme and some earlier protocol names. Use the [top-level guide](../README.md) for the current release.

- [Build, run and test](../docs/development.md)
- [Configure your server](../docs/self-hosting.md) · [Auf Deutsch](../docs/self-hosting.de.md)
- [Sample MCP calls](../api/) · [Independent reader](../journal/)
- [Security](../SECURITY.md) · [Move, restore or erase](../docs/portability.md)

## Try a conversation without a bank connection

Run `python3 scripts/web-pack.py Cumulus-Web.html` here and open the resulting file in a browser. Choose **Agents** and review the fictional monthly totals. Income is optional. Copy the question into your preferred chat or try the sample reply. Paste only the JSON part of a reply and inspect the preview before adding it. **Boards** shows the result and the monthly history. A provisional month never counts as a success.

The [offline example](Web/) has no server or account. It calculates results using the same six fictional months as the [MCP sample](../api/boards.ndjson). New boards last until reload. Download a JSON draft to keep it. Don't paste personal information into the sample. For real accounts, use the [native workspace and its separate permissions](../docs/agent-boards.md).

The [original owner service](Service/README.md), its web front end, callback adapter, SDK and related guides in this directory describe a separate deployment model. They can process plaintext and have their own setup, keys and permissions. You don't need that service for a local file or encrypted personal sync. Never install the older SQL or connect the older bank and web adapters as part of the new self-hosting wizard. No live bank endpoint, owner deployment or credentials ship in this tree.
