# Sample 4: Cross-architecture regression (architecture.md §7.2)
diff "sum-x64.ktr" "sum-a64.ktr" align contracts map "sum.kmap"
assert { diff.unmatched 0 = } "alignment incomplete"
assert { diff.observed_divergences 0 = } "different result"
