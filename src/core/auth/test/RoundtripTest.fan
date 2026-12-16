//
// Copyright (c) 2016, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   26 Apr 16  Brian Frank  Creation
//

using concurrent
using web

**
** RoundtripTest
**
class RoundtripTest : Test
{
  static const LogLevel clientLevel := LogLevel.info
  static const LogLevel serverLevel := LogLevel.info

  Service? wisp
  Int port

  Void test()
  {
    openServer

    verifyAccount("sally")   // scram
    verifyAccount("olive")   // scram with salted password as secret
    verifyBad("carl", "pass-carl")   // scram with malformed secret
    verifyBad("mike", "pass-mike")   // scram with malformed salted password
    verifyAccount("holden")  // hmac
    verifyAccount("peter")   // plaintext
    verifyAccount("xavier")  // x-plaintext
    verifyAuthBearer
    verifyNoSecret

    closeServer
  }

  Void verifyAccount(Str user)
  {
    verifyBad(user, "bad-one")
    verifyGood(user, "pass-$user")
  }

  Void verifyAuthBearer()
  {
    user := "auth-bearer-token"
    verifyGood(user, "tok-$user")
    verifyErr(IOErr#) {
      cx := openClient(user, "bad-$user")
      testBody := "test" + (0..100).random
      c := cx.prepare(WebClient(cx.uri+ `?${testBody}`))
      c.getStr
    }
  }

  ** Verify a user with no stored secret cannot login; in particular the
  ** digest must not be checked against the string "null"
  Void verifyNoSecret()
  {
    user := "nancy"
    verifyBad(user, "pass-$user")
    verifyBad(user, "null")

    // hello to get nonce
    c := WebClient(`http://localhost:$port/`)
    c.reqHeaders["Authorization"] = AuthMsg("hello", ["username": AuthUtil.toBase64(user)]).toStr
    c.writeReq.readRes
    verifyEq(c.resCode, 401)
    msg := AuthMsg.listFromStr(c.resHeaders["WWW-Authenticate"]).first
    c.close
    verifyEq(msg.scheme, "hmac")

    // respond with digest of "null:{nonce}"
    nonce := msg.param("nonce")
    c = WebClient(`http://localhost:$port/`)
    c.reqHeaders["Authorization"] = AuthMsg("hmac", [
      "username": AuthUtil.toBase64(user),
      "nonce":    nonce,
      "digest":   AuthUtil.toBase64("null:$nonce".toBuf.toDigest(msg.param("hash"))),
    ]).toStr
    c.writeReq.readRes
    verifyEq(c.resCode, 403)
    verifyNull(c.resHeaders["Authentication-Info"])
    c.close
  }

  Void verifyBad(Str user, Str pass)
  {
    verifyErr(AuthErr#)
    {
      openClient(user, pass)
    }
  }

  Void verifyGood(Str user, Str pass)
  {
    cx := openClient(user, pass)
    verify(cx.isAuthenticated)
    testBody := "test" + (0..100).random
    c := cx.prepare(WebClient(cx.uri+ `?${testBody}`))
    if (user.startsWith("b"))
      verifyEq(c.reqHeaders["Authorization"], "Basic " + "$user:$pass".toBuf.toBase64)
    else
      verifyEq(c.reqHeaders["Authorization"], "bearer authToken=tok-$user")
    verifyEq(c.getStr, testBody)
  }

  Void openServer()
  {
    wisp = Slot.findMethod("wisp::WispService.testSetup").call(TestMod())
    wisp.start
    port = wisp->httpPort
  }

  Void closeServer()
  {
    wisp.stop
  }

  AuthClientContext openClient(Str user, Str pass)
  {
    AuthClientContext.open(`http://localhost:$port/`, user, pass, Log.get("client")  { level = clientLevel })
  }
}

**************************************************************************
** TestMod
**************************************************************************

internal const class TestMod : WebMod
{
  override Void onService()
  {
    /* handle basic as special test case
    if (req.headers.get("Authorization", "").lower.startsWith("basic "))
    {
      s := Buf.fromBase64(req.headers["Authorization"][6..-1]).readAllStr
      u := s[0..<s.index(":")]
      p := s[s.index(":")+1..-1]
      user := cx.userByUsername(u) as TestAuthUser
      if (user == null || user.secret != p)
        return cx.sendRes(res, 403, "Auth failed!")
    }
    */

    cx := TestServerContext()
    user := cx.onService(req, res)
    if (user == null) return
    res.headers["Content-Type"] = "text/plain"
    res.out.w(req.uri.queryStr)
  }
}

**************************************************************************
** TestServerContext
**************************************************************************

internal class TestServerContext : AuthServerContext
{
  override const Log log := Log.get("server") { level = RoundtripTest.serverLevel }

  override Str login()
  {
    "tok-$user.username"
  }

  override Obj? sessionByAuthToken(Str authToken)
  {
    if (!authToken.startsWith("tok-")) return null
    return userByUsername(authToken[4..-1])
  }

  override Str? userSecret()
  {
    // user with no stored secret
    if (user.username[0] == 'n') return null

    return ((TestAuthUser)userByUsername(user.username)).secret
  }

  override AuthUser? userByUsername(Str username)
  {
    switch (username[0])
    {
      case 'a':
      case 's':
        return toScramUser(username) |scram, pass| { scram.toSecret(pass) }
      case 'o':
        return toScramUser(username) |scram, pass| { scram.toSaltedPassword(pass) }
      case 'c':
        return toScramUser(username) |scram, pass| { "scram:bad:bad" }
      case 'm':
        return toScramUser(username) |scram, pass| { "bad" }
      case 'h':
      case 'n':
        return toHmacUser(username)
      case 'b': return toBasicUser(username)
      case 'p': return toPlaintextUser(username)
      case 'x': return toPlaintextUser(username, "x-plaintext")
      default:  return null
    }
  }

  private AuthUser toScramUser(Str user, |ScramKey, Str->Str| toSecret)
  {
    pass   := "pass-$user"
    salt   := "salt-$user" // this must be valid base64uri
    scram  := ScramKey.gen(["hash": "SHA-256", "salt": salt.toBuf, "c": 100])
    msg    := scram.toAuthMsg
    return TestAuthUser(user, msg.scheme, msg.params, toSecret(scram, pass))
  }

  private AuthUser toHmacUser(Str user)
  {
    pass   := "pass-$user"
    salt   := "salt-$user"
    salt64 :=  Buf.fromBase64(salt).toBase64
    hash   := "SHA-1"
    secret := "$user:$salt64".toBuf.hmac(hash, pass.toBuf).toBase64
    return TestAuthUser(user, "hmac", ["salt":salt, "hash":hash], secret)
  }

  private AuthUser toBasicUser(Str user)
  {
    pass := "pass-$user"
    return TestAuthUser(user, "basic", [:], pass)
  }

  private AuthUser toPlaintextUser(Str user, Str scheme := "plaintext")
  {
    secret := "pass-$user"
    return TestAuthUser(user, scheme, [:], secret)
  }
}

**************************************************************************
** TestAuthUser
**************************************************************************

internal const class TestAuthUser : AuthUser
{
  new make(Str u, Str s, Str:Str p, Str x) : super(u, s, p) { secret = x }
  const Str secret
}