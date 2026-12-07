# Measurements on a microcontroller

Measured on 2026-12-04 and 2026-12-05 on a 32-bit Arm microcontroller,
single thread, with rustc 1.97.1, release profile, target
`thumbv7em-none-eabi`, through the buffer-writing (`_into`) functions. The
measurement harness is board specific and not included; the operations it
times are the public `_into` functions. Times come from the DWT cycle
counter; stack peaks from painting the stack before each operation and
calling it through a non-inlined trampoline, so the numbers are the
operation's own frames. Cache settings were not tuned; results may vary by
a few percent with cache configuration.

All three security levels passed end to end on the device: distributed key
generation, signing with every pair, combining on the device, repair of a
lost share in both directions, and signing again with repaired shares. Every
signature was checked by the plain ML-DSA verifier.

## Computation per party

### Threshold signing (one party, one attempt)

| Operation | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| round 1: commit | 360 ms | 863 ms | 991 ms |
| round 2: record commitments | 0.2 ms | 0.2 ms | 0.2 ms |
| round 3: respond | 355 ms | 824 ms | 889 ms |
| combine, including verification (average over all attempts) | 25 ms | 25 ms | 67 ms |
| **one attempt (round 1 + round 3)** | **715 ms** | **1687 ms** | **1880 ms** |
| success rate per attempt (host, large sample) | 0.59 | 0.49 | 0.55 |
| **expected signing compute per party** (attempt / success rate) | **1.2 s** | **3.4 s** | **3.4 s** |
| the same, with round 1 precomputed for every attempt | 0.6 s | 1.7 s | 1.6 s |

Round 1 does not depend on the message, so a device can compute it while
idle; each attempt needs a fresh round 1, so keep a few in reserve.
Combining is cheap and can run on any party, or on a server.

### Distributed key generation (one party)

| Round | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| 1 | 0.5 ms | 0.5 ms | 0.5 ms |
| 2 | 0.2 ms | 0.2 ms | 0.2 ms |
| 3 | 34 ms | 62 ms | 107 ms |
| 4 | 3.9 ms | 5.8 ms | 7.8 ms |
| finish | < 0.1 ms | < 0.1 ms | < 0.1 ms |
| **total** | **39 ms** | **69 ms** | **115 ms** |

### Share repair

| Operation | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| helper message (each of the two helpers) | 16 ms | 30 ms | 53 ms |
| rebuild the share and check it against the public key | 21 ms | 38 ms | 61 ms |

### Single-party ML-DSA, for reference

| Operation | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| key generation | 19 ms | 34 ms | 58 ms |
| sign (average of 5; varies with rejections) | 87 ms | 180 ms | 159 ms |
| verify | 18 ms | 32 ms | 56 ms |

## Stack

Peak stack of each operation's own frames on the device, called through
the `_into` functions with message buffers outside the measured frames.
The limits are enforced on the host by `tests/stack.rs`. Caller-owned
message buffers need additional RAM (see the message sizes below).

| | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 | Limit |
|---|---|---|---|---|
| deepest threshold operation | 12.6 KB | 13.6 KB | 15.7 KB | 20 KB |
| ML-DSA sign | 20.7 KB | 23.8 KB | 27.9 KB | 24 / 28 / 32 KB |

The library uses no heap. Large messages are written into caller buffers
through the `_into` functions.

## Message sizes

Bytes each party sends. The commitment hash and the confirmations are 32
bytes at every level.

| Message | ML-DSA-44 | ML-DSA-65 | ML-DSA-87 |
|---|---|---|---|
| signing round 1: commitment hash | 32 | 32 | 32 |
| signing round 2: commitments w | 8 832 | 22 080 | 23 552 |
| signing round 3: response | 8 833 | 18 401 | 20 609 |
| **one signing attempt, per party** | **17 697** | **40 513** | **44 193** |
| one signing attempt, both signers together | 35 394 | 81 026 | 88 386 |
| expected per signature, both signers together | ≈ 60 KB | ≈ 165 KB | ≈ 161 KB |
| DKG round 1: commitment | 32 | 32 | 32 |
| DKG round 2: reveal (broadcast) + seed (private, one peer) | 64 + 64 | 64 + 64 | 64 + 64 |
| DKG round 3: public parts of two sub-secrets | 5 888 | 8 832 | 11 776 |
| DKG round 4: confirmation | 32 | 32 | 32 |
| repair helper message | 3 010 | 4 482 | 5 954 |
| key share at rest | 263 | 263 | 263 |
| public key (standard ML-DSA) | 1 312 | 1 952 | 2 592 |
| signature (standard ML-DSA) | 2 420 | 3 309 | 4 627 |

Commitments and responses use 23 bits per coefficient so that no
per-party value can wrap; see the design document, section 2.7.

## Over a real link

The device was also driven as one party over a USB smart-card (CCID) link,
with a laptop running the other two parties. Transfer added 22, 46 and 48 ms
per signing attempt (3% of the attempt) at the three levels; computation on
the device dominates.

Over Bluetooth LE the result depends almost entirely on the link layer
around the library, where a fixed cost per message can exceed the transfer
itself. Applications should keep the number of messages per attempt low,
never send a party data it already holds, and use writes without response
for large messages.

## Constant time

The secret-dependent core of the sampler (`ct_probe::gaussian_pair_q56`:
logarithm, reciprocal, square root, sine and cosine in fixed point) was
tested on the device with a dudect-style Welch t-test, 20 000 samples per
class, inputs prepared before timing:

| Classes compared | t |
|---|---|
| control: random vs random | 0.91 |
| u1 = 0 (largest logarithm) vs random | 0.33 |
| last octant (u1, u2 maximal) vs random | -0.47 |
| octant edge vs random | -0.32 |
| fixed random value vs random | 0.19 |

No |t| reached the 4.5 threshold (cropped tests: at most 1.87). One call
takes 21 071 cycles in every class.

These results cover only the sampler core, on this build and target. They
do not establish constant-time behaviour for the full protocol or for other
targets; see the design document, section 2.9, for what the code is
designed to do and its known exceptions.
