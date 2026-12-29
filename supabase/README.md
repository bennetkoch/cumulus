# Encrypted personal workspaces

Install with [the guided setup](../docs/self-hosting.md) or [der deutschen Anleitung](../docs/self-hosting.de.md). Start with a dedicated, empty Supabase project. The schema under migrations defaults to self-hosting. The email template shows one-time codes. There are no production seed rows.

Self-hosting needs Auth and PostgREST. No billing process, service-role key, bucket, webhook, provider credentials or paid Cumulus account is needed. The optional managed components in functions require a distinct installation and operator configuration. [Read the runbook](../docs/operations.md) before considering deployment.

The older SQL under app/ belongs to separate compatibility features. Do not apply it to this database.
