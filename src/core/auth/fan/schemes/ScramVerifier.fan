//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Dec 2026  Matthew Giannini  Creation
//

**
** ScramVerifier is the server side of SCRAM: it can check a login, but
** can't make one. It holds only the two keys a server needs, so the
** value it encodes for the password database isn't itself a credential.
** See [ScramKey] for the client side which starts from a password.
**
** The terms used by [RFC 5802](https://tools.ietf.org/html/rfc5802):
**   - SaltedPassword: the slow PBKDF2 hash of the password; enough to
**     log in, so never store it
**   - ClientKey: computed from SaltedPassword; having it is what a
**     login proves
**   - StoredKey: hash of ClientKey; checks a login
**   - ServerKey: computed from SaltedPassword; proves to the client
**     that it is talking to the real server
**
@NoDoc @Js
const class ScramVerifier
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  ** Decode a value returned by [encode] for a user with the given hash
  ** function such as "SHA-256".  Raise ArgErr if not valid; the message
  ** never includes the value.
  static ScramVerifier decode(Str stored, Str hash)
  {
    toks := stored.split(':', false)
    if (toks.size != 3 || toks[0] != "scram") throw ArgErr("Invalid scram keys")
    return make(hash, Buf.fromBase64(toks[1]), Buf.fromBase64(toks[2]))
  }

  ** Derive the keys from the SaltedPassword
  static ScramVerifier fromSaltedPassword(Buf salted, Str hash)
  {
    checkSize("salted password", salted, hash)
    return make(hash, toClientKey(salted, hash).toDigest(hash), toServerKey(salted, hash))
  }

  private new make(Str hash, Buf storedKey, Buf serverKey)
  {
    checkSize("stored key", storedKey, hash)
    checkSize("server key", serverKey, hash)
    this.hashFunc  = hash
    this.storedKey = storedKey.toBase64Uri
    this.serverKey = serverKey.toBase64Uri
  }

  ** Buf.fromBase64 ignores malformed input, so always check the size
  private static Void checkSize(Str what, Buf buf, Str hash)
  {
    if (buf.size != ScramKey.keyBits(hash) / 8) throw ArgErr("Invalid scram $what size")
  }

//////////////////////////////////////////////////////////////////////////
// Encoding
//////////////////////////////////////////////////////////////////////////

  ** Encode to the string to store in the password database:
  ** "scram:{storedKey}:{serverKey}" with base64uri keys.
  Str encode() { "scram:$storedKey:$serverKey" }

//////////////////////////////////////////////////////////////////////////
// Verify
//////////////////////////////////////////////////////////////////////////

  ** Verify the proof computed by [ScramKey.proof] for the given message
  Bool verifyProof(Buf authMsg, Buf proof)
  {
    if (proof.size != ScramKey.keyBits(hashFunc) / 8) return false
    key := Buf.fromBase64(storedKey)
    clientKey := xor(proof, authMsg.hmac(hashFunc, key))
    return eq(clientKey.toDigest(hashFunc), key)
  }

  ** Signature of the given message which proves to the client that
  ** the server knows its keys
  Buf serverSignature(Buf authMsg)
  {
    authMsg.hmac(hashFunc, Buf.fromBase64(serverKey))
  }

  ** Verify the base64 SaltedPassword returned by [ScramKey.toSaltedPassword].
  ** The [encode] format is never accepted, otherwise the stored value
  ** would pass as proof of the password.
  Bool verifySaltedPassword(Str salted)
  {
    if (salted.contains(":")) return false
    buf := Buf.fromBase64(salted)
    if (buf.size != ScramKey.keyBits(hashFunc) / 8) return false
    return eq(toClientKey(buf, hashFunc).toDigest(hashFunc), Buf.fromBase64(storedKey))
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Compute ClientKey; "Client Key" is a fixed label from the RFC
  internal static Buf toClientKey(Buf salted, Str hash)
  {
    Buf().writeChars("Client Key").hmac(hash, salted)
  }

  ** Compute ServerKey; "Server Key" is a fixed label from the RFC
  internal static Buf toServerKey(Buf salted, Str hash)
  {
    Buf().writeChars("Server Key").hmac(hash, salted)
  }

  ** Exclusive or of two buffers with the same size
  internal static Buf xor(Buf a, Buf b)
  {
    if (a.size != b.size) throw ArgErr("sizes don't match: ${a.size} <> ${b.size}")
    x := Buf()
    for (i := 0; i < a.size; ++i) x.write(a.get(i).xor(b.get(i)))
    return x
  }

  ** Compare without leaking via timing where the buffers differ
  private static Bool eq(Buf a, Buf b)
  {
    if (a.size != b.size) return false
    diff := 0
    for (i := 0; i < a.size; ++i) diff = diff.or(a.get(i).xor(b.get(i)))
    return diff == 0
  }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  ** Never include the keys
  override Str toStr() { "ScramVerifier $hashFunc" }

  private const Str hashFunc
  private const Str storedKey   // base64uri
  private const Str serverKey   // base64uri
}
