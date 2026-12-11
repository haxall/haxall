//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   11 Dec 2026  Matthew Giannini  Creation
//

using xeto
using haystack
using axon
using hx

**
** MathColTransformTest
**
class MathColTransformTest : HxTest
{

//////////////////////////////////////////////////////////////////////////
// Integral
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testIntegral()
  {
    addLib("hx.math")

    // methods
    kw := g(["0, v0:10kW", "15, v0:20kW", "30, v0:20kW"])
    verifyCol("${kw}.integral", "v0", [null, x(3.75f, "kWh"), x(5f, "kWh")])
    verifyCol("${kw}.integral({method:\"trap\"})", "v0", [null, x(3.75f, "kWh"), x(5f, "kWh")])
    verifyCol("${kw}.integral({method:\"rect\"})", "v0", [null, x(2.5f, "kWh"), x(5f, "kWh")])
    verifyCol("${kw}.integral({cumulative})", "v0", [x(0f, "kWh"), x(3.75f, "kWh"), x(8.75f, "kWh")])
    verifyCol("${kw}.integral({cumulative, method:\"rect\"})", "v0", [x(0f, "kWh"), x(2.5f, "kWh"), x(7.5f, "kWh")])

    // hisMode defaults: cov is rect, anything else is trap
    verifyCol("${kw}.addColMeta(\"v0\", {hisMode:\"cov\"}).integral", "v0", [null, x(2.5f, "kWh"), x(5f, "kWh")])
    verifyCol("${kw}.addColMeta(\"v0\", {hisMode:\"cov\"}).integral({method:\"trap\"})", "v0", [null, x(3.75f, "kWh"), x(5f, "kWh")])
    verifyCol("${kw}.addColMeta(\"v0\", {hisMode:\"sampled\"}).integral", "v0", [null, x(3.75f, "kWh"), x(5f, "kWh")])
    verifyErr(EvalErr#) { eval("${kw}.addColMeta(\"v0\", {hisMode:\"consumption\"}).integral") }

    // bools default to rect and integrate to runtime hours
    bools := g(["0, v0:true", "15, v0:false", "30, v0:true", "60, v0:true"])
    verifyCol("${bools}.integral", "v0", [null, x(0.25f, "h"), x(0f, "h"), x(0.5f, "h")])
    verifyCol("${bools}.integral({cumulative})", "v0", [x(0f, "h"), x(0.25f, "h"), x(0.25f, "h"), x(0.75f, "h")])

    // units follow the multiply operator
    verifyIntegralUnit("10",        2.5f,   "h")
    verifyIntegralUnit("10°F",      2.5f,   "_°F_hr")
    verifyIntegralUnit("10%",       2.5f,   "_%_hr")
    verifyIntegralUnit("10cfm",     2.5f,   "_cfm_hr")
    verifyIntegralUnit("10gal/min", 2.5f,   "_gal/min_hr")
    verifyIntegralUnit("10min",     2.5f,   "_min_hr")
    verifyIntegralUnit("10h",       2.5f,   "_hr_hr")
    verifyIntegralUnit("10W",       2.5f,   "Wh")
    verifyCol("${kw}.integral({unit:\"BTU\"})", "v0", [null, x(3.75f, "BTU"), x(5f, "BTU")])

    // each col uses its own samples and its own method
    mixed := g(["0, v0:10kW", "15, v0:20kW, v1:4kW", "30, v0:20kW", "45, v1:8kW"]) + ".addColMeta(\"v1\", {hisMode:\"cov\"})"
    verifyCol("${mixed}.integral", "v0", [null, x(3.75f, "kWh"), x(5f, "kWh"), null])
    verifyCol("${mixed}.integral", "v1", [null, null, null, x(2f, "kWh")])
    verifyCol("${mixed}.integral({method:\"trap\"})", "v1", [null, null, null, x(3f, "kWh")])
    verifyCol("${mixed}.integral({cumulative})", "v0", [x(0f, "kWh"), x(3.75f, "kWh"), x(8.75f, "kWh"), null])
    verifyCol("${mixed}.integral({cumulative})", "v1", [null, x(0f, "kWh"), null, x(2f, "kWh")])

    // NA restarts integration, but cumulative total carries on
    na := g(["0, v0:10kW", "15, v0:20kW", "30, v0:na()", "45, v0:20kW", "60, v0:20kW"])
    verifyCol("${na}.integral", "v0", [null, x(3.75f, "kWh"), NA.val, null, x(5f, "kWh")])
    verifyCol("${na}.integral({cumulative})", "v0", [x(0f, "kWh"), x(3.75f, "kWh"), NA.val, x(3.75f, "kWh"), x(8.75f, "kWh")])

    // boundary conditions
    verifyEq(((Grid)eval("[].toGrid.addCol(\"ts\", r => null).integral")).size, 0)
    verifyCol(g(["0, v0:10kW"]) + ".integral", "v0", [null])
    verifyCol(g(["0, v0:10kW"]) + ".integral({cumulative})", "v0", [x(0f, "kWh")])

    // errors
    verifyErr(EvalErr#) { eval("[{v0:1}, {v0:2}].toGrid.integral") }
    verifyErr(EvalErr#) { eval("[{ts:1, v0:1}, {ts:2, v0:2}].toGrid.integral") }
    verifyErr(EvalErr#) { eval(g(["0, v0:\"a\"", "15, v0:\"b\""]) + ".integral") }
    verifyErr(EvalErr#) { eval("${kw}.integral({method:\"simpson\"})") }
    verifyErr(EvalErr#) { eval("${kw}.integral({unit:\"notAUnit\"})") }

    // meta
    Grid r := eval("${kw}.addMeta({foo:\"bar\"}).addColMeta(\"v0\", {dis:\"Power\", unit:\"kW\"}).addColMeta(\"ts\", {baz}).integral")
    verifyEq(r.meta["foo"], "bar")
    verifyEq(r.colNames, ["ts", "v0"])
    verifyEq(r.col("ts").meta.has("baz"), true)
    verifyEq(r.col("v0").meta["dis"], "Power")
    verifyEq(r.col("v0").meta["unit"], "kWh")
  }

  Void verifyIntegralUnit(Str val, Float expected, Str unit)
  {
    verifyCol(g(["0, v0:${val}", "15, v0:${val}"]) + ".integral", "v0", [null, x(expected, unit)])
  }

//////////////////////////////////////////////////////////////////////////
// Derivative
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testDerivative()
  {
    addLib("hx.math")

    // time base
    temp := g(["0, v0:70°F", "15, v0:72°F", "30, v0:71°F"])
    verifyCol("${temp}.derivative", "v0", [null, x(8f, "°F/h"), x(-4f, "°F/h")])
    verifyCol("${temp}.derivative({per:1h})", "v0", [null, x(8f, "°F/h"), x(-4f, "°F/h")])
    verifyCol("${temp}.derivative({per:1min})", "v0", [null, x(2f/15f, "°F/min"), x(-1f/15f, "°F/min")])
    verifyCol("${temp}.derivative({unit:\"°C/h\"})", "v0", [null, x(8f, "°C/h"), x(-4f, "°C/h")])

    // units follow the minus and divide operators
    verifyDerivativeUnit("kWh", "_kWh/hr")
    verifyDerivativeUnit("psi", "_psi/hr")
    verifyDerivativeUnit("%",   "_%/hr")
    verifyDerivativeUnit("°C",  "_Δ°C/hr")
    verifyDerivativeUnit("",    null)

    // each col uses its own samples
    mixed := g(["0, v0:10kW", "15, v0:20kW, v1:4kW", "30, v0:20kW", "45, v1:8kW"])
    verifyCol("${mixed}.derivative", "v0", [null, x(40f, "_kW/hr"), x(0f, "_kW/hr"), null])
    verifyCol("${mixed}.derivative", "v1", [null, null, null, x(8f, "_kW/hr")])

    // NA restarts
    na := g(["0, v0:1", "15, v0:2", "30, v0:na()", "45, v0:5", "60, v0:6"])
    verifyCol("${na}.derivative", "v0", [null, x(4f), NA.val, null, x(4f)])

    // duplicate timestamps
    dup := g(["0, v0:1", "15, v0:2", "15, v0:3", "30, v0:4"])
    verifyCol("${dup}.derivative", "v0", [null, x(4f), null, x(4f)])

    // boundary conditions
    verifyEq(((Grid)eval("[].toGrid.addCol(\"ts\", r => null).derivative")).size, 0)
    verifyCol(g(["0, v0:10kW"]) + ".derivative", "v0", [null])

    // errors
    verifyErr(EvalErr#) { eval("[{v0:1}, {v0:2}].toGrid.derivative") }
    verifyErr(EvalErr#) { eval(g(["0, v0:true", "15, v0:false"]) + ".derivative") }
    verifyErr(EvalErr#) { eval("${temp}.derivative({per:15min})") }
    verifyErr(EvalErr#) { eval("${temp}.derivative({per:1})") }
    verifyErr(EvalErr#) { eval("${temp}.derivative({per:1kW})") }
    verifyErr(EvalErr#) { eval("${temp}.derivative({per:\"h\"})") }

    // meta
    Grid r := eval("${temp}.addMeta({foo:\"bar\"}).addColMeta(\"v0\", {dis:\"Temp\", unit:\"°F\"}).derivative")
    verifyEq(r.meta["foo"], "bar")
    verifyEq(r.col("v0").meta["dis"], "Temp")
    verifyEq(r.col("v0").meta["unit"], "°F/h")
  }

  Void verifyDerivativeUnit(Str unit, Str? expected)
  {
    verifyCol(g(["0, v0:1${unit}", "15, v0:2${unit}"]) + ".derivative", "v0", [null, x(4f, expected)])
  }

//////////////////////////////////////////////////////////////////////////
// ZScore
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testZScore()
  {
    addLib("hx.math")

    // without ts col
    s := 5f.sqrt
    Grid r := eval("[{v0:4}, {v0:2}, {v0:5}, {v0:8}, {v0:6}].toGrid.zscore")
    verifyCells(r, "v0", [x(-1f/s), x(-3f/s), x(0f), x(3f/s), x(1f/s)])
    verifyNumApprox(r.col("v0").meta["mean"], 5f)
    verifyNumApprox(r.col("v0").meta["stdDev"], s)

    // must match the standardDeviation fold
    verifyNumApprox(eval("[4, 2, 5, 8, 6].fold(standardDeviation)"), s)

    // history grid with units, nulls, and multiple cols
    r = eval(g(["0, v0:4kW", "15, v0:2kW, v1:10°F", "30, v1:20°F", "45, v0:6kW, v1:30°F"]) +
      ".addMeta({foo:\"bar\"}).addColMeta(\"v0\", {dis:\"Power\", unit:\"kW\"}).zscore")
    verifyEq(r.meta["foo"], "bar")
    verifyEq(r.colNames, ["ts", "v0", "v1"])
    verifyEq(r.size, 4)
    verifyEq(r[0]["ts"], ts(0))
    verifyEq(r[3]["ts"], ts(45))
    verifyCells(r, "v0", [x(0f), x(-1f), null, x(1f)])
    verifyCells(r, "v1", [null, x(-1f), x(0f), x(1f)])
    verifyEq(r.col("v0").meta["dis"], "Power")
    verifyEq(r.col("v0").meta["unit"], null)
    verifyEq(r.col("v0").meta["mean"], x(4f, "kW"))
    verifyEq(r.col("v0").meta["stdDev"], x(2f, "kW"))
    verifyEq(r.col("v1").meta["mean"], x(20f, "°F"))
    verifyEq(r.col("v1").meta["stdDev"], x(10f, "°F"))

    // NA uses fold semantics
    r = eval("[{v0:4, v1:1}, {v0:na(), v1:2}, {v1:3}, {v0:6}].toGrid.zscore")
    verifyCells(r, "v0", [NA.val, NA.val, null, NA.val])
    verifyCells(r, "v1", [x(-1f), x(0f), x(1f), null])
    verifyEq(r.col("v0").meta["mean"], NA.val)
    verifyEq(r.col("v0").meta["stdDev"], NA.val)
    verifyEq(eval("[4, na(), 6].fold(standardDeviation)"), NA.val)

    // constant col
    r = eval("[{v0:3}, {v0:3}, {v0:3}].toGrid.zscore")
    verifyCells(r, "v0", [null, null, null])
    verifyEq(r.col("v0").meta["mean"], x(3f))
    verifyEq(r.col("v0").meta["stdDev"], x(0f))

    // single sample has an undefined standard deviation just like the fold
    r = eval("[{v0:3}, {v1:4}].toGrid.zscore")
    verifyCells(r, "v0", [null, null])
    verifyEq(r.col("v0").meta["mean"], x(3f))
    verifyEq(((Number)r.col("v0").meta["stdDev"]).isNaN, true)
    verifyEq(((Number)eval("[3].fold(standardDeviation)")).isNaN, true)

    // empty
    verifyEq(((Grid)eval("[].toGrid.zscore")).size, 0)

    // errors
    verifyErr(EvalErr#) { eval("[{v0:true}, {v0:false}].toGrid.zscore") }
    verifyErr(EvalErr#) { eval("[{v0:1, dis:\"a\"}, {v0:2, dis:\"b\"}].toGrid.zscore") }
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Axon for grid where each row is "minute, name:val, ..."
  Str g(Str[] rows)
  {
    dicts := rows.join(", ") |row|
    {
      toks := row.split(',')
      tags := toks[1..-1].join(", ")
      return "{ts: dateTime(2026-01-01, time(${toks[0].toInt/60}, ${toks[0].toInt%60}), \"New_York\"), ${tags}}"
    }
    return "[${dicts}].toGrid"
  }

  DateTime ts(Int min)
  {
    DateTime(2026, Month.jan, 1, min/60, min%60, 0, 0, TimeZone("New_York"))
  }

  ** Expected number where unit may be a custom unit
  Number x(Float val, Str? unit := null)
  {
    Number(val, unit == null ? null : Number.loadUnit(unit, true))
  }

  Void verifyCol(Str axon, Str col, Obj?[] expected)
  {
    verifyCells(eval(axon), col, expected)
  }

  Void verifyCells(Grid grid, Str col, Obj?[] expected)
  {
    actual := grid.colToList(col)
    // echo("~~~ ${col}: ${actual}")
    verifyEq(actual.size, expected.size)
    expected.each |e, i|
    {
      a := actual[i]
      if (e is Number)
      {
        if (a isnot Number) fail("${col}[${i}]: ${e} != ${a}")
        verifyEq(((Number)a).unit, ((Number)e).unit)
        verifyNumApprox(a, ((Number)e).toFloat)
      }
      else verifyEq(a, e)
    }
  }
}
