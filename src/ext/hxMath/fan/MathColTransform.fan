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
** MathColTransform
**************************************************************************

**
** MathColTransform is the base class for the column transforms which implement
** the `integral`, `derivative`, and `zscore` functions.  Every transform
** maps each value column of a grid independently to a new column with
** the same number of cells.
**
internal abstract class MathColTransform
{
  static Grid integral(Grid grid, Dict opts) { IntegralTransform(grid, opts).run }

  static Grid derivative(Grid grid, Dict opts) { DerivativeTransform(grid, opts).run }

  static Grid zscore(Grid grid) { ZScoreTransform(grid).run }

  new make(Grid grid, Dict opts)
  {
    this.grid  = grid
    this.opts  = opts
    this.tsCol = grid.col("ts", false)
  }

  const Grid grid
  const Dict opts
  const Col? tsCol

  ** Transform every value column and assemble result grid
  Grid run()
  {
    gb := GridBuilder().setMeta(grid.meta)
    cols := Obj?[][,]
    grid.cols.each |col|
    {
      vals := Obj?[,] { it.capacity = grid.size }
      grid.each |row| { vals.add(row.val(col)) }
      if (col === tsCol)
      {
        gb.addCol(col.name, col.meta)
        cols.add(vals)
      }
      else
      {
        c := MathCol(col, vals)
        onCol(c)
        gb.addCol(col.name, c.meta)
        cols.add(c.out)
      }
    }
    grid.size.times |i| { gb.addRow(cols.map |c| { c[i] }) }
    return gb.toGrid
  }

  ** Transform one value column from 'c.vals' to 'c.out'
  abstract Void onCol(MathCol c)

  ** Ticks for each row of the required ts column
  once Int[] ticks()
  {
    col := tsCol ?: throw Err("Grid missing ts col")
    acc := Int[,] { it.capacity = grid.size }
    grid.each |row|
    {
      ts := row.val(col) as DateTime ?: throw Err("Invalid ts: ${row.val(col)}")
      acc.add(ts.ticks)
    }
    return acc
  }

  ** Unit configured by the 'unit' option or null
  once Unit? unitOpt()
  {
    name := opts["unit"]
    if (name == null) return null
    return Number.loadUnit(name as Str ?: throw ArgErr("Invalid unit opt: ${name}"), true)
  }
}

**************************************************************************
** MathCol
**************************************************************************

**
** MathCol is the working state for one value column
**
internal class MathCol
{
  new make(Col col, Obj?[] vals)
  {
    this.name = col.name
    this.meta = col.meta
    this.vals = vals
    this.out  = Obj?[,] { it.size = vals.size }

    first := vals.find |v| { v != null && v !== NA.val }
    this.isBool = first is Bool
    this.unit   = (first as Number)?.unit
  }

  const Str name
  Dict meta
  Obj?[] vals     // input cells
  Obj?[] out      // output cells, initialized to null
  const Bool isBool
  const Unit? unit

  ** Get sample as float
  Float float(Int i, Bool allowBool := false)
  {
    v := vals[i]
    if (v is Number) return ((Number)v).toFloat
    if (v is Bool && allowBool) return v == true ? 1f : 0f
    throw Err("Unsupported val in col '${name}': ${v.typeof}")
  }

  ** Keep the 'unit' tag in sync if the col meta defines it
  Void updateUnit(Unit? unit)
  {
    if (meta.has("unit")) meta = Etc.dictSet(meta, "unit", unit?.toStr)
  }
}

**************************************************************************
** IntegralTransform
**************************************************************************

internal class IntegralTransform : MathColTransform
{
  new make(Grid grid, Dict opts) : super(grid, opts)
  {
    this.cumulative = opts.has("cumulative")
    this.method     = opts["method"]
    if (method != null && method != "trap" && method != "rect") throw ArgErr("Invalid method opt: ${method}")
  }

  const Bool cumulative
  const Obj? method

