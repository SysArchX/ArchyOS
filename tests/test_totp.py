"""TOTP setup accepted as otpauth:// URI or as the provider's raw base32 key."""

import unittest

from backend.totp import TotpService, parse_otpauth, totp


URI = (
    "otpauth://totp/Google:user%40example.com"
    "?secret=JBSWY3DPEHPK3PXP&issuer=Google&algorithm=SHA1&digits=6&period=30"
)
SECRET = "JBSWY3DPEHPK3PXP"


class FakeVault:
    def __init__(self):
        self.is_unlocked = True
        self.entries = []

    def add(self, title, login, secret, otp=""):
        self.entries.append(
            {"id": "id-1", "title": title, "login": login, "secret": secret, "otp": otp}
        )
        return "id-1"


class TotpInputTests(unittest.TestCase):
    def test_uri_keeps_all_provider_parameters(self):
        parsed = parse_otpauth(URI)
        self.assertEqual(parsed["secret"], SECRET)
        self.assertEqual(parsed["issuer"], "Google")
        self.assertEqual(parsed["account"], "user@example.com")
        self.assertEqual((parsed["digits"], parsed["period"], parsed["algorithm"]),
                         (6, 30, "SHA1"))

    def test_raw_key_uses_google_compatible_defaults(self):
        for value in (SECRET, SECRET.lower(), "jbsw y3dp ehpk 3pxp", SECRET + "===="):
            with self.subTest(value=value):
                parsed = parse_otpauth(value)
                self.assertEqual(parsed["secret"], SECRET)
                self.assertEqual((parsed["digits"], parsed["period"], parsed["algorithm"]),
                                 (6, 30, "SHA1"))
                self.assertEqual(len(totp(parsed["secret"])), 6)

    def test_rfc6238_vector(self):
        # RFC 6238, T = 59, 20-byte ASCII secret in base32.
        key = "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"
        self.assertEqual(totp(key, at=59), "287082")

    def test_rejects_short_or_non_base32_input(self):
        for value in ("123456", "ABC", "", "!!!!!!!!"):
            with self.subTest(value=value):
                with self.assertRaises(ValueError):
                    parse_otpauth(value)

    def test_service_adds_raw_key_to_vault(self):
        vault = FakeVault()
        service = TotpService(vault)
        self.assertTrue(service.add("jbsw y3dp ehpk 3pxp"))
        self.assertEqual(len(vault.entries), 1)
        self.assertEqual(vault.entries[0]["secret"], SECRET)
        self.assertEqual(vault.entries[0]["otp"], "totp:6:30:SHA1")


if __name__ == "__main__":
    unittest.main()
