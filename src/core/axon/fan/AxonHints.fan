//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   14 Dec 2026  Brian Frank  Creation
//

**
** Hints for unknown symbols that come from other languages
**
@NoDoc @Js
const class AxonHints
{
  ** Hint to append to unknown symbol error or empty string
  static Str unknown(Str name)
  {
    hint := map[name]
    return hint == null ? "" : "; $hint"
  }

  ** Unknown symbol name to hint; every func call in a hint must be in
  ** axon, hx, hx.xeto, or hx.math (checked by testXeto::AxonTest)
  static const Str:Str map :=
  [
    // other languages
    "typeof":     "use specOf(x) or debugType(x)",
    "keys":       "use names(dict)",
    "toCode":     "use toAxonCode(x)",
    "toZinc":     "use toAxonCode(x); eval results already print as trio/zinc",
    "toTrio":     "use toAxonCode(x); eval results already print as trio/zinc",
    "toInt":      "use floor(x)",
    "toUri":      "use parseUri(str)",
    "toRef":      "use parseRef(str)",
    "toDateTime": "use dateTime(date, time, tz)",
    "reverse":    "use sortr(x) to sort descending or x[-n..-1] for the last items",
    "head":       "use limit(x, n) or first(x)",
    "take":       "use limit(x, n) for a list or grid, s[0..n-1] for a str",
    "range":      "use range literal 0..n-1",
    "isNA":       "use x == na()",

    // grid rows
    "rows":       "grids work like lists; use the grid or toRecList(grid)",
    "toGridRows": "grids work like lists; use the grid or toRecList(grid)",
    "gridRows":   "grids work like lists; use the grid or toRecList(grid)",

    // xeto reflection
    "slot":       "use specSlot(spec, name)",
    "slots":      "use specSlots(spec)",
    "qname":      "use specQName(spec)",
    "lib":        "use specLib(name)",

    // tags used as vars
    "id":         "tags are not vars, use rec->id",
    "siteRef":    "tags are not vars, use rec->siteRef",
    "navName":    "tags are not vars, use rec->navName",
  ]
}