  override Void onCol(MathCol c)
  {
    // integrating a consumption value over time is meaningless
    hisMode := c.meta["hisMode"]
    if (hisMode == "consumption") throw Err("Cannot integrate consumption col '${c.name}'")

    rect  := method != null ? method == "rect" : (c.isBool || hisMode == "cov")
    unit  := unitOpt ?: Number.multUnit(c.unit, Number.hr)
    ticks := this.ticks
    total := 0f
    prev  := -1
    c.vals.each |v, i|
    {
      if (v == null) return
      if (v === NA.val) { c.out[i] = v; prev = -1; return }
      if (prev >= 0)
      {
        y0   := c.float(prev, true)
        y1   := rect ? y0 : c.float(i, true)
        area := (y0 + y1) / 2f * (ticks[i] - ticks[prev]).toFloat / ticksPerHr
        total += area
        c.out[i] = Number(cumulative ? total : area, unit)
      }
      else
      {
        c.float(i, true) // verify type
        if (cumulative) c.out[i] = Number(total, unit)
      }
      prev = i
    }
    c.updateUnit(unit)
  }

  static const Float ticksPerHr := 1hr.ticks.toFloat
}

**************************************************************************
** DerivativeTransform
**************************************************************************

internal class DerivativeTransform : MathColTransform
{
  new make(Grid grid, Dict opts) : super(grid, opts)
  {
    per := opts["per"] ?: Number(1f, Number.hr)
    num := per as Number
    if (num == null || num.toFloat != 1f || num.unit == null) throw ArgErr("Invalid per opt: ${per}")
    this.perUnit  = num.unit
    this.perTicks = num.toDuration.ticks.toFloat
  }

  const Unit perUnit
  const Float perTicks

  override Void onCol(MathCol c)
  {
    unit  := unitOpt ?: (c.unit == null ? null : Number.divUnit(Number.minusUnit(c.unit, c.unit), perUnit))
    ticks := this.ticks
    prev  := -1
    c.vals.each |v, i|
    {
      if (v == null) return
      if (v === NA.val) { c.out[i] = v; prev = -1; return }
      y1 := c.float(i)
      if (prev >= 0 && ticks[i] != ticks[prev])
        c.out[i] = Number((y1 - c.float(prev)) / ((ticks[i] - ticks[prev]).toFloat / perTicks), unit)
      prev = i
    }
    c.updateUnit(unit)
  }
}

**************************************************************************
** ZScoreTransform
**************************************************************************

internal class ZScoreTransform : MathColTransform
{
  new make(Grid grid) : super(grid, Etc.dict0) {}

  override Void onCol(MathCol c)
  {
    c.updateUnit(null)

    // same NA semantics as the folds: any NA means everything is NA
    if (c.vals.any |v| { v === NA.val })
    {
      c.vals.each |v, i| { if (v != null) c.out[i] = NA.val }
      c.meta = Etc.dictSet(Etc.dictSet(c.meta, "mean", NA.val), "stdDev", NA.val)
      return
    }

    // mean
    n := 0
    sum := 0f
    c.vals.each |v, i| { if (v != null) { sum += c.float(i); n++ } }
    if (n == 0) return
    mean := sum / n.toFloat

    // sample standard deviation: sqrt(Σ(xᵢ - mean)² / (n-1))
    sumsq := 0f
    c.vals.each |v, i| { if (v != null) { diff := c.float(i) - mean; sumsq += diff * diff } }
    stdDev := (sumsq / (n - 1).toFloat).sqrt

    // leave cells as null if standard deviation is zero or NaN
    if (stdDev > 0f)
      c.vals.each |v, i| { if (v != null) c.out[i] = Number((c.float(i) - mean) / stdDev) }

    c.meta = Etc.dictSet(Etc.dictSet(c.meta, "mean", Number(mean, c.unit)), "stdDev", Number(stdDev, c.unit))
  }
}
