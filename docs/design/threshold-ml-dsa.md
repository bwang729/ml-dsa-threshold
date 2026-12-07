# 2-of-3 threshold ML-DSA: design

This document describes what `crates/threshold` implements, where it follows
Celi, del Pino, Espitau, Niot, Prest, *Efficient Threshold ML-DSA* (USENIX
Security 2026; "the paper") and the authors' Go code, and where and why it
departs from them. Departures are documented with their rationale, the
assumptions they rely on, and the security questions that remain open.

## 1. Scheme (from the paper)

- Three short sub-secrets s_I, one per pair I in {01, 02, 12}, each shaped
  like an ML-DSA secret (coefficients in [-eta, eta]). Party i holds the two
  that contain i. The public key is the ML-DSA key of s = sum s_I:
  t = A s1 + s2, pk = (rho, t1). It is an ordinary ML-DSA public key.
- Signing, per attempt, R instances in parallel:
  1. r_i uniform in an ellipsoid (ball of radius r' with the first n*l
     coordinates stretched by nu); w_i = A r1_i + r2_i; broadcast H(tr, i, w_i).
  2. reveal w_i.
  3. w = sum w_i, c = SampleInBall(H(mu, HighBits(w))), z_i = c s_part,i + r_i;
     reject locally unless ||(z1/nu, z2)||_2 <= r; send z1_i.
  Combine adds z1 = sum z1_i, computes the hint for HighBits(w), checks the
  ML-DSA bounds, and outputs (c~, z1, h).
- Signing set {a, b}: the first signer uses {01, 02} (after relabelling), the
  second {12} (paper Algorithm 6).
- Parameters (R, nu, r, r') for (T, N) = (2, 3) are the authors'.

Measured per-attempt success rates (dealer key, 1000 / 400 / 400 attempts):
ML-DSA-44 0.589 +- 0.030, ML-DSA-65 0.490 +- 0.049, ML-DSA-87 0.547 +- 0.049,
in line with the paper's target of about 1/2.

## 2. Departures and additions

### 2.1 Fixed-point hyperball sampler

The authors' code draws Gaussians with float64 Box-Muller (log, cos, sin,
sqrt from the math library), scales to the radius in floating point, and
tests rejection in floating point. On a hardware wallet that is a problem:

- libm routines branch on their argument, and the argument here is the secret
  mask r_i; z_i = c s + r_i, so information on r_i is information on s;
- many microcontrollers lack a double-precision FPU (soft float is slow
  and also variable time);
- results differ between platforms, so a transcript cannot be pinned by
  test vectors.

`fixmath.rs` / `hyperball.rs` replace all of it with integer arithmetic:

| Step | Method | Accuracy |
|---|---|---|
| -ln u | leading-zero normalisation (branch-free CLZ), atanh series with Newton reciprocal | < 1e-13 abs |
| cos, sin | octant reduction by masks, Taylor series in Q62 | < 1e-13 abs |
| sqrt | bitwise integer square root, 64 fixed steps | exact floor |
| normalisation | exact integer sqrt of the sum of squares, exact long division | exact floor |
| coordinates | Q32 fixed point | |
| rejection | sum a^2 + nu^2 sum b^2 > nu^2 r^2 in 128-bit integers | exact for the represented fixed-point coordinates |

The accuracy column gives the error of each function against its exact
value, measured by tests over their input ranges; it is not an end-to-end
bound on the sampled coordinates.

The SHAKE256 stream is the authors' ("H" || rhop || nonce, 16 bytes per
pair). One input is changed: the 64-bit word U1 becomes v = (U1 >> 1) | 1
and u1 = v / 2^63, so u1 ranges over the odd multiples of 2^-63 in (0, 1)
and is never 0, where the logarithm is undefined. This is a different
discrete input distribution from the authors' (every even lattice point is
moved to its odd neighbour); each value of u1 moves by at most 2^-63.

**Validation, not proof.** Differential tests against a float64
implementation of the authors' algorithm, run on the same SHAKE stream,
agree to 1e-6 absolute on coordinates of size up to 4.4e6, and rounding to
integers agrees except at most once per 2048 coordinates. These are
numerical comparisons on finite samples.

