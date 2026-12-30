<p align="center"><img alt="" width="84" src="assets/kontur.png"></p>

<h1 align="center">Cumulus</h1>
<p align="center"><strong>Your bank data, ready for AI agents. You decide what they see.</strong></p>
<p align="center"><a href="https://bennetkoch.github.io/kontur-mac/">Website</a> · <a href="https://github.com/bennetkoch/cumulus/releases/latest/download/Cumulus-Mac.zip">Download for Mac</a> · <a href="docs/self-hosting.md">Self-host</a> · <a href="api/">MCP</a> · <a href="README.de.md" lang="de">Deutsch</a></p>

![Native Cumulus on Mac showing monthly limits and three months of results for a fictional household](assets/en/plan-small.webp)

**Would ordering takeout four times a month save €150?** For the sample household the answer is €106.98 per month, including €6 for each replacement meal. Change the assumptions in the [live calculation](https://bennetkoch.github.io/kontur-mac/#demo), inspect the [result](api/habit.json), or reproduce it through an agent on your Mac.

Cumulus is an open-source personal finance app. Import statements, explain changes and compare a plan against previous months. Bring your own AI client. The local API exposes eight calculations that run on your device. Cumulus doesn't initiate payments.

## Choose how to run it

| | What you need | Cost and availability |
| --- | --- | --- |
| On this device | A Mac or an iPhone build. Explore the example before importing any data. | Free. No account or API key required. |
| Your own sync server | A dedicated Supabase project, email codes and a recovery key. | Free from Cumulus. Your provider may charge. [Install →](docs/self-hosting.md) |
| Cumulus Cloud | Managed hosting for the same encrypted document. | Planned at €2.99/month. **Registration and purchases are closed.** [Cost model →](docs/pricing.md) |

**Mac** · [Download the signed and Apple-notarized ZIP](https://github.com/bennetkoch/cumulus/releases/latest) for Apple silicon and macOS 14+. Quit an older copy before replacing it. Move Cumulus.app to Applications. Select the example in English or German and try **Compare plans**.

**iPhone** · Native SwiftUI, iOS 17+. [Build in Xcode](docs/development.md#iphone) to try offline entry, plans, month view, file import and encrypted sync. There is no public App Store or TestFlight link yet. The iPhone previews a question before you share it. The MCP companion runs on Mac.

<p align="center">
  <img src="assets/en/iphone-overview.webp" width="29%" alt="Sample goal on iPhone">
  <img src="assets/en/iphone-scenario.webp" width="29%" alt="Calculate the change">
  <img src="assets/en/iphone-agent.webp" width="29%" alt="Review a question before sharing">
</p>

## Set up sync without a terminal

Open the [guided setup](https://bennetkoch.github.io/kontur-mac/setup/) alongside a **new, dedicated Supabase project**. The guide shows the [read-only check](setup/check.sql) and [transactional installer](setup/install.sql) for the SQL Editor. It never takes your credentials. Read the SQL and check the project name before running anything. You can also [use the CLI](docs/self-hosting.md).

**Setting up a second device?** In version 0.6.1 or later, save a setup file from the connected device and open it on the next one. It carries the server address and public key. Compare the address before connecting. Sign in and enter your recovery key separately. [Step by step](docs/self-hosting.md#5-verify-on-a-second-device)

## Run it from source

```sh
git clone https://github.com/bennetkoch/cumulus.git
cd cumulus
# Swift 6 and a current Xcode on macOS
(cd app && swift build --product Kontur)
app/.build/debug/Kontur --mcp < api/demo.ndjson
```

On Linux, try the reader and backend tests with Node 24 and Python 3.

```sh
npm ci --ignore-scripts
npm test
node --test journal/test.mjs journal/bridge.test.mjs
node journal/build.mjs --check
```

Open [Cumulus-Reader.html](journal/Cumulus-Reader.html) after downloading it. Choose [example.json](journal/example.json) to inspect a fictional household offline. The [adapters](journal/README.md) accept supported Finanze and Open Banking Rails exports. No live account access or provider contract is included.

## Ask an agent a narrow question

1. Open **Devices and sync → Agents** in your personal workspace.
2. Connect a local stdio MCP client. For Codex, run `codex mcp add cumulus -- /Applications/Cumulus.app/Contents/MacOS/Kontur --personal`.
3. Select the calculations and review the time limit. Ask *Which regular expenses rose because of frequency rather than price?* Inspect recent calls and revoke the grant when you're done.

The example CLI above needs no personal grant. The personal companion does. For the separate local file session, use `--companion` as described in [the API example](api/). Results may reveal private patterns and amounts. Your AI client may send them to its provider and retain them after a grant ends. [See the boundaries](SECURITY.md).

## Keep a way out

To check one account independently, choose **Journal** in the personal export screen, then select an account. Open that JSON in the [offline reader](journal/). It keeps the dates and amounts while omitting account and merchant names. Use a backup to move your entire workspace.

Save an encrypted backup and its key separately. Test recovery before deleting any copy. CSV and JSON are readable by anyone with the file. A sync server sees account and traffic metadata and receives encrypted personal documents. A separate, optional owner-operated service has a different trust model. [What lives where](docs/architecture.md) · [Move or delete your data](docs/portability.md)

| Build or change | Start here |
| --- | --- |
| Native apps and command line | [Developer guide](docs/development.md) · [Swift sources](app/Sources/) · [iPhone](app/Phone/) |
| Own server or managed deployment | [Setup](docs/self-hosting.md) · [Operations](docs/operations.md) · [Schema](supabase/migrations/) |
| Agent client or importer | [MCP examples](api/) · [Data API](docs/api.md) · [Portable journal](journal/) |
| Check a change | [Test matrix](docs/testing.md) · [Contributing](CONTRIBUTING.md) · [Report a vulnerability](SECURITY.md) |

Cumulus retains the name **Kontur** in command paths and existing protocols. No private deployment is required. Licensed under [Apache-2.0](LICENSE) with [third-party notices](THIRD_PARTY.md).
