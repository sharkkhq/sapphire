#!/usr/bin/env bash
# Milestone FV-S4 — Unown SMT-LIB2 + DRAT Formal Cryptographic Algebra &
# Protocol State-Machine Proof Suite.
#
# Every positive theorem below is checked by asking our pure-Sapphire SMT
# solver ../unown/build/unown to refute its negation (UNSAT over the full
# bit-vector domain = zero counterexamples).  Every section also contains
# non-vacuity mutation checks that drop one guard and require SAT with a
# concrete model.  Core protocol safety invariants are additionally encoded
# in DIMACS CNF and proved with --check-drat (independent DRAT verification).
#
# No files in src/, std/, or tools/ are modified.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
UNOWN="${UNOWN:-$ROOT_DIR/../unown/build/unown}"

if [[ ! -x "$UNOWN" ]]; then
	echo "SKIP: Unown solver not found at $UNOWN (isolated machine; FV-S4 suite skipped)"
	exit 0
fi

TMP_BASE="/tmp/opencode"
if [[ ! -d "$TMP_BASE" ]]; then
	TMP_BASE="${TMPDIR:-/tmp}"
fi
TMP="$(mktemp -d "$TMP_BASE/fv_s4.XXXXXX")" || exit 1
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/smt" "$TMP/res" "$TMP/drat"
CASES="$TMP/cases.tsv"
: > "$CASES"

add_unsat() { printf '%s\tunsat\n' "$1" >> "$CASES"; }
add_sat()   { printf '%s\tsat\n'   "$1" >> "$CASES"; }

TOTAL_START=$(date +%s%3N)

# ============================================================================
# PART 1 — Cryptographic Algebra Theorems (QF_BV)
# ============================================================================

