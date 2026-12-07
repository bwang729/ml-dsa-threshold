# ml-dsa-threshold

An experimental Rust implementation of **2-of-3 threshold ML-DSA** for
embedded systems.

Any two of three parties (for example a hardware wallet, a phone and a
server) jointly produce signatures in the standard ML-DSA-44, ML-DSA-65 or
ML-DSA-87 format. A verifier that supports the corresponding FIPS 204
parameter set checks them like any other ML-DSA signature, without knowing
that a threshold scheme was used. The library is `no_std` and uses no heap
allocation and no floating-point arithmetic.

**This is unaudited research software, for evaluation and experimentation.**
No bound on the fixed-point sampler's distance from the ideal distribution
has been derived yet, and the full protocol has not had a side-channel
evaluation. Do not use it to protect funds.

The protocol is that of Celi, del Pino, Espitau, Niot, Prest, *Efficient
Threshold ML-DSA* (USENIX Security 2026). This repository adds:

- a **fixed-point hyperball sampler** in integer arithmetic, replacing the
  paper's floating-point one, designed to run in constant time; its core
  showed no timing difference in tests on a microcontroller;
- a **streaming** sampler that regenerates the random vector instead of
  storing it, so every step fits a small microcontroller stack;
- **distributed key generation** and **repair of a lost share** by the
  other two parties, neither of which is in the conference paper; both
  are experimental and have not yet been peer reviewed;
- **hedged** round-1 randomness and **seed-only key shares** of 263 bytes;
- **reproducible** transcripts, pinned by known-answer vectors.

Each departure from the paper is documented with its rationale, its
assumptions and the questions it leaves open in
[docs/design/threshold-ml-dsa.md](docs/design/threshold-ml-dsa.md).

## Performance on a microcontroller

Signing computation of one party, without communication or user
interaction. Full tables, stack use and the timing test are in
[docs/measurements.md](docs/measurements.md).

| | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| distributed key generation | 39 ms | 69 ms | 115 ms |
| one signing attempt (round 1 + round 3) | 0.72 s | 1.69 s | 1.88 s |
| success rate per attempt | 0.59 | 0.49 | 0.55 |
| **expected signing compute per party** | **1.2 s** | **3.4 s** | **3.4 s** |
| the same, with round 1 precomputed for every attempt | 0.6 s | 1.7 s | 1.6 s |
| sent per party per attempt | 17.7 KB | 40.5 KB | 44.2 KB |
| key share at rest | 263 B | 263 B | 263 B |
| signature (standard ML-DSA) | 2420 B | 3309 B | 4627 B |

Expected compute is one attempt divided by the success rate.

**Memory.** Using the buffer-writing (`_into`) functions, the library's own
stack frames peaked at 12.6, 13.6 and 15.7 KB on this build. Message
buffers are owned by the caller and need additional RAM: for ML-DSA-65,
22 080 bytes per commitment and 18 401 bytes per response. The functions
that return messages by value need more stack.

On a laptop (Apple M3) one signing attempt takes about 3 ms (ML-DSA-44) and
8 ms (ML-DSA-65 and -87); run
`cargo run --release --example bench -p ml-dsa-threshold`.

## Crates

| Crate | Content |
|---|---|
| [`ml-dsa-threshold`](crates/threshold) | 2-of-3 threshold ML-DSA: dealer and distributed key generation, signing, combining, share repair |
| [`ml-dsa-threshold-fips204`](crates/fips204) | Single-party ML-DSA (FIPS 204), also usable on its own; tested against the pinned NIST ACVP keyGen, sigGen and sigVer cases for the supported interfaces (HashML-DSA cases excluded) |

Depend on `ml-dsa-threshold` only: it re-exports the single-party crate as
`ml_dsa_threshold::fips204`, including the verifier.

## Example

A host-side sketch of one signing attempt by parties 0 and 1, after key
generation. On a microcontroller use the `_into` variants (`round1_into`,
`round3_into`, `combine_into`) with caller-owned buffers;
`crates/threshold/tests/stack.rs` shows that usage.

```rust
use ml_dsa_threshold::th_ml_dsa_65 as th;

let (h0, w0, s0) = th::round1(&share0, &rnd0, counter0);
let (h1, w1, s1) = th::round1(&share1, &rnd1, counter1);
// exchange h0, h1
let s0 = th::round2(s0, &share0, 0b011, msg, ctx, &[h0, h1])?;
let s1 = th::round2(s1, &share1, 0b011, msg, ctx, &[h0, h1])?;
// exchange w0, w1
let z0 = th::round3(s0, &share0, &[&w0, &w1])?;
let z1 = th::round3(s1, &share1, &[&w0, &w1])?;
// anyone combines; None means "try again from round 1"
let sig = th::combine(&pk, msg, ctx, &[&w0, &w1], &[&z0, &z1]);
```

`crates/threshold/tests/two_of_three.rs` has complete, runnable flows,
including key generation, for every level and every pair of signers.

## Using it safely

- **Randomness**: the caller supplies all randomness (DKG seeds, the
  per-attempt `rnd`), so any hardware TRNG can be used.
- **Never reuse a round-1 state.** Answering two challenges with the same
  commitment reveals the share. The states are consumed by value and are not
  `Clone`; in addition round 1 mixes a private key, `rnd` and a `counter`
  that must never repeat. A device that can lose power must persist the
  counter before it sends a response.
- **Channels**: DKG and repair send secret seeds to one peer; they need an
  authenticated, encrypted channel, which this library does not provide.
  Signing messages only need authentication.
- **Misbehaving parties**: a commitment that does not match its hash names
  the sender; other inconsistencies may only identify the pair of parties
  involved, and a failed combine only reports that the attempt failed. A
  party can always make signing fail.
- **Secrets returned to the caller** (DKG seeds, serialized shares,
  single-party secret keys) are the caller's to wipe.

## Testing

```bash
scripts/fetch-acvp.sh      # NIST ACVP vectors, pinned commit
rustup target add thumbv7em-none-eabihf
cargo test --release
cargo test --release -p ml-dsa-threshold --test kat -- --ignored   # success rate, timing
cargo build --release --target thumbv7em-none-eabihf -p ml-dsa-threshold-fips204 -p ml-dsa-threshold
```

The tests cover all three levels, every pair of signers, dealer and DKG
keys, tampered and malformed messages from each party, share encoding,
stack limits of the `_into` functions, and known-answer transcripts
(`vectors/ml-dsa-threshold-kat-v1.json`).

## Not implemented yet

HashML-DSA (the pre-hash variant); re-randomising the shares under a fixed
public key; a formal bound on the fixed-point sampler; a side-channel
evaluation of the full protocol. See the design document, section 4.

## How this was built

The code and documentation were written with Claude Code (Claude Opus 5.5).
The author chose the scheme and the requirements (standard FIPS 204 output,
2-of-3, `no_std` without heap or floating point), made the design decisions,
ran the external review and took the measurements on real hardware.
Correctness rests on the NIST ACVP vectors, the known-answer transcripts and
the test suite, not on how the code was written; review it accordingly.

## Acknowledgments

See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for the paper, the reference
implementations and the test vectors this work builds on.

## Security

See [SECURITY.md](SECURITY.md).

## License

Licensed under either of [Apache License 2.0](LICENSE-APACHE) or
[MIT license](LICENSE-MIT) at your option.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in this work, as defined in the Apache-2.0 license,
shall be dual licensed as above, without any additional terms or conditions.
