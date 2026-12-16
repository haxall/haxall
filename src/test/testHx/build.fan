#! /usr/bin/env fan
//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   20 May 2021   Brian Frank  Creation
//

using build

**
** Build: testHx
**
class Build : BuildPod
{
  new make()
  {
    podName = "testHx"
    summary = "Tests for Haxall runtime"
    meta    = ["org.name":     "SkyFoundry",
               "org.uri":      "https://skyfoundry.com/",
               "proj.name":    "Haxall",
               "proj.uri":     "https://haxall.io/",
               "license.name": "Academic Free License 3.0",
               "vcs.name":     "Git",
               "vcs.uri":      "https://github.com/haxall/haxall"]
    depends = ["sys @{fan.depend}",
               "concurrent @{fan.depend}",
               "inet @{fan.depend}",
               "util @{fan.depend}",
               "web @{fan.depend}",
               "markdown @{fan.depend}",
               "xeto @{hx.depend}",
               "xetom @{hx.depend}",
               "haystack @{hx.depend}",
               "auth @{hx.depend}",
               "axon @{hx.depend}",
               "obs @{hx.depend}",
               "folio @{hx.depend}",
               "hx @{hx.depend}",
               "hxm @{hx.depend}",
               "hxApi @{hx.depend}",
               "hxd @{hx.depend}",
               "hxFolio @{hx.depend}",
               "hxConn @{hx.depend}",
               "hxRepo @{hx.depend}",
               "xetoc @{hx.depend}",
               "testXeto @{hx.depend}"]
    srcDirs = [`fan/`]
    resDirs = [`lib/`, `lib/connTest/`]
    index =   ["xeto.bindings":["hx.test", "hx.test.conn"], "ph.lib":"connTest" ]
  }
}

