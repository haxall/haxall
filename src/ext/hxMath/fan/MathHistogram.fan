//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   11 Dec 2026  Matthew Giannini  Creation
//

using xeto
using haystack

**************************************************************************
** MathHistogram
**************************************************************************

**
** MathHistogram implements the `histogram` function
**
internal class MathHistogram
{
  new make(Grid grid, Dict opts)
  {
    this.grid    = grid
    this.percent = opts.has("percent")
    this.width   = toOpt(opts, "interval")
    num := toOpt(opts, "buckets")
    if (num != null && width != null) throw ArgErr("Cannot use both buckets and interval opts")
    if (num != null && num.toFloat != num.toInt.toFloat) throw ArgErr("Invalid buckets opt: ${num}")
    this.buckets = num?.toInt ?: 10
  }

  private static Number? toOpt(Dict opts, Str name)
  {
    val := opts[name]
    if (val == null) return null
    num := val as Number ?: throw ArgErr("Invalid ${name} opt: ${val}")
    if (num.toFloat > 0f && !num.isSpecial) return num
    throw ArgErr("Invalid ${name} opt: ${val}")
  }

  const Grid grid
  const Bool percent
  const Int buckets      // buckets option (default 10)
  const Number? width    // interval option
  private MathHistogramCol[] cols := [,]
  private Unit? unit
  private Bool hasUnit
  private Float min := Float.posInf
  private Float max := Float.negInf

  Grid run()
  {
    grid.cols.each |col| { if (col.name != "ts") cols.add(readCol(col)) }

    gb := GridBuilder().setMeta(grid.meta)
    if (min > max) return addCols(gb, 0f).toGrid

    if (width != null && width.unit != null && width.unit !== unit) throw ArgErr("Invalid interval opt unit: ${width.unit} != ${unit}")

    // compute bucket layout
    start := min
    step  := 0f
    num   := 1
    if (width != null)
    {
      step  = width.toFloat
      start = (min / step).floor * step
      num   = ((max - start) / step).ceil.toInt.max(1)
    }
    else if (max > min)
    {
      num  = buckets
      step = (max - min) / num.toFloat
    }
    if (num > maxBuckets) throw ArgErr("Too many buckets: ${num} > ${maxBuckets}")

    // count samples into buckets; last bucket includes its upper bound
    cols.each |c|
    {
      c.counts = Int[,].fill(0, num)
      c.vals.each |v|
      {
        i := step == 0f ? 0 : ((v - start) / step).floor.toInt.clamp(0, num-1)
        c.counts[i] = c.counts[i] + 1
      }
    }

    addCols(gb, step)
    num.times |i|
    {
      cells := Obj?[Number(start + i.toFloat * step, unit)]
      cols.each |c| { cells.add(c.cell(i, percent)) }
      gb.addRow(cells)
    }
    return gb.toGrid
  }

  ** Define cols of result
  private GridBuilder addCols(GridBuilder gb, Float step)
  {
    gb.addCol("bucket", Etc.dict1("interval", Number(step, unit)))
    cols.each |c|
    {
      meta := c.col.meta
      if (meta.has("unit")) meta = percent ? Etc.dictSet(meta, "unit", "%") : Etc.dictRemove(meta, "unit")
      gb.addCol(c.col.name, meta)
    }
    return gb
  }

  ** Read number cells of the given column and update min, max, unit
  private MathHistogramCol readCol(Col col)
  {
    c := MathHistogramCol(col)
    grid.each |row|
    {
      v := row.val(col)
      if (v == null) return
      if (v === NA.val) { c.isNA = true; return }
      n := v as Number ?: throw Err("Unsupported val in col '${col.name}': ${v.typeof}")
      if (!hasUnit) { unit = n.unit; hasUnit = true }
      else if (n.unit !== unit) throw Err("Grid must have uniform unit: ${unit} != ${n.unit}")
      if (n.isSpecial) return
      f := n.toFloat
      c.vals.add(f)
      min = min.min(f)
      max = max.max(f)
    }
    return c
  }

  static const Int maxBuckets := 10_000
}

**************************************************************************
** MathHistogramCol
**************************************************************************

internal class MathHistogramCol
{
  new make(Col col) { this.col = col }

  const Col col
  Float[] vals := [,]    // non-null numbers
  Int[] counts := [,]    // count per bucket
  Bool isNA              // any NA makes every cell NA

  Obj? cell(Int i, Bool percent)
  {
    if (isNA) return NA.val
    if (!percent) return Number(counts[i].toFloat)
    if (vals.isEmpty) return null
    return Number(counts[i].toFloat * 100f / vals.size.toFloat, Number.percent)
  }
}
