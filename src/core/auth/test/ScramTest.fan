//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Dec 2026  Matthew Giannini  Creation
//

**
** ScramTest
**
@Js
class ScramTest : Test
{
  ** JavaScript only supports PBKDF2 with SHA-1 and SHA-256
  static const Str[] hashes := Env.cur.runtime == "js" ? ["SHA-1", "SHA-256"] : ["SHA-1", "SHA-256", "SHA-512"]

  ** Example from RFC 5802 section 5
  Void testRfc5802()
  {
    key     := ScramKey.compute("pencil", "SHA-1", "QSXCR+Q6sek8bf92", 4096)
    authMsg := "n=user,r=fyko+d2lbbFgONRv9qkxdawL,r=fyko+d2lbbFgONRv9qkxdawL3rfcNHYJY1ZVvWVs7j,s=QSXCR+Q6sek8bf92,i=4096,c=biws,r=fyko+d2lbbFgONRv9qkxdawL3rfcNHYJY1ZVvWVs7j".toBuf
    proof   := Buf.fromBase64("v0X8v3Bz2T0CJGbJQyF0X+HI4Ts=")
    v       := ScramVerifier.decode(key.toSecret("pencil"), "SHA-1")

    verifyEq(key.proof(authMsg).toBase64, proof.toBase64)
    verifyEq(v.verifyProof(authMsg, proof), true)
    verifyEq(v.serverSignature(authMsg).toBase64, "rmF9pqV8S7suAoZWja4dJRkFsKQ=")
  }

  Void testVerifier()
  {
    hashes.each |hash| { doTestVerifier(hash) }
  }

  private Void doTestVerifier(Str hash)
  {
    salt    := Buf.random(32)
    key     := ScramKey.compute("secret", hash, salt, 100)
    bad     := ScramKey.compute("wrong", hash, salt, 100)
    stored  := key.toSecret("secret")
    salted  := key.toSaltedPassword("secret")
    authMsg := "some message".toBuf

    // stored format
    verify(stored.startsWith("scram:"))
    verifyEq(stored.split(':').size, 3)
    verifyEq(stored.contains(salted), false)

    // from stored value and from salted password are the same keys
    [ScramVerifier.decode(stored, hash), ScramVerifier.fromSaltedPassword(Buf.fromBase64(salted), hash)].each |v|
    {
      verifyEq(v.encode, stored)
      verifyEq(v.toStr.contains(stored), false)

      // proof
      proof := key.proof(authMsg)
      verifyEq(v.verifyProof(authMsg, proof), true)
      verifyEq(v.verifyProof("other message".toBuf, proof), false)
      verifyEq(v.verifyProof(authMsg, bad.proof(authMsg)), false)
      verifyEq(v.verifyProof(authMsg, Buf()), false)
      verifyEq(v.verifyProof(authMsg, proof[0..-2]), false)

      // server signature
      verifyEq(v.serverSignature(authMsg).toHex, authMsg.hmac(hash, key.serverKey).toHex)

      // salted password is accepted, but never the stored value
      verifyEq(v.verifySaltedPassword(salted), true)
      verifyEq(v.verifySaltedPassword(bad.toSaltedPassword("wrong")), false)
      verifyEq(v.verifySaltedPassword(stored), false)
      verifyEq(v.verifySaltedPassword(key.storedKey.toBase64Uri), false)
      verifyEq(v.verifySaltedPassword(""), false)
    }

    // the stored keys can't make a proof
    keys := stored.split(':')[1..-1].map |s->Buf| { Buf.fromBase64(s) }
    v := ScramVerifier.decode(stored, hash)
    keys.each |Buf k|
    {
      verifyEq(v.verifyProof(authMsg, k), false)
      verifyEq(v.verifyProof(authMsg, authMsg.hmac(hash, k)), false)
      verifyEq(v.verifyProof(authMsg, ScramVerifier.xor(k, authMsg.hmac(hash, keys[0]))), false)
    }
  }

  Void testInvalid()
  {
    key    := ScramKey.compute("secret", "SHA-256", Buf.random(32), 100)
    stored := key.toSecret("secret")
    salted := key.toSaltedPassword("secret")
    toks   := stored.split(':')

    verifyInvalid("", "SHA-256")
    verifyInvalid("null", "SHA-256")
    verifyInvalid(salted, "SHA-256")
    verifyInvalid("scram-x:${toks[1]}:${toks[2]}", "SHA-256")
    verifyInvalid("scram:", "SHA-256")
    verifyInvalid("scram::", "SHA-256")
    verifyInvalid("scram:${toks[1]}", "SHA-256")
    verifyInvalid("scram:${toks[1]}:", "SHA-256")
    verifyInvalid("scram::${toks[2]}", "SHA-256")
    verifyInvalid("$stored:${toks[2]}", "SHA-256")
    verifyInvalid(stored, "SHA-1")
    verifyInvalid(stored, "bad")
  }

  private Void verifyInvalid(Str stored, Str hash)
  {
    try
    {
      ScramVerifier.decode(stored, hash)
      fail("decoded $stored.toCode")
    }
    catch (ArgErr e)
    {
      // value must never end up in a log
      verify(stored.size < 10 || !e.toStr.contains(stored))
    }
  }
}
