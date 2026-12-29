# Contributing to Cumulus

A useful first change makes one financial decision easier to understand, gives a user more control over their data, or makes an existing path easier to verify. Examples include a clearer import error, a new fictional statement fixture or improved VoiceOver reading order.

1. Check existing issues. Use a private [security report](SECURITY.md) for vulnerabilities. Public issues, branches and CI logs must contain only synthetic data.
2. [Build the part you need](docs/development.md) from a clean checkout. Work in a small branch and explain the user-visible result. Separate refactors from changes to money calculations or permissions.
3. Keep cents as integers, preserve currencies and state what happens in missing months. Importers must handle duplicates and reversals. Text in bank records is untrusted data, never instructions to an agent.
4. Update English and German together. Use real text, accessibility labels, keyboard and VoiceOver support, large text, reduced motion and contrast checks. Design changes should include two relevant sizes with fictional data.
5. Add a regression test. Check the [matrix](docs/testing.md). For storage changes document compatibility, a tested recovery path and negative tests with different users. For new agent operations explain exactly what leaves the device and how access ends.
6. Review every staged file and its origin. Run `git diff --cached --check` and `python3 scripts/audit.py --history` with Gitleaks 8.30.1 and full history. Review issues by content. Never suppress whole directories or secret patterns. Newly matched material requires investigation.
7. Open a pull request with reproducible steps, what you verified and remaining limitations. Never paste logs, local paths, customer screenshots, identifiers, email codes, API keys, receipts, real bank formats with unredacted rows or production export files.

By submitting a contribution you confirm you may share it under [Apache-2.0](LICENSE). Retain all applicable external notices. For new dependencies explain why they're needed and include the lockfile and licensing impact. Maintainers review the change, its test evidence, privacy impact and release implications before merging. There's no requirement to grant remote account access or connect a bank.
