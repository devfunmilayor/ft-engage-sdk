# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private vulnerability reporting on this repository (Security tab, "Report a vulnerability"). Include what you found, how to reproduce it, and which version.

You can expect an acknowledgement within a few working days. Fixes are released as a patch version with a note in the changelog.

## What the SDK protects

- Every app SDK (Flutter, web and React, React Native, iOS and Android) only ever holds a public key (`pk_`). A public key can register devices, write events, identify and read in-app messages, nothing else.
- Never place a secret key (`sk_`) in an app. Every app SDK refuses to start with one, and every server library refuses a public key.
- Text is masked on the device before it is queued, the same way on every platform.
- Report anything that makes an SDK send data it does not document in [docs/privacy.md](docs/privacy.md).
