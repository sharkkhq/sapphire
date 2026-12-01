# Sample 5: Recorded-memory regression at a stable anchor (architecture.md §7.2)
seek anchor("sum.done", 4)
assert { mem64(sym("result")) 55 = } "wrong sum"
