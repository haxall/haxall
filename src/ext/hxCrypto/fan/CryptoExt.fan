//
// Copyright (c) 2016, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//    3 Jan 2016  Brian Frank       Creation
//   31 Aug 2021  Matthew Giannini  Refactor for new Fantom crypto APIs
//    9 Sep 2021  Brian Frank       Refactor for Haxall
//

using crypto
using inet
using xeto
using haystack
using hx

using [java] java.lang::System

**
** Cryptographic certificate and key pair management
**
const class CryptoExt : ExtObj, ICryptoExt
{
//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  new make()
  {
    this.dir      = sys.varDir.plus(`crypto/`).create
    this.keystore = CryptoKeyStore(rt.exts.actorPool, dir, log, settings.actorTimeout)
  }

  ** Settings record
  override CryptoSettings settings() { super.settings }

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Directory for crypto keystore file
  const File dir

//////////////////////////////////////////////////////////////////////////
// HxCryptoService
//////////////////////////////////////////////////////////////////////////

  ** The keystore to store all trusted keys and certificates
  override const CryptoKeyStore keystore

  ** Get a keystore containing only the key aliased as "https".
  override KeyStore? httpsKey(Bool checked := true)
  {
    entry  := keystore.get("https", false) as PrivKeyEntry
    if (entry != null)
    {
      // create a single-entry keystore
      return Crypto.cur.loadKeyStore.set("https", entry)
    }
    if (checked) throw ArgErr("https key not found")
    return null
  }

  ** The host specific public/private key pair.
  override KeyPair hostKeyPair() { hostKey.keyPair }

  ** The host specific private key and certificate
  override PrivKeyEntry hostKey() { keystore.hostKey }

  ** Read the keystore into a Buf.
  override Buf readBuf() { keystore.readBuf }

  ** Overwrite the contents of the keystore on disk with the contents of this Buf.
  override Void writeBuf(Buf buf) { keystore.writeBuf(buf) }

//////////////////////////////////////////////////////////////////////////
// Utility
//////////////////////////////////////////////////////////////////////////

  ** Convenience for setting a key and notifying the HTTP Ext to reload
  ** the web server if necessary
  Void setKey(Str alias, PrivKey priv, Cert[] chain, [Str:Str] attrs := [:])
  {
    keystore.setPrivKey(alias, priv, chain, attrs)
    sys.broadcastToExts(HxMsg(ExtMsgId.certModified.name, alias))
  }

//////////////////////////////////////////////////////////////////////////
// Lifecycle
//////////////////////////////////////////////////////////////////////////

  override Void onStart()
  {
    // crypto dir gets deleted in test mode, so use jvm truststore for tests
    if (sys.config.isTest) return

    // set the default truststore to use for all sockets
    SocketConfig.setCur(SocketConfig {
      it.truststore = this.keystore
    })

    // Set default trust store for native java apis (e.g. ldap)
    System.setProperty("javax.net.ssl.trustStoreType", "pkcs12")
    System.setProperty("javax.net.ssl.trustStore", keystore.file.osPath)
    System.setProperty("javax.net.ssl.trustStorePassword", "changeit")
  }

  override Duration? houseKeepingFreq() { 3hr }

  override Void onHouseKeeping()
  {
    CryptoEst(this).checkForRenewals
  }
}

**************************************************************************
** CryptoSettings
**************************************************************************

@Gen
const class CryptoSettings : Settings
{
  ** Constructor
  new make(Dict d, |This| f) : super(d) { f(this) }

  ** Timeout for keystore actor messages
  @NoDoc @Gen @Setting
  const Duration actorTimeout := 1min
}
