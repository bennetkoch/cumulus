# Cumulus for Mac and iPhone

The Apple clients share [KonturCore](Sources/KonturCore/). **Kontur** survives in the Swift package, executable, Xcode scheme and some earlier protocol names. Use the [top-level guide](../README.md) for the current release.

- [Build, run and test](../docs/development.md)
- [Configure your server](../docs/self-hosting.md) · [Auf Deutsch](../docs/self-hosting.de.md)
- [Sample MCP calls](../api/) · [Independent reader](../journal/)
- [Security](../SECURITY.md) · [Move, restore or erase](../docs/portability.md)

The [original owner service](Service/README.md), its web front end, callback adapter, SDK and related guides in this directory describe a separate deployment model. They can process plaintext and have their own setup, keys and permissions. You don't need that service for a local file or encrypted personal sync. Never install the older SQL or connect the older bank and web adapters as part of the new self-hosting wizard. No live bank endpoint, owner deployment or credentials ship in this tree.
