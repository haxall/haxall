//
// Copyright (c) 2026, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   14 May 2026  Brian Frank  Creation
//

using util
using xeto
using haystack

**
** AiWriter formats values into text optimized for AI/LLM consumption.
** All value encoding flows through `val` which always clips large
** data; the public write methods are low-level utils shared with
** subclasses such as AiToolWriter.
**
@Js
class AiWriter
{
  ** Construct with out stream or if null to StrBuf
  new make(OutStream? out := null)
  {
    if (out != null)
    {
      this.out = out
    }
    else
    {
      this.buf = StrBuf(1024)
      this.out = buf.out
    }
  }

//////////////////////////////////////////////////////////////////////////
// Values
//////////////////////////////////////////////////////////////////////////

  ** Format a data value to its LLM text encoding.  Each type has one
  ** consistent encoding which always clips large data so one value
  ** cannot flood a conversation:
  **  - scalar: toStr truncated to truncate chars
  **  - dict: trio
  **  - list: markdown bullets or trio dicts; first maxItems items
  **  - grid: summary line + zinc; first maxRows rows
  This val(Obj? x)
  {
    if (x == null) return w("null")
    if (x is Grid) return grid(x)
    if (x is Dict) return dict(x)
    if (x is List) return list(x)
    return scalar(x)
  }

  ** Format error with its message; if it has a cause then the cause and
  ** its Fantom frames down to where Axon called into Fantom; then the
  ** Axon call stack.  Internal frames of the Axon interpreter are never
  ** written since the Axon stack locates the error
  This err(Err e, Str? axonTrace := null)
  {
    w("ERROR: $e").nl
    root := e
    while (root.cause != null) root = root.cause
    if (root !== e)
    {
      rootStr := root.toStr
      if (!e.toStr.contains(rootStr) && (root.msg.isEmpty || !e.msg.contains(root.msg))) w("Cause: $rootStr").nl
      fantomFrames(root, rootStr)
    }
    if (axonTrace != null) axonFrames(axonTrace)
    return this
  }

  ** Fantom frames of an err from the throw down to the Axon call;
  ** none if the err has a file loc since its message says where
  private Void fantomFrames(Err root, Str rootStr)
  {
    if (hasLoc(root)) return
    lines := root.traceToStr.splitLines
    skip := rootStr.splitLines.size
    n := 0
    Str? last := null
    lines.eachWhile |line, i|
    {
      if (i < skip || line.trim.isEmpty) return null
      if (n >= maxFrames || isAxonCall(line)) return line
      if (isRuntime(line)) return null
      method := line.split('(').first
      if (method == last) return null // default param wrapper
      last = method
      w(line).nl
      n++
      return null
    }
  }

  ** Is trace line where Axon called into Fantom or the clipped tail
  private static Bool isAxonCall(Str line)
  {
    line.contains("fan.sys.Method") || line.contains("reflect.") ||
    line.contains("axon::FantomFn") || line.contains("More...")
  }

  ** Is trace line in the Java or Fantom runtime
  private static Bool isRuntime(Str line)
  {
    s := line.trim
    return s.startsWith("java.") || s.startsWith("jdk.") || s.startsWith("fan.sys.")
  }

  ** Does err have a known file loc
  private static Bool hasLoc(Err e)
  {
    loc := (e as XetoErr)?.loc ?: (e as FileLocErr)?.loc
    return loc != null && !loc.isUnknown
  }

  ** Axon call stack clipped to maxFrames
  private Void axonFrames(Str trace)
  {
    lines := trace.splitLines.findAll { !it.trim.isEmpty }
    if (lines.isEmpty) return
    w("Axon stack:").nl
    lines.eachRange(0..<lines.size.min(maxFrames)) |line| { w(line).nl }
    if (lines.size > maxFrames) w("  ${lines.size - maxFrames} more").nl
  }

  ** Scalar as toStr truncated to truncate chars
  private This scalar(Obj x)
  {
    wtruncated(x)
  }

  ** Dict as trio
  private This dict(Dict x)
  {
    if (x.isEmpty) return w("{}").nl
    TrioWriter(out).writeDict(x)
    return this
  }

  ** List as trio dicts or markdown bullets; over maxItems write
  ** only the first items followed by count of those clipped
  private This list(Obj?[] x)
  {
    if (x.isEmpty) return w("[]")

    more := x.size - maxItems
    if (more > 0) x = x[0..<maxItems]

    dicts := x.all { it is Dict || it == null }
    if (dicts)
    {
      x.each |Dict? d, i|
      {
        if (i > 0) w("---").nl
        if (d == null) w("null").nl
        else if (d.isEmpty) w("{}").nl
        else TrioWriter(out).writeDict(d)
      }
    }
    else
    {
      x.each |v, i|
      {
        if (i > 0) tab
        w("- ").indent.val(v).unindent.nl
      }
    }

    if (more > 0) w("... ").w(more).w(" more items").nl
    return this
  }

  ** Grid shape without newline: "Grid 3 cols x 150 rows"
  This gridSummary(Grid x)
  {
    w("Grid ").w(x.cols.size).w(" cols x ").w(x.size).w(" rows")
  }

  ** Grid as summary line + zinc; over maxRows write only the first
  ** rows followed by count of those clipped and paging hint
  private This grid(Grid x)
  {
    gridSummary(x).nl

    // zinc rows: all if under maxRows, else first maxRows + paging hint
    more := x.size - maxRows
    if (more <= 0) { ZincWriter(out).writeGrid(x); return this }
    ZincWriter(out).writeGrid(Etc.makeDictsGrid(x.meta, x.toRows[0..<maxRows]))
    return w("... $more more rows; page with [${maxRows}..${maxRows*2-1}] or refine the query").nl
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Encode buf to string
  Str bufToStr() { buf?.toStr ?: throw Err("Created with explicit out") }

  ** Write string
  This w(Obj obj) { out.print(obj); sol = false; return this }

  ** Write one char
  This wc(Int char) { out.writeChar(char); sol = false;  return this }

  ** Write space
  This sp() { wc(' ') }

  ** Write newline
  This nl() { out.printLine; sol = true; return this }

  ** Write start of line indentation spaces
  This tab() { w(Str.spaces(indentation*2)) }

  ** Increment indentation by one level
  This indent() { ++indentation; return this }

  ** Decrement indentation by one level
  This unindent() { --indentation; return this }

  ** Flush underlying output stream
  This flush() { out.flush; return this }

  ** Write truncated string default length of truncate const
  This wtruncated(Obj x, Int limit := truncate) { w(x.toStr.truncate(limit, "..")) }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  ** Max chars for a scalar string before truncation
  static const Int truncate := 4096

  ** Max grid rows written before clipping
  static const Int maxRows := 100

  ** Max list items written before clipping
  static const Int maxItems := 100

  ** Max Fantom and max Axon frames written for an error
  static const Int maxFrames := 5

  private StrBuf? buf
  protected OutStream out
  private Int indentation
  private Bool sol := true
}

