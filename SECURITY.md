# Security

Security fixes are considered for the latest prerelease/source on `main`.
No response time or long-term support commitment is promised.

Use the repository's **Security → Report a vulnerability** option when available.
Do not put exploit details, credentials, or private files in a public issue.
If private reporting is unavailable, open an issue asking the maintainer to
arrange a private channel, without vulnerability details, and wait for one.

Reports are most useful with the version, macOS/CPU, affected action, impact,
and a minimal reproduction using disposable data. Avoid destructive testing on
real user files. No submission of secrets or personal clipboard data is needed.

Thimlet runs with the permissions you grant it. Accessibility and Finder
Automation can provide broad access; enable only the features you want. The app
has no account, telemetry, or licensing server. Update checks contact GitHub;
automatic checks are opt-in, and signed downloads require approval to install.
See [updater security and release preparation](docs/updating.md). Actions such
as opening URLs, email, AirDrop, or running Shortcuts explicitly invoke other
applications, whose own networking and privacy behavior applies.

Release ZIPs include SHA-256 checksums for integrity checking. Ad-hoc signatures
check bundle integrity but do not establish an Apple-verified developer identity
or notarization. Consult the release's actual signing status before installing.
