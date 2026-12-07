# Security

This is unaudited research software. It has not been reviewed by a third
party, its fixed-point sampler has no proven bound on its distance from the
ideal distribution, and the full protocol has not had a side-channel
evaluation. Do not use it to protect funds or other valuable assets.

## Reporting a problem

Please report suspected vulnerabilities privately, through GitHub's private
vulnerability reporting for this repository, rather than in a public issue.
Include the affected version or commit, a description, and if possible a
test case.

This is a personal project maintained on a best-effort basis; there is no
guaranteed response time. Fixes are released as normal commits, with credit
to the reporter unless they ask otherwise.

## Scope

In scope: the two crates in this repository and their documentation.
Integration concerns (key storage, transport security, the persistence of
the round-1 counter) are the integrator's responsibility, but reports that
the documentation gets them wrong are welcome.
