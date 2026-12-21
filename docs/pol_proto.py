#!/usr/bin/env python3
"""پل — پیاده‌سازیِ مرجعِ پروتکل (Noise_XK_P256_AESGCM_SHA256 + فریم‌بندی) و بردارهای آزمون.
هر پیاده‌سازیِ دیگر (Kotlin/Swift) باید دقیقاً همین بایت‌ها را بدهد:  python3 tools/pol_proto.py vectors
"""
import hashlib, hmac, json, os, struct, sys
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives import serialization

NAME = b"Noise_XK_P256_AESGCM_SHA256"
CURVE = ec.SECP256R1()

def sha(b): return hashlib.sha256(b).digest()
def hmac256(k, d): return hmac.new(k, d, hashlib.sha256).digest()
def hkdf(ck, ikm, n):
    t = hmac256(ck, ikm); o1 = hmac256(t, b"\x01"); o2 = hmac256(t, o1 + b"\x02"); o3 = hmac256(t, o2 + b"\x03")
    return (o1, o2, o3)[:n]

def gen(priv_int=None):
    k = ec.derive_private_key(priv_int, CURVE) if priv_int else ec.generate_private_key(CURVE)
    return k
def pub_bytes(k):  # x9.63 uncompressed, 65 bytes
    return k.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
def pub_from(b): return ec.EllipticCurvePublicKey.from_encoded_point(CURVE, b)
def dh(priv, pub_b): return priv.exchange(ec.ECDH(), pub_from(pub_b))  # 32 bytes (x)

def nonce(n): return b"\x00" * 4 + struct.pack(">Q", n)

class CipherState:
    def __init__(self, k=None): self.k, self.n = k, 0
    def encrypt(self, ad, pt):
        if self.k is None: return pt
        c = AESGCM(self.k).encrypt(nonce(self.n), pt, ad); self.n += 1; return c
    def decrypt(self, ad, ct):
        if self.k is None: return ct
        p = AESGCM(self.k).decrypt(nonce(self.n), ct, ad); self.n += 1; return p

class Handshake:
    """XK: <- s ... -> e,es ; <- e,ee ; -> s,se"""
    def __init__(self, initiator, s, rs=None, prologue=b"", e_fixed=None):
        self.init = initiator; self.s = s; self.rs = rs; self.e = None; self.re = None; self.e_fixed = e_fixed
        self.h = NAME + b"\x00" * (32 - len(NAME)); self.ck = self.h; self.cs = CipherState()
        self.mix_hash(prologue)
        self.mix_hash(rs if initiator else pub_bytes(s))   # pre-message: responder static
    def mix_hash(self, d): self.h = sha(self.h + d)
    def mix_key(self, ikm):
        self.ck, k = hkdf(self.ck, ikm, 2); self.cs = CipherState(k)
    def enc_hash(self, pt): c = self.cs.encrypt(self.h, pt); self.mix_hash(c); return c
    def dec_hash(self, ct): p = self.cs.decrypt(self.h, ct); self.mix_hash(ct); return p
    def _e(self): self.e = self.e_fixed or gen(); return pub_bytes(self.e)
    # initiator
    def write1(self, payload=b""):
        ep = self._e(); self.mix_hash(ep); self.mix_key(dh(self.e, self.rs)); return ep + self.enc_hash(payload)
    def read2(self, m):
        self.re = m[:65]; self.mix_hash(self.re); self.mix_key(dh(self.e, self.re)); return self.dec_hash(m[65:])
    def write3(self, payload=b""):
        sc = self.enc_hash(pub_bytes(self.s)); self.mix_key(dh(self.s, self.re)); return sc + self.enc_hash(payload)
    # responder
    def read1(self, m):
        self.re = m[:65]; self.mix_hash(self.re); self.mix_key(dh(self.s, self.re)); return self.dec_hash(m[65:])
    def write2(self, payload=b""):
        ep = self._e(); self.mix_hash(ep); self.mix_key(dh(self.e, self.re)); return ep + self.enc_hash(payload)
    def read3(self, m):
        self.rs = self.dec_hash(m[:65 + 16]); self.mix_key(dh(self.e, self.rs)); return self.dec_hash(m[65 + 16:])
    def split(self):
        c1, c2 = hkdf(self.ck, b"", 2)
        a, b = CipherState(c1), CipherState(c2)
        return (a, b) if self.init else (b, a)   # (send, recv)

