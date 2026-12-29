# Security policy

## Report privately

Use [GitHub private vulnerability reporting](https://github.com/bennetkoch/cumulus/security/advisories/new). Include the affected version or commit, platform, configuration type, a minimal reproduction with fictional data, expected boundaries and observed impact. Request a secure follow-up channel if necessary. **Do not file a public issue or attach any personal data.** A maintainer will triage and coordinate a fix and disclosure. This project does not offer a response-time guarantee or a paid bounty.

If a credential or statement was exposed, revoke or replace the credential at its issuer and protect the affected account promptly. Removing text from a current branch cannot remove copies already downloaded.

## Scope

The latest tagged Cumulus release and main branch receive review. Older Kontur builds and third-party hosts should migrate to supported versions. Report upstream platform bugs through the relevant provider's process. Test only an isolated system you control using synthetic users, data and payments. Do not probe a hosted deployment or attempt to retrieve another user's data.

| Boundary | Control to check |
| --- | --- |
| Device | Device-only Keychain key, personal file encryption, owner authentication on iPhone, app lock, protected backup and export handling |
| Client to server | HTTPS origins, isolated sessions, refresh rotation, confirmed email and live-session checks |
| Tenants | Forced row policies, separate column grants, restricted functions, no client receipt authority, no public Storage or Realtime dependency |
| Agent | Local process, explicit choice of calculations, expiry, revocation, no payment route |
| Billing | Apple-signed material, correct account and environment, limited receipt writer, no client authorization flag |
| Release | Clean build, synthetic fixtures, full-history privacy and license review, signed and notarized Mac distribution |

Read [the architecture](docs/architecture.md), [test plan](docs/testing.md), [recovery guide](docs/portability.md) and [operational limits](docs/operations.md). The app's separate [owner-service path](app/SECURITY.md) can process plaintext and has a different threat model.

Compromised clients, same-user malware, a compromised mailbox, retained chat responses, other people's exports, visible traffic metadata and denial of service remain risks. RLS is not an encryption scheme. A server administrator may bypass authorization checks. Maintain independent user-controlled backups and test recovery. No independent security certification is claimed.
