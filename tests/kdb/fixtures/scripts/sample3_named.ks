# Sample 3: Named deterministic predicate + on hook (architecture.md §7.2)
: bad_return ( -- bool ) { reg.rax 0 != }
on contract.exit("sum") if { bad_return } {
    regs emit
    contract.report emit
}
