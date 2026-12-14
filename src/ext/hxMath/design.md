# hxMath Design

## Column transforms

`integral`, `derivative`, and `zscore` are grid-to-grid column transforms.
The Axon entry points in `MathFuncs` are one-liners; all the work is in
`MathColTransform.fan`.

### Key types

- `MathColTransform`: abstract base. `run` is the single choke point which reads
  each column into a list, calls `onCol` for every value column, and
  assembles the result grid. The `ts` column is passed thru untouched.
- `MathCol`: working state for one value column: input cells, output
  cells (pre-sized, all null), mutable col meta, and the unit of the
  first sample.
- `IntegralTransform`, `DerivativeTransform`, `ZScoreTransform`: each
  implements only `onCol`.

### Rules

These hold for every transform, so a new one only has to fill `c.out`:

- **Columns are independent.** A column is walked over its own non-null
  samples. Nothing interpolates; a null cell in means a null cell out.
  This is what makes multi-column grids with unaligned timestamps safe,
  and it keeps the pod free of any dependency on the his extension.
- **Same shape out as in.** Rows, columns, grid meta, and col meta are
  preserved. A cell that cannot be computed (first sample, zero time
  step) is null rather than dropping the row.
- **Units are resolved once per column**, never per cell, using the
  static unit methods on `Number` (`multUnit`, `divUnit`, `minusUnit`).
  Results therefore carry exactly the unit the Axon `*`, `/`, and `-`
  operators would produce, including custom `_a_b` units when the unit
  database has no match. The one exception is the derivative of a
  unitless column, which stays unitless: `divUnit` would label it with
  the time unit. If the col meta has a `unit` tag it is kept in sync.

### NA

NA handling follows the nearest existing precedent rather than one rule:

- `integral` and `derivative` are local computations, so they behave
  like `hisCuSum`: the NA cell is NA, and the next sample starts over.
  A cumulative total carries on from its last value.
- `zscore` depends on a fold of the whole column, so it behaves like
  the folds: one NA makes the mean, standard deviation, and every
  non-null cell NA.

### Integration method

Rectangle (previous sample held) and trapezoid correspond to the `cov`
and linear interpretations of `hisMode`, so the default is read from
col meta and each column of a mixed grid gets the right method. Bool
columns are always rectangle by default. A `consumption` column is
rejected because its values are already per-interval totals.

## Histogram

`histogram` is implemented by `MathHistogram`. It is not a
`MathColTransform` because it breaks the "same shape out as in" rule:
the rows of the result are buckets, not samples.

- **Buckets are shared by every column.** The range is the min/max of
  all the numbers in the grid, so the counts of each column line up on
  one `bucket` column. This follows the shape of `hisDurProfile` and is why
  the grid must have a uniform unit.
- **The last bucket includes its upper bound.** Every other bucket is
  `[lower, upper)`. Without this the max value of the grid would never
  be counted.
- **Counting is a fold of the whole column**, so NA follows the folds:
  one NA makes every cell of that column NA. NA never affects the
  bucket range. Special numbers (NaN, infinity) are skipped.
- **Only sample counts.** Time spent in a bucket is a history concern
  (see `hisDurProfile` and `hisFindPeriods`) and would require a
  dependency on the his extension.

The `mostFrequent` fold computes the mode and matches exact values. A
bucketed mode is the row of a histogram with the largest count, so
there is no separate function.
