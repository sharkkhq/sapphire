# Sample 2: Trace query (architecture.md §7.2)
open "dispatch.ktr"
each (events kind COMMAND_PACKET queue 3 limit 1000) {
    packet.decode emit
}
assert { losses.count 0 = } "capture incomplete"
