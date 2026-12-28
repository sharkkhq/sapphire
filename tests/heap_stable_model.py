#!/usr/bin/env python3
"""Generate a freestanding randomized differential fixture for std/ds/heap.hydro stable heap.

The Python model below is the reference oracle: every emitted operation is applied to
the model first, then the fixture asserts the same result from the Sapphire assembly
implementation on native x86-64 and QEMU AArch64.
"""

import random
import sys

U64_MAX = (1 << 64) - 1
CAP = 16


class Model:
    def __init__(self):
        self.active = {}  # id -> (key, order)
        self.next_seq = 0

    def clear(self):
        self.active = {}
        self.next_seq = 0

    def push(self, key, ident):
        if ident in self.active or len(self.active) >= CAP or self.next_seq == U64_MAX:
            return False
        self.active[ident] = (key, self.next_seq)
        self.next_seq += 1
        return True

    def push_tie(self, key, ident, tie):
        if ident in self.active or len(self.active) >= CAP:
            return False
        self.active[ident] = (key, tie)
        return True

    def _min(self):
        if not self.active:
            return None
        return min((key, order, ident) for ident, (key, order) in self.active.items())

    def pop(self):
        m = self._min()
        if m is None:
            return 0, 0, False
        key, _order, ident = m
        del self.active[ident]
        return key, ident, True

    def peek(self):
        m = self._min()
        if m is None:
            return 0, 0, False
        key, _order, ident = m
        return key, ident, True

    def decrease(self, ident, new_key):
        if ident not in self.active:
            return False
        key, order = self.active[ident]
        if new_key > key:
            return False
        self.active[ident] = (new_key, order)
        return True

    def increase(self, ident, new_key):
        if ident not in self.active:
            return False
        key, order = self.active[ident]
        if new_key < key:
            return False
        self.active[ident] = (new_key, order)
        return True

    def remove(self, ident):
        if ident not in self.active:
            return 0, False
        key, _order = self.active[ident]
        del self.active[ident]
        return key, True

    def heapify(self, rows, next_seq=0):
        # rows: list of (key, id, order), caller guarantees unique in-range ids.
        self.active = {ident: (key, order) for key, ident, order in rows}
        if rows:
            max_order = max(order for _key, _ident, order in rows)
            if max_order == U64_MAX:
                self.next_seq = U64_MAX
            else:
                cand = max_order + 1
                self.next_seq = max(next_seq, cand)
        else:
            self.next_seq = next_seq


