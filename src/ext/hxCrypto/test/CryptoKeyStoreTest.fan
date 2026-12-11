//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   11 Dec 2026  Matthew Giannini  Creation
//

using concurrent
using crypto

**
** CryptoKeyStoreTest
**
class CryptoKeyStoreTest : Test
{
  Void testAutosave()
  {
    ks   := makeKeyStore
    file := ks.file
    tmp  := tempDir.plus(`keystore.p12.tmp`)
    verify(file.exists)
    verify(tempDir.plus(`keystore-bkup.p12`).exists)
    verifyFalse(tmp.exists)

    // set is saved to disk
    cert := ks.hostKey.cert
    ks.setTrust("foo", cert)
    verifyFalse(tmp.exists)
    verify(load(file).containsAlias("foo"))

    // remove is saved to disk
    ks.remove("foo")
    verifyFalse(tmp.exists)
    verifyFalse(load(file).containsAlias("foo"))

    // writeBuf writes the exact bytes given
    ks.setTrust("bar", cert)
    buf := ks.readBuf
    ks.remove("bar")
    ks.writeBuf(buf)
    verifyFalse(tmp.exists)
    verifyEq(file.readAllBuf.toHex, buf.toHex)
    verify(ks.containsAlias("bar"))

    // reopen from disk
    verify(makeKeyStore.containsAlias("bar"))
  }

  private CryptoKeyStore makeKeyStore()
  {
    CryptoKeyStore(ActorPool(), tempDir, Log.get("cryptoTest"))
  }

  private KeyStore load(File file) { Crypto.cur.loadKeyStore(file) }
}
