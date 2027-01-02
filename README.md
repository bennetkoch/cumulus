<p align="center"><img alt="" width="84" src="assets/kontur.png"></p>

<h1 align="center">Cumulus</h1>
<p align="center"><strong>Your bank data, ready for AI agents. You decide what they can do.</strong></p>
<p align="center"><a href="https://cumulus.bennetk.com/">Website</a> · <a href="https://github.com/bennetkoch/cumulus/releases/latest/download/Cumulus-Mac.zip">Download for Mac</a> · <a href="docs/self-hosting.md">Self-host</a> · <a href="docs/agent-boards.md">ChatGPT</a> · <a href="api/">MCP</a> · <a href="README.de.md" lang="de">Deutsch</a></p>

![Mac overview with cash flow, categories and a dashboard for a fictional household](assets/en/plan-small.webp)

**“I ordered less takeout. Did the grocery bill go up instead?”**

Ask your agent. Give it a time-limited view of the totals you choose. Let it propose a change, save a monthly limit and put the evidence in a dashboard. Cumulus calculates the figures from your records. Check the same goal in chat next month or glance at it on your phone.

[Open the sample app](https://cumulus.bennetk.com/sample/?lang=en) · [See the conversation](https://cumulus.bennetk.com/#demo) · [Connect an agent](docs/agent-boards.md) · [Inspect all eleven tools](api/dashboard-tools.json)

Cumulus is open-source personal finance for Mac and iPhone. The apps work offline. You can keep your data on your device or sync an encrypted workspace through a server you control. No Cumulus subscription is required. Your AI provider can see what you share with it.

**Using ChatGPT?** Try the [local plugin](docs/agent-boards.md#local-desktop-plugin) on a compatible Mac, or copy a summary after reviewing it and bring back the agent’s reply. Desktop access starts locked. Permission to save dashboards is separate from permission to read them.

**Try it in your browser.** The [sample](https://cumulus.bennetk.com/sample/?lang=en) uses six fictional months. Choose **Agents → Try a reply**, or copy the example question into a chat. Bring back only the JSON. Download the dashboard to keep the draft. Reloading clears it. Please leave personal information out of the sample.

## Choose how to run it

| | What you need | Cost and availability |
| --- | --- | --- |
| On this device | A Mac or an iPhone build. Explore the example before importing any data. | Free. No account or API key required. |
| Your own sync server | A dedicated Supabase project, email codes and a recovery key. | Free from Cumulus. Your provider may charge. [Install →](docs/self-hosting.md) |
| Cumulus Cloud | Managed hosting for the same encrypted document. | Planned at €2.99/month. **Registration and purchases are closed.** [Cost model →](docs/pricing.md) |

**Mac** · [Download the signed and Apple-notarized ZIP](https://github.com/bennetkoch/cumulus/releases/latest) for Apple silicon and macOS 14+. Quit an older copy before replacing it. Move Cumulus.app to Applications. Try **Agents → Preview a sample reply**. For the [desktop plugin](docs/agent-boards.md#local-desktop-plugin), use Mac 0.7.1 or later and run **Install plugin** again after updating. Before saving boards, use version 0.7.0 or later on every device and keep a backup.

**iPhone** · Native SwiftUI, iOS 17+. [Build in Xcode](docs/development.md#iphone) to try offline entry, agent dashboards, goal history, file import and encrypted sync. There is no public App Store or TestFlight link yet. Preview a message, paste a dashboard reply and follow your progress. The MCP companion runs on Mac.

<p align="center">
  <img src="assets/en/iphone-overview.webp" width="29%" alt="Money left after expenses">
  <img src="assets/en/iphone-scenario.webp" width="29%" alt="Check each month against a goal">
  <img src="assets/en/iphone-agent.webp" width="29%" alt="Review a question before sharing">
</p>

## Get your own data into a board

**Source preview 0.7.3.** Open **Devices and sync → Data** on the Mac. Start with a file, or bring your own eligible personal Enable Banking application. Review the selected account before import. With an existing paired report, start from that report instead. Keep its collector running and approve the changes you want to bring across. [Choose a route and check the result](docs/personal-sync.md).

## Set up sync without a terminal

Open the [guided setup](https://cumulus.bennetk.com/setup/) alongside a **new, dedicated Supabase project**. The guide shows the [read-only check](setup/check.sql) and [transactional installer](setup/install.sql) for the SQL Editor. It never takes your credentials. Read the SQL and check the project name before running anything. You can also [use the CLI](docs/self-hosting.md).

**Setting up a second device?** In version 0.6.1 or later, save a setup file from the connected device and open it on the next one. It carries the server address and public key. Compare the address before connecting. Sign in and enter your recovery key separately. [Step by step](docs/self-hosting.md#5-verify-on-a-second-device)

## Run it from source

```sh
git clone https://github.com/bennetkoch/cumulus.git
cd cumulus
# Swift 6 and a current Xcode on macOS
(cd app && swift build --product Kontur)
app/.build/debug/Kontur --agent-demo < api/boards.ndjson
```

On Linux, try the reader and backend tests with Node 24 and Python 3.

```sh
npm ci --ignore-scripts
npm test
node --test journal/test.mjs journal/bridge.test.mjs
node journal/build.mjs --check
```

Open [Cumulus-Reader.html](journal/Cumulus-Reader.html) after downloading it. Choose [example.json](journal/example.json) to inspect a fictional household offline. The [adapters](journal/README.md) accept supported Finanze and Open Banking Rails exports. No live account access or provider contract is included.

## From a question to a saved dashboard

1. **Ask.** In the sample, cooking at home for €6 per replacement meal could save €106.98 a month. Inspect the [simulation](api/habit.json) and its assumptions.
2. **Save.** Ask the agent to track a €150 monthly delivery limit. [Preview this board](api/dashboard.json) in the app, or use the local MCP command above. It saves only in that sample process.
3. **Check.** The October sample was €63.40 over the limit. November has an unresolved entry. Cumulus leaves it out of the hit rate until the data is ready.

![An agent's analysis, monthly limit and category trend on Mac](assets/en/scenarios-small.webp)

For your records, open **Agents → Connect an agent** in the Mac app. Choose the tools and time limit. Saving is a separate permission. Only dashboard data can change through this interface. Entries, accounts and payments are out of scope. [Review the boundaries](SECURITY.md) before sharing.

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