**Security status.** The paper's analysis assumes r_i is distributed as the
continuous uniform ellipsoid, rounded. The fixed-point sampler is designed
to approximate that distribution closely, and its rejection test is exact
for the coordinates it produces, but no bound on its statistical distance
(or Renyi divergence) from the ideal distribution has been derived yet. The
paper's security proof should therefore not be assumed to cover this
modification unchanged; deriving such a bound is open work (section 4).

### 2.2 Streaming sampler

The vector r_i is never stored. `Hyperball::new` streams the Gaussians once
to get the norm; `for_each` regenerates them. Round 1 needs only the rounded
r_i polynomials; round 3 regenerates r_i from (rhop, instance), so the state
carried between rounds is 64 bytes per signer instead of 8 * 256 * (k + l)
bytes per instance (48 KB for ML-DSA-44, 123 KB for ML-DSA-87 in the
authors' layout).

### 2.3 Hedged round-1 randomness

rhop = SHAKE256("ml-dsa-threshold/v1/rhop" || hedge_key || id || counter || rnd), with
hedge_key a 32-byte secret in the share, rnd the caller's fresh random bytes
and counter a value the caller must never repeat. Answering two different
challenges with one rhop reveals the share (z - z' = (c - c') s), so a stuck
or repeating RNG must not be enough to cause it: with a working counter the
rhop are distinct even if rnd repeats, and an observer of rnd alone cannot
compute rhop. In addition the round states are consumed by value and are
not `Clone` (a compile-fail doctest checks it).

### 2.4 Seed-only key shares

A share stores its two sub-secret seeds (64 bytes each) and re-expands them
with ML-DSA ExpandS when signing: 263 bytes at every level (version, level,
(T, N), id, rho, tr = H(pk), hedge key, two (mask, seed) pairs). Decoding
checks version, level, id and masks.

### 2.5 Distributed key generation (not in the conference paper)

The paper defers its DKG to the full version. For 2-of-3 with replicated
sharing a simple design suffices; it is in `dkg.rs` with its argument:

- each sub-secret is derived from a seed chosen by one of its two holders
  (01 by 0, 12 by 1, 02 by 2) and sent privately to the other holder;
- round 1 commits to (rho_i, H(seed)); round 2 reveals them; rho is the hash
  of all three rho_i;
- round 3: each party publishes t_I = A s1_I + s2_I for its two sub-secrets;
- round 4: the two holders of each t_I must agree; pk from sum t_I; H(pk) is
  broadcast and all three must agree.

With one corrupted party, one sub-secret is held by the two honest parties
and sampled by one of them; the adversary sees it only through t_I, an MLWE
sample, so pk is pseudorandom as in the dealer case. Publishing full t_I
amounts to publishing t0, which ML-DSA's security does not depend on hiding.
Sub-secrets are always ExpandS outputs, hence short whoever picked the seed.
Every t_I has an honest holder, so a cheater cannot shift the key without a
detected disagreement. Aborts name the party at fault where possible.

The private seed transfer needs an authenticated, encrypted channel, which
the caller's transport provides.

### 2.6 Share repair

If party x loses its share, the helpers a and b each send x the seed of the
sub-secret they share with x, plus the public part of the sub-secret {a,b}.
x recomputes all three public parts and accepts only if they reproduce the
expected public key exactly (and the helpers agree on t_{ab}). A wrong seed
changes the key except with negligible probability. The repaired share has
the same sub-secrets and a fresh hedge key; the public key and every address
derived from it stay the same.

Limitation: repair restores the old sub-secrets. If the lost device is in an
attacker's hands, that copy still counts as one of the two shares needed to
sign. Re-randomising the sharing under a fixed public key needs the
a-posteriori sharing of the paper's full version (7-12 bits of security
loss) and is future work.

### 2.7 Message formats

- commitments w: R * k polynomials, 23 bits per coefficient (mod q);
- responses: 1 flag byte (bit i: instance i accepted), R * l polynomials of
  23 bits. The authors pack z with gamma1 bits, which can silently wrap a
  per-party coefficient; 23 bits are always exact. A rejected instance's
  slots are zero and ignored.
- every message is checked for length and for coefficients below q.

