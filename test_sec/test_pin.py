"""نموذج مرجعي لـ lib/pin_guard.dart (نفس الصيغة p2$iters$salt$hash ونفس جدول القفل)."""
import hashlib, os, hmac, unittest
ITERS = 10000
def hash_pin(pin, salt=None):
    if not pin: return ''
    salt = salt or os.urandom(16)
    return f"p2${ITERS}${salt.hex()}${hashlib.pbkdf2_hmac('sha256', pin.encode(), salt, ITERS, 32).hex()}"
def legacy(pin): return hashlib.sha256(('asm|' + pin).encode()).hexdigest()
def is_legacy(s): return bool(s) and not s.startswith('p2$')
def verify(stored, pin):
    if not stored: return True
    if is_legacy(stored): return hmac.compare_digest(stored, legacy(pin))
    p = stored.split('$')
    if len(p) != 4: return False
    n = int(p[1])
    if n < 1000 or n > 5_000_000: return False
    return hmac.compare_digest(p[3], hashlib.pbkdf2_hmac('sha256', pin.encode(), bytes.fromhex(p[2]), n, 32).hex())
def delay_for(f): return 0 if f < 5 else min(900, 30 * (f - 4))
class T(unittest.TestCase):
    def test_new_hash_roundtrip(self):
        h = hash_pin('1234'); self.assertTrue(verify(h, '1234')); self.assertFalse(verify(h, '1235'))
    def test_salt_unique(self):
        self.assertNotEqual(hash_pin('1234'), hash_pin('1234'))
    def test_legacy_accepted_and_detected(self):
        l = legacy('4321'); self.assertTrue(is_legacy(l)); self.assertTrue(verify(l, '4321')); self.assertFalse(verify(l, '0000'))
        self.assertFalse(is_legacy(hash_pin('4321')))
    def test_empty_pin_means_no_pin(self):
        self.assertEqual(hash_pin(''), ''); self.assertTrue(verify('', 'x'))
    def test_malformed_and_downgrade_rejected(self):
        for bad in ['p2$10000$zz', 'p2$1$aa$bb', 'p2$99999999$aa$bb']:
            self.assertFalse(verify(bad, '1234'))
    def test_lockout_schedule(self):
        self.assertEqual([delay_for(i) for i in (1, 4, 5, 6, 10, 100)], [0, 0, 30, 60, 180, 900])
if __name__ == '__main__': unittest.main()
