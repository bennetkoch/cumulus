# Product thesis

> The companion, private service and paired reader use the stable Kontur identifiers. For personal Mac and iPhone sync see the [Cumulus architecture](../../docs/architecture.md) and [self-hosting guide](../../docs/self-hosting.md).

**Choose your agent. See exactly what it can read. Keep one reliable ledger.**

Kontur owns data quality, calculations and consent. The owner chooses an agent for interpretation and advice. The same scoped tool should give the same answer on a fixed ledger and date, whichever client asks. The owner should be able to change assistants without reconnecting a bank or migrating financial history.

## The first minute with an agent

Open an account, leave optional data off, inspect the projected response, and test a real read. Pause the grant and see a subsequent call denied. The server must preserve uncertainty when history is incomplete or balance semantics are unclear. Clients can vary in their explanations. Records remain traceable to their source.

## A standalone exercise

In the fictional household, the owner wants €150 per month without cutting travel or sport. At most four delivery orders per month, with €6 per alternative, would have yielded €106.98 per month on average in the replay. The owner can change the replacement cost and see the effect. They can then compare that single habit with the smallest combination that reaches the training target or use category limits instead.

[Actual Budget](https://actualbudget.org/docs/advanced/bank-sync/enable-banking/) provides a reference for owner-configured bank sync. A connector alone cannot explain which change is worth trying. The product hypothesis here is that a small number of measurable alternatives, independently replayed and explained under explicit privacy limits, helps an owner make a better choice. This is a hypothesis to test with users.

## Design principles

Show a single decision, the monthly target and the supporting evidence. Use rows for comparable amounts. Reserve elevation for the selected option, a separate result or a sheet. The line artwork is decorative. A real time series needs dates and units. A missing observation remains visibly missing. Keep the controls accessible in increased contrast and with reduced transparency.

## Checks before inviting users

- See whether a first-time user reaches a useful scenario in a minute from the local example without credentials or a terminal.
- Have five independent testers import supported synthetic files, choose a protected area and explain a proposal in their own words. Record friction and differences across clients.
- Establish whether people understand the weakest month, a counterfactual's assumptions, excluded transfers and the difference between modeled spending and cash.
- Test an actual month-end follow-up without refitting the plan. Use consenting participants and aggregate findings.
- Verify an owner-controlled callback, a new personal cloud installation, local revocation, upgrades and recovery independently.

## Before public distribution

Select a license with the owner. Review third-party notices, provider branding, API terms and the security model. Create a clean repository from a deliberately reviewed source allowlist. Never publish a personal project tree, history or private adapter. Provide signed builds, private reporting, a release process and maintainers before offering a public installer.

The [Codex for Open Source program](https://openai.com/form/codex-for-oss/) selects maintainers. A source release does not create an entitlement or pay for ongoing operations. The application runs locally without depending on a grant.
