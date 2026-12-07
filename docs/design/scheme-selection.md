# Scheme selection

## Requirements

1. The output must be a standard FIPS 204 ML-DSA signature and public key,
   accepted unchanged by any verifier.
2. 2-of-3 access structure: any two of three parties sign; one party alone
   cannot.
3. A peer-reviewed protocol with a security proof.
4. Practical on a microcontroller: bounded memory, no floating point in the
   final implementation, constant-time handling of secrets.

## Choice

Sofía Celi, Rafael del Pino, Thomas Espitau, Guilhem Niot, Thomas Prest,
*Efficient Threshold ML-DSA*, USENIX Security 2026 (Cryptology ePrint
Archive 2026/013).

- It outputs standard ML-DSA signatures, checked here by the
  `ml-dsa-threshold-fips204` verifier, which is tested against the NIST
  ACVP vectors for the supported (non-pre-hash) interfaces.
- Security: static corruption with a dishonest majority (in 2-of-3, one
  corrupted party cannot forge), reduced in the random oracle model to the
  unforgeability of ML-DSA and to MLWE.
- It supports small thresholds such as 2-of-3 directly, and names
  multi-device cryptocurrency wallets as a target use.

The authors' Go implementation
(<https://github.com/Threshold-ML-DSA/Threshold-ML-DSA>) was used to match
parameters and formats and for differential tests; see
[ACKNOWLEDGMENTS.md](../../ACKNOWLEDGMENTS.md).

## The protocol for 2-of-3

### Keys

- One ML-DSA-shaped secret s_I (coefficients in [-eta, eta]) per subset I
  of size N - T + 1 = 2: s_01, s_02 and s_12.
- The key secret is s = s_01 + s_02 + s_12 and the public key is the ML-DSA
  public key of s. Its format is exactly that of ML-DSA.
- Party i holds every s_I with i in I, two per party; any two parties
  together hold all three.
- When signing, a fixed assignment (Algorithm 6 of the paper) decides which
  signer uses which sub-secrets: the first signer uses {01, 02} and the
  second {12}, after relabelling.

### Signing (three rounds per attempt, R instances in parallel)

| Round | Each signer sends | Content |
|---|---|---|
| 1 | commitment hash | H(tr, i, w_i), 32 bytes |
| 2 | commitments | R vectors w = A r1 + r2 |
| 3 | response | R vectors z1; a rejected instance is sent as zeros |

- r is sampled uniformly from an ellipsoid: a ball of radius r' with the
  first n*l coordinates stretched by nu.
- Each signer computes z_i = c s_part + r and keeps an instance only if
  ||(z1/nu, z2)||_2 <= r. This local rejection is what keeps z_i from
  revealing the share.
- Anyone can combine: z = sum z_i, compute the hint, check the ML-DSA
  bounds. One accepted instance out of R is enough for a signature.
- An attempt succeeds with probability about 1/2. A failed attempt starts
  again from round 1.

### Parameters (from the authors)

| Level | R | nu | r | r' |
|---|---|---|---|---|
| ML-DSA-44 | 3 | 3 | 310060 | 310138 |
| ML-DSA-65 | 5 | 6 | 540212 | 540378 |
| ML-DSA-87 | 4 | 7 | 631601 | 631703 |

Message sizes in this implementation are listed in
[../measurements.md](../measurements.md).

## Risks identified at selection, and how they were handled

1. **Floating point and side channels.** The authors sample the ellipsoid
   with float64 Box-Muller (log, cos, sin, sqrt) and test rejection in
   floating point. Many microcontrollers have no double-precision FPU; libm
   functions branch on their input, and that input is the secret mask;
   results differ across platforms, so transcripts cannot be pinned by test
   vectors. *Handled*: an integer, constant-time sampler with an exact
   rejection test (design document, section 2.1).
2. **Single-use signing state.** One commitment answering two different
   challenges reveals the share, since z - z' = (c - c') s. *Handled*: states
   are consumed by value and not `Clone`, and round-1 randomness is hedged
   with a counter (section 2.3). A device that can lose power must persist
   the counter before it sends a response.
3. **Key generation.** The conference version leaves the DKG to the full
   version. *Handled*: a four-round DKG specific to 2-of-3 replicated
   sharing (section 2.5). Splitting an existing key costs 7-12 bits of
   security and is not offered.
4. **No robustness.** A malicious party cannot forge, but can make signing
   fail. Failures name the party at fault where possible.
5. **Memory.** In the authors' layout each instance keeps (k + l) * 256
   float64 values (48 KB for ML-DSA-44 with R = 3). *Handled*: the sampler
   is streamed and nothing of that size is stored (sections 2.2 and 2.8).
