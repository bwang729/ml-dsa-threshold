# Contributing

ml-dsa-threshold aims to be a reference implementation of threshold ML-DSA that can
be audited and cited. Contributions are welcome; they are held to the rules
below.

## Repository layout

| Path | Content |
|---|---|
| `crates/fips204` | Single-party ML-DSA (FIPS 204). The `hazmat` module exposes building blocks for the threshold crate |
| `crates/threshold` | 2-of-3 threshold ML-DSA: dealer and DKG key generation, three-round signing, combining, share repair, fixed-point sampler |
| `vectors/acvp/` | NIST ACVP vectors, fetched by `scripts/fetch-acvp.sh` (not committed) |
| `vectors/ml-dsa-threshold-kat-v1.json` | Known-answer transcripts of this implementation |
| `docs/design/` | Scheme choice, protocol, and every departure from the paper with its security argument |
| `docs/measurements.md` | Measurements on a microcontroller |

## Rules

1. **`no_std`, no heap, no `unsafe`.** Every library crate is `#![no_std]`
   and `#![forbid(unsafe_code)]` and builds for `thumbv7em-none-eabihf`.
   `std` appears only in tests.
2. **No floating point** in library code: no `f32`, `f64` or libm. Floating
   point is allowed in tests, as a reference.
3. **Constant time.** No branch or memory index may depend on a secret; use
   masks, and fixed loop counts. The only exception is the rejection
   sampling FIPS 204 itself specifies (rejection on XOF output).
4. **Stack limits.** `tests/stack.rs` measures each protocol step through
   its buffer-writing (`_into`) form where one exists, with message buffers
   outside the measured frames: threshold steps stay under 20 KB at every
   level, single-party ML-DSA under 24 / 28 / 32 KB at 44 / 65 / 87. The
   convenience functions that return large arrays by value need more. Exceeding a limit is a bug:
   fix the code (caller buffers through `_into` functions, row-by-row
   streaming), do not raise the limit.
5. **Dependencies** must be under MIT, Apache-2.0, BSD, ISC, CC0, Zlib or
   Unicode licenses (`deny.toml`). No copyleft code. Prefer implementing a
   small primitive over adding a dependency.
6. **No copied code.** Code under a non-permissive license, or under no
   license, may be read to understand it and used for differential tests,
   but not copied.
7. **Cryptographic discipline.**
   - Only peer-reviewed schemes.
   - Any departure from the paper or the authors' implementation is
     documented in `docs/design/` with its rationale and security argument.
   - Signing states are single use: consumed by value, never `Clone`.
   - Secret material is zeroized after use.
   - Errors caused by a peer name that peer.
8. **English** in code, comments and public documentation.

## Tests

Once, before the first run:

```bash
scripts/fetch-acvp.sh                    # NIST ACVP vectors, pinned commit
rustup target add thumbv7em-none-eabihf
```

Every change must pass (CI runs the same commands):

```bash
cargo fmt
cargo clippy --all-targets -- -D warnings
cargo test --release
cargo build --release --target thumbv7em-none-eabihf -p ml-dsa-threshold-fips204 -p ml-dsa-threshold
cargo test --release -p ml-dsa-threshold --test kat -- --ignored   # after changes to sampling or parameters
```

- New behaviour comes with positive and negative tests: tampered, replayed,
  wrong-party and wrong-length input.
- Every signature in a test is checked with the `ml-dsa-threshold-fips204` verifier.
- A change to `vectors/ml-dsa-threshold-kat-v1.json` means the protocol output
  changed. It must be intended and explained in the commit message.
  Regenerate with `ML_DSA_THRESHOLD_UPDATE_KAT=1 cargo test`.

## Commits

Conventional Commits (`feat(threshold): ...`), title at most 65
characters, body lines at most 72 characters, explaining why the change is
made.