def frame_hs(msg): return struct.pack(">H", len(msg)) + msg
def seal(cs_send, pt):
    ctr = cs_send.n; ct = cs_send.encrypt(b"", pt); body = struct.pack(">Q", ctr) + ct
    return struct.pack(">H", len(body)) + body
def open_frame(cs_recv, frame):
    n = struct.unpack(">H", frame[:2])[0]; body = frame[2:2 + n]
    ctr = struct.unpack(">Q", body[:8])[0]; cs_recv.n = ctr   # counter صریح (جلوگیری از ریپلی با پنجره در پیاده‌سازیِ واقعی)
    return cs_recv.decrypt(b"", body[8:])

def derive_pair_secret(h): return hkdf(h, b"pol/pair-secret", 1)[0]
def relay_id(pair_secret): return hmac256(pair_secret, b"pol/relay-id")[:16]
def relay_key(pair_secret): return hmac256(pair_secret, b"pol/relay-key")
def pair_relay_id(token): return hmac256(token, b"pol/pair-relay")[:16]

def vectors():
    # کلیدهای ثابتِ آزمون (فقط برای تست!)
    S_H = gen(0x1111111111111111111111111111111111111111111111111111111111111111)   # host static
    S_C = gen(0x2222222222222222222222222222222222222222222222222222222222222222)   # client static
    E_C = gen(0x3333333333333333333333333333333333333333333333333333333333333333)
    E_H = gen(0x4444444444444444444444444444444444444444444444444444444444444444)
    token = bytes(range(16)); prologue = b"pol/1" + token
    ini = Handshake(True, S_C, rs=pub_bytes(S_H), prologue=prologue, e_fixed=E_C)
    res = Handshake(False, S_H, prologue=prologue, e_fixed=E_H)
    m1 = ini.write1(); res.read1(m1); m2 = res.write2(); ini.read2(m2); m3 = ini.write3(); res.read3(m3)
    assert res.rs == pub_bytes(S_C) and ini.h == res.h
    i_send, i_recv = ini.split(); r_send, r_recv = res.split()
    f1 = seal(i_send, b'{"t":"hello","v":1}'); f2 = seal(r_send, b'{"t":"hello","v":1,"name":"host"}')
    assert open_frame(r_recv, f1) == b'{"t":"hello","v":1}'; assert open_frame(i_recv, f2).startswith(b'{"t":"hello"')
    ps = derive_pair_secret(ini.h)
    return {
        "host_static_priv": "11"*32, "client_static_priv": "22"*32, "client_eph_priv": "33"*32, "host_eph_priv": "44"*32,
        "host_static_pub": pub_bytes(S_H).hex(), "client_static_pub": pub_bytes(S_C).hex(),
        "token": token.hex(), "prologue": prologue.hex(),
        "msg1": m1.hex(), "msg2": m2.hex(), "msg3": m3.hex(), "handshake_hash": ini.h.hex(),
        "client_frame0": f1.hex(), "host_frame0": f2.hex(),
        "pair_secret": ps.hex(), "relay_id": relay_id(ps).hex(), "relay_key": relay_key(ps).hex(), "pair_relay_id": pair_relay_id(token).hex(),
    }

if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "vectors":
        v = vectors(); print(json.dumps(v, indent=1))
        if len(sys.argv) > 2: open(sys.argv[2], "w").write(json.dumps(v, indent=1))
