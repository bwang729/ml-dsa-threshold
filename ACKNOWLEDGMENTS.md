# Acknowledgments

## The scheme

The threshold protocol is the one of

> Sofía Celi, Rafael del Pino, Thomas Espitau, Guilhem Niot, Thomas Prest.
> *Efficient Threshold ML-DSA.* USENIX Security 2026. Cryptology ePrint
> Archive, Paper 2026/013.

including its short replicated secret sharing, the three-round signing
protocol, the imbalanced hyperball rejection sampling and the signing-set
assignment table.

## Parameters and formats

The threshold parameters (parallel instances, radii, stretch factor), the
trusted-dealer derivation order, the commitment hash and the hyperball
randomness stream follow the authors' Go implementation,
<https://github.com/Threshold-ML-DSA/Threshold-ML-DSA> (its `implementation`
directory is distributed under the BSD-3-Clause license). No code was copied
from it; it was read to match parameters and formats so that the two
implementations can be compared.

## ML-DSA

The single-party ML-DSA follows FIPS 204 (NIST, 2024) and FIPS 202 for
SHAKE. A few well-known constants and arithmetic idioms (Montgomery
reduction, the Decompose multipliers, the bounded-coefficient reduction)
are those of the CRYSTALS-Dilithium reference implementation,
<https://github.com/pq-crystals/dilithium> (CC0 / Apache-2.0).

## Test vectors

ML-DSA known-answer tests use the NIST ACVP vectors from
<https://github.com/usnistgov/ACVP-Server>.

## Implementation work in this repository

The fixed-point hyperball sampler and its integer rejection test, the streaming sampler, hedged round-one randomness, the
seed-only share format, the distributed key generation, share repair, the
`no_std` implementation of all of the above, and the test suite. See
[docs/design/threshold-ml-dsa.md](docs/design/threshold-ml-dsa.md).