# ---- 1. X25519 scalar clamping (RFC 7748 §5) ----
cat > "$TMP/smt/x25519_clamp.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun k () (_ BitVec 256))
(define-fun k1 () (_ BitVec 256) (bvand k #xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff8))
(define-fun k2 () (_ BitVec 256) (bvand k1 #x7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff))
(define-fun k3 () (_ BitVec 256) (bvor k2 #x4000000000000000000000000000000000000000000000000000000000000000))
(assert (not (and
  (= (bvurem k3 #x0000000000000000000000000000000000000000000000000000000000000008)
     #x0000000000000000000000000000000000000000000000000000000000000000)
  (bvuge k3 #x4000000000000000000000000000000000000000000000000000000000000000)
  (bvult k3 #x8000000000000000000000000000000000000000000000000000000000000000))))
(check-sat)
SMT
add_unsat x25519_clamp

cat > "$TMP/smt/m_x25519_no_clamp.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun k () (_ BitVec 256))
; Mutation: drop the k0 &= 248 low-3-bit clearing guard.
(assert (not (= (bvurem k #x0000000000000000000000000000000000000000000000000000000000000008)
                #x0000000000000000000000000000000000000000000000000000000000000000)))
(check-sat)
(get-value (k))
SMT
add_sat m_x25519_no_clamp

# ---- 2. Fe25519 radix-2^51 carry chain & weak reduction ----
emit_fe_common() {
cat <<'SMT'
(set-logic QF_BV)
(declare-fun l0 () (_ BitVec 64))
(declare-fun l1 () (_ BitVec 64))
(declare-fun l2 () (_ BitVec 64))
(declare-fun l3 () (_ BitVec 64))
(declare-fun l4 () (_ BitVec 64))
(assert (bvult l0 #x4000000000000000))
(assert (bvult l1 #x4000000000000000))
(assert (bvult l2 #x4000000000000000))
(assert (bvult l3 #x4000000000000000))
(assert (bvult l4 #x4000000000000000))
(define-fun c0 () (_ BitVec 64) (bvlshr l0 (_ bv51 64)))
(define-fun t0 () (_ BitVec 64) (bvand l0 #x0007ffffffffffff))
(define-fun s1 () (_ BitVec 64) (bvadd l1 c0))
(define-fun c1 () (_ BitVec 64) (bvlshr s1 (_ bv51 64)))
(define-fun t1 () (_ BitVec 64) (bvand s1 #x0007ffffffffffff))
(define-fun s2 () (_ BitVec 64) (bvadd l2 c1))
(define-fun c2 () (_ BitVec 64) (bvlshr s2 (_ bv51 64)))
(define-fun t2 () (_ BitVec 64) (bvand s2 #x0007ffffffffffff))
(define-fun s3 () (_ BitVec 64) (bvadd l3 c2))
(define-fun c3 () (_ BitVec 64) (bvlshr s3 (_ bv51 64)))
(define-fun t3 () (_ BitVec 64) (bvand s3 #x0007ffffffffffff))
(define-fun s4 () (_ BitVec 64) (bvadd l4 c3))
(define-fun c4 () (_ BitVec 64) (bvlshr s4 (_ bv51 64)))
(define-fun t4 () (_ BitVec 64) (bvand s4 #x0007ffffffffffff))
(define-fun prod () (_ BitVec 64) (bvmul c4 (_ bv19 64)))
(define-fun l0f () (_ BitVec 64) (bvadd t0 prod))
SMT
}

emit_fe_common > "$TMP/smt/fe25519_no_overflow.smt2"
cat >> "$TMP/smt/fe25519_no_overflow.smt2" <<'SMT'
; One full carry pass never wraps any 64-bit unsigned addition/multiplication.
(assert (not (and
  (bvuge s1 l1) (bvuge s2 l2) (bvuge s3 l3) (bvuge s4 l4)
  (bvuge l0f t0)
  (bvult c4 (_ bv4096 64))
  (bvult prod (_ bv77824 64)))))
(check-sat)
SMT
add_unsat fe25519_no_overflow

emit_fe_common > "$TMP/smt/fe25519_bounds.smt2"
cat >> "$TMP/smt/fe25519_bounds.smt2" <<'SMT'
; All reduced limbs stay within 52 bits.
(assert (not (and
  (bvult t0 #x0010000000000000) (bvult t1 #x0010000000000000)
  (bvult t2 #x0010000000000000) (bvult t3 #x0010000000000000)
  (bvult t4 #x0010000000000000) (bvult l0f #x0010000000000000))))
(check-sat)
SMT
add_unsat fe25519_bounds

emit_fe_common > "$TMP/smt/fe25519_residue_mod_p.smt2"
cat >> "$TMP/smt/fe25519_residue_mod_p.smt2" <<'SMT'
; Exact identity: S_old == S_new + c4 * (2^255 - 19), hence congruent mod p.
(define-fun sold () (_ BitVec 320)
  (bvadd
    (bvadd ((_ zero_extend 256) l0) (bvshl ((_ zero_extend 256) l1) (_ bv51 320)))
    (bvadd (bvshl ((_ zero_extend 256) l2) (_ bv102 320))
      (bvadd (bvshl ((_ zero_extend 256) l3) (_ bv153 320))
             (bvshl ((_ zero_extend 256) l4) (_ bv204 320))))))
(define-fun snew () (_ BitVec 320)
  (bvadd
    (bvadd ((_ zero_extend 256) l0f) (bvshl ((_ zero_extend 256) t1) (_ bv51 320)))
    (bvadd (bvshl ((_ zero_extend 256) t2) (_ bv102 320))
      (bvadd (bvshl ((_ zero_extend 256) t3) (_ bv153 320))
             (bvshl ((_ zero_extend 256) t4) (_ bv204 320))))))
(assert (not (= sold
  (bvsub (bvadd snew (bvshl ((_ zero_extend 256) c4) (_ bv255 320)))
         (bvmul ((_ zero_extend 256) c4) (_ bv19 320))))))
(check-sat)
SMT
add_unsat fe25519_residue_mod_p

cat > "$TMP/smt/m_fe25519_no_mask.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun l0 () (_ BitVec 64))
(declare-fun l1 () (_ BitVec 64))
(assert (bvult l0 #x4000000000000000))
(assert (bvult l1 #x4000000000000000))
; Mutation: t1 omits the & mask51 reduction, so the 52-bit limb bound breaks.
(define-fun c0 () (_ BitVec 64) (bvlshr l0 (_ bv51 64)))
(define-fun s1 () (_ BitVec 64) (bvadd l1 c0))
(define-fun t1_bad () (_ BitVec 64) s1)
(assert (bvuge t1_bad #x0010000000000000))
(check-sat)
(get-value (l0 l1 c0 s1 t1_bad))
SMT
add_sat m_fe25519_no_mask

# ---- 3. ChaCha20 quarter-round bijectivity (RFC 8439 §2.1) ----
cat > "$TMP/smt/chacha20_qround_bij.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun a () (_ BitVec 32))
(declare-fun b () (_ BitVec 32))
(declare-fun c () (_ BitVec 32))
(declare-fun d () (_ BitVec 32))
(define-fun rotl16 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000010) (bvlshr x #x00000010)))
(define-fun rotr16 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x00000010) (bvshl x #x00000010)))
(define-fun rotl12 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x0000000c) (bvlshr x #x00000014)))
(define-fun rotr12 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x0000000c) (bvshl x #x00000014)))
(define-fun rotl8  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000008) (bvlshr x #x00000018)))
(define-fun rotr8  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x00000008) (bvshl x #x00000018)))
(define-fun rotl7  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000007) (bvlshr x #x00000019)))
(define-fun rotr7  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x00000007) (bvshl x #x00000019)))
(define-fun a1 () (_ BitVec 32) (bvadd a b))
(define-fun d1 () (_ BitVec 32) (rotl16 (bvxor d a1)))
(define-fun c1 () (_ BitVec 32) (bvadd c d1))
(define-fun b1 () (_ BitVec 32) (rotl12 (bvxor b c1)))
(define-fun a2 () (_ BitVec 32) (bvadd a1 b1))
(define-fun d2 () (_ BitVec 32) (rotl8 (bvxor d1 a2)))
(define-fun c2 () (_ BitVec 32) (bvadd c1 d2))
(define-fun b2 () (_ BitVec 32) (rotl7 (bvxor b1 c2)))
(define-fun ib1 () (_ BitVec 32) (bvxor (rotr7 b2) c2))
(define-fun ic1 () (_ BitVec 32) (bvsub c2 d2))
(define-fun id1 () (_ BitVec 32) (bvxor (rotr8 d2) a2))
(define-fun ia1 () (_ BitVec 32) (bvsub a2 ib1))
(define-fun ib0 () (_ BitVec 32) (bvxor (rotr12 ib1) ic1))
(define-fun ic0 () (_ BitVec 32) (bvsub ic1 id1))
(define-fun id0 () (_ BitVec 32) (bvxor (rotr16 id1) ia1))
(define-fun ia0 () (_ BitVec 32) (bvsub ia1 ib0))
(assert (not (and (= ia0 a) (= ib0 b) (= ic0 c) (= id0 d))))
(check-sat)
SMT
add_unsat chacha20_qround_bij

cat > "$TMP/smt/m_chacha_bad_inverse.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun a () (_ BitVec 32))
(declare-fun b () (_ BitVec 32))
(declare-fun c () (_ BitVec 32))
(declare-fun d () (_ BitVec 32))
(define-fun rotl16 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000010) (bvlshr x #x00000010)))
(define-fun rotr16 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x00000010) (bvshl x #x00000010)))
(define-fun rotl12 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x0000000c) (bvlshr x #x00000014)))
(define-fun rotr12 ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x0000000c) (bvshl x #x00000014)))
(define-fun rotl8  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000008) (bvlshr x #x00000018)))
(define-fun rotr8  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvlshr x #x00000008) (bvshl x #x00000018)))
(define-fun rotl7  ((x (_ BitVec 32))) (_ BitVec 32) (bvor (bvshl x #x00000007) (bvlshr x #x00000019)))
(define-fun a1 () (_ BitVec 32) (bvadd a b))
(define-fun d1 () (_ BitVec 32) (rotl16 (bvxor d a1)))
(define-fun c1 () (_ BitVec 32) (bvadd c d1))
(define-fun b1 () (_ BitVec 32) (rotl12 (bvxor b c1)))
(define-fun a2 () (_ BitVec 32) (bvadd a1 b1))
(define-fun d2 () (_ BitVec 32) (rotl8 (bvxor d1 a2)))
(define-fun c2 () (_ BitVec 32) (bvadd c1 d2))
(define-fun b2 () (_ BitVec 32) (rotl7 (bvxor b1 c2)))
; Mutation: inverse uses rotl7 instead of rotr7 on b2 -> state forgeable.
(define-fun ib1_bad () (_ BitVec 32) (bvxor (rotl7 b2) c2))
(define-fun ic1 () (_ BitVec 32) (bvsub c2 d2))
(define-fun id1 () (_ BitVec 32) (bvxor (rotr8 d2) a2))
(define-fun ia1 () (_ BitVec 32) (bvsub a2 ib1_bad))
(define-fun ib0 () (_ BitVec 32) (bvxor (rotr12 ib1_bad) ic1))
(define-fun ic0 () (_ BitVec 32) (bvsub ic1 id1))
(define-fun id0 () (_ BitVec 32) (bvxor (rotr16 id1) ia1))
(define-fun ia0 () (_ BitVec 32) (bvsub ia1 ib0))
(assert (not (and (= ia0 a) (= ib0 b) (= ic0 c) (= id0 d))))
(check-sat)
(get-value (a b c d))
SMT
add_sat m_chacha_bad_inverse

# ---- 4. Poly1305 r clamping (RFC 8439 §2.5) ----
cat > "$TMP/smt/poly1305_clamp.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun r () (_ BitVec 128))
(define-fun rc () (_ BitVec 128) (bvand r #x0ffffffc0ffffffc0ffffffc0fffffff))
(assert (not (and
  (= (bvand ((_ extract 31 28) rc) #xf) #x0)
  (= (bvand ((_ extract 63 60) rc) #xf) #x0)
  (= (bvand ((_ extract 95 92) rc) #xf) #x0)
  (= (bvand ((_ extract 127 124) rc) #xf) #x0)
  (= (bvand ((_ extract 33 32) rc) #b11) #b00)
  (= (bvand ((_ extract 65 64) rc) #b11) #b00)
  (= (bvand ((_ extract 97 96) rc) #b11) #b00))))
(check-sat)
SMT
add_unsat poly1305_clamp

cat > "$TMP/smt/m_poly_no_clamp.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun r () (_ BitVec 128))
; Mutation: drop clamp mask on byte 3.
(assert (not (= (bvand ((_ extract 31 28) r) #xf) #x0)))
(check-sat)
(get-value (r))
SMT
add_sat m_poly_no_clamp

# ---- 5. TLS 1.3 & QUIC AEAD nonce injectivity ----
cat > "$TMP/smt/tls13_quic_nonce_injective.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun iv () (_ BitVec 96))
(declare-fun seq1 () (_ BitVec 64))
(declare-fun seq2 () (_ BitVec 64))
(define-fun n1 () (_ BitVec 96) (bvxor iv (concat #x00000000 seq1)))
(define-fun n2 () (_ BitVec 96) (bvxor iv (concat #x00000000 seq2)))
(assert (and (bvult seq1 #xfffffffffffffffe)
             (bvult seq2 #xfffffffffffffffe)
             (not (= seq1 seq2))
             (= n1 n2)))
(check-sat)
SMT
add_unsat tls13_quic_nonce_injective

cat > "$TMP/smt/m_nonce_same_seq.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun iv () (_ BitVec 96))
(declare-fun seq1 () (_ BitVec 64))
(declare-fun seq2 () (_ BitVec 64))
; Mutation: drop seq1 != seq2 guard -> nonce reuse is SAT.
(assert (and (bvult seq1 #xfffffffffffffffe)
             (bvult seq2 #xfffffffffffffffe)
             (= (bvxor iv (concat #x00000000 seq1))
                (bvxor iv (concat #x00000000 seq2)))))
(check-sat)
(get-value (iv seq1 seq2))
SMT
add_sat m_nonce_same_seq

# ---- 6. Constant-time bitwise identities exactly as in std/crypto/ct.hydro ----
cat > "$TMP/smt/ct_mask_nonzero.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun x () (_ BitVec 64))
(define-fun neg () (_ BitVec 64) (bvsub #x0000000000000000 x))
(define-fun t () (_ BitVec 64) (bvlshr (bvor neg x) #x000000000000003f))
(define-fun res () (_ BitVec 64) (bvsub #x0000000000000000 t))
(assert (not (= res (ite (= x #x0000000000000000)
                        #x0000000000000000 #xffffffffffffffff))))
(check-sat)
SMT
add_unsat ct_mask_nonzero

cat > "$TMP/smt/ct_eq_u64.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun a () (_ BitVec 64))
(declare-fun b () (_ BitVec 64))
; Exact ct.asm eq_u64: returns 1-bit boolean 0/1 in a u64.
; (Note: ct.asm does NOT negate the shifted mask; it does x >>= 63; x ^= 1.)
(define-fun x0 () (_ BitVec 64) (bvxor a b))
(define-fun neg () (_ BitVec 64) (bvsub #x0000000000000000 x0))
(define-fun t () (_ BitVec 64) (bvlshr (bvor x0 neg) #x000000000000003f))
(define-fun res () (_ BitVec 64) (bvxor t #x0000000000000001))
(define-fun mask_eq () (_ BitVec 64) (bvsub #x0000000000000000 res))
(assert (not (and
  (= res (ite (= a b) #x0000000000000001 #x0000000000000000))
  (= mask_eq (ite (= a b) #xffffffffffffffff #x0000000000000000)))))
(check-sat)
SMT
add_unsat ct_eq_u64

cat > "$TMP/smt/ct_lt_u64.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun a () (_ BitVec 64))
(declare-fun b () (_ BitVec 64))
; Exact ct.asm lt_u64:
; diff = a-b; xab = (~(a^b)) & diff; term1 = ((~a)&b) | xab; res = term1>>63
(define-fun diff () (_ BitVec 64) (bvsub a b))
(define-fun xab () (_ BitVec 64) (bvand (bvxor (bvxor a b) #xffffffffffffffff) diff))
(define-fun term1 () (_ BitVec 64) (bvor (bvand (bvxor a #xffffffffffffffff) b) xab))
(define-fun res () (_ BitVec 64) (bvlshr term1 #x000000000000003f))
(define-fun mask_lt () (_ BitVec 64) (bvsub #x0000000000000000 res))
(assert (not (and
  (= res (ite (bvult a b) #x0000000000000001 #x0000000000000000))
  (= mask_lt (ite (bvult a b) #xffffffffffffffff #x0000000000000000)))))
(check-sat)
SMT
add_unsat ct_lt_u64

cat > "$TMP/smt/ct_select_u64.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun m () (_ BitVec 64))
(declare-fun a () (_ BitVec 64))
(declare-fun b () (_ BitVec 64))
(define-fun sel () (_ BitVec 64)
  (bvxor (bvand (bvxor a b) m) b))
(assert (not (and
  (=> (= m #xffffffffffffffff) (= sel a))
  (=> (= m #x0000000000000000) (= sel b)))))
(check-sat)
SMT
add_unsat ct_select_u64

cat > "$TMP/smt/m_ct_bad_shift.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun x () (_ BitVec 64))
; Mutation: use >>62 instead of >>63 -> not a constant-time mask.
(define-fun neg () (_ BitVec 64) (bvsub #x0000000000000000 x))
(define-fun t_bad () (_ BitVec 64) (bvlshr (bvor neg x) #x000000000000003e))
(define-fun res_bad () (_ BitVec 64) (bvsub #x0000000000000000 t_bad))
(assert (not (= res_bad (ite (= x #x0000000000000000)
                            #x0000000000000000 #xffffffffffffffff))))
(check-sat)
(get-value (x res_bad))
SMT
add_sat m_ct_bad_shift

# ---- 7. QUIC RFC 9000 varint bijectivity & Appendix A.3 pn_decode ----
cat > "$TMP/smt/quic_varint_1byte.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun v () (_ BitVec 64))
(define-fun enc1 ((x (_ BitVec 64))) (_ BitVec 8) ((_ extract 7 0) x))
(define-fun dec1 ((b0 (_ BitVec 8))) (_ BitVec 64)
  ((_ zero_extend 56) (bvand b0 #x3f)))
(assert (and (bvult v #x0000000000000040)
             (not (= (dec1 (enc1 v)) v))))
(check-sat)
SMT
add_unsat quic_varint_1byte

cat > "$TMP/smt/quic_varint_2byte.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun v () (_ BitVec 64))
(define-fun enc2 ((x (_ BitVec 64))) (_ BitVec 16)
  (bvor #x4000 ((_ extract 15 0) x)))
(define-fun dec2 ((w (_ BitVec 16))) (_ BitVec 64)
  ((_ zero_extend 48) (bvand w #x3fff)))
(assert (and (bvult v #x0000000000004000)
             (not (= (dec2 (enc2 v)) v))))
(check-sat)
SMT
add_unsat quic_varint_2byte

cat > "$TMP/smt/quic_varint_4byte.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun v () (_ BitVec 64))
(define-fun enc4 ((x (_ BitVec 64))) (_ BitVec 32)
  (bvor #x80000000 ((_ extract 31 0) x)))
(define-fun dec4 ((w (_ BitVec 32))) (_ BitVec 64)
  ((_ zero_extend 32) (bvand w #x3fffffff)))
(assert (and (bvult v #x0000000040000000)
             (not (= (dec4 (enc4 v)) v))))
(check-sat)
SMT
add_unsat quic_varint_4byte

cat > "$TMP/smt/quic_varint_8byte.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun v () (_ BitVec 64))
(define-fun enc8 ((x (_ BitVec 64))) (_ BitVec 64)
  (bvor #xc000000000000000 x))
(define-fun dec8 ((w (_ BitVec 64))) (_ BitVec 64)
  (bvand w #x3fffffffffffffff))
(assert (and (bvult v #x4000000000000000)
             (not (= (dec8 (enc8 v)) v))))
(check-sat)
SMT
add_unsat quic_varint_8byte

cat > "$TMP/smt/m_varint_no_prefix_mask.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun v () (_ BitVec 64))
; Mutation: decoder forgets to clear the 2-bit length prefix -> corrupts value.
(define-fun enc2 ((x (_ BitVec 64))) (_ BitVec 16)
  (bvor #x4000 ((_ extract 15 0) x)))
(define-fun dec2_bad ((w (_ BitVec 16))) (_ BitVec 64)
  ((_ zero_extend 48) w))
(assert (and (bvult v #x0000000000004000)
             (not (= (dec2_bad (enc2 v)) v))))
(check-sat)
(get-value (v))
SMT
add_sat m_varint_no_prefix_mask

emit_pn_case() {
	local out="$1" nbits="$2" win="$3" hwin="$4" mask="$5" maxminus="$6" mut="${7:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<SMT
(declare-fun largest () (_ BitVec 64))
(declare-fun pn () (_ BitVec 64))
(define-fun expected () (_ BitVec 64) (bvadd largest #x0000000000000001))
(define-fun win () (_ BitVec 64) $win)
(define-fun hwin () (_ BitVec 64) $hwin)
(define-fun mask () (_ BitVec 64) $mask)
(define-fun maxminus () (_ BitVec 64) $maxminus)
(define-fun trunc () (_ BitVec 64) (bvand pn mask))
(define-fun cand () (_ BitVec 64) (bvor (bvand expected (bvnot mask)) trunc))
(assert (bvult largest #x1000000000000000))
(assert (or (and (bvuge pn expected) (bvult (bvsub pn expected) hwin))
            (and (bvult pn expected) (bvult (bvsub expected pn) hwin))))
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation: omit the second (subtract pn_win) wrap correction branch.
(define-fun decoded () (_ BitVec 64)
  (ite (and (bvule (bvadd cand hwin) expected) (bvult cand maxminus))
       (bvadd cand win)
       cand))
(assert (not (= decoded pn)))
(check-sat)
(get-value (largest pn expected cand decoded))
SMT
		else
			cat <<'SMT'
(define-fun decoded () (_ BitVec 64)
  (ite (and (bvule (bvadd cand hwin) expected) (bvult cand maxminus))
       (bvadd cand win)
       (ite (and (bvugt cand (bvadd expected hwin)) (bvuge cand win))
            (bvsub cand win)
            cand)))
(assert (not (= decoded pn)))
(check-sat)
SMT
		fi
	} > "$out"
}

emit_pn_case "$TMP/smt/quic_pn_decode_8.smt2" 8 \
	"#x0000000000000100" "#x0000000000000080" "#x00000000000000ff" "#x3fffffffffffff00"
add_unsat quic_pn_decode_8
emit_pn_case "$TMP/smt/quic_pn_decode_16.smt2" 16 \
	"#x0000000000010000" "#x0000000000008000" "#x000000000000ffff" "#x3fffffffffff0000"
add_unsat quic_pn_decode_16
emit_pn_case "$TMP/smt/quic_pn_decode_24.smt2" 24 \
	"#x0000000001000000" "#x0000000000800000" "#x0000000000ffffff" "#x3fffffffff000000"
add_unsat quic_pn_decode_24
emit_pn_case "$TMP/smt/quic_pn_decode_32.smt2" 32 \
	"#x0000000100000000" "#x0000000080000000" "#x00000000ffffffff" "#x3fffffff00000000"
add_unsat quic_pn_decode_32
emit_pn_case "$TMP/smt/m_pn_no_wrap_adjust.smt2" 8 \
	"#x0000000000000100" "#x0000000000000080" "#x00000000000000ff" "#x3fffffffffffff00" 1
add_sat m_pn_no_wrap_adjust

# ---- 8. HTTP/2 31-bit flow-control window & QPACK RIC modular decode ----
cat > "$TMP/smt/h2_window_no_overflow.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun win () (_ BitVec 32))
(declare-fun inc () (_ BitVec 32))
(define-fun sum () (_ BitVec 32) (bvadd win inc))
(assert (and
  (bvule win #x7fffffff)
  (bvuge inc #x00000001)
  (bvule inc #x7fffffff)
  (bvule (bvadd win inc) #x7fffffff)
  (not (and (bvuge sum win) (bvuge sum inc)
            (bvuge sum #x00000001) (bvule sum #x7fffffff)))))
(check-sat)
SMT
add_unsat h2_window_no_overflow

cat > "$TMP/smt/m_h2_window_overflow.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun win () (_ BitVec 32))
(declare-fun inc () (_ BitVec 32))
; Mutation: drop win+inc <= max guard -> wrapped 31-bit window escapes range.
(assert (and (bvule win #x7fffffff) (bvuge inc #x00000001) (bvule inc #x7fffffff)
             (bvugt (bvadd win inc) #x7fffffff)))
(check-sat)
(get-value (win inc))
SMT
add_sat m_h2_window_overflow

emit_qpack() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
; RFC 9204 §4.5.1.1 QPACK Required Insert Count modular encode/decode.
; 20-bit exact bit-vector arithmetic; T,M < 512 makes all products exact
; (q*F < 2^20, q2*F < 2^20), proving the universal algebraic recovery law.
(declare-fun M () (_ BitVec 20))
(declare-fun T () (_ BitVec 20))
(declare-fun R () (_ BitVec 20))
(declare-fun q () (_ BitVec 20))
(declare-fun r () (_ BitVec 20))
(declare-fun q2 () (_ BitVec 20))
(declare-fun r2 () (_ BitVec 20))
(assert (bvuge M (_ bv1 20)))
(assert (bvuge R (_ bv1 20)))
(assert (bvule R T))
; RFC valid window: Total - MaxEntries < ReqInsertCount <= Total, written overflow-free.
(assert (bvugt (bvadd R M) T))
(assert (bvult T (_ bv512 20)))
(assert (bvult M (_ bv512 20)))
(define-fun F () (_ BitVec 20) (bvmul M (_ bv2 20)))
(assert (bvule q T))
(assert (= R (bvadd (bvmul q F) r)))
(assert (bvult r F))
(define-fun MV () (_ BitVec 20) (bvadd T M))
(assert (bvule q2 MV))
(assert (= MV (bvadd (bvmul q2 F) r2)))
(assert (bvult r2 F))
(define-fun EIC () (_ BitVec 20) (bvadd r (_ bv1 20)))
(define-fun MW () (_ BitVec 20) (bvmul q2 F))
(define-fun REQ0 () (_ BitVec 20) (bvsub (bvadd MW EIC) (_ bv1 20)))
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation: omit wraparound subtraction when REQ0 > MV.
(define-fun REQ1 () (_ BitVec 20) REQ0)
SMT
		else
			cat <<'SMT'
(define-fun ERRWRAP () Bool (and (bvugt REQ0 MV) (bvule REQ0 F)))
(define-fun REQ1 () (_ BitVec 20) (ite (bvugt REQ0 MV) (bvsub REQ0 F) REQ0))
(define-fun BAD () Bool (or ERRWRAP (= REQ1 (_ bv0 20)) (bvugt REQ1 T) (not (= REQ1 R))))
SMT
		fi
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
(define-fun BAD () Bool (or (bvugt REQ1 T) (not (= REQ1 R))))
(assert BAD)
(check-sat)
(get-value (M T R F MV REQ0 REQ1))
SMT
		else
			cat <<'SMT'
(assert BAD)
(check-sat)
SMT
		fi
	} > "$out"
}
emit_qpack "$TMP/smt/qpack_ric_recover.smt2" 0
add_unsat qpack_ric_recover
emit_qpack "$TMP/smt/m_qpack_no_wrap_adjust.smt2" 1
add_sat m_qpack_no_wrap_adjust

# ============================================================================
# PART 2 — Exact Protocol State-Machine Safety Proofs
# ============================================================================

# ---- TLS 1.3: strict SH -> EE -> Cert -> CV -> SFin ordering (8 steps) ----
emit_tls13_order() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(define-fun set_st13 ((c (_ BitVec 8)) (st (_ BitVec 4))) (_ BitVec 8)
  (bvor (bvand c #xf0) ((_ zero_extend 4) st)))
(define-fun set_stg ((c (_ BitVec 8)) (stg (_ BitVec 3))) (_ BitVec 8)
  (bvor (bvand c #x8f) (bvshl ((_ zero_extend 5) stg) #x04)))
(define-fun set_hrr ((c (_ BitVec 8)) (v (_ BitVec 1))) (_ BitVec 8)
  (bvor (bvand c #x7f) (bvshl ((_ zero_extend 7) v) #x07)))
(define-fun next13 ((c (_ BitVec 8)) (ev (_ BitVec 4))) (_ BitVec 8)
  (let ((s ((_ extract 3 0) c)))
    (ite (= s #x1)
      (ite (= ev #x1) (set_stg (set_st13 c #x2) #b001)
      (ite (= ev #x2) (ite (= ((_ extract 7 7) c) #b0) (set_hrr c #b1) (set_st13 c #xa))
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
      (ite (= ev #x6) (set_st13 c #x8)
      (ite (= ev #x0) c (set_st13 c #xa)))))
SMT
		else
			cat <<'SMT'
      (ite (= ev #x0) c (set_st13 c #xa))))
SMT
		fi
		cat <<'SMT'
    (ite (= s #x2)
      (ite (= ev #x3) (set_stg (set_st13 c #x3) #b010)
      (ite (= ev #x0) c (set_st13 c #xa)))
    (ite (= s #x3)
      (ite (= ev #x4) (set_stg (set_st13 c #x4) #b011)
      (ite (= ev #x0) c (set_st13 c #xa)))
    (ite (= s #x4)
      (ite (= ev #x5) (set_stg (set_st13 c #x5) #b100)
      (ite (= ev #x0) c (set_st13 c #xa)))
    (ite (= s #x5)
      (ite (= ev #x6) (set_stg (set_st13 c #x8) #b101)
      (ite (= ev #x0) c (set_st13 c #xa)))
    (ite (= s #x8)
      (ite (= ev #x0) c (set_st13 c #xa))
      (ite (= s #xa) c (set_st13 c #xa))))))))))
(define-fun c0 () (_ BitVec 8) #x01)
SMT
		for ((i=0;i<8;i++)); do
			echo "(declare-fun ev$i () (_ BitVec 4))"
		done
		for ((i=1;i<=8;i++)); do
			j=$((i-1))
			echo "(define-fun c$i () (_ BitVec 8) (next13 c$j ev$j))"
		done
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation drops the WAIT_SH message-type guard, allowing early FIN -> ESTABLISHED.
(assert (and (= ((_ extract 3 0) c8) #x8) (not (= ((_ extract 6 4) c8) #b101))))
(check-sat)
(get-value (ev0 ev1 ev2 ev3 ev4 ev5 ev6 ev7 c8))
SMT
		else
			cat <<'SMT'
; Reaching TLS_ST_ESTABLISHED requires stage == 5 (SH,EE,Cert,CV,SFin in order).
(assert (and (= ((_ extract 3 0) c8) #x8) (not (= ((_ extract 6 4) c8) #b101))))
(check-sat)
SMT
		fi
	} > "$out"
}
emit_tls13_order "$TMP/smt/tls13_handshake_order.smt2" 0
add_unsat tls13_handshake_order
emit_tls13_order "$TMP/smt/m_tls13_early_fin.smt2" 1
add_sat m_tls13_early_fin

# ---- TLS 1.3: RFC 8446 §5.1 key-change boundary (no trailing bytes after SH) ----
cat > "$TMP/smt/tls13_key_change_boundary.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun st () (_ BitVec 4))
(declare-fun msg_t () (_ BitVec 8))
(declare-fun trailing () (_ BitVec 8))
(declare-fun dispatch_ok () (_ BitVec 1))
(define-fun boundary () Bool
  (or (= st #x1) (= st #x6) (= st #x5) (= st #x7) (= msg_t #x18)))
(define-fun rejected () Bool
  (or (= dispatch_ok #b0)
      (and (not (= trailing #x00)) boundary)))
(assert (and (= st #x1) (= msg_t #x02) (= dispatch_ok #b1)
             (not (= trailing #x00))
             (not rejected)))
(check-sat)
SMT
add_unsat tls13_key_change_boundary

cat > "$TMP/smt/m_tls13_boundary_drop.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun st () (_ BitVec 4))
(declare-fun msg_t () (_ BitVec 8))
(declare-fun trailing () (_ BitVec 8))
(declare-fun dispatch_ok () (_ BitVec 1))
; Mutation drops the trailing-bytes boundary check.
(define-fun rejected_mut () Bool (= dispatch_ok #b0))
(assert (and (= st #x1) (= msg_t #x02) (= dispatch_ok #b1)
             (not (= trailing #x00))
             (not rejected_mut)))
(check-sat)
(get-value (st msg_t trailing dispatch_ok))
SMT
add_sat m_tls13_boundary_drop

# ---- TLS 1.3: downgrade sentinel rejection ----
cat > "$TMP/smt/tls13_downgrade_oracle.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun tail () (_ BitVec 64))
(declare-fun st () (_ BitVec 4))
(declare-fun is_hrr () (_ BitVec 1))
(declare-fun base_ok () (_ BitVec 1))
(define-fun downgrd_bad () Bool
  (and (= is_hrr #b0)
       (or (= tail #x444f574e47524401) (= tail #x444f574e47524400))))
(define-fun accepted_sh () Bool
  (and (= st #x1) (= base_ok #b1) (= is_hrr #b0) (not downgrd_bad)))
(assert (and accepted_sh
             (or (= tail #x444f574e47524401) (= tail #x444f574e47524400))))
(check-sat)
SMT
add_unsat tls13_downgrade_oracle

cat > "$TMP/smt/m_tls13_downgrade_drop.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun tail () (_ BitVec 64))
(declare-fun st () (_ BitVec 4))
(declare-fun is_hrr () (_ BitVec 1))
(declare-fun base_ok () (_ BitVec 1))
; Mutation removes the DOWNGRD\x01 / DOWNGRD\x00 rejection guard.
(define-fun accepted_mut () Bool (and (= st #x1) (= base_ok #b1) (= is_hrr #b0)))
(assert (and accepted_mut
             (or (= tail #x444f574e47524401) (= tail #x444f574e47524400))))
(check-sat)
(get-value (tail st is_hrr base_ok))
SMT
add_sat m_tls13_downgrade_drop

# ---- TLS 1.3: max 2 accepted ChangeCipherSpec records (10 steps) ----
emit_tls13_ccs() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(declare-fun raw0 () (_ BitVec 4))
(assert (= raw0 #x0))
(declare-fun acc0 () (_ BitVec 4))
(assert (= acc0 #x0))
SMT
		for ((i=0;i<10;i++)); do
			echo "(declare-fun ccs$i () (_ BitVec 1))"
		done
		for ((i=0;i<10;i++)); do
			j=$((i+1))
			echo "(define-fun raw$j () (_ BitVec 4) (bvadd raw$i ((_ zero_extend 3) ccs$i)))"
			if [[ "$mut" == "1" ]]; then
				echo "(define-fun acc$j () (_ BitVec 4) (bvadd acc$i ((_ zero_extend 3) ccs$i)))"
			else
				echo "(define-fun a$i () (_ BitVec 4) (ite (and (= ccs$i #b1) (bvule (bvadd raw$i ((_ zero_extend 3) ccs$i)) #x2)) #x1 #x0))"
				echo "(define-fun acc$j () (_ BitVec 4) (bvadd acc$i a$i))"
			fi
		done
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation removes the raw CCS count <= 2 acceptance limit.
(assert (bvugt acc10 #x2))
(check-sat)
(get-value (ccs0 ccs1 ccs2 ccs3 ccs4 ccs5 ccs6 ccs7 ccs8 ccs9 raw10 acc10))
SMT
		else
			cat <<'SMT'
; TLS 1.3 code accepts CCS only when incremented ccs_count <= 2; total accepted <= 2.
(assert (bvugt acc10 #x2))
(check-sat)
SMT
		fi
	} > "$out"
}
emit_tls13_ccs "$TMP/smt/tls13_ccs_limit2.smt2" 0
add_unsat tls13_ccs_limit2
emit_tls13_ccs "$TMP/smt/m_tls13_ccs_no_limit.smt2" 1
add_sat m_tls13_ccs_no_limit

# ---- TLS 1.2: 10-step client state machine (RX_ENC, AEAD suites, no renegotiation) ----
emit_tls12_model() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(define-fun set_st ((c (_ BitVec 32)) (st (_ BitVec 4))) (_ BitVec 32)
  (bvor (bvand c #xfffffff0) ((_ zero_extend 28) st)))
(define-fun set_rx ((c (_ BitVec 32)) (v (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvand c #xffffffef) (bvshl ((_ zero_extend 31) v) #x00000004)))
(define-fun set_tx ((c (_ BitVec 32)) (v (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvand c #xffffffdf) (bvshl ((_ zero_extend 31) v) #x00000005)))
(define-fun set_keys ((c (_ BitVec 32)) (v (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvand c #xffffffbf) (bvshl ((_ zero_extend 31) v) #x00000006)))
(define-fun set_seen ((c (_ BitVec 32)) (v (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvand c #xffffff7f) (bvshl ((_ zero_extend 31) v) #x00000007)))
(define-fun set_cipher ((c (_ BitVec 32)) (ci (_ BitVec 16))) (_ BitVec 32)
  (bvor (bvand c #xff0000ff) (bvshl ((_ zero_extend 16) ci) #x00000008)))
(define-fun supsuite ((su (_ BitVec 16))) Bool
  (or (= su #xc02b) (= su #xc02c) (= su #xc02f)
      (= su #xc030) (= su #xcca8) (= su #xcca9)))
(define-fun next_cfg ((c (_ BitVec 32)) (act (_ BitVec 4)) (suite (_ BitVec 16))) (_ BitVec 32)
  (let ((s ((_ extract 3 0) c))
        (rx ((_ extract 4 4) c))
        (keys ((_ extract 6 6) c)))
    (ite (= act #x0) c
    (ite (= act #x1) (ite (= s #x0) (set_st c #x1) (set_st c #xb))
    (ite (= act #x2)
SMT
		if [[ "$mut" == "2" ]]; then
			cat <<'SMT'
      ; Mutation drops the _suite_supported whitelist.
      (ite (= s #x1)
SMT
		else
			cat <<'SMT'
      (ite (and (= s #x1) (supsuite suite))
SMT
		fi
		cat <<'SMT'
        (set_cipher (set_st c #x2) suite) (set_st c #xb))
    (ite (= act #x3) (ite (= s #x2) (set_st c #x3) (set_st c #xb))
    (ite (= act #x4) (ite (= s #x3) (set_st c #x4) (set_st c #xb))
    (ite (= act #x5) (ite (= s #x4) (set_keys (set_tx (set_st c #x5) #b1) #b1) (set_st c #xb))
    (ite (= act #x6) (ite (and (= rx #b0) (or (= s #x5) (= s #x8)) (= keys #b1))
                          (set_rx c #b1) (set_st c #xb))
    (ite (= act #x7) (ite (and (= s #x5)
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
                               (= #b0 #b0)
SMT
		else
			cat <<'SMT'
                               (= rx #b1)
SMT
		fi
		cat <<'SMT'
                          ) (set_seen (set_st c #x9) #b1) (set_st c #xb))
    (ite (= act #x8) (ite (and (= s #x9) (= rx #b1)) c (set_st c #xb))
    (ite (= act #x9) (ite (and (= s #x9) (= rx #b1)) c (set_st c #xb))
      (set_st c #xb)))))))))))))
(define-fun c0 () (_ BitVec 32) #x00000000)
SMT
		# The mutation for suite whitelist needs its own variant; if mut==2 handled below.
		for ((i=0;i<10;i++)); do
			echo "(declare-fun act$i () (_ BitVec 4))"
			echo "(declare-fun suite$i () (_ BitVec 16))"
		done
		for ((i=1;i<=10;i++)); do
			j=$((i-1))
			echo "(define-fun c$i () (_ BitVec 32) (next_cfg c$j act$j suite$j))"
		done
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation drops RX_ENC==1 requirement for Finished -> ESTABLISHED with rx_enc==0.
(assert (and (= ((_ extract 3 0) c10) #x9) (= ((_ extract 4 4) c10) #b0)))
(check-sat)
(get-value (act0 act1 act2 act3 act4 act5 act6 act7 act8 act9 suite0 suite1 suite2 suite3 suite4 suite5 suite6 suite7 suite8 suite9 c10))
SMT
		elif [[ "$mut" == "2" ]]; then
			cat <<'SMT'
; Mutation drops suite whitelist -> ESTABLISHED with a non-AEAD cipher suite.
(define-fun ci () (_ BitVec 16) ((_ extract 23 8) c10))
(define-fun ok_suite () Bool
  (or (= ci #xc02b) (= ci #xc02c) (= ci #xc02f)
      (= ci #xc030) (= ci #xcca8) (= ci #xcca9)))
(assert (and (= ((_ extract 3 0) c10) #x9) (not (= ci #x0000)) (not ok_suite)))
(check-sat)
(get-value (act0 act1 act2 act3 act4 act5 act6 act7 act8 act9 suite2 suite3 suite4 suite5 suite6 suite7 suite8 suite9 c10))
SMT
		else
			cat <<'SMT'
; Theorem 1: ESTABLISHED implies RX_ENC == 1 (CCS processed before Finished).
(assert (and (= ((_ extract 3 0) c10) #x9) (= ((_ extract 4 4) c10) #b0)))
(check-sat)
SMT
		fi
	} > "$out"
}
emit_tls12_model "$TMP/smt/tls12_established_rx_enc.smt2" 0
add_unsat tls12_established_rx_enc
emit_tls12_model "$TMP/smt/m_tls12_drop_rx_enc.smt2" 1
add_sat m_tls12_drop_rx_enc
emit_tls12_model "$TMP/smt/m_tls12_bad_suite.smt2" 2
add_sat m_tls12_bad_suite

# TLS 1.2 suite confinement theorem: same 10-step model, different final assertion.
head -n -3 "$TMP/smt/tls12_established_rx_enc.smt2" > "$TMP/smt/tls12_suite_confinement.smt2"
cat >> "$TMP/smt/tls12_suite_confinement.smt2" <<'SMT'
; Theorem: established / negotiated cipher always in the 6 AEAD suites.
(define-fun ci () (_ BitVec 16) ((_ extract 23 8) c10))
(define-fun ok_suite () Bool
  (or (= ci #xc02b) (= ci #xc02c) (= ci #xc02f)
      (= ci #xc030) (= ci #xcca8) (= ci #xcca9)))
(assert (or (and (not (= ci #x0000)) (not ok_suite))
            (and (= ((_ extract 3 0) c10) #x9) (not ok_suite))))
(check-sat)
SMT
add_unsat tls12_suite_confinement

# TLS 1.2 no-renegotiation theorem (same model, forbidden established -> handshake state).
head -n -3 "$TMP/smt/tls12_established_rx_enc.smt2" > "$TMP/smt/tls12_no_renegotiation.smt2"
cat >> "$TMP/smt/tls12_no_renegotiation.smt2" <<'SMT'
; Theorem: once ESTABLISHED (seen bit7=1), never re-enter a handshake state 0..8.
(assert (and (= ((_ extract 7 7) c10) #b1) (bvult ((_ extract 3 0) c10) #x9)))
(check-sat)
SMT
add_unsat tls12_no_renegotiation

# ---- QUIC v1: unauthenticated Initial packet cannot mutate state/CIDs (10 steps) ----
emit_quic_aead() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(define-fun mk ((st (_ BitVec 4)) (rl (_ BitVec 1)) (od (_ BitVec 8)) (dd (_ BitVec 8)) (sn (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvor ((_ zero_extend 28) st) (bvshl ((_ zero_extend 31) rl) #x00000004))
    (bvor (bvshl ((_ zero_extend 24) od) #x00000008)
      (bvor (bvshl ((_ zero_extend 24) dd) #x00000010)
            (bvshl ((_ zero_extend 31) sn) #x00000018)))))
(define-fun qst ((c (_ BitVec 32))) (_ BitVec 4) ((_ extract 3 0) c))
(define-fun odcid ((c (_ BitVec 32))) (_ BitVec 8) ((_ extract 15 8) c))
(define-fun ddci ((c (_ BitVec 32))) (_ BitVec 8) ((_ extract 23 16) c))
(define-fun sset ((c (_ BitVec 32)) (st (_ BitVec 4))) (_ BitVec 32)
  (bvor (bvand c #xfffffff0) ((_ zero_extend 28) st)))
(define-fun oset ((c (_ BitVec 32)) (od (_ BitVec 8))) (_ BitVec 32)
  (bvor (bvand c #xffff00ff) (bvshl ((_ zero_extend 24) od) #x00000008)))
(define-fun dset ((c (_ BitVec 32)) (dd (_ BitVec 8))) (_ BitVec 32)
  (bvor (bvand c #xff00ffff) (bvshl ((_ zero_extend 24) dd) #x00000010)))
(define-fun rset ((c (_ BitVec 32)) (v (_ BitVec 1))) (_ BitVec 32)
  (bvor (bvand c #xfeffffff) (bvshl ((_ zero_extend 31) v) #x00000018)))
(define-fun nextq ((c (_ BitVec 32)) (act (_ BitVec 1)) (aead (_ BitVec 1)) (lenok (_ BitVec 1)) (idc (_ BitVec 8)) (isc (_ BitVec 8))) (_ BitVec 32)
  (let ((q (qst c)) (rl ((_ extract 4 4) c)) (seen ((_ extract 24 24) c)))
    (ite (= act #b0) c
      (ite (= rl #b1)
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation drops the AEAD-before-state-commit guard on server first Initial.
        (ite (and (= q #x0) (= seen #b0))
          (ite (= lenok #b0) c
            (rset (dset (oset (sset c #x1) idc) isc) #b1))
          c)
SMT
		else
			cat <<'SMT'
        (ite (and (= q #x0) (= seen #b0))
          (ite (= lenok #b0) c
          (ite (= aead #b0) c
            (rset (dset (oset (sset c #x1) idc) isc) #b1)))
          c)
SMT
		fi
		cat <<'SMT'
        (ite (and (= rl #b0) (= seen #b0))
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
          (rset (dset c isc) #b1)
          c)))))
SMT
		else
			cat <<'SMT'
          (ite (= aead #b0) c
            (rset (dset c isc) #b1))
          c)))))
SMT
		fi
		cat <<'SMT'
(declare-fun role () (_ BitVec 1))
(declare-fun orig_init () (_ BitVec 8))
(declare-fun dcid_init () (_ BitVec 8))
(define-fun c0 () (_ BitVec 32) (mk (ite (= role #b1) #x0 #x1) role orig_init dcid_init #b0))
SMT
		for ((i=0;i<10;i++)); do
			echo "(declare-fun act$i () (_ BitVec 1))"
			echo "(declare-fun aead$i () (_ BitVec 1))"
			echo "(declare-fun len$i () (_ BitVec 1))"
			echo "(declare-fun idc$i () (_ BitVec 8))"
			echo "(declare-fun isc$i () (_ BitVec 8))"
		done
		for ((i=1;i<=10;i++)); do
			j=$((i-1))
			echo "(define-fun c$i () (_ BitVec 32) (nextq c$j act$j aead$j len$j idc$j isc$j))"
		done
		# Build OR of any unauthenticated mutation across the 10 steps.
		printf '(assert (or'
		for ((i=0;i<10;i++)); do
			j=$((i+1))
			printf '\n  (and (= act%d #b1) (= aead%d #b0) (or (not (= (qst c%d) (qst c%d))) (not (= (odcid c%d) (odcid c%d))) (not (= (ddci c%d) (ddci c%d)))))' \
				"$i" "$i" "$i" "$j" "$i" "$j" "$i" "$j"
		done
		printf '))\n'
		if [[ "$mut" == "1" ]]; then
			echo "(check-sat)"
			printf '(get-value (role orig_init dcid_init'
			for ((i=0;i<10;i++)); do printf ' aead%d act%d' "$i" "$i"; done
			printf ' c0 c10))\n'
		else
			echo "(check-sat)"
		fi
	} > "$out"
}
emit_quic_aead "$TMP/smt/quic_unauth_initial_no_mutation.smt2" 0
add_unsat quic_unauth_initial_no_mutation
emit_quic_aead "$TMP/smt/m_quic_drop_aead.smt2" 1
add_sat m_quic_drop_aead

# ---- QUIC: peer STREAM on locally-initiated uni stream rejected ----
cat > "$TMP/smt/quic_peer_uni_stream_reject.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun role () (_ BitVec 1))
(declare-fun space () (_ BitVec 2))
(declare-fun sid () (_ BitVec 64))
(declare-fun ftype () (_ BitVec 4))
(define-fun is_stream () Bool (and (bvuge ftype #x8) (bvule ftype #xf)))
(define-fun uni_peer_inject () Bool
  (and (= space #b10) is_stream
       (= (bvand sid #x0000000000000002) #x0000000000000002)
       (= ((_ extract 0 0) sid) role)))
(define-fun accepted () Bool
  (and (= space #b10) is_stream (not uni_peer_inject)))
(assert (and accepted uni_peer_inject))
(check-sat)
SMT
add_unsat quic_peer_uni_stream_reject

cat > "$TMP/smt/m_quic_drop_uni_guard.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun role () (_ BitVec 1))
(declare-fun space () (_ BitVec 2))
(declare-fun sid () (_ BitVec 64))
(declare-fun ftype () (_ BitVec 4))
(define-fun is_stream () Bool (and (bvuge ftype #x8) (bvule ftype #xf)))
(define-fun uni_peer_inject () Bool
  (and (= space #b10) is_stream
       (= (bvand sid #x0000000000000002) #x0000000000000002)
       (= ((_ extract 0 0) sid) role)))
; Mutation drops RFC 9000 §2.1 uni-stream rejection guard.
(define-fun accepted_mut () Bool (and (= space #b10) is_stream))
(assert (and accepted_mut uni_peer_inject))
(check-sat)
(get-value (role space sid ftype))
SMT
add_sat m_quic_drop_uni_guard

# ---- QUIC: server cannot accept HANDSHAKE_DONE ----
cat > "$TMP/smt/quic_server_handshake_done_reject.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun role () (_ BitVec 1))
(declare-fun space () (_ BitVec 2))
(declare-fun accepted () Bool)
(assert (= accepted
  (and (= space #b10) (not (= role #b1)))))
(assert (and accepted (= role #b1)))
(check-sat)
SMT
add_unsat quic_server_handshake_done_reject

cat > "$TMP/smt/m_quic_drop_hd_role.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun role () (_ BitVec 1))
(declare-fun space () (_ BitVec 2))
; Mutation drops server-side HANDSHAKE_DONE rejection.
(define-fun accepted_mut () Bool (= space #b10))
(assert (and accepted_mut (= role #b1)))
(check-sat)
(get-value (role space))
SMT
add_sat m_quic_drop_hd_role

# ---- QUIC: 64-PN anti-replay window (exact _record_rx_pn) ----
cat > "$TMP/smt/quic_replay_window_reject.smt2" <<'SMT'
(set-logic QF_BV)
(declare-fun largest () (_ BitVec 64))
(declare-fun mask () (_ BitVec 64))
(declare-fun pn () (_ BitVec 64))
(define-fun diff () (_ BitVec 64) (bvsub largest pn))
(define-fun behind () Bool (and (bvule pn largest) (bvuge diff #x0000000000000040)))
(define-fun dupe () Bool
  (and (bvule pn largest) (bvult diff #x0000000000000040)
       (not (= (bvand mask (bvshl #x0000000000000001 diff)) #x0000000000000000))))
(define-fun accepted () Bool
  (ite (bvugt pn largest) true
    (ite (bvuge diff #x0000000000000040) false
      (ite (not (= (bvand mask (bvshl #x0000000000000001 diff)) #x0000000000000000)) false true))))
(assert (or (and accepted behind) (and accepted dupe)))
(check-sat)
SMT
add_unsat quic_replay_window_reject

cat > "$TMP/smt/m_quic_drop_replay_window.smt2" <<'SMT'
(set-logic QF_BV)
(set-option :produce-models true)
(declare-fun largest () (_ BitVec 64))
(declare-fun mask () (_ BitVec 64))
(declare-fun pn () (_ BitVec 64))
(define-fun diff () (_ BitVec 64) (bvsub largest pn))
(define-fun behind () Bool (and (bvule pn largest) (bvuge diff #x0000000000000040)))
; Mutation drops diff >= 64 behind-window rejection (bvshl by >=64 yields 0).
(define-fun accepted_mut () Bool
  (ite (bvugt pn largest) true
    (ite (not (= (bvand mask (bvshl #x0000000000000001 diff)) #x0000000000000000)) false true)))
(assert (and accepted_mut behind))
(check-sat)
(get-value (largest mask pn diff))
SMT
add_sat m_quic_drop_replay_window

# ---- HTTP/1.1: dual Content-Length + Transfer-Encoding rejection (10 header lines) ----
emit_http_clte() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(declare-fun rc0 () (_ BitVec 1))
(assert (= rc0 #b0))
(declare-fun rk0 () (_ BitVec 1))
(assert (= rk0 #b0))
(declare-fun sc0 () (_ BitVec 1))
(assert (= sc0 #b0))
(declare-fun sk0 () (_ BitVec 1))
(assert (= sk0 #b0))
SMT
		for ((i=0;i<10;i++)); do
			echo "(declare-fun ra$i () (_ BitVec 2))"
			echo "(declare-fun sa$i () (_ BitVec 2))"
		done
		for ((i=0;i<10;i++)); do
			j=$((i+1))
			echo "(define-fun rc$j () (_ BitVec 1) (bvor rc$i (ite (= ra$i #b01) #b1 #b0)))"
			echo "(define-fun rk$j () (_ BitVec 1) (bvor rk$i (ite (= ra$i #b10) #b1 #b0)))"
			echo "(define-fun sc$j () (_ BitVec 1) (bvor sc$i (ite (= sa$i #b01) #b1 #b0)))"
			echo "(define-fun sk$j () (_ BitVec 1) (bvor sk$i (ite (= sa$i #b10) #b1 #b0)))"
		done
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation removes RFC 9112 §6.3 dual CL+TE rejection for requests.
(define-fun acc_r_mut () Bool true)
(assert (and acc_r_mut (= rc10 #b1) (= rk10 #b1)))
(check-sat)
(get-value (ra0 ra1 ra2 ra3 ra4 ra5 ra6 ra7 ra8 ra9 rc10 rk10))
SMT
		else
			cat <<'SMT'
(define-fun acc_r () Bool (not (and (= rc10 #b1) (= rk10 #b1))))
(define-fun acc_s () Bool (not (and (= sc10 #b1) (= sk10 #b1))))
(assert (or (and acc_r (= rc10 #b1) (= rk10 #b1))
            (and acc_s (= sc10 #b1) (= sk10 #b1))))
(check-sat)
SMT
		fi
	} > "$out"
}
emit_http_clte "$TMP/smt/http_cl_te_dual_reject.smt2" 0
add_unsat http_cl_te_dual_reject
emit_http_clte "$TMP/smt/m_http_drop_cl_te.smt2" 1
add_sat m_http_drop_cl_te

# ---- HTTP/2: strict CONTINUATION sequencing (8 adversarial frames) ----
emit_h2_cont() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(define-fun fexp ((c (_ BitVec 10))) (_ BitVec 1) ((_ extract 0 0) c))
(define-fun fesid ((c (_ BitVec 10))) (_ BitVec 8) ((_ extract 8 1) c))
(define-fun ferr ((c (_ BitVec 10))) (_ BitVec 1) ((_ extract 9 9) c))
(define-fun setx ((c (_ BitVec 10)) (v (_ BitVec 1))) (_ BitVec 10)
  (bvor (bvand c (_ bv1022 10)) ((_ zero_extend 9) v)))
(define-fun sets ((c (_ BitVec 10)) (s (_ BitVec 8))) (_ BitVec 10)
  (bvor (bvand c (_ bv513 10)) (bvshl ((_ zero_extend 2) s) (_ bv1 10))))
(define-fun sete ((c (_ BitVec 10)) (v (_ BitVec 1))) (_ BitVec 10)
  (bvor (bvand c (_ bv511 10)) (bvshl ((_ zero_extend 9) v) (_ bv9 10))))
(define-fun next2 ((c (_ BitVec 10)) (ft (_ BitVec 2)) (sid (_ BitVec 8)) (eh (_ BitVec 1))) (_ BitVec 10)
  (let ((exp (fexp c)) (esid (fesid c)) (err (ferr c)))
    (ite (= err #b1) c
SMT
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation drops RFC 9113 §6.10 continuation sequencing guard.
      (ite (and (= ft #b10) (= exp #b0))
        (sete c #b1)
        (ite (and (= ft #b01) (= eh #b0))
          (sets (setx c #b1) sid)
          (ite (and (= ft #b10) (= eh #b1))
            (sets (setx c #b0) #x00)
            c))))))
SMT
		else
			cat <<'SMT'
      (ite (and (= exp #b1) (or (not (= ft #b10)) (not (= sid esid))))
        (sete c #b1)
        (ite (and (= ft #b10) (= exp #b0))
          (sete c #b1)
          (ite (and (= ft #b01) (= eh #b0))
            (sets (setx c #b1) sid)
            (ite (and (= ft #b10) (= eh #b1))
              (sets (setx c #b0) #x00)
              c)))))))
SMT
		fi
		cat <<'SMT'
(define-fun c0 () (_ BitVec 10) (_ bv0 10))
SMT
		for ((i=0;i<8;i++)); do
			echo "(declare-fun ft$i () (_ BitVec 2))"
			echo "(declare-fun sid$i () (_ BitVec 8))"
			echo "(declare-fun eh$i () (_ BitVec 1))"
		done
		for ((i=1;i<=8;i++)); do
			j=$((i-1))
			echo "(define-fun c$i () (_ BitVec 10) (next2 c$j ft$j sid$j eh$j))"
		done
		printf '(assert (or'
		for ((i=0;i<8;i++)); do
			j=$((i+1))
			printf '\n  (and (= (fexp c%d) #b1) (= (ferr c%d) #b0) (or (not (= ft%d #b10)) (not (= sid%d (fesid c%d)))))' \
				"$i" "$j" "$i" "$i" "$i"
		done
		printf '))\n(check-sat)\n'
		if [[ "$mut" == "1" ]]; then
			printf '(get-value (ft0 ft1 ft2 ft3 ft4 ft5 ft6 ft7 sid0 sid1 eh0 eh1 c1 c2 c8))\n'
		fi
	} > "$out"
}
emit_h2_cont "$TMP/smt/h2_continuation_sequencing.smt2" 0
add_unsat h2_continuation_sequencing
emit_h2_cont "$TMP/smt/m_h2_drop_cont_guard.smt2" 1
add_sat m_h2_drop_cont_guard

# ---- Client: cross-origin & https->http auth stripping (8 redirect hops) ----
emit_client_auth() {
	local out="$1" mut="${2:-0}"
	{
		echo "(set-logic QF_BV)"
		if [[ "$mut" == "1" ]]; then
			echo "(set-option :produce-models true)"
		fi
		cat <<'SMT'
(declare-fun orig_https () (_ BitVec 1))
(declare-fun orig_host () (_ BitVec 8))
(declare-fun orig_port () (_ BitVec 8))
(define-fun strip0 () (_ BitVec 1) #b0)
SMT
		for ((i=0;i<8;i++)); do
			echo "(declare-fun sch$i () (_ BitVec 1))"
			echo "(declare-fun host$i () (_ BitVec 8))"
			echo "(declare-fun port$i () (_ BitVec 8))"
			echo "(declare-fun kind$i () (_ BitVec 1))"
		done
		for ((i=0;i<8;i++)); do
			j=$((i+1))
			echo "(define-fun same$i () (_ BitVec 1) (bvand (bvand (ite (= sch$i orig_https) #b1 #b0) (ite (= host$i orig_host) #b1 #b0)) (ite (= port$i orig_port) #b1 #b0)))"
			echo "(define-fun strip$j () (_ BitVec 1) (bvor strip$i (bvxor same$i #b1)))"
		done
		if [[ "$mut" == "1" ]]; then
			cat <<'SMT'
; Mutation removes strip_auth guard before emitting Authorization/Cookie/Proxy-Authorization.
(define-fun emitted0_mut () (_ BitVec 1) #b1)
(define-fun emitted1_mut () (_ BitVec 1) #b1)
(define-fun emitted2_mut () (_ BitVec 1) #b1)
(define-fun emitted3_mut () (_ BitVec 1) #b1)
(define-fun emitted4_mut () (_ BitVec 1) #b1)
(define-fun emitted5_mut () (_ BitVec 1) #b1)
(define-fun emitted6_mut () (_ BitVec 1) #b1)
(define-fun emitted7_mut () (_ BitVec 1) #b1)
SMT
			printf '(assert (or'
			for ((i=0;i<8;i++)); do
				printf '\n  (and (= kind%d #b1) (= emitted%d_mut #b1) (not (= same%d #b1)))' "$i" "$i" "$i"
			done
			printf '))\n(check-sat)\n(get-value (orig_https orig_host orig_port sch0 host0 port0 kind0 strip1))\n'
		else
			for ((i=0;i<8;i++)); do
				echo "(define-fun emit$i () (_ BitVec 1) (ite (and (= strip$((i+1)) #b1) (= kind$i #b1)) #b0 #b1))"
			done
			printf '(assert (or'
			for ((i=0;i<8;i++)); do
				printf '\n  (and (= emit%d #b1) (= kind%d #b1) (or (not (= same%d #b1)) (and (= orig_https #b1) (= sch%d #b0))))' \
					"$i" "$i" "$i" "$i"
			done
			printf '))\n(check-sat)\n'
		fi
	} > "$out"
}
emit_client_auth "$TMP/smt/client_cross_origin_auth_strip.smt2" 0
add_unsat client_cross_origin_auth_strip
emit_client_auth "$TMP/smt/m_client_drop_strip_auth.smt2" 1
add_sat m_client_drop_strip_auth

# ============================================================================
# PART 3 — Independent DRAT Proofs
# ============================================================================

# Variables: 1=est, 2=fin, 3=rx_enc, 4=ccs, 5=keys, 6/7=assumption branches.
# Branches encode est=true and ccs=false without unit-propagation shortcuts.
cat > "$TMP/drat/tls12_ccs_before_finished.cnf" <<'CNF'
p cnf 7 8
1 6 0
1 -6 0
-4 7 0
-4 -7 0
-1 2 0
-2 3 0
-3 4 0
-4 5 0
CNF

# Variables: 1=est, 2=sfin, 3=cv, 4=cert, 5=ee, 6=sh, 7/8=assumption branches.
# Est forces strict reverse chain SFin<-CV<-Cert<-EE<-SH; SH is asserted false.
cat > "$TMP/drat/tls13_handshake_order.cnf" <<'CNF'
p cnf 8 9
1 7 0
1 -7 0
-6 8 0
-6 -8 0
-1 2 0
-2 3 0
-3 4 0
-4 5 0
-5 6 0
CNF

# Variables: 1=aead_ok, 2=state_mut, 3=dcid_mut, 4=orig_mut, 5=pkt_accepted,
# 6/7=assumption branches forcing !aead_ok and pkt_accepted.
cat > "$TMP/drat/quic_aead_before_mutation.cnf" <<'CNF'
p cnf 7 8
-1 6 0
-1 -6 0
5 7 0
5 -7 0
-2 1 0
-3 1 0
-4 1 0
-5 2 3 0
CNF

# ============================================================================
# Run all SMT queries in parallel with bounded worker slots.
# ============================================================================
MAXJOBS="$(nproc 2>/dev/null || echo 4)"
if (( MAXJOBS > 8 )); then MAXJOBS=8; fi
if (( MAXJOBS < 1 )); then MAXJOBS=1; fi

run_smt_job() {
	local name="$1"
	local t0 t1 rc
	t0=$(date +%s%3N)
	"$UNOWN" -smt2 "$TMP/smt/$name.smt2" > "$TMP/res/$name.out" 2>&1
	rc=$?
	t1=$(date +%s%3N)
	printf '%s\t%s\n' "$rc" "$((t1 - t0))" > "$TMP/res/$name.meta"
}

active=0
while IFS=$'\t' read -r name expected; do
	while (( active >= MAXJOBS )); do
		wait -n
		active=$((active - 1))
	done
	run_smt_job "$name" &
	active=$((active + 1))
done < "$CASES"
wait

# Run DRAT jobs in parallel.
run_drat_job() {
	local name="$1"
	local t0 t1 rc
	t0=$(date +%s%3N)
	"$UNOWN" -dimacs --check-drat --drat "$TMP/drat/$name.drat" \
		"$TMP/drat/$name.cnf" > "$TMP/drat/$name.out" 2>&1
	rc=$?
	t1=$(date +%s%3N)
	printf '%s\t%s\n' "$rc" "$((t1 - t0))" > "$TMP/drat/$name.meta"
}
for drat_name in tls12_ccs_before_finished tls13_handshake_order quic_aead_before_mutation; do
	run_drat_job "$drat_name" &
done
wait

# ============================================================================
# Verify results, report counts/timings/counterexamples.
# ============================================================================
failures=0
theorems=0
mutations=0
smt_cpu_ms=0

while IFS=$'\t' read -r name expected; do
	rc=$(cut -f1 "$TMP/res/$name.meta")
	ms=$(cut -f2 "$TMP/res/$name.meta")
	out="$(cat "$TMP/res/$name.out")"
	first="$(printf '%s\n' "$out" | head -n 1)"
	smt_cpu_ms=$((smt_cpu_ms + ms))
	if [[ "$expected" == "unsat" ]]; then
		theorems=$((theorems + 1))
		if [[ "$rc" == "0" && "$first" == "unsat" ]]; then
			printf 'PASS [theorem ] %-40s UNSAT  (%4s ms)\n' "$name" "$ms"
		else
			printf 'FAIL [theorem ] %-40s expected UNSAT, got rc=%s first=%q\n' \
				"$name" "$rc" "$first"
			printf '%s\n' "$out" | sed 's/^/    /'
			failures=$((failures + 1))
		fi
	else
		mutations=$((mutations + 1))
		model="$(printf '%s\n' "$out" | sed -n '2p')"
		if [[ "$rc" == "0" && "$first" == "sat" && "$model" == "(("* ]]; then
			printf 'PASS [mutation] %-40s SAT    (%4s ms) model=%s\n' \
				"$name" "$ms" "$model"
		else
			printf 'FAIL [mutation] %-40s expected SAT+model, got rc=%s first=%q model=%q\n' \
				"$name" "$rc" "$first" "$model"
			printf '%s\n' "$out" | sed 's/^/    /'
			failures=$((failures + 1))
		fi
	fi
done < "$CASES"

drat_ok=0
for drat_name in tls12_ccs_before_finished tls13_handshake_order quic_aead_before_mutation; do
	rc=$(cut -f1 "$TMP/drat/$drat_name.meta")
	ms=$(cut -f2 "$TMP/drat/$drat_name.meta")
	out="$(cat "$TMP/drat/$drat_name.out")"
	if [[ "$rc" == "0" && "$out" == *"s UNSATISFIABLE"* && -f "$TMP/drat/$drat_name.drat" ]]; then
		lines=$(wc -l < "$TMP/drat/$drat_name.drat" | tr -d ' ')
		bytes=$(wc -c < "$TMP/drat/$drat_name.drat" | tr -d ' ')
		printf 'PASS [DRAT    ] %-40s VERIFIED (%4s ms) proof=%s lines/%s bytes\n' \
			"$drat_name" "$ms" "$lines" "$bytes"
		drat_ok=$((drat_ok + 1))
	else
		printf 'FAIL [DRAT    ] %-40s rc=%s out=%q\n' "$drat_name" "$rc" "$out"
		failures=$((failures + 1))
	fi
done

TOTAL_MS=$(( $(date +%s%3N) - TOTAL_START ))
echo "------------------------------------------------------------------------"
echo "FV-S4 summary: theorems_unsat=$theorems mutations_sat=$mutations drat_verified=$drat_ok failures=$failures"
echo "Timings: total_wall=${TOTAL_MS} ms (sum-of-SMT-job-times=${smt_cpu_ms} ms)"
if (( failures != 0 )); then
	exit 1
fi
echo "FV-S4: ALL CHECKS PASSED"
exit 0
