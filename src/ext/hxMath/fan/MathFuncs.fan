//
// Copyright (c) 2010, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   28 Dec 2010   Brian Frank   Creation
//

using math
using util
using xeto
using haystack
using axon
using hx

**
** Axon functions for math
**
@Gen
const class MathFuncs
{

//////////////////////////////////////////////////////////////////////////
// Constants
//////////////////////////////////////////////////////////////////////////

  ** Return constant for pi: 3.141592653589793
  @Api @Axon static Number pi() { piVal }
  private static const Number piVal := Number(Float.pi)

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Return the remainder or modulo of division: `a % b`.
  ** Result has same unit as `a`.
  @Api @Axon static Number remainder(Number a, Number b) { Number(a.toFloat % b.toFloat, a.unit) }

  ** Return the smallest whole number greater than or equal to val.
  ** Result has same unit as `val`.
  @Api @Axon static Number ceil(Number val) { Number(val.toFloat.ceil, val.unit) }

  ** Return the largest whole number less than or equal to val.
  ** Result has same unit as `val`.
  @Api @Axon static Number floor(Number val) { Number(val.toFloat.floor, val.unit) }

  ** Returns the nearest whole number to val.
  ** Result has same unit as `val`.
  @Api @Axon static Number round(Number val) { Number(val.toFloat.round, val.unit) }

  ** Return e raised to val.
  @Api @Axon static Number exp(Number val) { Number(val.toFloat.exp) }

  ** Return natural logarithm to the base e of val.
  @Api @Axon static Number logE(Number val) { Number(val.toFloat.log) }

  ** Return base 10 logarithm of val.
  @Api @Axon static Number log10(Number val) { Number(val.toFloat.log10) }

  ** Return val raised to the specified power.
  @Api @Axon static Number pow(Number val, Number exp) { Number(val.toFloat.pow(exp.toFloat)) }

  ** Return square root of val.
  @Api @Axon static Number sqrt(Number val) { Number(val.toFloat.sqrt) }

  ** Return random integer within given inclusive range.
  ** If range is null, then full range of representative
  ** integers is assumed.
  **
  ** Examples:
  **
  **      random()       // random num with no range
  **      random(0..100) // random num between 0 and 100
  @Api @Axon static Number random(Obj? range := null)
  {
    r := range == null ?
         -2251799813685248..2251799813685248 :
         (range as ObjRange ?: throw AxonFuncs.argTypeErr("random", "range", "Range", range)).toIntRange
    return Number.makeInt(r.random)
  }

//////////////////////////////////////////////////////////////////////////
// Bitwise
//////////////////////////////////////////////////////////////////////////

  ** Bitwise not: `~a`
  @Api @Axon static Number bitNot(Number a) { Number.makeInt(a.toInt.not) }

  ** Bitwise and: `a & b`
  @Api @Axon static Number bitAnd(Number a, Number b) { Number.makeInt(a.toInt.and(b.toInt)) }

  ** Bitwise or: `a | b`
  @Api @Axon static Number bitOr(Number a, Number b) { Number.makeInt(a.toInt.or(b.toInt)) }

  ** Bitwise xor: `a ^ b`
  @Api @Axon static Number bitXor(Number a, Number b) { Number.makeInt(a.toInt.xor(b.toInt)) }

  ** Bitwise right shift: `a >> b`
  @Api @Axon static Number bitShiftr(Number a, Number b) { Number.makeInt(a.toInt.shiftr(b.toInt)) }

  ** Bitwise left shift: `a << b`
  @Api @Axon static Number bitShiftl(Number a, Number b) { Number.makeInt(a.toInt.shiftl(b.toInt)) }

//////////////////////////////////////////////////////////////////////////
// Trig
//////////////////////////////////////////////////////////////////////////

  ** Return the arc cosine.
  @Api @Axon static Number acos(Number val) { Number(val.toFloat.acos) }

  ** Return the arc sine.
  @Api @Axon static Number asin(Number val) { Number(val.toFloat.asin) }

  ** Return the arc tangent.
  @Api @Axon static Number atan(Number val) { Number(val.toFloat.atan) }

  ** Converts rectangular coordinates (x, y) to polar (r, theta).
  @Api @Axon static Number atan2(Number y, Number x) { Number(Float.atan2(y.toFloat, x.toFloat)) }

  ** Return the cosine of angle in radians.
  @Api @Axon static Number cos(Number val) { Number(val.toFloat.cos) }

  ** Return the hyperbolic cosine.
  @Api @Axon static Number cosh(Number val) { Number(val.toFloat.cosh) }

  ** Return sine of angle in radians.
  @Api @Axon static Number sin(Number val) { Number(val.toFloat.sin) }

  ** Return hyperbolic sine.
  @Api @Axon static Number sinh(Number val) { Number(val.toFloat.sinh) }

  ** Return tangent of angle in radians.
  @Api @Axon static Number tan(Number val) { Number(val.toFloat.tan) }

  ** Return hyperbolic tangent.
  @Api @Axon static Number tanh(Number val) { Number(val.toFloat.tanh) }

  ** Convert angle in radians to an angle in degrees.
  @Api @Axon static Number toDegrees(Number val) { Number(val.toFloat.toDegrees) }

  ** Convert angle in degrees to an angle in radians.
  @Api @Axon static Number toRadians(Number val) { Number(val.toFloat.toRadians) }

//////////////////////////////////////////////////////////////////////////
// Statistics
//////////////////////////////////////////////////////////////////////////

  ** Fold a sample of numbers into their standard average or arithmetic
  ** mean.  This function is the same as [core::avg](avg()).  Nulls
  ** values are ignored.  Return null if no values.
  **
  ** Example:
  **
  **     [2, 4, 5, 3].fold(mean)
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::mean"] }
  static Obj? mean(Obj? val, Obj? acc)
  {
    AxonFuncs.avg(val, acc)
  }

  ** Fold a sample of numbers into their median value which is the
  ** middle value of the sorted samples.  If there are an even number
  ** of sample, then the median is the mean of the middle two.  Null
  ** values are ignored.  Return null if no values.
  **
  ** Example:
  **
  **     [2, 4, 5, 3, 1].fold(median)
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::median"] }
  static Obj? median(Obj? val, Obj? acc)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("median")
    fold := AxonFuncs.toFold("median", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Fold a sample of numbers into their RMSE (root mean square error).
  ** The RMSE function determines the RMSE between a sample set and
  ** its mean using the n-degrees of freedom RMSE:
  **
  **     RMBE = sqrt( Σ(xᵢ - median)² ) / (n - nDegrees)
  **
  ** Examples:
  **
  **     samples.fold(rootMeanSquareErr)         // unbiased zero degrees of freedom
  **     samples.fold(rootMeanSquareErr(_,_,1))  // 1 degree of freedom
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::rootMeanSquareErr"] }
  static Obj? rootMeanSquareErr(Obj? val, Obj? acc, Number nDegrees := Number.zero)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("rootMeanSquareErr", Etc.dict1("n", nDegrees))
    fold := AxonFuncs.toFold("rootMeanSquareErr", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Fold a sample of numbers into their MBE (mean bias error).
  ** The MBE function determines the MBE between a sample set and
  ** its mean:
  **
  **     MBE = Σ(xᵢ - median) / (n - nDegrees)
  **
  ** Examples:
  **
  **     samples.fold(meanBiasErr)         // unbiased zero degrees of freedom
  **     samples.fold(meanBiasErr(_,_,1))  // 1 degree of freedom
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::meanBiasErr"] }
  static Obj? meanBiasErr(Obj? val, Obj? acc, Number nDegrees := Number.zero)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("meanBiasErr", Etc.dict1("n", nDegrees))
    fold := AxonFuncs.toFold("meanBiasErr", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Fold a series of numbers into the standard deviation of a *sample*:
  **
  **     s = sqrt(Σ (xᵢ - mean)² / (n-1))
  **
  ** Example:
  **
  **     [4, 2, 5, 8, 6].fold(standardDeviation)
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::standardDeviation"] }
  static Obj? standardDeviation(Obj? val, Obj? acc)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("standardDeviation")
    fold := AxonFuncs.toFold("standardDeviation", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Fold a sample of numbers into their mode, which is the value that
  ** occurs most frequently.  If more than one value occurs most
  ** frequently, then the smallest of them is returned.  Null values are
  ** ignored.  Return null if no values.
  **
  ** Values are matched exactly, so this fold is best suited to discrete
  ** data such as setpoints or stages.  To find the most common range
  ** of a continuous value use [histogram()].
  **
  ** Example:
  **
  **     [2, 4, 4, 3, 2, 4].fold(mostFrequent)  >>  4
  @Api @Axon { meta = ["foldOn":"Number", "disKey":"ui::mode"] }
  static Obj? mostFrequent(Obj? val, Obj? acc)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("mostFrequent")
    fold := AxonFuncs.toFold("mostFrequent", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Computes the p*th* quantile of a list of numbers, according to the specified interpolation method.
  ** The value p must be a number between 0.0 to 1.0.
  **
  **  - **linear** (default): Interpolates proportionally between the two closest values
  **  - **nearest**: Rounds to the nearest data point
  **  - **lower**: Rounds to the nearest lower data point
  **  - **higher**: Rounds to the nearest higher data point
  **  - **midpoint**: Averages two nearest values
  **
  ** Usage:
  **
  **     [1,2,3].fold(quantile(p, method))
  **
  ** Examples:
  **
  **     [10,10,10,25,100].fold(quantile(0.7 )) => 22 //default to linear
  **     [10,10,10,25,100].fold(quantile(0.7, "nearest")) => 25
  **     [10,10,10,25,100].fold(quantile(0.7, "lower")) => 10
  **     [10,10,10,25,100].fold(quantile(0.7, "higher")) => 25
  **     [10,10,10,25,100].fold(quantile(0.7, "linear")) => 22 //same as no arg
  **     [10,10,10,25,100].fold(quantile(0.7, "midpoint")) => 17.5
  **
  ** Detailed Logic:
  **
  **      p: percentile (decimal 0-1)
  **      n: list size
  **      rank: p * (n-1) // this is the index of the percentile in your list
  **      // if rank is an integer, return list[rank]
  **      // if rank is not an integer, interpolate via one of the above methods (illustrated below in examples)
  **
  **      [1,2,3,4,5].percentile(0.5) => 3 // rank=2 is an int so we can index[2] directly
  **
  **      [10,10,10, 25, 100].percentile(0.7, method)
  **        rank = (0.7 * 4) => 2.8
  **
  **        //adjust rank based on method
  **        nearest =  index[3]                // => 25
  **        lower =    index[2]                // => 10
  **        higher =   index[3]                // => 25
  **
  **        //or interpolate for these methods
  **
  **        //takes the 2 closest indices and calculates midpoint
  **        midpoint = (25-10)/2 + 10          // => 17.5
  **
  **        //takes the 2 closest indices and calculates weighted average
  **        linear =   (0.2 * 10) + (0.8 * 25) // => 22
  @Api @Axon
  static Obj? quantile(Number percent, Str method := "linear")
  {
    //check boundaries
    perc := percent.toFloat
    if (perc < 0f || perc > 1f) throw ArgErr("Percent must be between 0-1")

    //this needs to return an axon::Fn equivalent to quantileFold(_,_,perc)
    return AxonContext.cur.evalToFunc("quantileFold(_,_,${percent}, \"${method}\")")
  }

  //the above func is a wrapper which takes a number percent and calls
  //this which does the calcs
  @NoDoc @Api @Axon
  static Obj? quantileFold(Obj? val, Obj? acc, Number perc, Str method)
  {
    if (val === AxonFuncs.foldStart) return Fold.createAxon("quantile", Etc.dict2("percent", perc, "method", method))
    fold := AxonFuncs.toFold("quantileFold", acc)
    if (val === AxonFuncs.foldEnd) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Compute the z-score (standard score) for each number cell of a grid:
  **
  **     z = (x - mean) / s
  **
  ** Where the mean and *sample* standard deviation `s` are computed
  ** independently for each column.  Also see [standardDeviation()].
  ** If the grid has a `ts` column, then it is passed thru.  The result
  ** has the same rows, columns, and meta as the input grid.  In addition
  ** the meta of each value column is updated with these tags:
  **   - `mean`: mean of the column
  **   - `stdDev`: sample standard deviation of the column
  **
  ** The result numbers have no unit.  Null cells are skipped.  If a
  ** column contains NA, then its mean, standard deviation, and every
  ** non-null cell is NA.  If the standard deviation of a column is
  ** zero or undefined, then every cell is null.
  **
  ** Example:
  **
  **     [{v0:4}, {v0:2}, {v0:5}, {v0:8}, {v0:6}].toGrid.zscore
  **
  **     >>> -0.447, -1.342, 0, 1.342, 0.447
  @Api @Axon
  static Grid zscore(Grid grid)
  {
    MathColTransform.zscore(grid)
  }

  ** Compute a histogram which counts how many number cells of each
  ** column fall into each bucket of the value range.  All the numbers
  ** of the grid must have the same unit.  The result is a grid shaped
  ** as follows:
  **
  **      bucket   v0               v1
  **      ------   --------------   --------------
  **        a      count v0 in a    count v1 in a  ...
  **        b      count v0 in b    count v1 in b  ...
  **      ....
  **
  ** The buckets are equal width and are shared by every column; they
  ** are computed from the min/max range of all the numbers in the
  ** grid.  The `bucket` column is the lower bound of each bucket and
  ** its meta defines the bucket width as the `interval` tag.  A number
  ** falls into a bucket when it is greater than or equal to the
  ** bucket's lower bound and less than its upper bound, except the
  ** last bucket which also includes its upper bound.  If the grid has
  ** a `ts` column it is removed.  The input's value columns and meta
  ** remain unchanged, except the cells are now counts with no unit.
  **
  ** Options:
  **   - `buckets`: number of buckets to create (default is 10)
  **   - `interval`: width of each bucket to use instead of a bucket
  **     count.  The bounds of the buckets are multiples of the interval.
  **   - `percent`: marker to compute each cell as the percentage of the
  **     column's numbers instead of a count
  **
  ** Null cells are skipped.  If a column contains NA, then every cell
  ** of that column is NA.  If the grid contains no numbers, then the
  ** result has no rows.
  **
  ** Examples:
  **
  **     // ten buckets across the range of the data
  **     read(zone and temp).hisRead(pastMonth).histogram
  **
  **     // buckets which are each 2°F wide
  **     read(zone and temp).hisRead(pastMonth).histogram({interval: 2°F})
  **
  **     // percentage of samples in each of 20 buckets
  **     readAll(zone and temp).hisRead(pastMonth).histogram({buckets: 20, percent})
  @Api @Axon
  static Grid histogram(Grid grid, Dict? opts := null)
  {
    MathHistogram(grid, opts ?: Etc.dict0).run
  }

  ** Given a grid of x, y coordinates compute the best fit linear
  ** regression equation using the ordinary least squares method.
  ** The first column of the grid is used for `x` and the second
  ** column is `y`.  Any rows without a Number for both x and y
  ** are skipped.  Any special Numbers (infinity/NaN) are skipped.
  **
  ** Options:
  **   - `x`: column name to use for x if not first column
  **   - `y`: column name to use for y if not second column
  **
  ** The resulting linear equation is:
  **
  **     yᵢ = mxᵢ + b
  **
  ** The equation is returned as a dictionary with these keys:
  **   - `m`: slope of the best fit regression line
  **   - `b`: intercept of the best fit regression line
  **   - `r2`:  R² coefficient of determination as a number between
  **     1.0 (perfect correlation) and 0.0 (no correlation)
  **   - `xmin`: minimum value of x variable in sample data
  **   - `xmax`: maximum value of x variable in sample data
  **   - `ymin`: minimum value of y variable in sample data
  **   - `ymax`: maximum value of y variable in sample data
  **
  ** Also see [matrixFitLinearRegression()] to compute a multiple linear
  ** regression.
  **
  ** Example:
  **
  **     data: [{x:1, y:2},
  **            {x:2, y:4},
  **            {x:4, y:4},
  **            {x:6, y:5}].toGrid
  **      fitLinearRegression(data)
  **
  **      >>> {m:0.4915, b: 2.1525, r2: 0.7502}
  @Api @Axon
  static Dict fitLinearRegression(Grid grid, Dict? opts := null)
  {
    // transform grid into point list, which calculates our x, y means
    points := MathPointList(grid, opts)
    xmean := points.xmean
    ymean := points.ymean

    // solve for best fit linear regression
    //  sumxy  = Σ (xᵢ - xmean) (yᵢ - ymean)
    //  sumx2  = Σ (xᵢ - xmean)²
    //  m      = sumxy / sumx2
    //  b      = ymean - m*xmean
    sumxy := 0f
    sumx2 := 0f
    xmin  := Float.posInf; xmax  := Float.negInf
    ymin  := Float.posInf; ymax  := Float.negInf
    points.each |pt|
    {
      xdiff := pt.x - xmean
      ydiff := pt.y - ymean
      sumxy += xdiff * ydiff
      sumx2 += xdiff * xdiff
      xmin = xmin.min(pt.x); xmax = xmax.max(pt.x)
      ymin = ymin.min(pt.y); ymax = ymax.max(pt.y)
    }
    m := sumxy / sumx2
    b := ymean - (m * xmean)

    // solve for coefficient of determination
    //   SStot = Σ (yᵢ - ymean)²
    //   SSerr = Σ (yᵢ - yᵣ)²
    //   R²    = 1 - SSerr / SStot
    SStot := 0f
    SSerr := 0f
    points.each |pt|
    {
      yrdiff := pt.y - (m*pt.x + b)
      ymdiff := pt.y - ymean
      SStot += ymdiff * ymdiff
      SSerr += yrdiff * yrdiff
    }
    r2 := 1f - SSerr/SStot

    // return {m, b, r2} dict
    return Etc.makeDict(["m": Number(m), "b": Number(b), "r2":Number(r2),
                         "xmin": Number(xmin), "xmax": Number(xmax),
                         "ymin": Number(ymin), "ymax": Number(ymax)])
  }

//////////////////////////////////////////////////////////////////////////
// Matrix
//////////////////////////////////////////////////////////////////////////

  ** Convert a general grid to an optimized matrix grid.  Matrixs are two
  ** dimensional grids of Numbers.  Columns are named "v0", "v1", "v2", etc.
  ** Grid meta is preserved, but not column meta.  Numbers in the resulting
  ** matrix are unitless; any units passed in are stripped.
  **
  ** The following options are supported:
  ** - nullVal (Number): replace null values in the grid with this value
  ** - naVal (Number): replace NA values in the grid with this value
  **
  ** ```
  **   toMatrix(grid, {nullVal: 0, naVal: 0})
  ** ```
  **
  ** To create a sparse or initialized matrix you can pass a Dict with the
  ** the following tags (all required)
  **
  **     toMatrix({rows:10, cols: 1000, init: 0})
  @Api @Axon static MatrixGrid toMatrix(Obj obj, Dict opts := Etc.dict0)
  {
    if (obj is MatrixGrid) return obj
    if (obj is Grid) return MatrixGrid.makeGrid(obj, opts)
    if (obj is Dict)
    {
      nrows  := (((Dict)obj)["rows"] as Number)?.toInt ?: throw ArgErr("Invalid rows: $obj")
      ncols  := (((Dict)obj)["cols"] as Number)?.toInt ?: throw ArgErr("Invalid cols: $obj")
      init   := (((Dict)obj)["init"] as Number)?.toFloat ?: throw ArgErr("Invalid init: $obj")
      matrix := Math.matrix(nrows, ncols).fill(init)
      return MatrixGrid(Etc.dict0, matrix)
    }
    throw AxonFuncs.argTypeErr("toMatrix", "obj", "Grid or Dict", obj)
  }

  ** Transpose the given matrix which is any value accepted by [toMatrix()].
  @Api @Axon static MatrixGrid matrixTranspose(Obj m)
  {
    toMatrix(m).transpose
  }

  ** Return the determinant as a unitless Number for the given matrix which
  ** is any value accepted by [toMatrix()].  The matrix must be square.
  @Api @Axon static Number matrixDeterminant(Obj m)
  {
    Number(toMatrix(m).determinant)
  }

  ** Return the inverse of the given matrix which is any value accepted by [toMatrix()].
  @Api @Axon static MatrixGrid matrixInverse(Obj m)
  {
    toMatrix(m).inverse
  }

  ** Add two matrices together and return new matrix.  The parameters may
  ** be any value supported [toMatrix()].  Matrices must have the same dimensions.
  @Api @Axon static MatrixGrid matrixAdd(Obj a, Obj b)
  {
    toMatrix(a) + toMatrix(b)
  }

  ** Subtract two matrices and return new matrix.  The parameters may
  ** be any value supported [toMatrix()].  Matrices must have the same dimensions.
  @Api @Axon static MatrixGrid matrixSub(Obj a, Obj b)
  {
    toMatrix(a) - toMatrix(b)
  }

  ** Multiply two matrices and return new matrix.  The parameters may
  ** be any value supported [toMatrix()].  Matrix `a` column count must match
  ** matrix `b` row count.
  @Api @Axon static MatrixGrid matrixMult(Obj a, Obj b)
  {
    toMatrix(a) * toMatrix(b)
  }

  ** Given a matrix of y coordinates and a matrix of multiple x coordinates
  ** compute the best fit multiple linear regression equation using
  ** the ordinary least squares method.  Both `y` and `x` may be any value
  ** accepted by [toMatrix()].
  **
  ** The resulting linear equation for r X coordinates is:
  **
  **     yᵢ = bias + b₁xᵢ₁ + b₂xᵢ₂ +...+ bᵣxᵢᵣ
  **
  ** The equation is returned as a grid.  The grid meta:
  **   - `bias`: bias or zero coefficient which is independent of any of the x factors
  **   - `r2`:  R² coefficient of determination as a number between 1.0 (perfect correlation) and 0.0 (no correlation)
  **   - `r`: the square root of R², referred to as the correlation coefficient
  **   - `rowCount`: the number of rows of data used in the correlation
  ** For each X factor there is a row with the following tags:
  **   - `b`: the correlation coefficient for the given X factor
  @Api @Axon static Grid matrixFitLinearRegression(Obj y, Obj x)
  {
    MatrixGrid.fitLinearRegression(toMatrix(y), toMatrix(x))
  }

//////////////////////////////////////////////////////////////////////////
// Calculus
//////////////////////////////////////////////////////////////////////////

  ** Integrate each value column of a time series grid over time.
  ** The grid must have a `ts` column of DateTimes; every other column
  ** is integrated independently using its own non-null samples.  Each
  ** cell is the area under the curve between the previous sample and
  ** that row, with time measured in hours.  The result has the same
  ** rows, columns, and meta as the input grid.
  **
  ** Options:
  **   - `cumulative`: marker to return the running total instead of
  **     the area of each interval
  **   - `method`: "trap" for trapezoid or "rect" for rectangle where
  **     the previous sample is held.  The default is "rect" for Bool
  **     columns and columns with a `hisMode` of "cov", otherwise "trap".
  **   - `unit`: unit name to use for the result
  **
  ** The result unit is the unit of the column multiplied by hours
  ** using the same rules as the `*` operator.  Bools are integrated
  ** as zero and one.
  **
  ** Null cells are skipped.  An NA cell results in NA, then integration
  ** restarts with the next sample; a cumulative total continues from
  ** its last value.  The first sample of a column is null, or zero if
  ** cumulative.  It is an error to integrate a column with a `hisMode`
  ** of "consumption".
  **
  ** Examples:
  **
  **     // input data (dates ignored)
  **     ts,    v0
  **     00:00, 10kW
  **     00:15, 20kW
  **     00:30, 20kW
  **
  **     integral(grid)                  // null, 3.75kWh, 5kWh
  **     integral(grid, {cumulative})    // 0kWh, 3.75kWh, 8.75kWh
  **     integral(grid, {method:"rect"}) // null, 2.5kWh, 5kWh
  @Api @Axon
  static Grid integral(Grid grid, Dict? opts := null)
  {
    MathColTransform.integral(grid, opts ?: Etc.dict0)
  }

  ** Differentiate each value column of a time series grid over time.
  ** The grid must have a `ts` column of DateTimes; every other column
  ** is differentiated independently using its own non-null samples.
  ** Each cell is the change from the previous sample divided by the
  ** elapsed time, which is the slope leading into that row.  The
  ** result has the same rows, columns, and meta as the input grid.
  **
  ** Options:
  **   - `per`: time base as Number of one with a time unit such
  **     as `1min`.  The default is `1h`.
  **   - `unit`: unit name to use for the result
  **
  ** The result unit is the unit of the column's delta divided by
  ** the time base using the same rules as the `/` operator.  Columns
  ** without a unit result in numbers without a unit.
  **
  ** Null cells are skipped.  An NA cell results in NA, then the next
  ** sample is treated as the first.  The first sample of a column
  ** is null, as is any sample with the same timestamp as the
  ** previous sample.
  **
  ** Examples:
  **
  **     // input data (dates ignored)
  **     ts,    v0
  **     00:00, 70°F
  **     00:15, 72°F
  **     00:30, 71°F
  **
  **     derivative(grid)              // null, 8°F/h, -4°F/h
  **     derivative(grid, {per:1min})  // null, 0.1333°F/min, -0.0667°F/min
  @Api @Axon
  static Grid derivative(Grid grid, Dict? opts := null)
  {
    MathColTransform.derivative(grid, opts ?: Etc.dict0)
  }

}
