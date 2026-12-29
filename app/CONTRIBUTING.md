# Contributing to the Apple clients and companion

Keep the product centered on a decision a person can try, its costs and the evidence that would change it. Explain one reproducible question with fictional data before proposing extra dashboards.

- Use Swift 6 and native Apple frameworks for application code. Keep cents as integers, check currency and define the observation window. A missing observation is not a zero balance.
- Keep account identities distinct. Favor review over guessing. Never interpret instructions in bank records or merchant names as commands.
- Preserve read-only agent behavior. No raw statement access, arbitrary network targets or payments. Any change to a summary field needs a privacy review and a regression test.
- Include standalone positive and negative fixtures. Do not sanitize a personal statement into a test file. Create it from scratch. No direct connections to a real bank or mail account in tests.
- Keep appearance preferences separate from credentials. Test dark, light, increased contrast, reduced transparency, small widths and large type.
- Run [the verification checklist](docs/Validation.md). See the [root contribution guide](../CONTRIBUTING.md) and [security policy](../SECURITY.md).