| Level | R | w per signer | response per signer | round 1 | round 3 | combine |
|---|---|---|---|---|---|---|
| ML-DSA-44 | 3 | 8832 B | 8833 B | 1.6 ms | 1.5 ms | 0.1 ms |
| ML-DSA-65 | 5 | 22080 B | 18401 B | 4.9 ms | 3.5 ms | 0.1 ms |
| ML-DSA-87 | 4 | 23552 B | 20609 B | 4.3 ms | 3.9 ms | 0.4 ms |

Times: one party, one attempt, Apple M3, single thread. On the microcontroller
used in the measurements round 1 takes 360 / 863 / 991 ms and round 3 355 / 824 / 889 ms;
see [../measurements.md](../measurements.md).

### 2.8 Bounded stack

A first on-device run overflowed a 160 KB thread stack at ML-DSA-87: the
signing code kept tens of polynomials (1 KB each) alive at once and the API
returned 20 KB messages by value. Every operation now streams: secret
polynomials are expanded from seeds when needed, rows of t, w and z are
produced and packed one at a time, the hint is written as it is computed,
and `_into` variants write messages into caller buffers. Outputs are
byte-for-byte unchanged (ACVP and known-answer vectors).

Measured stack peaks (host, release), worst operation per level (on the
microcontroller the deepest threshold operation used 12.6 / 13.6 / 15.7 KB and
ML-DSA signing 20.7 / 23.8 / 27.9 KB, within the same limits):

| Level | worst threshold operation | ML-DSA sign | budgets enforced by `tests/stack.rs` |
|---|---|---|---|
| ML-DSA-44 | 13 KB (repair finish, combine) | 21 KB | threshold 20 KB, ML-DSA 24 KB |
| ML-DSA-65 | 15 KB (dealer keygen) | 24 KB | threshold 20 KB, ML-DSA 28 KB |
| ML-DSA-87 | 17 KB (dealer keygen) | 28 KB | threshold 20 KB, ML-DSA 32 KB |

Commitments and responses are decoded and added in place, without a
temporary polynomial, and the final verification runs in its own frame.

### 2.9 Timing behaviour

Design intent, not a verified property. The code avoids branches and
memory indices that depend on secrets, using masks instead, with these
exceptions:

- sub-secrets are expanded from their seeds with FIPS 204 rejection
  sampling (`rej_bounded_poly`), whose loop count and branches depend on
  the secret-seeded XOF output, exactly as in ML-DSA key generation;
- round 3 branches on whether each instance is accepted; that outcome is
  published in the response's flag byte;
- operations on public data (commitments, challenges, combining) are not
  constant time.

Measured so far: the fixed-point Gaussian core (`gaussian_pair_q56`) on one
microcontroller build, with no timing difference at the dudect threshold
([../measurements.md](../measurements.md)). This does not establish
constant-time behaviour for the full protocol, for other targets or for
other compiler versions; a full side-channel evaluation is open work.

## 3. Tests

- `ml-dsa-threshold-fips204`: the pinned NIST ACVP keyGen (75), sigGen
  (270) and sigVer (135) cases for the pure, internal and external-mu
  interfaces; the HashML-DSA cases (90 sigGen, 45 sigVer) are skipped
  because that variant is not implemented.
- fixed-point math against float64 (ln, cos/sin, Box-Muller), exact division,
  square root and CLZ; hyperball against a float64 implementation of the
  authors' algorithm; sample inside the ball and near its surface.
- end to end at all three levels: dealer and DKG keys, every pair signs,
  signatures checked by the ML-DSA verifier and rejected for another message
  or context.
- failure paths: tampered commitment (blames the sender), party outside the
  set, invalid set, state used with the wrong share, context too long,
  combine for another message; DKG with a wrong reveal, wrong seed,
  inconsistent public part, wrong confirmation; repair with a lying helper,
  inconsistent public part, wrong public key.
- share encoding round trip and rejection of malformed encodings.
- hedged randomness; single-use state (compile-fail doctest).
- known-answer transcripts (`vectors/ml-dsa-threshold-kat-v1.json`).
- success-rate estimate and host timing (`--ignored`).

## 4. Open work

- Formal bound for the fixed-point approximation (2.1).
- Re-randomising shares under a fixed key (2.6).
- HashML-DSA (pre-hash) signing.
- Side-channel evaluation of the full protocol on a device, including the
  generated machine code; so far only the sampler core has been measured
  (2.9).
- Fuzzing of every message decoder.
