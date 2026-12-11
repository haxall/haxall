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
** MathHistogramTest
**
class MathHistogramTest : HxTest
{

  @HxTestProj
  Void test()
  {
    addLib("hx.math")

    // buckets: max value is counted in last bucket
    g := "[{v0:0}, {v0:10}, {v0:50}, {v0:100}, {v0:100}, {v0:100}].toGrid"
    verifyHistogram("${g}.histogram({buckets:5})", n(20), [n(0), n(20), n(40), n(60), n(80)], ["v0":[2, 0, 1, 0, 3]])
    verifyHistogram("${g}.histogram({buckets:1})", n(100), [n(0)], ["v0":[6]])

    // default is 10 buckets
    verifyHistogram("${g}.histogram", n(10),
      [n(0), n(10), n(20), n(30), n(40), n(50), n(60), n(70), n(80), n(90)],
      ["v0":[1, 1, 0, 0, 0, 1, 0, 0, 0, 3]])
    verifyHistogram("${g}.histogram(null)", n(10),
      [n(0), n(10), n(20), n(30), n(40), n(50), n(60), n(70), n(80), n(90)],
      ["v0":[1, 1, 0, 0, 0, 1, 0, 0, 0, 3]])

    // interval: bounds are multiples of the interval
    verifyHistogram("[{v0:3}, {v0:7}, {v0:12}, {v0:20}].toGrid.histogram({interval:5})", n(5),
      [n(0), n(5), n(10), n(15)], ["v0":[1, 1, 1, 1]])
    verifyHistogram("[{v0:-3}, {v0:4}].toGrid.histogram({interval:5})", n(5),
      [n(-5), n(0)], ["v0":[1, 1]])

    // units
    f := "[{v0:61°F}, {v0:64°F}, {v0:65°F}].toGrid"
    verifyHistogram("${f}.histogram({interval:2°F})", n(2, "°F"), [n(60, "°F"), n(62, "°F"), n(64, "°F")], ["v0":[1, 0, 2]])
    verifyHistogram("${f}.histogram({interval:2})",   n(2, "°F"), [n(60, "°F"), n(62, "°F"), n(64, "°F")], ["v0":[1, 0, 2]])
    verifyHistogram("${f}.histogram({buckets:2})",       n(2, "°F"), [n(61, "°F"), n(63, "°F")], ["v0":[1, 2]])

    // percent
    r := verifyHistogram("${g}.histogram({buckets:5, percent})", n(20), [n(0), n(20), n(40), n(60), n(80)], null)
    verifyPercents(r, "v0", [33.333333f, 0f, 16.666667f, 0f, 50f])

    // multiple cols share buckets, ts col is removed, nulls are skipped
    multi := "[{ts:now(), v0:0, v1:10}, {ts:now(), v0:10}, {ts:now(), v1:20}].toGrid"
    r = verifyHistogram("${multi}.histogram({buckets:2})", n(10), [n(0), n(10)], ["v0":[1, 1], "v1":[0, 2]])
    verifyEq(r.colNames, ["bucket","v0", "v1"])

    // NA col is all NA, but still shares the buckets
    r = verifyHistogram("[{v0:na(), v1:1}, {v0:5, v1:3}].toGrid.histogram({buckets:2})", n(2), [n(1), n(3)], ["v1":[1, 1]])
    verifyEq(r.colToList("v0"), Obj?[NA.val, NA.val])

    // percent of col with no numbers is null
    r = verifyHistogram("[{v0:1}, {v0:3}].toGrid.addCol(\"v1\", r => null).histogram({buckets:2, percent})", n(1), [n(1), n(2)], null)
    verifyPercents(r, "v0", [50f, 50f])
    verifyEq(r.colToList("v1"), Obj?[null, null])

    // all values equal
    verifyHistogram("[{v0:7kW}, {v0:7kW}, {v0:7kW}].toGrid.histogram", n(0, "kW"), [n(7, "kW")], ["v0":[3]])
    verifyHistogram("[{v0:7}, {v0:7}].toGrid.histogram({interval:5})", n(5), [n(5)], ["v0":[2]])

    // no numbers
    r = eval("[{v0:1}, {v0:2}].toGrid.findAll(r => false).histogram")
    verifyEq(r.size, 0)
    verifyEq(r.colNames, ["bucket","v0"])
    r = eval("[{v1:na()}].toGrid.addCol(\"v0\", r => null).histogram")
    verifyEq(r.size, 0)

    // meta
    r = eval("${g}.addMeta({foo}).addColMeta(\"v0\", {dis:\"Val\", unit:\"kW\"}).histogram({buckets:5})")
    verifyDictEq(r.meta, ["foo":Marker.val])
    verifyDictEq(r.col("v0").meta, ["dis":"Val"])
    r = eval("${g}.addColMeta(\"v0\", {dis:\"Val\", unit:\"kW\"}).histogram({buckets:5, percent})")
    verifyDictEq(r.col("v0").meta, ["dis":"Val", "unit":"%"])

    // errors
    verifyErr(EvalErr#) { eval("[{v0:1kW}, {v0:2W}].toGrid.histogram") }
    verifyErr(EvalErr#) { eval("[{v0:1kW}, {v0:2}].toGrid.histogram") }
    verifyErr(EvalErr#) { eval("[{v0:1}, {v0:\"x\"}].toGrid.histogram") }
    verifyErr(EvalErr#) { eval("${g}.histogram({buckets:5, interval:5})") }
    verifyErr(EvalErr#) { eval("${g}.histogram({buckets:0})") }
    verifyErr(EvalErr#) { eval("${g}.histogram({buckets:2.5})") }
    verifyErr(EvalErr#) { eval("${g}.histogram({buckets:\"5\"})") }
    verifyErr(EvalErr#) { eval("${g}.histogram({interval:-1})") }
    verifyErr(EvalErr#) { eval("${g}.histogram({interval:0.0001})") }
    verifyErr(EvalErr#) { eval("${f}.histogram({interval:2kW})") }
  }

  Grid verifyHistogram(Str axon, Number interval, Number?[] buckets, [Str:Int[]]? counts)
  {
    Grid r := eval(axon)
    verifyEq(r.col("bucket").meta["interval"], interval)
    verifyEq(r.colToList("bucket"), Obj?[,].addAll(buckets))
    counts?.each |list, col|
    {
      verifyEq(r.colToList(col), Obj?[,].addAll(list.map |x->Number| { Number(x) }))
    }
    return r
  }

  Void verifyPercents(Grid r, Str col, Float[] expected)
  {
    actual := r.colToList(col)
    verifyEq(actual.size, expected.size)
    actual.each |Number x, i|
    {
      verifySame(x.unit, Number.percent)
      verify(x.toFloat.approx(expected[i], 0.0001f), "${x} != ${expected[i]}")
    }
  }
}
