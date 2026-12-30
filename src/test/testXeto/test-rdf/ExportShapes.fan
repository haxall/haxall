// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0

using xeto
using xetom
using haystack

** Export the current implementation's shapes for the external SHACL tests.
class ExportShapes
{
  static Void main(Str[] args)
  {
    ns := XetoEnv.cur.resolveNamespace(["sys"])
    lib := ns.compileTempLib(File.os(args[0]).readAllStr)
    out := File.os(args[1]).out
    try
      RdfExporter(ns, out, Etc.dict1("schemaOnly", Marker.val)).start.lib(lib).end
    finally
      out.close
  }
}