class Emitter:
    def __init__(self):
        self.lines = []
        self.checks = 0

    def line(self, text=""):
        self.lines.append(text)

    def fail(self, msg):
        self.checks = (self.checks + 1) % 240 + 1
        self.line(f"\t\t\t\t// {msg}")
        self.line(f"\t\t\t\ta0 = {self.checks}")
        self.line("\t\t\t\tinvoke fail")

    def check_imm(self, reg, expected, msg):
        self.line(f"\t\t\t\tif {reg} ~= {expected} then")
        self.line(f"\t\t\t\t\ta0 = {(self.checks + 1) % 240 + 1}")
        self.line("\t\t\t\t\tinvoke fail")
        self.line("\t\t\t\tend")
        self.checks = (self.checks + 1) % 240

    def check_reg_eq(self, left, right, msg):
        self.line(f"\t\t\t\tif {left} ~= {right} then")
        self.line(f"\t\t\t\t\ta0 = {(self.checks + 1) % 240 + 1}")
        self.line("\t\t\t\t\tinvoke fail")
        self.line("\t\t\t\tend")
        self.checks = (self.checks + 1) % 240

    def init_heap(self, cap=CAP):
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 := p4")
        self.line("\t\t\t\tinvoke heap.stable_init")
        self.check_imm("r0", 1, "stable_init")
        self.set_cfg_cap(cap)

    def set_cfg_cap(self, cap):
        self.line(f"\t\t\t\tt0 = {cap}")
        self.line("\t\t\t\tmem32[p4 + heap.StableHeapConfig.cap] = t0:32")

    def push(self, key, ident, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line(f"\t\t\t\ta1 = {key}")
        self.line(f"\t\t\t\ta2 = {ident}")
        self.line("\t\t\t\tinvoke heap.stable_push")
        self.check_imm("r0", 1 if ok else 0, msg or "push")

    def push_tie(self, key, ident, tie, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line(f"\t\t\t\ta1 = {key}")
        self.line(f"\t\t\t\ta2 = {ident}")
        self.line(f"\t\t\t\ta3 = {tie}")
        self.line("\t\t\t\tinvoke heap.stable_push_tie")
        self.check_imm("r0", 1 if ok else 0, msg or "push_tie")

    def pop(self, key, ident, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\taddr_stack @a1, frame.okey")
        self.line("\t\t\t\taddr_stack @a2, frame.oid")
        self.line("\t\t\t\tinvoke heap.stable_pop")
        self.check_imm("r0", 1 if ok else 0, msg or "pop")
        if ok:
            self.line("\t\t\t\taddr_stack @t0, frame.okey")
            self.line("\t\t\t\tt1 = mem64[t0]")
            self.check_imm("t1", key, "pop key")
            self.line("\t\t\t\taddr_stack @t0, frame.oid")
            self.line("\t\t\t\tt1 = mem32[t0]")
            self.check_imm("t1", ident, "pop id")

    def peek(self, key, ident, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\taddr_stack @a1, frame.okey")
        self.line("\t\t\t\taddr_stack @a2, frame.oid")
        self.line("\t\t\t\tinvoke heap.stable_peek")
        self.check_imm("r0", 1 if ok else 0, msg or "peek")
        if ok:
            self.line("\t\t\t\taddr_stack @t0, frame.okey")
            self.line("\t\t\t\tt1 = mem64[t0]")
            self.check_imm("t1", key, "peek key")
            self.line("\t\t\t\taddr_stack @t0, frame.oid")
            self.line("\t\t\t\tt1 = mem32[t0]")
            self.check_imm("t1", ident, "peek id")

    def remove(self, ident, key, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line(f"\t\t\t\ta1 = {ident}")
        self.line("\t\t\t\tinvoke heap.stable_remove")
        self.check_imm("r1", 1 if ok else 0, msg or "remove ok")
        if ok:
            self.check_imm("r0", key, "remove key")
        else:
            self.check_imm("r0", 0, "remove failure key")

    def decrease(self, ident, new_key, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line(f"\t\t\t\ta1 = {ident}")
        self.line(f"\t\t\t\ta2 = {new_key}")
        self.line("\t\t\t\tinvoke heap.stable_decrease_key")
        self.check_imm("r0", 1 if ok else 0, msg or "decrease_key")

    def increase(self, ident, new_key, ok, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line(f"\t\t\t\ta1 = {ident}")
        self.line(f"\t\t\t\ta2 = {new_key}")
        self.line("\t\t\t\tinvoke heap.stable_increase_key")
        self.check_imm("r0", 1 if ok else 0, msg or "increase_key")

    def clear(self, msg=""):
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_clear")

    def len_check(self, expected):
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_len")
        self.check_imm("r0", expected, "stable_len")

    def emit_random_phase(self, seed, count, explicit_ties):
        rng = random.Random(seed)
        m = Model()
        self.init_heap()
        for step in range(count):
            if not m.active:
                choice = "push_tie" if explicit_ties else "push"
            else:
                r = rng.random()
                if explicit_ties:
                    if r < 0.34:
                        choice = "push_tie"
                    elif r < 0.58:
                        choice = "pop"
                    elif r < 0.70:
                        choice = "remove"
                    elif r < 0.80:
                        choice = "decrease"
                    elif r < 0.90:
                        choice = "increase"
                    elif r < 0.97:
                        choice = "peek"
                    else:
                        choice = "clear"
                else:
                    if r < 0.32:
                        choice = "push"
                    elif r < 0.56:
                        choice = "pop"
                    elif r < 0.68:
                        choice = "remove"
                    elif r < 0.78:
                        choice = "decrease"
                    elif r < 0.88:
                        choice = "increase"
                    elif r < 0.96:
                        choice = "peek"
                    else:
                        choice = "clear"

            if choice == "clear":
                m.clear()
                self.clear()
            elif choice in ("push", "push_tie"):
                if rng.random() < 0.85:
                    ident = rng.randrange(CAP)
                    if ident in m.active:
                        # find a free id most of the time, but still test duplicates
                        free = [i for i in range(CAP) if i not in m.active]
                        if free and rng.random() < 0.8:
                            ident = rng.choice(free)
                else:
                    ident = rng.randrange(CAP)
                key = rng.randrange(8)
                if choice == "push":
                    ok = m.push(key, ident)
                    self.push(key, ident, ok, f"rand step {step}")
                else:
                    tie = rng.randrange(4)
                    ok = m.push_tie(key, ident, tie)
                    self.push_tie(key, ident, tie, ok, f"rand step {step}")
            elif choice == "pop":
                key, ident, ok = m.pop()
                self.pop(key, ident, ok, f"rand step {step}")
            elif choice == "peek":
                key, ident, ok = m.peek()
                self.peek(key, ident, ok, f"rand step {step}")
            elif choice == "remove":
                if rng.random() < 0.8 and m.active:
                    ident = rng.choice(list(m.active))
                else:
                    ident = rng.randrange(CAP)
                key, ok = m.remove(ident)
                self.remove(ident, key, ok, f"rand step {step}")
            elif choice == "decrease":
                if rng.random() < 0.85 and m.active:
                    ident = rng.choice(list(m.active))
                    old_key = m.active[ident][0]
                    if rng.random() < 0.8:
                        new_key = rng.randrange(old_key + 1)
                    else:
                        new_key = old_key + rng.randrange(1, 3)
                else:
                    ident = rng.randrange(CAP)
                    new_key = rng.randrange(8)
                ok = m.decrease(ident, new_key)
                self.decrease(ident, new_key, ok, f"rand step {step}")
            elif choice == "increase":
                if rng.random() < 0.85 and m.active:
                    ident = rng.choice(list(m.active))
                    old_key = m.active[ident][0]
                    if rng.random() < 0.8:
                        new_key = old_key + rng.randrange(8)
                    else:
                        new_key = max(0, old_key - rng.randrange(1, 3))
                else:
                    ident = rng.randrange(CAP)
                    new_key = rng.randrange(8)
                ok = m.increase(ident, new_key)
                self.increase(ident, new_key, ok, f"rand step {step}")
            self.len_check(len(m.active))

    def emit_deterministic(self):
        # 1. Stable insertion order with equal keys.
        self.init_heap()
        m = Model()
        for key, ident in [(5, 1), (5, 2), (5, 3), (4, 4), (5, 5)]:
            ok = m.push(key, ident)
            self.push(key, ident, ok, "stable insert")
        for _ in range(5):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "stable insert pop")

        # 2. Updates preserve insertion order.
        self.init_heap()
        m = Model()
        for key, ident in [(5, 1), (5, 2), (5, 3)]:
            ok = m.push(key, ident)
            self.push(key, ident, ok, "update setup")
        ok = m.decrease(3, 5)
        self.decrease(3, 5, ok, "equal decrease keeps order")
        ok = m.decrease(2, 4)
        self.decrease(2, 4, ok, "decrease moves ahead")
        key, ident, ok = m.pop()
        self.pop(key, ident, ok, "update pop 1")
        ok = m.increase(2, 5)
        self.increase(2, 5, ok, "increase restores key, keeps order")
        for _ in range(3):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "update pop order")

        # 3. Remove and reinsert gets a fresh sequence.
        self.init_heap()
        m = Model()
        for key, ident in [(5, 1), (5, 2), (5, 3)]:
            ok = m.push(key, ident)
            self.push(key, ident, ok, "remove/reinsert setup")
        key, ok = m.remove(1)
        self.remove(1, key, ok, "remove head")
        key, ok = m.remove(1)
        self.remove(1, key, ok, "remove missing")
        ok = m.push(5, 1)
        self.push(5, 1, ok, "reinsert gets fresh sequence")
        for _ in range(3):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "remove/reinsert pop")

        # 4. Caller-supplied tie-break with deterministic id fallback.
        self.init_heap()
        m = Model()
        for key, ident, tie in [(5, 1, 10), (5, 2, 5), (5, 3, 5), (5, 4, 7)]:
            ok = m.push_tie(key, ident, tie)
            self.push_tie(key, ident, tie, ok, "explicit tie setup")
        for _ in range(4):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "explicit tie pop")
        # Explicit ties do not consume next_seq: auto push starts at order 0.
        ok = m.push(5, 5)
        self.push(5, 5, ok, "auto push after ties")
        key, ident, ok = m.pop()
        self.pop(key, ident, ok, "auto push after ties pop")

        # 5. Sequence exhaustion: auto push fails unchanged; explicit tie still works.
        self.init_heap()
        m = Model()
        ok = m.push(7, 1)
        self.push(7, 1, ok, "overflow setup")
        self.line("\t\t\t\tmovi @t0, 0xFFFFFFFFFFFFFFFF")
        self.line("\t\t\t\tmem64[p0 + heap.StableIndexedHeap.next_seq] = t0")
        m.next_seq = U64_MAX
        ok = m.push(3, 2)
        self.push(3, 2, ok, "exhausted auto push rejected")
        key, ident, ok = m.peek()
        self.peek(key, ident, ok, "exhausted heap unchanged")
        ok = m.push_tie(2, 3, 99)
        self.push_tie(2, 3, 99, ok, "explicit tie while exhausted")
        for _ in range(2):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "exhausted pop")

        # 6. Capacity overflow leaves the heap unchanged.
        self.init_heap()
        m = Model()
        for i in range(CAP):
            ok = m.push(i, i)
            self.push(i, i, ok, "capacity fill")
        ok = m.push(99, CAP)
        self.push(99, CAP, ok, "capacity overflow rejected")
        key, ident, ok = m.peek()
        self.peek(key, ident, ok, "capacity overflow unchanged")
        self.len_check(len(m.active))

        # 7. Heapify uses caller-supplied orders and advances next_seq.
        self.init_heap()
        rows = [
            (50, 1, 30),
            (20, 2, 10),
            (50, 3, 5),
            (10, 4, 40),
            (20, 5, 20),
            (50, 6, 1),
            (20, 7, 10),
            (10, 8, 50),
        ]
        for slot, (key, ident, order) in enumerate(rows):
            self.line(f"\t\t\t\tt0 = {key}")
            self.line(f"\t\t\t\tmem64[p1 + {slot * 16}] = t0")
            self.line(f"\t\t\t\tt0 = {ident}")
            self.line(f"\t\t\t\tmem32[p1 + {slot * 16 + 8}] = t0:32")
            self.line(f"\t\t\t\tt0 = {order}")
            self.line(f"\t\t\t\tmem64[p3 + {slot * 8}] = t0")
        self.line(f"\t\t\t\tt0 = {len(rows)}")
        self.line("\t\t\t\tmem32[p0 + heap.StableIndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 1, "heapify")
        m.heapify(rows)
        # next_seq advanced to 51; push key 10 gets order 51 and follows order 40/50.
        ok = m.push(10, 9)
        self.push(10, 9, ok, "push after heapify")
        key, ok = m.remove(5)
        self.remove(5, key, ok, "remove after heapify")
        while m.active:
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "heapify pop")
        self.len_check(0)

        # 7b. Heapify with U64_MAX order saturates next_seq (auto push rejected).
        self.init_heap()
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem64[p1 + 0] = t0")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p1 + 8] = t0:32")
        self.line("\t\t\t\tmovi @t0, 0xFFFFFFFFFFFFFFFF")
        self.line("\t\t\t\tmem64[p3 + 0] = t0")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p0 + heap.StableIndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 1, "heapify max order")
        m2 = Model()
        m2.heapify([(1, 1, U64_MAX)])
        ok = m2.push(0, 2)
        self.push(0, 2, ok, "heapify exhausted auto push rejected")
        ok = m2.push_tie(0, 2, 0)
        self.push_tie(0, 2, 0, ok, "heapify exhausted explicit tie")
        for _ in range(2):
            key, ident, ok = m2.pop()
            self.pop(key, ident, ok, "heapify saturation pop")

        # 8. Clear resets length, next_seq, and pos_map.
        self.init_heap()
        m = Model()
        for key, ident in [(5, 1), (4, 2), (5, 3)]:
            ok = m.push(key, ident)
            self.push(key, ident, ok, "clear setup")
        m.clear()
        self.clear()
        self.len_check(0)
        ok = m.push(5, 1)
        self.push(5, 1, ok, "clear reset sequence")
        ok = m.push(5, 2)
        self.push(5, 2, ok, "clear reset sequence 2")
        for _ in range(2):
            key, ident, ok = m.pop()
            self.pop(key, ident, ok, "clear pop")

        # 9. Invalid/null arguments and handle failures.
        self.line("\t\t\t\ta0 = 0")
        self.line("\t\t\t\ta1 := p4")
        self.line("\t\t\t\tinvoke heap.stable_init")
        self.check_imm("r0", 0, "init null h")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 0")
        self.line("\t\t\t\tinvoke heap.stable_init")
        self.check_imm("r0", 0, "init null cfg")
        self.line("\t\t\t\tt0 = 0")
        self.line("\t\t\t\tmem64[p4 + heap.StableHeapConfig.order] = t0")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 := p4")
        self.line("\t\t\t\tinvoke heap.stable_init")
        self.check_imm("r0", 0, "init null order")
        self.line("\t\t\t\tt0 = 0")
        self.line("\t\t\t\tmem64[p4 + heap.StableHeapConfig.entries] = t0")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 := p4")
        self.line("\t\t\t\tinvoke heap.stable_init")
        self.check_imm("r0", 0, "init null entries")
        # restore cfg fields
        self.line("\t\t\t\tmem64[p4 + heap.StableHeapConfig.entries] = p1")
        self.line("\t\t\t\tmem64[p4 + heap.StableHeapConfig.order] = p3")
        self.init_heap()
        self.line("\t\t\t\ta0 = 0")
        self.line("\t\t\t\tinvoke heap.stable_len")
        self.check_imm("r0", 0, "null len")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\taddr_stack @a1, frame.okey")
        self.line("\t\t\t\taddr_stack @a2, frame.oid")
        self.line("\t\t\t\tinvoke heap.stable_pop")
        self.check_imm("r0", 0, "empty pop")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\taddr_stack @a1, frame.okey")
        self.line("\t\t\t\taddr_stack @a2, frame.oid")
        self.line("\t\t\t\tinvoke heap.stable_peek")
        self.check_imm("r0", 0, "empty peek")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\tinvoke heap.stable_remove")
        self.check_imm("r1", 0, "remove missing")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\ta2 = 0")
        self.line("\t\t\t\tinvoke heap.stable_decrease_key")
        self.check_imm("r0", 0, "decrease missing")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\ta2 = 0")
        self.line("\t\t\t\tinvoke heap.stable_increase_key")
        self.check_imm("r0", 0, "increase missing")
        # heapify rejects len > cap and duplicate ids
        self.line(f"\t\t\t\tt0 = {CAP + 1}")
        self.line("\t\t\t\tmem32[p0 + heap.StableIndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 0, "heapify len > cap")
        self.init_heap()
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem64[p1 + 0] = t0")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p1 + 8] = t0:32")
        self.line("\t\t\t\tmem64[p1 + 16] = t0")
        self.line("\t\t\t\tmem32[p1 + 24] = t0:32")
        self.line("\t\t\t\tt0 = 2")
        self.line("\t\t\t\tmem32[p0 + heap.StableIndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 0, "heapify duplicate id")

    def _emit_entries(self, rows):
        for slot, (key, ident, order) in enumerate(rows):
            self.line(f"\t\t\t\tt0 = {key}")
            self.line(f"\t\t\t\tmem64[p1 + {slot * 16}] = t0")
            self.line(f"\t\t\t\tt0 = {ident}")
            self.line(f"\t\t\t\tmem32[p1 + {slot * 16 + 8}] = t0:32")
            self.line(f"\t\t\t\tt0 = {order}")
            self.line(f"\t\t\t\tmem64[p3 + {slot * 8}] = t0")

    def _check_pmap_none(self, ids, msg):
        self.line("\t\t\t\tmovi @t1, 0xFFFFFFFF")
        for ident in ids:
            self.line(f"\t\t\t\tt0 = mem32[p2 + {ident * 4}]")
            self.check_reg_eq("t0", "t1", msg)

    def emit_regressions(self):
        # Stable heapify duplicate rejection must leave entries/order/next_seq/pos_map unchanged.
        self.init_heap()
        rows = [(5, 1, 10), (7, 2, 20), (3, 1, 30)]
        self._emit_entries(rows)
        self.line("\t\t\t\tt0 = 3")
        self.line("\t\t\t\tmem32[p0 + heap.StableIndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 0, "stable heapify duplicate rejected")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_len")
        self.check_imm("r0", 3, "stable heapify rejection keeps len")
        for slot, (key, ident, order) in enumerate(rows):
            self.line(f"\t\t\t\tt0 = mem64[p1 + {slot * 16}]")
            self.check_imm("t0", key, "stable heapify rejection keeps key")
            self.line(f"\t\t\t\tt0 = mem32[p1 + {slot * 16 + 8}]")
            self.check_imm("t0", ident, "stable heapify rejection keeps id")
            self.line(f"\t\t\t\tt0 = mem64[p3 + {slot * 8}]")
            self.check_imm("t0", order, "stable heapify rejection keeps order")
        self.line("\t\t\t\tt0 = mem64[p0 + heap.StableIndexedHeap.next_seq]")
        self.check_imm("t0", 0, "stable heapify rejection keeps next_seq")
        self._check_pmap_none((0, 1, 2), "stable heapify rejection restores pos_map")

        # Old indexed_heapify duplicate rejection uses the same shared restore path.
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 := p1")
        self.line("\t\t\t\ta2 = 16")
        self.line("\t\t\t\ta3 := p2")
        self.line("\t\t\t\tinvoke heap.indexed_init")
        self.check_imm("r0", 1, "indexed_init regression")
        self._emit_entries(rows)
        self.line("\t\t\t\tt0 = 3")
        self.line("\t\t\t\tmem32[p0 + heap.IndexedHeap.len] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.indexed_heapify")
        self.check_imm("r0", 0, "indexed heapify duplicate rejected")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.indexed_len")
        self.check_imm("r0", 3, "indexed heapify rejection keeps len")
        for slot, (key, ident, _order) in enumerate(rows):
            self.line(f"\t\t\t\tt0 = mem64[p1 + {slot * 16}]")
            self.check_imm("t0", key, "indexed heapify rejection keeps key")
            self.line(f"\t\t\t\tt0 = mem32[p1 + {slot * 16 + 8}]")
            self.check_imm("t0", ident, "indexed heapify rejection keeps id")
        self._check_pmap_none((0, 1, 2), "indexed heapify rejection restores pos_map")

        # Stale pos_map identity check: stable handle ops reject without mutation.
        self.init_heap()
        self.push(5, 1, True, "stale stable setup")
        self.push(6, 2, True, "stale stable setup 2")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 1, "stable heapify accepts an existing map")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p1 + 24] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\tinvoke heap.stable_heapify")
        self.check_imm("r0", 0, "duplicate on rebuild rejected")
        self.line("\t\t\t\tt0 = mem32[p2 + 4]")
        self.check_imm("t0", 0, "first position untouched on failed rebuild")
        self.line("\t\t\t\tt0 = mem32[p2 + 8]")
        self.check_imm("t0", 1, "second position untouched on failed rebuild")
        self.line("\t\t\t\tt0 = 2")
        self.line("\t\t\t\tmem32[p1 + 24] = t0:32")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p2 + 4] = t0:32")
        self.decrease(1, 4, False, "stale stable decrease rejected")
        self.increase(1, 7, False, "stale stable increase rejected")
        self.remove(1, 0, False, "stale stable remove rejected")
        self.peek(5, 1, True, "stale stable heap unchanged")
        self.line("\t\t\t\tt0 = 0")
        self.line("\t\t\t\tmem32[p2 + 4] = t0:32")
        self.pop(5, 1, True, "stale stable pop 1")
        self.pop(6, 2, True, "stale stable pop 2")

        # Same stale pos_map identity check for old IndexedHeap.
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 := p1")
        self.line("\t\t\t\ta2 = 16")
        self.line("\t\t\t\ta3 := p2")
        self.line("\t\t\t\tinvoke heap.indexed_init")
        self.check_imm("r0", 1, "stale indexed init")
        for key, ident in ((5, 1), (6, 2)):
            self.line("\t\t\t\ta0 := p0")
            self.line(f"\t\t\t\ta1 = {key}")
            self.line(f"\t\t\t\ta2 = {ident}")
            self.line("\t\t\t\tinvoke heap.indexed_push")
            self.check_imm("r0", 1, "stale indexed push")
        self.line("\t\t\t\tt0 = 1")
        self.line("\t\t\t\tmem32[p2 + 4] = t0:32")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\ta2 = 4")
        self.line("\t\t\t\tinvoke heap.decrease_key")
        self.check_imm("r0", 0, "stale indexed decrease rejected")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\ta2 = 7")
        self.line("\t\t\t\tinvoke heap.indexed_increase_key")
        self.check_imm("r0", 0, "stale indexed increase rejected")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\ta1 = 1")
        self.line("\t\t\t\tinvoke heap.indexed_remove")
        self.check_imm("r1", 0, "stale indexed remove rejected")
        self.check_imm("r0", 0, "stale indexed remove failure key")
        self.line("\t\t\t\ta0 := p0")
        self.line("\t\t\t\taddr_stack @a1, frame.okey")
        self.line("\t\t\t\taddr_stack @a2, frame.oid")
        self.line("\t\t\t\tinvoke heap.indexed_peek")
        self.check_imm("r0", 1, "stale indexed peek")
        self.line("\t\t\t\taddr_stack @t0, frame.okey")
        self.line("\t\t\t\tt1 = mem64[t0]")
        self.check_imm("t1", 5, "stale indexed heap unchanged key")
        self.line("\t\t\t\taddr_stack @t0, frame.oid")
        self.line("\t\t\t\tt1 = mem32[t0]")
        self.check_imm("t1", 1, "stale indexed heap unchanged id")
        self.line("\t\t\t\tt0 = 0")
        self.line("\t\t\t\tmem32[p2 + 4] = t0:32")
        for key, ident in ((5, 1), (6, 2)):
            self.line("\t\t\t\ta0 := p0")
            self.line("\t\t\t\taddr_stack @a1, frame.okey")
            self.line("\t\t\t\taddr_stack @a2, frame.oid")
            self.line("\t\t\t\tinvoke heap.indexed_pop")
            self.check_imm("r0", 1, "stale indexed pop")
            self.line("\t\t\t\taddr_stack @t0, frame.okey")
            self.line("\t\t\t\tt1 = mem64[t0]")
            self.check_imm("t1", key, "stale indexed pop key")
            self.line("\t\t\t\taddr_stack @t0, frame.oid")
            self.line("\t\t\t\tt1 = mem32[t0]")
            self.check_imm("t1", ident, "stale indexed pop id")

    def render(self):
        prologue = """import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/ds/heap.hydro" as heap

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit heap.indexed
emit heap.stable

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

align 16
exit_code:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(okey: u64, oid: u32), align 16
            addr.near @p0, g_heap
            addr.near @p1, g_entries
            addr.near @p2, g_pmap
            addr.near @p3, g_order
            addr.near @p4, g_cfg
            mem64[p4 + heap.StableHeapConfig.entries] = p1
            mem64[p4 + heap.StableHeapConfig.pos_map] = p2
            mem64[p4 + heap.StableHeapConfig.order] = p3
            t0 = 16
            mem32[p4 + heap.StableHeapConfig.cap] = t0:32
"""
        epilogue = """            a0 = 0
            invoke exit_code
        end
    end

align 4096
text_end:
rw_start:
g_heap:
    qword 0, 0, 0, 0, 0, 0
g_cfg:
    qword 0, 0, 0, 0
g_entries:
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
g_pmap:
    qword 0, 0, 0, 0, 0, 0, 0, 0
g_order:
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
file_end:
mem_end:
"""
        # replace fail call name with exit_code
        body = "\n".join(self.lines).replace("invoke fail", "invoke exit_code")
        return prologue + body + "\n" + epilogue


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: heap_stable_model.py <out.asm>")
    em = Emitter()
    em.emit_random_phase(seed=0x295A, count=300, explicit_ties=False)
    em.emit_random_phase(seed=0x295B, count=200, explicit_ties=True)
    em.emit_deterministic()
    em.emit_regressions()
    with open(sys.argv[1], "w", encoding="utf-8") as f:
        f.write(em.render())


if __name__ == "__main__":
    main()
