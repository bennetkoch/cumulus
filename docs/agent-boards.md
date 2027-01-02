# Bring a financial question back as a dashboard

[Deutsch](agent-boards.de.md) · [Examples](../api/) · [Permissions](#what-can-an-agent-do) · [ChatGPT](#connect-chatgpt-on-a-mac)

Start with a question. Your AI client can use the numbers you choose, write a recommendation and save a dashboard. Cumulus draws the charts and checks the goals against the records on your device. You can ask the same agent to review the results later.

> Look at my last six months. Where could I spend less without cutting sports or travel? Show the evidence. Include the cost of replacing deliveries with groceries. Propose a monthly limit and a target for what I have left after spending. Ask before saving anything.

Then try

> Save that as a Cumulus dashboard with a short analysis, a delivery limit, a chart, one action and a monthly savings goal. Read it back and tell me what still needs checking.

Later

> Check my dashboard. Which complete months met the limit? Did my grocery spending absorb the difference? Explain provisional months separately. Keep the existing plan unless I ask you to change it.

These are example prompts. The model runs with your provider. You can review a snapshot in chat, or let a connected MCP client request new figures while your Mac grants access. Cumulus does not run a background AI service or guarantee a saving.

## Try it with fictional data

Use Cumulus 0.7.0 or later on **all** devices before saving a board. Back up your workspace. Older builds cannot read the new dashboard format. Writing a board does not upgrade the bank connection, move funds or create a standing order.

1. Open **Agents** in the sample workspace on Mac or iPhone. Choose **Preview a sample reply**. Scroll through the preview and save.
2. Open **Boards**. Pick a board and choose **Progress**. The app uses the current records, even if the agent has not been called again. Check each monthly row or open the chart's figures.
3. Try another question. Choose whether to include income, review the exact message and copy it to your trusted chat. Paste the reply or open a JSON file in **Agents**. Check the content and the selected accounts before saving. There is no automatic upload. Your clipboard can sync to other devices.
4. To work with your records, open the personal workspace. Local Mac files are separate. A Mac file needs an explicit save. The sample resets. Connected devices receive changes through your chosen sync backend.

### Run a reproducible agent session

From a clean source checkout on macOS, with Xcode selected, run

```sh
swift build --package-path app -j 2
"$(swift build --package-path app --show-bin-path)/Kontur" --agent-demo < api/boards.ndjson
```

This starts a temporary process, lists the tools, reads six sample months, saves a board, then checks it. Its state ends with the process. The [example request](../api/dashboard.json) is also the document you can preview in the app. A direct MCP client can start this session with

```sh
codex mcp add cumulus-sample -- /Applications/Cumulus.app/Contents/MacOS/Kontur --agent-demo
```

Use the command shown in your copy of Cumulus for a different install path. Restart the client if necessary. The internal binary name is retained for compatibility.

## What can an agent do?

| Mode | Data available | Writes |
| --- | --- | --- |
| Review and paste | Only the message you copy to your chat | Preview and save in the app |
| `--agent-demo` | Fictional data | Boards in memory |
| `--mcp` | Fictional data, original eight tools | None |
| `--companion` | Explicitly shared local file summaries | No direct saving |
| `--personal` | Owner-approved tools in the Mac workspace | Only boards if separately enabled |
| Private ChatGPT tunnel on Mac | Sample, or a separately unlocked personal session | Personal calls need local confirmation as well as a grant |

For a local personal client open **Agents → Local MCP** on Mac. Choose the accounts first. Copy the command for your client, start it, open the Cumulus companion in the menu bar and unlock. Select individual tools for five or fifteen minutes. The direct Mac client can make repeated calls within your grant. Grant this only to a trusted client. Revoke in the menu bar when finished. Do not pipe personal output to a log or public endpoint.

* [All eleven tools](../api/dashboard-tools.json) include the original [eight read-only tools](../api/tools.json). A tools list describes potential abilities. It does not show consent.
* `cashflow_summary` returns the last six months of category totals, income, spending, money left, coverage and protected categories. Excludes merchant strings, bank credentials and raw entries.
* `dashboard_progress` without arguments lists boards in the current selection. With an `id` it returns the version, observations and an editable draft. Access can reveal previously saved text, targets, income and other amounts. Never store account numbers or secrets in a board. Treat all agent text, including titles, as untrusted data.
* `publish_dashboard` is disabled initially. It requires the dashboard reading grant. Saving replaces the matching board and keeps one previous version. Only you can restore or remove a board in the app. Agents cannot edit transactions, permissions, account access or payments using this tool.

Your local agent grant and your private banking reader are separate. An old access token or a read-only session never gains writing rights. Sharing aggregates still discloses financial information to the provider you chose. Ending a grant cannot retract replies, chat history or copies.

## Connect ChatGPT on a Mac

For a first try, use the preview and paste steps above. It works without a tunnel. If ChatGPT returns prose, ask for a single JSON object matching the instructions in the copied message.

### Local desktop plugin

Use Mac 0.7.1 or later. If a previous Cumulus plugin is installed, close the current grant and update the app at the same path. Run **Install plugin** again so the client gets the new copy. Restart the client and open a fresh chat. If an old copy still reports a missing `ttlMs`, remove that Cumulus plugin in the client and install it again.

For ChatGPT Desktop and Codex versions that support local plugins, try the **Cumulus Workspace** plugin. You don't need an OpenAI Platform tunnel key for this route. Check your client's local plugin support and your AI plan. A successful local installation does not guarantee that a specific account or chat has access.

1. Keep the signed app in a stable location. In your personal Mac workspace, choose **Agents → Desktop plugin**. Check the box and select **Install plugin**. This registers the bundled local source in your default profile using the signed desktop CLI. It installs no banking session.
2. Restart your client. Select **Cumulus Workspace** in a new conversation. The older **Cumulus** plugin remains a separate read-only file companion. If only that plugin appears, use **Local MCP**, the reviewed copy flow, or the private tunnel below.
3. When you see **Cumulus MCP** in the Mac menu bar, open it and unlock. Check the selection. For a first analysis, allow only the summaries you need. For a dashboard, grant reading and saving separately. The client can act repeatedly within the selected time. Close the menu window to revoke access.
4. Ask the agent to read the saved version back. Open **Boards** in Cumulus. Check the status of sync on both devices before expecting a change on your phone.

To remove the workspace plugin, first close its grant. Uninstall **Cumulus Workspace** in the client or run `codex plugin remove cumulus-workspace@kontur-local` in the same profile. This leaves your saved dashboards and the older plugin in place. Remove the local source with `codex plugin marketplace remove kontur-local` only if you no longer use either plugin. Restart the client. Reinstall after an app update to refresh its private copy of the executable.

### Private ChatGPT tunnel

Use this route only with a private workspace you alone can use. Check [OpenAI's current requirements](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels), plan limits, permissions and costs first. A private tunnel is not a public plugin listing. Never register the same tunnel for a shared service. Cumulus cannot identify the remote conversation.

1. In [OpenAI Platform](https://platform.openai.com/settings/organization/tunnels), create a private tunnel for the target ChatGPT workspace. Creation needs Tunnels Read + Manage. Use only a restricted **Read + Use** runtime key with Cumulus. Never paste keys into chat, commands or issue reports.
2. Download the matching macOS archive from the [OpenAI tunnel-client release](https://github.com/openai/tunnel-client/releases/tag/v0.0.23) and extract it. Cumulus checks the executable against the pinned digest for its architecture. Do not bypass macOS security. Use the copy route if your system blocks the helper.
3. Start with **Agents → Try ChatGPT with sample data**. Choose the executable, enter the tunnel ID and runtime key in the local dialog and start. Cumulus passes the key to the helper through a pipe. It does not save it in app settings. The helper connects out to OpenAI. “Helper ready” is a local check.
4. In [ChatGPT settings](https://chatgpt.com/#settings/Connectors) add a private plugin using the same Secure MCP Tunnel. Test the sample. End that relay. For personal data, start **Connect ChatGPT** inside the Mac personal workspace. Unlock the separate menu bar session, choose permissions and approve each incoming call. Decline unexpected requests. Closing the grant, locking or stopping ends access. The relay has its own fifteen-minute limit.
5. Check that the selected board appears on your Mac. For an iPhone, sync both devices to the same workspace. Select the same accounts and currency. No new board means no confirmed save. After a lost reply read progress before trying again.

## Make your own client

Start with [boards.ndjson](../api/boards.ndjson). Use the same process for the full session. A dashboard consists of a stable ID, currency, title, revision check and 1–12 ordered blocks. Cumulus builds the native layout from these blocks. Neither arbitrary code nor network resources are executed.

| Block | Fields |
| --- | --- |
| `note`, `action` | Plain `text`, up to 1,400 or 420 UTF-8 bytes |
| `metric`, `trend` | `measure` is `income`, `spending` or `margin`. Optional `category` for spending |
| `breakdown` | Latest month's category totals |
| `budget` | Integer `amount_minor` ≥ 0, `start_month` (YYYY-MM) and optional `category` |
| `savings` | Positive integer `amount_minor` and `start_month` for monthly income less spending |

Use minor units with scale 100 and an existing supported currency. Keep titles within 120 UTF-8 bytes. Documents are bounded to 20 KiB and 12 boards per workspace. Use one limit per category, one overall limit and one savings goal. A protected category cannot be targeted. The app rejects unexpected fields. Do not include an account selector, literal measurements, external links or instructions to other agents.

Create with `if_revision: "new"`. For an update, read `dashboard_progress` for the board and use its `dashboard.edit` object including the returned revision. Edit only the intended fields. Send the **full** draft. Changes based on an older version fail. Retrying an identical current draft is safe. Local saving and remote sync are separate acknowledgements. Resolve any sync conflict on the device before another edit.

A positive `headroom_minor` is good for either goal. The app subtracts spending from the limit, or the savings target from income less spending. Refunds reduce spending. Transfers, pending and unreviewed items are excluded. Months before the start, months without data, partial account coverage and provisional months do not establish success. Only `met` and `missed` count. Having some entries does not certify a complete statement. Savings is a cash-flow estimate, not the bank balance.

### Verify without an account

```sh
binary="$(swift build --package-path app --show-bin-path)/Kontur"
node tests/integration/mcp.mjs "$binary"
# Optional on Mac with a compatible ChatGPT desktop app
node tests/integration/desktop.mjs "$binary"
# On a logged-in Mac with a trusted, complete app bundle, also verify the plugin
node tests/integration/desktop.mjs /Applications/Cumulus.app/Contents/MacOS/Kontur --locked-plugin
# Optional on Mac with the pinned, separately obtained official executable
node tests/integration/chatgpt.mjs "$binary" /path/to/tunnel-client
```

The desktop check uses an isolated profile, the signed desktop runtime and the fictional household. It checks discovery, reads six months and updates English and German dashboards. It rejects stale edits. It sends no prompt to a model. The optional plugin check installs Cumulus Workspace in a separate temporary profile. Leave its menu item closed. It checks all eleven tools deny access until the owner grants it. The temporary profile is removed on exit.

The tunnel check runs the real helper with an ephemeral loopback control plane and a synthetic credential. It checks startup, readiness, tools, storage in sample memory, stale and malformed writes, compatibility and shutdown. It never signs in to ChatGPT. For responsible disclosure see [SECURITY.md](../SECURITY.md).
