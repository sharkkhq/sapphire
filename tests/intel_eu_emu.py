#!/usr/bin/env python3
"""Independent Intel EU (Gen9 / Gen12 / Xe / Xe2) Decoder, Static Silicon Hazard Linter
& Multi-Thread Workgroup SIMD8/SIMD16 Emulator.

Driven directly from upstream Mesa's bitfield definitions:
  - /tmp/opencode/mesa-intel/src/intel/compiler/gen/pre_xe.json
  - /tmp/opencode/mesa-intel/src/intel/compiler/gen/xe.json
  - /tmp/opencode/mesa-intel/src/intel/compiler/gen/gen_opcodes.py
  - gen_encoding.cpp, gen_encoding_pre_xe.cpp, brw_reg_type.c, gen_enums.h
with a complete embedded parsed-table fallback when /tmp/opencode/mesa-intel is absent.

Targets:
  - ISA_GEN9  = 0  (Pre_Xe, 32B GRF, SIMD8, CURBE payload, HDC1 A64, Thread Spawner EOT)
  - ISA_GEN12 = 1  (Xe 12.0, 32B GRF, SIMD8, CURBE payload, HDC1 A64, Thread Spawner EOT, SWSB)
  - ISA_XE    = 2  (Xe 12.5, 32B GRF, SIMD8, COMPUTE_WALKER + LSC UGM/SLM, Gateway EOT, SWSB)
  - ISA_XE2   = 3  (Xe2 20,  64B GRF, SIMD16, COMPUTE_WALKER + LSC UGM/SLM, Gateway EOT, 10b SWSB)
"""

import importlib.util
import json
import math
import os
import struct

MASK32 = 0xFFFFFFFF
MASK64 = 0xFFFFFFFFFFFFFFFF

ISA_GEN9 = 0
ISA_GEN12 = 1
ISA_XE = 2
ISA_XE2 = 3

ISA_INFO = {
    ISA_GEN9:  {"name": "gen9",  "profile": "Pre_Xe", "op_key": "pre_xe", "grf_bytes": 32, "simd": 8,  "ver": 9,  "verx10": 90,  "has_lsc": False, "has_swsb": False},
    ISA_GEN12: {"name": "gen12", "profile": "Xe",     "op_key": "xe",     "grf_bytes": 32, "simd": 8,  "ver": 12, "verx10": 120, "has_lsc": False, "has_swsb": True},
    ISA_XE:    {"name": "xe",    "profile": "Xe",     "op_key": "xe",     "grf_bytes": 32, "simd": 8,  "ver": 12, "verx10": 125, "has_lsc": True,  "has_swsb": True},
    ISA_XE2:   {"name": "xe2",   "profile": "Xe2",    "op_key": "xe2",    "grf_bytes": 64, "simd": 16, "ver": 20, "verx10": 200, "has_lsc": True,  "has_swsb": True},
}

# ---- Mesa SFID, Sync, Math, Condition, Predicate, ARF, LSC & HDC Enums (gen_enums.h) ----

SFID_NULL = 0
SFID_SAMPLER = 2
SFID_MESSAGE_GATEWAY = 3
SFID_HDC2 = 4
SFID_RENDER_CACHE = 5
SFID_URB = 6
SFID_THREAD_SPAWNER = 7
SFID_HDC_RO = 9
SFID_HDC0 = 10
SFID_PIXEL_INTERPOLATOR = 11
SFID_HDC1 = 12
SFID_TGM = 13
SFID_SLM = 14
SFID_UGM = 15

SYNC_NOP = 0x0
SYNC_ALLRD = 0x2
SYNC_ALLWR = 0x3
SYNC_FENCE = 0xD
SYNC_BAR = 0xE
SYNC_HOST = 0xF

MATH_INV = 1
MATH_LOG = 2
MATH_EXP = 3
MATH_SQRT = 4
MATH_RSQ = 5
MATH_SIN = 6
MATH_COS = 7
MATH_FDIV = 9
MATH_POW = 10
MATH_INT_DIV_BOTH = 11
MATH_INT_DIV_QUOTIENT = 12
MATH_INT_DIV_REMAINDER = 13

COND_NONE = 0
COND_ZE = 1
COND_NZ = 2
COND_GT = 3
COND_GE = 4
COND_LT = 5
COND_LE = 6
COND_OV = 8
COND_UN = 9

PRED_NONE = 0
PRED_NORMAL = 1
PRED_ANYV = 2
PRED_ALLV = 3
PRED_ANY2H = 4
PRED_ALL2H = 5
PRED_ANY4H = 6
PRED_ALL4H = 7
PRED_ANY8H = 8
PRED_ALL8H = 9
PRED_ANY16H = 10
PRED_ALL16H = 11
PRED_ANY32H = 12
PRED_ALL32H = 13

ARF_NULL = 0x00
ARF_ADDRESS = 0x10
ARF_ACCUMULATOR = 0x20
ARF_FLAG = 0x30
ARF_MASK = 0x40
ARF_SCALAR = 0x60
ARF_STATE = 0x70
ARF_CONTROL = 0x80
ARF_NOTIFICATION_COUNT = 0x90
ARF_IP = 0xA0

LSC_OP_LOAD = 0
LSC_OP_LOAD_CMASK = 2
LSC_OP_STORE = 4
LSC_OP_STORE_CMASK = 6
LSC_OP_ATOMIC_INC = 8
LSC_OP_ATOMIC_DEC = 9
LSC_OP_ATOMIC_LOAD = 10
LSC_OP_ATOMIC_STORE = 11
LSC_OP_ATOMIC_ADD = 12
LSC_OP_ATOMIC_SUB = 13
LSC_OP_ATOMIC_MIN = 14
LSC_OP_ATOMIC_MAX = 15
LSC_OP_ATOMIC_UMIN = 16
LSC_OP_ATOMIC_UMAX = 17
LSC_OP_ATOMIC_CMPXCHG = 18
LSC_OP_ATOMIC_FADD = 19
LSC_OP_ATOMIC_FSUB = 20
LSC_OP_ATOMIC_FMIN = 21
LSC_OP_ATOMIC_FMAX = 22
LSC_OP_ATOMIC_FCMPXCHG = 23
LSC_OP_ATOMIC_AND = 24
LSC_OP_ATOMIC_OR = 25
LSC_OP_ATOMIC_XOR = 26
LSC_OP_FENCE = 31

LSC_ADDR_SIZE_A16 = 1
LSC_ADDR_SIZE_A32 = 2
LSC_ADDR_SIZE_A64 = 3

LSC_DATA_SIZE_D8 = 0
LSC_DATA_SIZE_D16 = 1
LSC_DATA_SIZE_D32 = 2
LSC_DATA_SIZE_D64 = 3
LSC_DATA_SIZE_D8U32 = 4
LSC_DATA_SIZE_D16U32 = 5

LSC_VECT_ELEMS = [1, 2, 3, 4, 8, 16, 32, 64]

HDC1_UNTYPED_READ = 0x01
HDC1_UNTYPED_ATOMIC = 0x02
HDC1_UNTYPED_WRITE = 0x09
HDC1_A64_SCATTERED_READ = 0x10
HDC1_A64_UNTYPED_READ = 0x11
HDC1_A64_UNTYPED_ATOMIC = 0x12
HDC1_A64_OWORD_READ = 0x14
HDC1_A64_OWORD_WRITE = 0x15
HDC1_A64_UNTYPED_WRITE = 0x19
HDC1_A64_SCATTERED_WRITE = 0x1A
HDC1_UNTYPED_ATOMIC_FLOAT = 0x1B
HDC1_A64_UNTYPED_ATOMIC_FLOAT = 0x1D

HDC0_DWORD_SCATTERED_READ = 3
HDC0_BYTE_SCATTERED_READ = 4
HDC0_MEMORY_FENCE = 7
HDC0_DWORD_SCATTERED_WRITE = 11
HDC0_BYTE_SCATTERED_WRITE = 12

AOP_AND = 1
AOP_OR = 2
AOP_XOR = 3
AOP_MOV = 4
AOP_INC = 5
AOP_DEC = 6
AOP_ADD = 7
AOP_SUB = 8
AOP_REVSUB = 9
AOP_IMAX = 10
AOP_IMIN = 11
AOP_UMAX = 12
AOP_UMIN = 13
AOP_CMPWR = 14
AOP_PREDEC = 15

AOP_FMAX = 1
AOP_FMIN = 2
AOP_FCMPWR = 3
AOP_FADD = 4

TYPE_BYTES = {
    "UB": 1, "B": 1, "UW": 2, "W": 2, "UD": 4, "D": 4, "UQ": 8, "Q": 8,
    "HF": 2, "F": 4, "DF": 8, "BF": 2, "UV": 4, "V": 4, "VF": 4,
}
INT_TYPES = {"UB", "B", "UW", "W", "UD", "D", "UQ", "Q", "UV", "V"}
FLOAT_TYPES = {"HF", "F", "DF", "BF", "VF"}
SIGNED_TYPES = {"B", "W", "D", "Q"}

# ---- Embedded Mesa Parsed-Table Fallback (exact mirror of pre_xe.json, xe.json, gen_opcodes.py) ----

_FALLBACK_PRE_XE = {
    "fields": {
        "HW_OPCODE": [6, 0], "CONTROLS": [31, 8], "OPERAND_CONTROLS": [63, 32], "SOURCES": [127, 64],
        "DEBUG_CONTROL": [30, 30], "MATH_FC": [27, 24],
        "BRANCH_SRC1_FILE": [90, 89], "BRANCH_SRC1_TYPE": [94, 91],
        "BRANCH_UIP": [95, 64], "BRANCH_JIP": [127, 96],
        "SEND_CONTROLS_A": [23, 8], "SEND_SFID": [27, 24], "SEND_CONTROLS_B": [31, 28],
        "SEND_EX_DESC_IS_REG": [61, 61], "SEND_DESC_IS_REG": [77, 77], "SEND_MSG": [127, 96],
        "SENDS_FLAG_SUBNR": [32, 32], "SENDS_FLAG_NR": [33, 33], "SENDS_NO_MASK": [34, 34],
        "SENDS_DST_FILE": [35, 35], "SENDS_SRC1_FILE": [36, 36], "SENDS_DST_TYPE": [40, 37],
        "SENDS_SRC1_NR": [51, 44], "SENDS_DST_SUBNR": [52, 52], "SENDS_DST_NR": [60, 53],
        "SENDS_SRC0_SUBNR": [68, 68], "SENDS_SRC0_NR": [76, 69], "SENDS_SRC0_ADDR_MODE": [79, 79],
        "SENDS_DST_ADDR_MODE": [63, 63],
        "THREE_FLAG_SUBNR": [32, 32], "THREE_FLAG_NR": [33, 33], "THREE_NO_MASK": [34, 34],
        "THREE_SRC2_TYPE": [35, 35], "THREE_SRC1_TYPE": [36, 36],
        "THREE_SRC0_ABS": [37, 37], "THREE_SRC0_NEGATE": [38, 38],
        "THREE_SRC1_ABS": [39, 39], "THREE_SRC1_NEGATE": [40, 40],
        "THREE_SRC2_ABS": [41, 41], "THREE_SRC2_NEGATE": [42, 42],
        "THREE_SRC_TYPE": [45, 43], "THREE_DST_TYPE": [48, 46],
        "THREE_DST_WRITEMASK": [52, 49], "THREE_DST_SUBNR": [55, 53], "THREE_DST_NR": [63, 56],
        "THREE_SRC0_OPERAND": [84, 64], "THREE_SRC1_OPERAND": [105, 85], "THREE_SRC2_OPERAND": [126, 106],
    },
    "sub-fields": {
        "SRC0_OPERAND": [24, 0], "SRC1_FILE": [26, 25], "SRC1_TYPE": [30, 27], "SRC1_OPERAND": [56, 32],
        "IMM_32": [63, 32], "IMM_64": [63, 0],
        "ACCESS_MODE": [0, 0], "NO_DD_CLEAR": [1, 1], "NO_DD_CHECK": [2, 2],
        "NIB_CONTROL": [3, 3], "QTR_CONTROL": [5, 4], "THREAD_CONTROL": [7, 6],
        "PRED_CONTROL": [11, 8], "PRED_INV": [12, 12], "EXEC_SIZE": [15, 13],
        "BRANCH_CONTROL": [0, 0], "ACC_WR_CONTROL": [0, 0], "SATURATE": [3, 3],
        "FLAG_SUBNR": [0, 0], "FLAG_NR": [1, 1], "NO_MASK": [2, 2],
        "DST_FILE": [4, 3], "DST_TYPE": [8, 5], "SRC0_FILE": [10, 9], "SRC0_TYPE": [14, 11],
        "DST_OPERAND": [31, 16],
        "SEND_DESC_IMM": [30, 0], "SEND_EOT": [31, 31],
        "SRC_NR": [12, 5], "SRC_ABS": [13, 13], "SRC_NEGATE": [14, 14], "SRC_ADDRESS_MODE": [15, 15],
        "SRC_VSTRIDE": [24, 21], "SRC_A1_SUBNR": [4, 0], "SRC_A1_HSTRIDE": [17, 16], "SRC_A1_WIDTH": [20, 18],
        "SRC_A16_SWIZZLE": [19, 16, 3, 0], "SRC_A16_SUBNR": [4, 4],
        "DST_ADDR_MODE": [15, 15], "DST_NR": [12, 5], "DST_A1_SUBNR": [4, 0], "DST_A1_HSTRIDE": [14, 13],
        "DST_A16_WRITEMASK": [3, 0], "DST_A16_SUBNR": [4, 4],
        "THREE_SRC_REP_CTRL": [0, 0], "THREE_SRC_SWIZZLE": [8, 1], "THREE_SRC_SUBNR": [11, 9],
        "THREE_SRC_NR": [19, 12], "THREE_SRC_SUBNR_EXTRA": [20, 20],
        "CONTROLS_A": [15, 0], "COND_MODIFIER": [19, 16], "CONTROLS_B": [23, 20],
    },
}

_FALLBACK_XE = {
    "fields": {
        "HW_OPCODE": [6, 0], "SWSB": [15, 8], "EXEC_SIZE": [18, 16], "CHAN_OFFSET": [21, 19],
        "FLAG_SUBNR": [22, 22], "FLAG_NR": [23, 23], "PRED_CONTROL": [27, 24], "PRED_INV": [28, 28],
        "DEBUG_CONTROL": [30, 30], "NO_MASK": [31, 31], "ATOMIC_CONTROL": [32, 32],
        "SATURATE": [34, 34], "DST_ADDRESS_MODE": [35, 35], "DST_TYPE": [39, 36],
        "SRC0_TYPE": [43, 40], "SRC0_ABS": [44, 44], "SRC0_NEGATE": [45, 45],
        "SRC0_IS_IMM": [46, 46], "SRC1_IS_IMM": [47, 47], "DST_HSTRIDE": [49, 48],
        "DST_OPERAND": [63, 50], "SRC0_HSTRIDE": [65, 64], "SRC0_OPERAND": [79, 66],
        "SRC0_ADDRESS_MODE": [80, 80], "SRC0_WIDTH": [83, 81], "SRC0_VSTRIDE": [87, 84],
        "SRC1_TYPE": [91, 88], "COND_MODIFIER": [95, 92], "SRC1_HSTRIDE": [97, 96],
        "SRC1_OPERAND": [111, 98], "SRC1_ADDRESS_MODE": [112, 112], "SRC1_WIDTH": [115, 113],
        "SRC1_VSTRIDE": [119, 116], "SRC1_ABS": [120, 120], "SRC1_NEGATE": [121, 121],
        "BRANCH_CONTROL": [33, 33], "ACC_WR_CONTROL": [33, 33],
        "IMM_LO_32": [127, 96], "IMM_HI_32": [95, 64],
        "THREE_DST_TYPE": [38, 36], "THREE_EXEC_DATA_TYPE": [39, 39],
        "THREE_SRC0_TYPE": [42, 40], "THREE_SRC0_VSTRIDE": [43, 43, 35, 35],
        "THREE_SRC2_IS_IMM": [47, 47], "THREE_DST_HSTRIDE": [48, 48],
        "THREE_DST_OPERAND": [63, 50], "THREE_SRC0_HSTRIDE": [65, 64], "THREE_SRC0_OPERAND": [79, 66],
        "THREE_SRC2_TYPE": [82, 80], "THREE_SRC2_ABS": [84, 84], "THREE_SRC2_NEGATE": [85, 85],
        "THREE_SRC1_ABS": [86, 86], "THREE_SRC1_NEGATE": [87, 87],
        "THREE_SRC1_TYPE": [90, 88], "THREE_SRC1_VSTRIDE": [91, 91, 83, 83],
        "THREE_SRC1_HSTRIDE": [97, 96], "THREE_SRC1_OPERAND": [111, 98],
        "THREE_SRC2_HSTRIDE": [113, 112], "THREE_SRC2_OPERAND": [127, 114],
        "THREE_SRC0_IMM": [79, 64], "THREE_SRC2_IMM": [127, 112],
        "MATH_FC": [95, 92], "SYNC_CTRL": [95, 92],
        "BFN_COND_MODIFIER": [45, 44], "BFN_FUNC_CONTROL": [95, 92, 87, 84],
        "SEND_FUSION_CONTROL": [33, 33], "SEND_EOT": [34, 34], "SEND_EX_BSO": [39, 39],
        "SEND_DESC_IS_REG": [48, 48], "SEND_EX_DESC_IS_REG": [49, 49], "SEND_SFID": [95, 92],
        "SEND_SRC1_LEN": [103, 99],
    },
    "sub-fields": {"REG_NR": [13, 6]},
}

_FALLBACK_XE2_FIELDS = {
    **_FALLBACK_XE["fields"],
    "SWSB": [17, 8], "EXEC_SIZE": [20, 18], "FLAG_SUBNR": [21, 21], "FLAG_NR": [23, 22],
    "CHAN_OFFSET": [25, 24], "PRED_CONTROL": [27, 26],
    "SRC0_VSTRIDE": [86, 84], "SRC1_VSTRIDE": [118, 116],
    "DST_OPERAND_EXTRA": [33, 33], "SRC0_OPERAND_EXTRA": [87, 87],
    "ACC_WR_CONTROL": None, "SEND_FUSION_CONTROL": None,
}

# Fallback opcodes: (name, format, {pre_xe, xe, xe2}, num_srcs)
_FALLBACK_OPCODES = [
    ("illegal",  "GEN_FORMAT_ILLEGAL",         {"pre_xe": 0,   "xe": 0,   "xe2": 0},   0),
    ("bfrev",    "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 23,  "xe": 119, "xe2": 119}, 1),
    ("cbit",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 77,  "xe": 77,  "xe2": 77},  1),
    ("fbh",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 75,  "xe": 75,  "xe2": 75},  1),
    ("fbl",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 76,  "xe": 76,  "xe2": 76},  1),
    ("frc",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 67,  "xe": 67,  "xe2": 67},  1),
    ("lzd",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 74,  "xe": 74,  "xe2": 74},  1),
    ("mov",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 1,   "xe": 97,  "xe2": 97},  1),
    ("not",      "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 4,   "xe": 100, "xe2": 100}, 1),
    ("rndd",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 69,  "xe": 69,  "xe2": 69},  1),
    ("rnde",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 70,  "xe": 70,  "xe2": 70},  1),
    ("rndu",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 68,  "xe": 68,  "xe2": 68},  1),
    ("rndz",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 71,  "xe": 71,  "xe2": 71},  1),
    ("sync",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": None,"xe": 1,   "xe2": 1},   1),
    ("wait",     "GEN_FORMAT_BASIC_ONE_SRC",   {"pre_xe": 48,  "xe": 48,  "xe2": 48},  1),
    ("add",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 64,  "xe": 64,  "xe2": 64},  2),
    ("addc",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 78,  "xe": 78,  "xe2": 78},  2),
    ("and",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 5,   "xe": 101, "xe2": 101}, 2),
    ("asr",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 12,  "xe": 108, "xe2": 108}, 2),
    ("avg",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 66,  "xe": 66,  "xe2": 66},  2),
    ("bfi1",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 25,  "xe": 121, "xe2": 121}, 2),
    ("cmp",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 16,  "xe": 112, "xe2": 112}, 2),
    ("cmpn",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 17,  "xe": 113, "xe2": 113}, 2),
    ("dp2",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 87,  "xe": None,"xe2": None},2),
    ("dp3",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 86,  "xe": None,"xe2": None},2),
    ("dp4",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 84,  "xe": None,"xe2": None},2),
    ("line",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 89,  "xe": None,"xe2": None},2),
    ("mac",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 72,  "xe": 72,  "xe2": 72},  2),
    ("mach",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 73,  "xe": 73,  "xe2": 73},  2),
    ("macl",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": None,"xe": None,"xe2": 83},  2),
    ("math",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 56,  "xe": 56,  "xe2": 56},  2),
    ("movi",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 3,   "xe": 99,  "xe2": 99},  2),
    ("mul",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 65,  "xe": 65,  "xe2": 65},  2),
    ("or",       "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 6,   "xe": 102, "xe2": 102}, 2),
    ("pln",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 90,  "xe": None,"xe2": None},2),
    ("rol",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 15,  "xe": 111, "xe2": 111}, 2),
    ("ror",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 14,  "xe": 110, "xe2": 110}, 2),
    ("sel",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 2,   "xe": 98,  "xe2": 98},  2),
    ("shl",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 9,   "xe": 105, "xe2": 105}, 2),
    ("shr",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 8,   "xe": 104, "xe2": 104}, 2),
    ("smov",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 10,  "xe": 106, "xe2": 106}, 2),
    ("subb",     "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 79,  "xe": 79,  "xe2": 79},  2),
    ("xor",      "GEN_FORMAT_BASIC_TWO_SRC",   {"pre_xe": 7,   "xe": 103, "xe2": 103}, 2),
    ("add3",     "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": None,"xe": 82,  "xe2": 82},  3),
    ("bfe",      "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 24,  "xe": 120, "xe2": 120}, 3),
    ("bfi2",     "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 26,  "xe": 122, "xe2": 122}, 3),
    ("bfn",      "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": None,"xe": 107, "xe2": 107}, 3),
    ("csel",     "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 18,  "xe": 114, "xe2": 114}, 3),
    ("dp4a",     "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": None,"xe": 88,  "xe2": 88},  3),
    ("lrp",      "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 92,  "xe": None,"xe2": None},3),
    ("mad",      "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 91,  "xe": 91,  "xe2": 91},  3),
    ("madm",     "GEN_FORMAT_BASIC_THREE_SRC", {"pre_xe": 93,  "xe": 93,  "xe2": 93},  3),
    ("dpas",     "GEN_FORMAT_DPAS_THREE_SRC",  {"pre_xe": None,"xe": 89,  "xe2": 89},  3),
    ("send",     "GEN_FORMAT_SEND",            {"pre_xe": 49,  "xe": 49,  "xe2": 49},  1),
    ("sendc",    "GEN_FORMAT_SEND",            {"pre_xe": 50,  "xe": 50,  "xe2": 50},  1),
    ("sends",    "GEN_FORMAT_SEND",            {"pre_xe": 51,  "xe": None,"xe2": None},1),
    ("sendsc",   "GEN_FORMAT_SEND",            {"pre_xe": 52,  "xe": None,"xe2": None},1),
    ("brd",      "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 33,  "xe": 33,  "xe2": 33},  1),
    ("call",     "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 44,  "xe": 44,  "xe2": 44},  1),
    ("calla",    "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 43,  "xe": 43,  "xe2": 43},  1),
    ("endif",    "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 37,  "xe": 37,  "xe2": 37},  1),
    ("jmpi",     "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 32,  "xe": 32,  "xe2": 32},  1),
    ("join",     "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 47,  "xe": 47,  "xe2": 47},  1),
    ("ret",      "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 45,  "xe": 45,  "xe2": 45},  1),
    ("while",    "GEN_FORMAT_BRANCH_ONE_SRC",  {"pre_xe": 39,  "xe": 39,  "xe2": 39},  1),
    ("brc",      "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 35,  "xe": 35,  "xe2": 35},  2),
    ("break",    "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 40,  "xe": 40,  "xe2": 40},  2),
    ("continue", "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 41,  "xe": 41,  "xe2": 41},  2),
    ("else",     "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 36,  "xe": 36,  "xe2": 36},  2),
    ("goto",     "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 46,  "xe": 46,  "xe2": 46},  2),
    ("halt",     "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 42,  "xe": 42,  "xe2": 42},  2),
    ("if",       "GEN_FORMAT_BRANCH_TWO_SRC",  {"pre_xe": 34,  "xe": 34,  "xe2": 34},  2),
    ("nop",      "GEN_FORMAT_NOP",             {"pre_xe": 126, "xe": 96,  "xe2": 96},  0),
]


def _load_mesa_specs():
    """Load bitfield & opcode specs directly from upstream Mesa if on disk, else fallback."""
    mesa_dir = "/tmp/opencode/mesa-intel/src/intel/compiler/gen"
    pre_xe_path = os.path.join(mesa_dir, "pre_xe.json")
    xe_path = os.path.join(mesa_dir, "xe.json")
    opcodes_path = os.path.join(mesa_dir, "gen_opcodes.py")

    if os.path.isfile(pre_xe_path) and os.path.isfile(xe_path) and os.path.isfile(opcodes_path):
        with open(pre_xe_path, "r") as f:
            pre_xe_json = json.load(f)
        with open(xe_path, "r") as f:
            xe_json = json.load(f)
        spec = importlib.util.spec_from_file_location("mesa_gen_opcodes", opcodes_path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)

        profiles = {}
        profiles["Pre_Xe"] = {
            "fields": {k: v for k, v in pre_xe_json["Pre_Xe"]["fields"].items() if not k.startswith("#")},
            "sub-fields": {k: v for k, v in pre_xe_json["Pre_Xe"]["sub-fields"].items() if not k.startswith("#")},
        }
        xe_fields = {k: v for k, v in xe_json["Xe"]["fields"].items() if not k.startswith("#")}
        xe_sub = {k: v for k, v in xe_json["Xe"]["sub-fields"].items() if not k.startswith("#")}
        profiles["Xe"] = {"fields": xe_fields, "sub-fields": xe_sub}
        xe2_fields = dict(xe_fields)
        for k, v in xe_json["Xe2"]["fields"].items():
            if not k.startswith("#"):
                xe2_fields[k] = v
        profiles["Xe2"] = {"fields": xe2_fields, "sub-fields": dict(xe_sub)}

        op_tables = {"pre_xe": {}, "xe": {}, "xe2": {}}
        for op in mod.OPCODES:
            for key in ("pre_xe", "xe", "xe2"):
                hw = op.hw_opcode.get(key)
                if hw is not None:
                    op_tables[key][hw] = {
                        "name": op.name.upper(),
                        "format": op.format,
                        "num_srcs": op.num_srcs,
                    }
        return profiles, op_tables, True

    profiles = {
        "Pre_Xe": _FALLBACK_PRE_XE,
        "Xe": _FALLBACK_XE,
        "Xe2": {"fields": _FALLBACK_XE2_FIELDS, "sub-fields": _FALLBACK_XE["sub-fields"]},
    }
    op_tables = {"pre_xe": {}, "xe": {}, "xe2": {}}
    for name, fmt, hw_map, nsrcs in _FALLBACK_OPCODES:
        for key in ("pre_xe", "xe", "xe2"):
            hw = hw_map.get(key)
            if hw is not None:
                op_tables[key][hw] = {"name": name.upper(), "format": fmt, "num_srcs": nsrcs}
    return profiles, op_tables, False


MESA_PROFILES, MESA_OPCODES, MESA_LIVE_LOADED = _load_mesa_specs()

# ---- Low-level Bit & IEEE-754 Helpers ----

def get_bits(lo64, hi64, hi, lo):
    word = lo64 if hi < 64 else hi64
    h, l = hi % 64, lo % 64
    return (word >> l) & ((1 << (h - l + 1)) - 1)


def get_field(lo64, hi64, ranges):
    val = 0
    for i in range(0, len(ranges), 2):
        h, l = ranges[i], ranges[i + 1]
        val = (val << (h - l + 1)) | get_bits(lo64, hi64, h, l)
    return val


def get_subfield(lo64, hi64, parent_range, sub_ranges):
    p_lo = parent_range[1]
    val = 0
    for i in range(0, len(sub_ranges), 2):
        h, l = p_lo + sub_ranges[i], p_lo + sub_ranges[i + 1]
        val = (val << (h - l + 1)) | get_bits(lo64, hi64, h, l)
    return val


def sext(val, width):
    sign = 1 << (width - 1)
    val &= (1 << width) - 1
    return val - (1 << width) if (val & sign) else val


def u32_to_f32(u):
    return struct.unpack("<f", struct.pack("<I", u & MASK32))[0]


def f32_to_u32(f):
    try:
        return struct.unpack("<I", struct.pack("<f", f))[0]
    except OverflowError:
        return 0x7F800000 if f > 0 else 0xFF800000


def f16_to_f32(h):
    return struct.unpack("<e", struct.pack("<H", h & 0xFFFF))[0]


def f32_to_f16_bits(f):
    try:
        return struct.unpack("<H", struct.pack("<e", f))[0]
    except OverflowError:
        return 0x7C00 if f > 0 else 0xFC00


def decode_stride(raw):
    return 0 if raw == 0 else (1 << (raw - 1))


def decode_vstride_3src(raw):
    return (0, 1, 4, 8)[raw & 3]


# ---- Type Decoding (exact mirror of Mesa brw_reg_type.c) ----

_PRE_XE_REG_TYPES = [
    "UD", "D", "UW", "W", "UB", "B", "DF", "F", "UQ", "Q", "HF",
    "INVALID", "INVALID", "INVALID", "INVALID", "INVALID",
]
_PRE_XE_IMM_TYPES = [
    "UD", "D", "UW", "W", "UV", "VF", "V", "F", "UQ", "Q", "DF", "HF",
    "INVALID", "INVALID", "INVALID", "INVALID",
]
_PRE_XE_3SRC_TYPES = ["F", "D", "UD", "DF", "HF", "INVALID", "INVALID", "INVALID"]

_XE_TYPES = [
    "UB", "UW", "UD", "UQ", "B", "W", "D", "Q",
    "BF8", "HF", "F", "DF", "HF8", "BF", "INVALID", "INVALID",
]
_XE_3SRC_INT_TYPES = ["UB", "UW", "UD", "UQ", "B", "W", "D", "Q"]
_XE_3SRC_FLT_TYPES = ["BF8", "HF", "F", "DF", "HF8", "BF", "INVALID", "INVALID"]


def decode_type(isa_id, file_str, hw_type):
    if isa_id == ISA_GEN9:
        tbl = _PRE_XE_IMM_TYPES if file_str == "IMM" else _PRE_XE_REG_TYPES
        return tbl[hw_type & 0xF]
    t = _XE_TYPES[hw_type & 0xF]
    if file_str == "IMM":
        if t == "UB":
            return "UV"
        if t == "B":
            return "V"
        if t in ("BF8", "HF8"):
            return "VF"
    return t


def decode_type_3src(isa_id, hw_type, is_float):
    if isa_id == ISA_GEN9:
        return _PRE_XE_3SRC_TYPES[hw_type & 0x7]
    return (_XE_3SRC_FLT_TYPES if is_float else _XE_3SRC_INT_TYPES)[hw_type & 0x7]


# ---- SWSB Decoding (exact mirror of Mesa gen_encoding.cpp:504-584) ----

def decode_swsb(isa_id, is_unordered, x, mnem):
    info = ISA_INFO[isa_id]
    if info["ver"] >= 20:
        if x & 0x300:
            if mnem in ("SEND", "SENDC", "SENDG", "SENDGC"):
                pipe = "INT" if (x & 0x300) == 0x300 else ("FLOAT" if (x & 0x300) == 0x200 else "ALL")
                return {"regdist": (x & 0xE0) >> 5, "pipe": pipe, "sbid": x & 0x1F, "mode": "SET", "raw": x}
            if mnem == "DPAS":
                mode = "DST" if (x & 0x300) == 0x300 else ("SRC" if (x & 0x300) == 0x200 else "SET")
                return {"regdist": (x & 0xE0) >> 5, "pipe": "NONE", "sbid": x & 0x1F, "mode": mode, "raw": x}
            pipe = "ALL" if (x & 0x300) == 0x300 else "NONE"
            mode = "SRC" if (x & 0x300) == 0x200 else "DST"
            return {"regdist": (x & 0xE0) >> 5, "pipe": pipe, "sbid": x & 0x1F, "mode": mode, "raw": x}
        if (x & 0xE0) == 0x80:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0x1F, "mode": "DST", "raw": x}
        if (x & 0xE0) == 0xA0:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0x1F, "mode": "SRC", "raw": x}
        if (x & 0xE0) == 0xC0:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0x1F, "mode": "SET", "raw": x}
        pmap = {0x10: "FLOAT", 0x18: "INT", 0x20: "LONG", 0x28: "MATH", 0x30: "SCALAR", 0x08: "ALL"}
        return {"regdist": x & 0x7, "pipe": pmap.get(x & 0x38, "NONE"), "sbid": 0, "mode": "NONE", "raw": x}
    else:
        if x & 0x80:
            return {
                "regdist": (x & 0x70) >> 4, "pipe": "NONE", "sbid": x & 0xF,
                "mode": "SET" if is_unordered else "DST", "raw": x,
            }
        if (x & 0x70) == 0x20:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0xF, "mode": "DST", "raw": x}
        if (x & 0x70) == 0x30:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0xF, "mode": "SRC", "raw": x}
        if (x & 0x70) == 0x40:
            return {"regdist": 0, "pipe": "NONE", "sbid": x & 0xF, "mode": "SET", "raw": x}
        pmap = {0x10: "FLOAT", 0x18: "INT", 0x50: "LONG", 0x08: "ALL"}
        pipe = pmap.get(x & 0x78, "NONE")
        return {"regdist": x & 0x7, "pipe": pipe, "sbid": 0, "mode": "NONE", "raw": x}


def decode_lsc_desc(isa_id, raw_desc):
    op = raw_desc & 0x3F
    addr_type = (raw_desc >> 29) & 3
    addr_size = (raw_desc >> 7) & 3
    mlen = (raw_desc >> 25) & 0xF
    rlen = (raw_desc >> 20) & 0x1F
    if op == LSC_OP_FENCE:
        return {
            "op": op, "addr_type": addr_type, "addr_size": addr_size,
            "scope": (raw_desc >> 9) & 7, "flush": (raw_desc >> 12) & 7,
            "route_lsc": (raw_desc >> 18) & 1, "mlen": mlen, "rlen": rlen,
        }
    data_size = (raw_desc >> 9) & 7
    cache_ctrl = ((raw_desc >> 16) & 0xF) if isa_id == ISA_XE2 else ((raw_desc >> 17) & 0x7)
    is_cmask = op in (LSC_OP_LOAD_CMASK, LSC_OP_STORE_CMASK)
    return {
        "op": op, "addr_type": addr_type, "addr_size": addr_size,
        "data_size": data_size, "cache_ctrl": cache_ctrl,
        "cmask": ((raw_desc >> 12) & 0xF) if is_cmask else 0,
        "vect_size": 0 if is_cmask else ((raw_desc >> 12) & 7),
        "transpose": 0 if is_cmask else ((raw_desc >> 15) & 1),
        "mlen": mlen, "rlen": rlen,
    }


# ---- 128-Bit Instruction Decoder ----

def _decode_pre_xe(lo64, hi64, off, op_info):
    prof = MESA_PROFILES["Pre_Xe"]
    F = prof["fields"]
    SF = prof["sub-fields"]
    mnem = op_info["name"]
    fmt = op_info["format"]

    insn = {
        "off": off, "lo64": lo64, "hi64": hi64, "isa": ISA_GEN9,
        "mnem": mnem, "format": fmt, "exec_size": 1, "chan_offset": 0,
        "pred_ctrl": 0, "pred_inv": 0, "flag_nr": 0, "flag_subnr": 0,
        "no_mask": 0, "cmod": 0, "saturate": 0, "branch_ctrl": 0, "align16": 0,
        "dst": None, "srcs": [], "swsb": None,
    }

    if fmt in ("GEN_FORMAT_NOP", "GEN_FORMAT_ILLEGAL"):
        return insn

    def decode_ctrl_a(parent):
        insn["align16"] = get_subfield(lo64, hi64, parent, SF["ACCESS_MODE"])
        qtr = get_subfield(lo64, hi64, parent, SF["QTR_CONTROL"])
        nib = get_subfield(lo64, hi64, parent, SF["NIB_CONTROL"])
        insn["chan_offset"] = qtr * 8 + nib * 4
        insn["pred_ctrl"] = get_subfield(lo64, hi64, parent, SF["PRED_CONTROL"])
        insn["pred_inv"] = get_subfield(lo64, hi64, parent, SF["PRED_INV"])
        es = get_subfield(lo64, hi64, parent, SF["EXEC_SIZE"])
        if es > 5:
            raise ValueError(f"Invalid EXEC_SIZE {es} at 0x{off:x}")
        insn["exec_size"] = 1 << es

    def decode_ctrl_b(parent):
        if fmt in ("GEN_FORMAT_BRANCH_ONE_SRC", "GEN_FORMAT_BRANCH_TWO_SRC"):
            insn["branch_ctrl"] = get_subfield(lo64, hi64, parent, SF["BRANCH_CONTROL"])
        else:
            insn["acc_wr"] = get_subfield(lo64, hi64, parent, SF["ACC_WR_CONTROL"])
        insn["saturate"] = get_subfield(lo64, hi64, parent, SF["SATURATE"])

    file_map = {0: "ARF", 1: "GRF", 3: "IMM"}

    def decode_src_reg(src_range, rf, typ):
        if rf == "IMM":
            return {"file": "IMM", "type": typ, "imm": 0}
        nr = get_subfield(lo64, hi64, src_range, SF["SRC_NR"])
        abs_ = get_subfield(lo64, hi64, src_range, SF["SRC_ABS"]) if fmt != "GEN_FORMAT_SEND" else 0
        neg = get_subfield(lo64, hi64, src_range, SF["SRC_NEGATE"]) if fmt != "GEN_FORMAT_SEND" else 0
        vs_raw = get_subfield(lo64, hi64, src_range, SF["SRC_VSTRIDE"])
        vs = 0xFF if vs_raw == 0xF else decode_stride(vs_raw)
        if insn["align16"]:
            subnr = get_subfield(lo64, hi64, src_range, SF["SRC_A16_SUBNR"]) << 4
            swiz = get_subfield(lo64, hi64, src_range, SF["SRC_A16_SWIZZLE"])
            return {"file": rf, "type": typ, "nr": nr, "subnr": subnr, "abs": abs_, "neg": neg, "swizzle": swiz, "vstride": vs, "width": 4, "hstride": 1}
        subnr = get_subfield(lo64, hi64, src_range, SF["SRC_A1_SUBNR"])
        hs = decode_stride(get_subfield(lo64, hi64, src_range, SF["SRC_A1_HSTRIDE"]))
        w = 1 << get_subfield(lo64, hi64, src_range, SF["SRC_A1_WIDTH"])
        return {"file": rf, "type": typ, "nr": nr, "subnr": subnr, "abs": abs_, "neg": neg, "vstride": vs, "width": w, "hstride": hs}

    if fmt == "GEN_FORMAT_SEND":
        decode_ctrl_a(F["SEND_CONTROLS_A"])
        decode_ctrl_b(F["SEND_CONTROLS_B"])
        sfid = get_field(lo64, hi64, F["SEND_SFID"])
        desc_is_reg = get_field(lo64, hi64, F["SEND_DESC_IS_REG"])
        ex_desc_is_reg = get_field(lo64, hi64, F["SEND_EX_DESC_IS_REG"])
        desc_imm = get_subfield(lo64, hi64, F["SEND_MSG"], SF["SEND_DESC_IMM"])
        eot = get_subfield(lo64, hi64, F["SEND_MSG"], SF["SEND_EOT"])
        desc_dw3 = (eot << 31) | desc_imm
        is_split = mnem in ("SENDS", "SENDSC")
        if is_split:
            insn["flag_subnr"] = get_field(lo64, hi64, F["SENDS_FLAG_SUBNR"])
            insn["flag_nr"] = get_field(lo64, hi64, F["SENDS_FLAG_NR"])
            insn["no_mask"] = get_field(lo64, hi64, F["SENDS_NO_MASK"])
            dst_rf = "GRF" if get_field(lo64, hi64, F["SENDS_DST_FILE"]) else "ARF"
            dst_nr = get_field(lo64, hi64, F["SENDS_DST_NR"])
            dst_sub = get_field(lo64, hi64, F["SENDS_DST_SUBNR"]) << 4
            s0_nr = get_field(lo64, hi64, F["SENDS_SRC0_NR"])
            s0_sub = get_field(lo64, hi64, F["SENDS_SRC0_SUBNR"]) << 4
            s1_rf = "GRF" if get_field(lo64, hi64, F["SENDS_SRC1_FILE"]) else "ARF"
            s1_nr = get_field(lo64, hi64, F["SENDS_SRC1_NR"])
            ex_desc = (get_bits(lo64, hi64, 95, 80) << 16) | (get_bits(lo64, hi64, 67, 64) << 6)
            insn["dst"] = {"file": dst_rf, "nr": dst_nr, "subnr": dst_sub, "type": "UD", "hstride": 1}
            insn["srcs"] = [
                {"file": "GRF", "nr": s0_nr, "subnr": s0_sub, "type": "UD"},
                {"file": s1_rf, "nr": s1_nr, "subnr": 0, "type": "UD"},
            ]
        else:
            oc = F["OPERAND_CONTROLS"]
            sc = F["SOURCES"]
            insn["flag_subnr"] = get_subfield(lo64, hi64, oc, SF["FLAG_SUBNR"])
            insn["flag_nr"] = get_subfield(lo64, hi64, oc, SF["FLAG_NR"])
            insn["no_mask"] = get_subfield(lo64, hi64, oc, SF["NO_MASK"])
            dst_rf = file_map.get(get_subfield(lo64, hi64, oc, SF["DST_FILE"]), "ARF")
            dst_op_range = [oc[1] + SF["DST_OPERAND"][0], oc[1] + SF["DST_OPERAND"][1]]
            dst_nr = get_subfield(lo64, hi64, dst_op_range, SF["DST_NR"])
            s0_rf = file_map.get(get_subfield(lo64, hi64, oc, SF["SRC0_FILE"]), "GRF")
            s0_op_range = [sc[1] + SF["SRC0_OPERAND"][0], sc[1] + SF["SRC0_OPERAND"][1]]
            s0_nr = get_subfield(lo64, hi64, s0_op_range, SF["SRC_NR"])
            ex_desc = (
                (get_bits(lo64, hi64, 94, 91) << 28)
                | (get_bits(lo64, hi64, 88, 85) << 24)
                | (get_bits(lo64, hi64, 83, 80) << 20)
                | (get_bits(lo64, hi64, 67, 64) << 16)
            )
            insn["dst"] = {"file": dst_rf, "nr": dst_nr, "subnr": 0, "type": "UD", "hstride": 1}
            insn["srcs"] = [{"file": s0_rf, "nr": s0_nr, "subnr": 0, "type": "UD"}]
        insn["send"] = {
            "sfid": sfid, "eot": eot, "desc": desc_imm, "desc_dw3": desc_dw3,
            "ex_desc": ex_desc, "desc_is_reg": desc_is_reg, "ex_desc_is_reg": ex_desc_is_reg,
            "mlen": (desc_imm >> 25) & 0xF, "rlen": (desc_imm >> 20) & 0x1F,
            "ex_mlen": (ex_desc >> 6) & 0xF if is_split else 0, "is_split": is_split,
        }
        return insn

    ctrl = F["CONTROLS"]
    ctrl_a_range = [ctrl[1] + SF["CONTROLS_A"][0], ctrl[1] + SF["CONTROLS_A"][1]]
    ctrl_b_range = [ctrl[1] + SF["CONTROLS_B"][0], ctrl[1] + SF["CONTROLS_B"][1]]
    decode_ctrl_a(ctrl_a_range)
    decode_ctrl_b(ctrl_b_range)
    if mnem == "MATH":
        insn["math_fc"] = get_field(lo64, hi64, F["MATH_FC"])
    else:
        insn["cmod"] = get_subfield(lo64, hi64, ctrl, SF["COND_MODIFIER"])

    if fmt in ("GEN_FORMAT_BRANCH_ONE_SRC", "GEN_FORMAT_BRANCH_TWO_SRC"):
        oc = F["OPERAND_CONTROLS"]
        insn["flag_subnr"] = get_subfield(lo64, hi64, oc, SF["FLAG_SUBNR"])
        insn["flag_nr"] = get_subfield(lo64, hi64, oc, SF["FLAG_NR"])
        insn["no_mask"] = get_subfield(lo64, hi64, oc, SF["NO_MASK"])
        insn["jip"] = sext(get_field(lo64, hi64, F["BRANCH_JIP"]), 32)
        insn["uip"] = sext(get_field(lo64, hi64, F["BRANCH_UIP"]), 32) if fmt == "GEN_FORMAT_BRANCH_TWO_SRC" else 0
        return insn

    if fmt == "GEN_FORMAT_BASIC_THREE_SRC":
        insn["flag_subnr"] = get_field(lo64, hi64, F["THREE_FLAG_SUBNR"])
        insn["flag_nr"] = get_field(lo64, hi64, F["THREE_FLAG_NR"])
        insn["no_mask"] = get_field(lo64, hi64, F["THREE_NO_MASK"])
        src_t = decode_type_3src(ISA_GEN9, get_field(lo64, hi64, F["THREE_SRC_TYPE"]), True)
        dst_t = decode_type_3src(ISA_GEN9, get_field(lo64, hi64, F["THREE_DST_TYPE"]), True)
        s1_t = "HF" if get_field(lo64, hi64, F["THREE_SRC1_TYPE"]) else src_t
        s2_t = "HF" if get_field(lo64, hi64, F["THREE_SRC2_TYPE"]) else src_t
        insn["dst"] = {
            "file": "GRF", "type": dst_t,
            "nr": get_field(lo64, hi64, F["THREE_DST_NR"]),
            "subnr": get_field(lo64, hi64, F["THREE_DST_SUBNR"]) << 2,
            "writemask": get_field(lo64, hi64, F["THREE_DST_WRITEMASK"]),
            "hstride": 1,
        }
        types3 = (src_t, s1_t, s2_t)
        abs3 = (get_field(lo64, hi64, F["THREE_SRC0_ABS"]), get_field(lo64, hi64, F["THREE_SRC1_ABS"]), get_field(lo64, hi64, F["THREE_SRC2_ABS"]))
        neg3 = (get_field(lo64, hi64, F["THREE_SRC0_NEGATE"]), get_field(lo64, hi64, F["THREE_SRC1_NEGATE"]), get_field(lo64, hi64, F["THREE_SRC2_NEGATE"]))
        for idx, key in enumerate(("THREE_SRC0_OPERAND", "THREE_SRC1_OPERAND", "THREE_SRC2_OPERAND")):
            r = F[key]
            rep = get_subfield(lo64, hi64, r, SF["THREE_SRC_REP_CTRL"])
            swiz = get_subfield(lo64, hi64, r, SF["THREE_SRC_SWIZZLE"])
            sub = (get_subfield(lo64, hi64, r, SF["THREE_SRC_SUBNR"]) << 2) | (get_subfield(lo64, hi64, r, SF["THREE_SRC_SUBNR_EXTRA"]) << 1)
            nr = get_subfield(lo64, hi64, r, SF["THREE_SRC_NR"])
            insn["srcs"].append({
                "file": "GRF", "type": types3[idx], "nr": nr, "subnr": sub,
                "rep_ctrl": rep, "swizzle": swiz, "abs": abs3[idx], "neg": neg3[idx],
                "vstride": 0 if rep else 4, "width": 1 if rep else 4, "hstride": 0 if rep else 1,
            })
        return insn

    # BASIC_ONE_SRC / BASIC_TWO_SRC
    oc = F["OPERAND_CONTROLS"]
    sc = F["SOURCES"]
    insn["flag_subnr"] = get_subfield(lo64, hi64, oc, SF["FLAG_SUBNR"])
    insn["flag_nr"] = get_subfield(lo64, hi64, oc, SF["FLAG_NR"])
    insn["no_mask"] = get_subfield(lo64, hi64, oc, SF["NO_MASK"])
    dst_rf = file_map.get(get_subfield(lo64, hi64, oc, SF["DST_FILE"]), "ARF")
    dst_t = decode_type(ISA_GEN9, dst_rf, get_subfield(lo64, hi64, oc, SF["DST_TYPE"]))
    dst_op_range = [oc[1] + SF["DST_OPERAND"][0], oc[1] + SF["DST_OPERAND"][1]]
    dst_nr = get_subfield(lo64, hi64, dst_op_range, SF["DST_NR"])
    if insn["align16"]:
        dst_sub = get_subfield(lo64, hi64, dst_op_range, SF["DST_A16_SUBNR"]) << 4
        dst_wm = get_subfield(lo64, hi64, dst_op_range, SF["DST_A16_WRITEMASK"])
        dst_hs = 1
    else:
        dst_sub = get_subfield(lo64, hi64, dst_op_range, SF["DST_A1_SUBNR"])
        dst_wm = 0xF
        dst_hs = decode_stride(get_subfield(lo64, hi64, dst_op_range, SF["DST_A1_HSTRIDE"]))
    insn["dst"] = {"file": dst_rf, "type": dst_t, "nr": dst_nr, "subnr": dst_sub, "hstride": dst_hs, "writemask": dst_wm}

    s0_rf = file_map.get(get_subfield(lo64, hi64, oc, SF["SRC0_FILE"]), "GRF")
    s0_t = decode_type(ISA_GEN9, s0_rf, get_subfield(lo64, hi64, oc, SF["SRC0_TYPE"]))
    s0_range = [sc[1] + SF["SRC0_OPERAND"][0], sc[1] + SF["SRC0_OPERAND"][1]]
    s0 = decode_src_reg(s0_range, s0_rf, s0_t)
    insn["srcs"].append(s0)
    imm_src = 0 if s0_rf == "IMM" else -1

    if fmt == "GEN_FORMAT_BASIC_TWO_SRC":
        s1_rf = file_map.get(get_subfield(lo64, hi64, sc, SF["SRC1_FILE"]), "GRF")
        s1_t = decode_type(ISA_GEN9, s1_rf, get_subfield(lo64, hi64, sc, SF["SRC1_TYPE"]))
        s1_range = [sc[1] + SF["SRC1_OPERAND"][0], sc[1] + SF["SRC1_OPERAND"][1]]
        s1 = decode_src_reg(s1_range, s1_rf, s1_t)
        insn["srcs"].append(s1)
        if s1_rf == "IMM":
            imm_src = 1

    if imm_src != -1:
        t = insn["srcs"][imm_src]["type"]
        if TYPE_BYTES.get(t, 4) > 4:
            insn["srcs"][imm_src]["imm"] = get_subfield(lo64, hi64, sc, SF["IMM_64"])
        else:
            insn["srcs"][imm_src]["imm"] = get_subfield(lo64, hi64, sc, SF["IMM_32"])
    return insn


def _decode_xe(lo64, hi64, off, isa_id, op_info):
    info = ISA_INFO[isa_id]
    prof = MESA_PROFILES[info["profile"]]
    F = prof["fields"]
    mnem = op_info["name"]
    fmt = op_info["format"]
    is_xe2 = isa_id == ISA_XE2

    is_unordered = mnem in ("SEND", "SENDC", "SENDG", "SENDGC", "DPAS") or (info["ver"] < 20 and mnem == "MATH")
    swsb_raw = get_field(lo64, hi64, F["SWSB"])
    swsb = decode_swsb(isa_id, is_unordered, swsb_raw, mnem)

    es = get_field(lo64, hi64, F["EXEC_SIZE"])
    if es > 5:
        raise ValueError(f"Invalid EXEC_SIZE {es} at 0x{off:x}")

    insn = {
        "off": off, "lo64": lo64, "hi64": hi64, "isa": isa_id,
        "mnem": mnem, "format": fmt,
        "exec_size": 1 << es,
        "chan_offset": get_field(lo64, hi64, F["CHAN_OFFSET"]) * (8 if is_xe2 else 4),
        "flag_subnr": get_field(lo64, hi64, F["FLAG_SUBNR"]),
        "flag_nr": get_field(lo64, hi64, F["FLAG_NR"]),
        "pred_ctrl": get_field(lo64, hi64, F["PRED_CONTROL"]),
        "pred_inv": get_field(lo64, hi64, F["PRED_INV"]),
        "no_mask": get_field(lo64, hi64, F["NO_MASK"]),
        "saturate": get_field(lo64, hi64, F["SATURATE"]),
        "cmod": 0, "branch_ctrl": 0, "align16": 0,
        "dst": None, "srcs": [], "swsb": swsb,
    }

    if fmt in ("GEN_FORMAT_NOP", "GEN_FORMAT_ILLEGAL"):
        return insn

    def dec_direct_op(field_name, extra_field=None, skip_subnr=False):
        r = F[field_name]
        p_lo = r[1]
        rf = "GRF" if get_bits(lo64, hi64, p_lo, p_lo) else "ARF"
        nr = get_bits(lo64, hi64, p_lo + 13, p_lo + 6)
        if skip_subnr:
            subnr = 0
        else:
            raw_sub = get_bits(lo64, hi64, p_lo + 5, p_lo + 1)
            if is_xe2:
                extra = get_field(lo64, hi64, F[extra_field]) if extra_field else 0
                subnr = (raw_sub << 1) | extra
            else:
                subnr = raw_sub
        return rf, nr, subnr

    if mnem == "MATH":
        insn["math_fc"] = get_field(lo64, hi64, F["MATH_FC"])
    elif mnem == "SYNC":
        insn["sync_fc"] = get_field(lo64, hi64, F["SYNC_CTRL"])
    elif mnem == "BFN":
        insn["bfn_fc"] = get_field(lo64, hi64, F["BFN_FUNC_CONTROL"])
    else:
        insn["cmod"] = get_field(lo64, hi64, F["COND_MODIFIER"])

    if fmt == "GEN_FORMAT_SEND":
        eot = get_field(lo64, hi64, F["SEND_EOT"])
        sfid = get_field(lo64, hi64, F["SEND_SFID"])
        desc_is_reg = get_field(lo64, hi64, F["SEND_DESC_IS_REG"])
        ex_desc_is_reg = get_field(lo64, hi64, F["SEND_EX_DESC_IS_REG"])
        ex_bso = get_field(lo64, hi64, F["SEND_EX_BSO"])
        d_rf, d_nr, _ = dec_direct_op("DST_OPERAND", skip_subnr=True)
        s0_rf, s0_nr, _ = dec_direct_op("SRC0_OPERAND", skip_subnr=True)
        s1_rf, s1_nr, _ = dec_direct_op("SRC1_OPERAND", skip_subnr=True)
        # Exact 5+5 bitfield reassembly matching Mesa gen_encoding.cpp:923-951
        desc_imm = (
            (get_bits(lo64, hi64, 123, 122) << 30)
            | (get_bits(lo64, hi64, 71, 67) << 25)
            | (get_bits(lo64, hi64, 55, 51) << 20)
            | (get_bits(lo64, hi64, 121, 113) << 11)
            | get_bits(lo64, hi64, 91, 81)
        )
        ex_desc_imm = (
            (get_bits(lo64, hi64, 127, 124) << 28)
            | (get_bits(lo64, hi64, 97, 96) << 26)
            | (get_bits(lo64, hi64, 65, 64) << 24)
            | (get_bits(lo64, hi64, 47, 35) << 11)
            | (get_bits(lo64, hi64, 103, 99) << 6)
        )
        insn["dst"] = {"file": d_rf, "nr": d_nr, "subnr": 0, "type": "UD", "hstride": 1}
        insn["srcs"] = [
            {"file": s0_rf, "nr": s0_nr, "subnr": 0, "type": "UD"},
            {"file": s1_rf, "nr": s1_nr, "subnr": 0, "type": "UD"},
        ]
        ex_mlen = ((ex_desc_imm >> 6) & 0x1F) if is_xe2 else ((ex_desc_imm >> 6) & 0xF)
        insn["send"] = {
            "sfid": sfid, "eot": eot, "desc": desc_imm, "desc_dw3": desc_imm,
            "ex_desc": ex_desc_imm, "desc_is_reg": desc_is_reg, "ex_desc_is_reg": ex_desc_is_reg,
            "ex_bso": ex_bso, "mlen": (desc_imm >> 25) & 0xF, "rlen": (desc_imm >> 20) & 0x1F,
            "ex_mlen": ex_mlen, "is_split": True,
        }
        return insn

    if fmt in ("GEN_FORMAT_BRANCH_ONE_SRC", "GEN_FORMAT_BRANCH_TWO_SRC"):
        insn["branch_ctrl"] = get_field(lo64, hi64, F["BRANCH_CONTROL"])
        insn["src0_is_imm"] = get_field(lo64, hi64, F["SRC0_IS_IMM"])
        insn["src1_is_imm"] = get_field(lo64, hi64, F["SRC1_IS_IMM"])
        insn["jip"] = sext(get_field(lo64, hi64, F["IMM_LO_32"]), 32)
        insn["uip"] = sext(get_field(lo64, hi64, F["IMM_HI_32"]), 32) if fmt == "GEN_FORMAT_BRANCH_TWO_SRC" else 0
        return insn

    if fmt == "GEN_FORMAT_BASIC_THREE_SRC":
        is_flt = bool(get_field(lo64, hi64, F["THREE_EXEC_DATA_TYPE"]))
        dst_t = decode_type_3src(isa_id, get_field(lo64, hi64, F["THREE_DST_TYPE"]), is_flt)
        s0_t = decode_type_3src(isa_id, get_field(lo64, hi64, F["THREE_SRC0_TYPE"]), is_flt)
        s1_t = decode_type_3src(isa_id, get_field(lo64, hi64, F["THREE_SRC1_TYPE"]), is_flt)
        s2_t = decode_type_3src(isa_id, get_field(lo64, hi64, F["THREE_SRC2_TYPE"]), is_flt)
        d_rf, d_nr, d_sub = dec_direct_op("THREE_DST_OPERAND")
        insn["dst"] = {
            "file": d_rf, "type": dst_t, "nr": d_nr, "subnr": d_sub,
            "hstride": get_field(lo64, hi64, F["THREE_DST_HSTRIDE"]) + 1, "writemask": 0xF,
        }
        s0_imm = get_field(lo64, hi64, F["SRC0_IS_IMM"])
        s2_imm = get_field(lo64, hi64, F["THREE_SRC2_IS_IMM"])
        abs0 = get_field(lo64, hi64, F["SRC0_ABS"]) if mnem != "BFN" else 0
        neg0 = get_field(lo64, hi64, F["SRC0_NEGATE"]) if mnem != "BFN" else 0
        abs1 = get_field(lo64, hi64, F["THREE_SRC1_ABS"]) if mnem != "BFN" else 0
        neg1 = get_field(lo64, hi64, F["THREE_SRC1_NEGATE"]) if mnem != "BFN" else 0
        abs2 = get_field(lo64, hi64, F["THREE_SRC2_ABS"]) if mnem != "BFN" else 0
        neg2 = get_field(lo64, hi64, F["THREE_SRC2_NEGATE"]) if mnem != "BFN" else 0

        if s0_imm:
            insn["srcs"].append({"file": "IMM", "type": s0_t, "imm": get_field(lo64, hi64, F["THREE_SRC0_IMM"])})
        else:
            rf, nr, sub = dec_direct_op("THREE_SRC0_OPERAND")
            vs = decode_vstride_3src(get_field(lo64, hi64, F["THREE_SRC0_VSTRIDE"]))
            hs = decode_stride(get_field(lo64, hi64, F["THREE_SRC0_HSTRIDE"]))
            w = 1 if vs == 0 and hs == 0 else (4 if vs >= 4 else max(1, vs))
            insn["srcs"].append({"file": rf, "type": s0_t, "nr": nr, "subnr": sub, "vstride": vs, "width": w, "hstride": hs, "abs": abs0, "neg": neg0})

        rf, nr, sub = dec_direct_op("THREE_SRC1_OPERAND")
        vs = decode_vstride_3src(get_field(lo64, hi64, F["THREE_SRC1_VSTRIDE"]))
        hs = decode_stride(get_field(lo64, hi64, F["THREE_SRC1_HSTRIDE"]))
        w = 1 if vs == 0 and hs == 0 else (4 if vs >= 4 else max(1, vs))
        insn["srcs"].append({"file": rf, "type": s1_t, "nr": nr, "subnr": sub, "vstride": vs, "width": w, "hstride": hs, "abs": abs1, "neg": neg1})

        if s2_imm:
            insn["srcs"].append({"file": "IMM", "type": s2_t, "imm": get_field(lo64, hi64, F["THREE_SRC2_IMM"])})
        else:
            rf, nr, sub = dec_direct_op("THREE_SRC2_OPERAND")
            hs = decode_stride(get_field(lo64, hi64, F["THREE_SRC2_HSTRIDE"]))
            vs = 0 if hs == 0 else (8 if hs == 1 else 16)
            w = 1 if hs == 0 else 8
            insn["srcs"].append({"file": rf, "type": s2_t, "nr": nr, "subnr": sub, "vstride": vs, "width": w, "hstride": hs, "abs": abs2, "neg": neg2})
        return insn

    # BASIC_ONE_SRC / BASIC_TWO_SRC
    if mnem != "SYNC":
        d_rf, d_nr, d_sub = dec_direct_op("DST_OPERAND", extra_field="DST_OPERAND_EXTRA")
        d_t = decode_type(isa_id, d_rf, get_field(lo64, hi64, F["DST_TYPE"]))
        d_hs = decode_stride(get_field(lo64, hi64, F["DST_HSTRIDE"]))
        insn["dst"] = {"file": d_rf, "type": d_t, "nr": d_nr, "subnr": d_sub, "hstride": d_hs, "writemask": 0xF}

    imm_src = -1
    if get_field(lo64, hi64, F["SRC0_IS_IMM"]):
        imm_src = 0
        s0_t = decode_type(isa_id, "IMM", get_field(lo64, hi64, F["SRC0_TYPE"]))
        insn["srcs"].append({"file": "IMM", "type": s0_t, "imm": 0})
    else:
        rf, nr, sub = dec_direct_op("SRC0_OPERAND", extra_field="SRC0_OPERAND_EXTRA")
        s0_t = decode_type(isa_id, rf, get_field(lo64, hi64, F["SRC0_TYPE"]))
        vs_raw = get_field(lo64, hi64, F["SRC0_VSTRIDE"])
        vs = 0xFF if (not is_xe2 and vs_raw == 0xF) else decode_stride(vs_raw)
        w = 1 << get_field(lo64, hi64, F["SRC0_WIDTH"])
        hs = decode_stride(get_field(lo64, hi64, F["SRC0_HSTRIDE"]))
        insn["srcs"].append({
            "file": rf, "type": s0_t, "nr": nr, "subnr": sub,
            "vstride": vs, "width": w, "hstride": hs,
            "abs": get_field(lo64, hi64, F["SRC0_ABS"]),
            "neg": get_field(lo64, hi64, F["SRC0_NEGATE"]),
        })

    if fmt == "GEN_FORMAT_BASIC_TWO_SRC":
        if get_field(lo64, hi64, F["SRC1_IS_IMM"]):
            imm_src = 1
            s1_t = decode_type(isa_id, "IMM", get_field(lo64, hi64, F["SRC1_TYPE"]))
            insn["srcs"].append({"file": "IMM", "type": s1_t, "imm": 0})
        else:
            rf, nr, sub = dec_direct_op("SRC1_OPERAND")
            s1_t = decode_type(isa_id, rf, get_field(lo64, hi64, F["SRC1_TYPE"]))
            vs_raw = get_field(lo64, hi64, F["SRC1_VSTRIDE"])
            vs = 0xFF if (not is_xe2 and vs_raw == 0xF) else decode_stride(vs_raw)
            w = 1 << get_field(lo64, hi64, F["SRC1_WIDTH"])
            hs = decode_stride(get_field(lo64, hi64, F["SRC1_HSTRIDE"]))
            insn["srcs"].append({
                "file": rf, "type": s1_t, "nr": nr, "subnr": sub,
                "vstride": vs, "width": w, "hstride": hs,
                "abs": get_field(lo64, hi64, F["SRC1_ABS"]),
                "neg": get_field(lo64, hi64, F["SRC1_NEGATE"]),
            })

    if imm_src != -1:
        t = insn["srcs"][imm_src]["type"]
        val = get_field(lo64, hi64, F["IMM_LO_32"])
        if TYPE_BYTES.get(t, 4) > 4:
            val |= get_field(lo64, hi64, F["IMM_HI_32"]) << 32
        insn["srcs"][imm_src]["imm"] = val
    return insn


def decode_insn(code, off, isa_id):
    lo64, hi64 = struct.unpack_from("<QQ", code, off)
    if get_bits(lo64, hi64, 29, 29):
        raise ValueError(f"Unexpected compacted instruction at 0x{off:x}")
    info = ISA_INFO[isa_id]
    hw_opc = get_bits(lo64, hi64, 6, 0)
    op_info = MESA_OPCODES[info["op_key"]].get(hw_opc)
    if op_info is None or op_info["name"] == "ILLEGAL":
        raise ValueError(f"Illegal/unknown HW opcode {hw_opc} for {info['name']} at 0x{off:x}")
    if isa_id == ISA_GEN9:
        return _decode_pre_xe(lo64, hi64, off, op_info)
    return _decode_xe(lo64, hi64, off, isa_id, op_info)


# ---- Static Silicon Hazard Linter ----

def _reg_span(op, exec_size, grf_bytes, is_dst=False):
    if not op or op.get("file") != "GRF":
        return set()
    nr = op["nr"]
    subnr = op.get("subnr", 0)
    tbytes = TYPE_BYTES.get(op.get("type", "UD"), 4)
    if is_dst:
        hs = max(1, op.get("hstride", 1))
        end_byte = nr * grf_bytes + subnr + max(0, exec_size - 1) * hs * tbytes + tbytes - 1
    else:
        vs = op.get("vstride", 0)
        w = max(1, op.get("width", 1))
        hs = op.get("hstride", 0)
        if vs == 0xFF:
            vs = w * hs
        last = max(0, exec_size - 1)
        elem = (last // w) * vs + (last % w) * hs
        end_byte = nr * grf_bytes + subnr + elem * tbytes + tbytes - 1
    return set(range(nr, (end_byte // grf_bytes) + 1))


def _send_reg_spans(insn):
    s = insn["send"]
    dst_regs = set()
    if insn["dst"] and insn["dst"]["file"] == "GRF" and s["rlen"] > 0:
        dst_regs = set(range(insn["dst"]["nr"], insn["dst"]["nr"] + s["rlen"]))
    src_regs = set()
    if insn["srcs"] and insn["srcs"][0]["file"] == "GRF" and s["mlen"] > 0:
        src_regs |= set(range(insn["srcs"][0]["nr"], insn["srcs"][0]["nr"] + s["mlen"]))
    if len(insn["srcs"]) > 1 and insn["srcs"][1]["file"] == "GRF" and s["ex_mlen"] > 0:
        src_regs |= set(range(insn["srcs"][1]["nr"], insn["srcs"][1]["nr"] + s["ex_mlen"]))
    return dst_regs, src_regs


def _alu_pipe(insn, isa_id):
    mnem = insn["mnem"]
    if mnem in ("NOP", "SYNC", "WAIT", "SEND", "SENDC", "SENDS", "SENDSC",
                "IF", "ELSE", "ENDIF", "WHILE", "BREAK", "CONTINUE", "HALT", "GOTO"):
        return None
    if mnem == "MATH":
        return "MATH" if isa_id == ISA_XE2 else None
    types = []
    if insn["dst"]:
        types.append(insn["dst"]["type"])
    for s in insn["srcs"]:
        types.append(s["type"])
    if any(t in FLOAT_TYPES for t in types):
        return "FLOAT"
    return "INT"


def lint_shader(code, isa_id):
    """Decode and statically verify all Intel EU silicon rules & workarounds."""
    info = ISA_INFO[isa_id]
    grf_bytes = info["grf_bytes"]
    assert len(code) > 0 and len(code) % 64 == 0, f"{info['name']}: code size {len(code)} must be non-zero multiple of 64"

    insns = [decode_insn(code, off, isa_id) for off in range(0, len(code), 16)]
    by_off = {ins["off"]: (idx, ins) for idx, ins in enumerate(insns)}

    eot_indices = [i for i, ins in enumerate(insns) if ins["format"] == "GEN_FORMAT_SEND" and ins["send"]["eot"]]
    assert eot_indices, f"{info['name']}: shader has no EOT SEND!"
    last_eot = eot_indices[-1]
    for i in range(last_eot + 1, len(insns)):
        assert insns[i]["mnem"] == "NOP", f"{info['name']}: non-NOP {insns[i]['mnem']} after EOT at 0x{insns[i]['off']:x}"

    # Track SWSB SBID tokens (Gen12/Xe/Xe2) and ALU pipe crossings (Xe/Xe2)
    pending_sbid = {}  # sbid -> {"dst": set, "src": set, "off": int}
    last_writer_pipe = {}  # grf_nr -> pipe ("FLOAT", "INT", "MATH")
    cf_mnems = {"IF", "ELSE", "ENDIF", "WHILE", "BREAK", "CONTINUE", "GOTO", "HALT", "JMPI", "BRC", "BRD"}

    for idx, ins in enumerate(insns):
        mnem = ins["mnem"]
        fmt = ins["format"]
        off = ins["off"]

        # 2. Integer 32x32 MUL check
        if mnem == "MUL":
            s0_t = ins["srcs"][0]["type"]
            s1_t = ins["srcs"][1]["type"]
            if s0_t in ("D", "UD") or s1_t in ("D", "UD"):
                assert s1_t in ("W", "UW"), f"{info['name']} @0x{off:x}: illegal 32x32 integer MUL ({s0_t} * {s1_t})"

        # 3. 64-bit integer ALU check on Gen9/Gen12/Xe
        if isa_id in (ISA_GEN9, ISA_GEN12, ISA_XE) and fmt in (
            "GEN_FORMAT_BASIC_ONE_SRC", "GEN_FORMAT_BASIC_TWO_SRC", "GEN_FORMAT_BASIC_THREE_SRC"
        ):
            all_t = ([ins["dst"]["type"]] if ins["dst"] else []) + [s["type"] for s in ins["srcs"]]
            for t in all_t:
                assert t not in ("UQ", "Q"), f"{info['name']} @0x{off:x}: illegal 64-bit int ({t}) ALU on {info['name']}"

        # 3b. UV immediate legality (Mesa gen_validate.cpp: dst_type_size * dst_hstride == 2)
        for s in ins["srcs"]:
            if s.get("file") == "IMM" and s.get("type") == "UV":
                dst = ins["dst"]
                assert dst is not None and TYPE_BYTES.get(dst["type"], 0) * max(1, dst.get("hstride", 1)) == 2, (
                    f"{info['name']} @0x{off:x} ({mnem}): UV immediate requires dst_type_size * dst_hstride == 2, "
                    f"got {dst['type'] if dst else None}<{dst.get('hstride', 1) if dst else 0}>"
                )

        # 3c. Xe/Xe2 (verx10 >= 125) float-type (F/HF) non-scalar regioning legality
        if isa_id in (ISA_XE, ISA_XE2) and fmt in ("GEN_FORMAT_BASIC_ONE_SRC", "GEN_FORMAT_BASIC_TWO_SRC") and ins["dst"] is not None:
            dst = ins["dst"]
            dst_t = dst["type"]
            dst_sub = dst.get("subnr", 0)
            dst_bs = TYPE_BYTES.get(dst_t, 4) * max(1, dst.get("hstride", 1))
            for s in ins["srcs"]:
                if s.get("file") != "GRF":
                    continue
                if s["type"] not in ("F", "HF") and dst_t not in ("F", "HF"):
                    continue
                vs = s.get("vstride", 0)
                w = max(1, s.get("width", 1))
                hs = s.get("hstride", 0)
                is_scalar = (vs == 0 and hs == 0 and w == 1)
                if not is_scalar:
                    assert hs >= 1 and (vs == 0xFF or vs == w * hs), (
                        f"{info['name']} @0x{off:x} ({mnem}): non-linear float region <{vs};{w},{hs}> on {s['type']}"
                    )
                    assert s.get("subnr", 0) == dst_sub, (
                        f"{info['name']} @0x{off:x} ({mnem}): float subreg mismatch src.{s.get('subnr', 0)} != dst.{dst_sub}"
                    )
                    src_bs = TYPE_BYTES.get(s["type"], 4) * hs
                    assert src_bs == dst_bs, (
                        f"{info['name']} @0x{off:x} ({mnem}): float stride mismatch src={src_bs}B != dst={dst_bs}B"
                    )

        # 3d. Gen9 Pre_Xe 1-src immediate must mirror SRC0_TYPE in SRC1_TYPE (dw2[30:27])
        if isa_id == ISA_GEN9 and fmt == "GEN_FORMAT_BASIC_ONE_SRC" and ins["srcs"] and ins["srcs"][0]["file"] == "IMM":
            s0_hw = get_bits(ins["lo64"], ins["hi64"], 46, 43)
            s1_hw = get_bits(ins["lo64"], ins["hi64"], 94, 91)
            assert s1_hw == s0_hw, f"gen9 @0x{off:x} ({mnem}): 1-src imm must set SRC1_TYPE ({s1_hw}) == SRC0_TYPE ({s0_hw})"

        # 4. SWSB discipline on Gen12 / Xe / Xe2
        if info["has_swsb"]:
            sw = ins["swsb"]
            if isa_id == ISA_GEN12:
                assert sw["pipe"] == "NONE", f"gen12 @0x{off:x}: illegal pipe SWSB 0x{sw['raw']:02x}"
                assert sw["raw"] != 0x10, f"gen12 @0x{off:x}: illegal 0x10 SWSB token!"

            # Process SBID waits BEFORE checking operand hazards
            if sw["mode"] == "DST":
                pending_sbid.pop(sw["sbid"], None)
            elif sw["mode"] == "SRC":
                if sw["sbid"] in pending_sbid:
                    pending_sbid[sw["sbid"]]["src"] = set()

            if mnem == "SYNC":
                if ins["sync_fc"] == SYNC_ALLWR:
                    pending_sbid.clear()
                    last_writer_pipe.clear()
                elif ins["sync_fc"] == SYNC_ALLRD:
                    for v in pending_sbid.values():
                        v["src"] = set()
                elif ins["sync_fc"] == SYNC_BAR:
                    last_writer_pipe.clear()

            # Check operand hazards against unwaited SBIDs
            if fmt == "GEN_FORMAT_SEND":
                cur_dst, cur_src = _send_reg_spans(ins)
            else:
                cur_dst = _reg_span(ins["dst"], ins["exec_size"], grf_bytes, is_dst=True)
                cur_src = set()
                for s in ins["srcs"]:
                    cur_src |= _reg_span(s, ins["exec_size"], grf_bytes, is_dst=False)

            for sid, info_s in pending_sbid.items():
                if cur_src & info_s["dst"]:
                    raise AssertionError(f"{info['name']} @0x{off:x} ({mnem}): RAW hazard on {cur_src & info_s['dst']} from unwaited SBID ${sid} (set @0x{info_s['off']:x})")
                if cur_dst & info_s["dst"]:
                    raise AssertionError(f"{info['name']} @0x{off:x} ({mnem}): WAW hazard on {cur_dst & info_s['dst']} from unwaited SBID ${sid} (set @0x{info_s['off']:x})")
                if cur_dst & info_s["src"]:
                    raise AssertionError(f"{info['name']} @0x{off:x} ({mnem}): WAR hazard on {cur_dst & info_s['src']} from unwaited SBID ${sid} (set @0x{info_s['off']:x})")

            # Out-of-order SEND (and MATH on Gen12/Xe) must set a valid SBID token
            is_ooo = fmt == "GEN_FORMAT_SEND" or (isa_id in (ISA_GEN12, ISA_XE) and mnem == "MATH")
            if is_ooo:
                is_eot = fmt == "GEN_FORMAT_SEND" and ins["send"]["eot"]
                if not is_eot:
                    assert sw["mode"] == "SET", f"{info['name']} @0x{off:x} ({mnem}): out-of-order insn must set SBID token (got raw=0x{sw['raw']:x})"
                    if isa_id in (ISA_GEN12, ISA_XE):
                        assert 0 <= sw["sbid"] <= 15, f"{info['name']} @0x{off:x}: SBID {sw['sbid']} out of range"
                    else:
                        assert 0 <= sw["sbid"] <= 31, f"{info['name']} @0x{off:x}: SBID {sw['sbid']} out of range"
                    pending_sbid[sw["sbid"]] = {"dst": cur_dst, "src": cur_src, "off": off}

            # Pipe crossing check on Xe / Xe2
            if isa_id in (ISA_XE, ISA_XE2):
                pipe = _alu_pipe(ins, isa_id)
                if pipe is not None:
                    for r in (cur_src | cur_dst):
                        prev_p = last_writer_pipe.get(r)
                        if prev_p is not None and prev_p != pipe:
                            # Bare single-pipe @N (pipe == NONE and regdist > 0) does NOT synchronize across pipes!
                            if sw["regdist"] > 0 and sw["pipe"] == "NONE":
                                raise AssertionError(
                                    f"{info['name']} @0x{off:x} ({mnem}): cross-pipe hazard on r{r} ({prev_p}->{pipe}) using bare @{sw['regdist']} instead of A@N or explicit pipe!"
                                )
                    if sw["pipe"] == "ALL" and sw["regdist"] > 0:
                        last_writer_pipe.clear()
                    for r in cur_dst:
                        last_writer_pipe[r] = pipe
                elif mnem in cf_mnems:
                    last_writer_pipe.clear()

        # 5. SEND checks
        if fmt == "GEN_FORMAT_SEND":
            s = ins["send"]
            sfid = s["sfid"]
            desc = s["desc"]

            if s["eot"]:
                assert ins["dst"]["file"] == "ARF" and ins["dst"]["nr"] == ARF_NULL, f"{info['name']} @0x{off:x}: EOT dst must be ARF NULL"
                assert ins["srcs"][0]["file"] == "GRF" and 112 <= ins["srcs"][0]["nr"] <= 127, f"{info['name']} @0x{off:x}: EOT src0 r{ins['srcs'][0]['nr']} must be in r112..r127"
                assert ins["no_mask"] == 1, f"{info['name']} @0x{off:x}: EOT SEND must set NoMask=1"
                if isa_id == ISA_GEN9:
                    assert sfid == SFID_THREAD_SPAWNER, f"gen9 @0x{off:x}: EOT SFID must be 7 (THREAD_SPAWNER), got {sfid}"
                    assert s["desc_dw3"] == 0x82000010, f"gen9 @0x{off:x}: EOT desc must be 0x82000010, got 0x{s['desc_dw3']:08x}"
                elif isa_id == ISA_GEN12:
                    assert sfid == SFID_THREAD_SPAWNER, f"gen12 @0x{off:x}: EOT SFID must be 7 (THREAD_SPAWNER), got {sfid}"
                    assert desc == 0x02000000, f"gen12 @0x{off:x}: EOT desc must be 0x02000000, got 0x{desc:08x}"
                else:
                    assert sfid == SFID_MESSAGE_GATEWAY, f"{info['name']} @0x{off:x}: EOT SFID must be 3 (MESSAGE_GATEWAY), got {sfid}"
                    assert desc == 0x02000000, f"{info['name']} @0x{off:x}: EOT desc must be 0x02000000, got 0x{desc:08x}"
                    assert ins["swsb"]["raw"] != 0, f"{info['name']} @0x{off:x}: EOT SEND must have non-zero SWSB (Wa_14013672992)!"

            elif sfid == SFID_MESSAGE_GATEWAY and (desc & 0x7) == 4:
                # 6. Barrier checks
                assert ins["dst"]["file"] == "ARF" and ins["dst"]["nr"] == ARF_NULL, f"{info['name']} @0x{off:x}: barrier dst must be ARF NULL"
                assert ins["no_mask"] == 1, f"{info['name']} @0x{off:x}: barrier SEND must set NoMask=1"
                assert desc == 0x02000004, f"{info['name']} @0x{off:x}: barrier desc must be 0x02000004, got 0x{desc:08x}"
                # Must be immediately followed by WAIT n0.0 (Gen9) or SYNC.BAR (Gen12/Xe/Xe2)
                assert idx + 1 < len(insns), f"{info['name']} @0x{off:x}: barrier SEND at end of shader"
                nxt = insns[idx + 1]
                if isa_id == ISA_GEN9:
                    assert nxt["mnem"] == "WAIT", f"gen9 @0x{off:x}: barrier SEND must be followed by WAIT n0.0, got {nxt['mnem']}"
                    assert nxt["srcs"][0]["file"] == "ARF" and nxt["srcs"][0]["nr"] == ARF_NOTIFICATION_COUNT and nxt["srcs"][0]["subnr"] == 0, \
                        f"gen9 @0x{off:x}: WAIT must target n0.0"
                else:
                    assert nxt["mnem"] == "SYNC" and nxt["sync_fc"] == SYNC_BAR, \
                        f"{info['name']} @0x{off:x}: barrier SEND must be followed by SYNC.BAR, got {nxt['mnem']}"
                    assert nxt["swsb"]["raw"] == 0, f"{info['name']} @0x{off:x}: SYNC.BAR must have SWSB=0"
                    assert nxt["no_mask"] == 1, f"{info['name']} @0x{off:x}: SYNC.BAR must have NoMask=1"
                # Must be preceded by committed memory fence (HDC0 on Gen9/12, SLM 0x0210029f on Xe/Xe2) + sync.allwr on Gen12+
                found_fence = False
                found_allwr = (isa_id == ISA_GEN9)
                for b in range(idx - 1, max(-1, idx - 12), -1):
                    prev = insns[b]
                    if prev["mnem"] == "SYNC" and prev["sync_fc"] == SYNC_ALLWR:
                        found_allwr = True
                    if prev["format"] == "GEN_FORMAT_SEND":
                        ps = prev["send"]
                        if isa_id in (ISA_GEN9, ISA_GEN12) and ps["sfid"] == SFID_HDC0 and ((ps["desc"] >> 14) & 0x1F) == HDC0_MEMORY_FENCE:
                            found_fence = True
                        if isa_id in (ISA_XE, ISA_XE2) and ps["sfid"] == SFID_SLM and ps["desc"] == 0x0210029F:
                            found_fence = True
                    if found_fence and found_allwr:
                        break
                assert found_fence, f"{info['name']} @0x{off:x}: Gateway barrier missing preceding committed memory fence!"
                assert found_allwr, f"{info['name']} @0x{off:x}: Gateway barrier missing preceding SYNC.ALLWR!"

            elif sfid == SFID_HDC1:
                assert isa_id in (ISA_GEN9, ISA_GEN12), f"{info['name']} @0x{off:x}: SFID_HDC1 not used on LSC targets"
                mt = (desc >> 14) & 0x1F
                if mt in (HDC1_UNTYPED_WRITE, HDC1_A64_UNTYPED_WRITE, HDC1_A64_SCATTERED_WRITE, HDC1_A64_OWORD_WRITE):
                    assert ins["dst"]["file"] == "ARF" and ins["dst"]["nr"] == ARF_NULL, f"{info['name']} @0x{off:x}: store dst must be ARF NULL"

            elif sfid in (SFID_UGM, SFID_SLM):
                assert isa_id in (ISA_XE, ISA_XE2), f"{info['name']} @0x{off:x}: LSC SFID {sfid} illegal on {info['name']}"
                ld = decode_lsc_desc(isa_id, desc)
                assert ld["mlen"] >= 1, f"{info['name']} @0x{off:x}: LSC mlen must be >= 1"
                if ld["op"] != LSC_OP_FENCE:
                    if sfid == SFID_UGM:
                        assert ld["addr_size"] in (LSC_ADDR_SIZE_A64, LSC_ADDR_SIZE_A32), f"{info['name']} @0x{off:x}: bad UGM addr_size {ld['addr_size']}"
                    else:
                        assert ld["addr_size"] == LSC_ADDR_SIZE_A32, f"{info['name']} @0x{off:x}: bad SLM addr_size {ld['addr_size']}"
                    assert ld["data_size"] in (LSC_DATA_SIZE_D32, LSC_DATA_SIZE_D64), f"{info['name']} @0x{off:x}: bad LSC data_size {ld['data_size']}"
                    if ld["op"] in (LSC_OP_STORE, LSC_OP_STORE_CMASK):
                        assert ins["dst"]["file"] == "ARF" and ins["dst"]["nr"] == ARF_NULL, f"{info['name']} @0x{off:x}: LSC store dst must be ARF NULL"
                        assert s["ex_mlen"] >= 1, f"{info['name']} @0x{off:x}: LSC store must have ex_mlen >= 1"
                    elif ld["op"] in (LSC_OP_LOAD, LSC_OP_LOAD_CMASK):
                        assert ld["rlen"] >= 1, f"{info['name']} @0x{off:x}: LSC load must have rlen >= 1"
                    elif sfid == SFID_UGM and ld["op"] >= LSC_OP_ATOMIC_INC:
                        assert ((desc >> 18) & 1) == 1, (
                            f"{info['name']} @0x{off:x}: LSC UGM atomic desc=0x{desc:08x} must set L1UC_L3WB (bit 18)"
                        )

            elif sfid == SFID_SAMPLER:
                simd_mode = (desc >> 17) & 3
                if isa_id == ISA_XE2:
                    assert simd_mode == 2, f"xe2 @0x{off:x}: SFID_SAMPLER must use SIMD16 (simd_mode==2), got {simd_mode}"
                else:
                    assert simd_mode == 1, f"{info['name']} @0x{off:x}: SFID_SAMPLER must use SIMD8 (simd_mode==1), got {simd_mode}"

        # 7. Control-flow checks
        if fmt in ("GEN_FORMAT_BRANCH_ONE_SRC", "GEN_FORMAT_BRANCH_TWO_SRC"):
            jip_tgt = off + ins["jip"]
            assert jip_tgt % 16 == 0 and 0 <= jip_tgt < len(code), f"{info['name']} @0x{off:x} ({mnem}): bad JIP target 0x{jip_tgt:x}"
            if fmt == "GEN_FORMAT_BRANCH_TWO_SRC":
                uip_tgt = off + ins["uip"]
                assert uip_tgt % 16 == 0 and 0 <= uip_tgt < len(code), f"{info['name']} @0x{off:x} ({mnem}): bad UIP target 0x{uip_tgt:x}"
                if isa_id in (ISA_GEN12, ISA_XE, ISA_XE2):
                    assert ins["src0_is_imm"] == 1 and ins["src1_is_imm"] == 1, \
                        f"{info['name']} @0x{off:x} ({mnem}): 2-src branch must set BOTH SRC0_IS_IMM and SRC1_IS_IMM"
            if isa_id == ISA_GEN9 and mnem == "ELSE":
                assert ins["branch_ctrl"] == 1, f"gen9 @0x{off:x}: ELSE must set branch_control=1 (Wa_220160235)"
                t_idx, t_ins = by_off[jip_tgt]
                assert t_ins["mnem"] == "NOP" and t_idx + 1 < len(insns) and insns[t_idx + 1]["mnem"] == "ENDIF", \
                    f"gen9 @0x{off:x}: ELSE JIP must target NOP right before ENDIF (Wa_220160235)"
            if isa_id == ISA_XE2 and mnem == "WHILE":
                if idx > 0:
                    assert insns[idx - 1]["mnem"] not in cf_mnems, \
                        f"xe2 @0x{off:x}: WHILE immediately preceded by CF insn {insns[idx - 1]['mnem']} (HSD 22020521218)"

    return insns


# ---- Multi-Thread Workgroup SIMD8 / SIMD16 Emulator ----

class _MemSpace:
    """Virtual address space backed by caller gmem dict(s) + optional argument block."""
    def __init__(self, gmem, arg_va=None, arg_block=None):
        self.regions = []
        if isinstance(gmem, dict) and "base" in gmem and "buf" in gmem:
            self.regions.append((gmem["base"], gmem["buf"]))
        elif isinstance(gmem, list):
            for r in gmem:
                self.regions.append((r["base"], r["buf"]))
        if arg_va is not None and arg_block is not None:
            self.regions.append((arg_va, arg_block))

    def _locate(self, va, size):
        for base, buf in self.regions:
            if base <= va and va + size <= base + len(buf):
                return buf, va - base
        raise KeyError(f"Unmapped global VA 0x{va:016x} (size={size})")

    def read_u32(self, va):
        buf, off = self._locate(va, 4)
        return struct.unpack_from("<I", buf, off)[0]

    def write_u32(self, va, val):
        buf, off = self._locate(va, 4)
        struct.pack_into("<I", buf, off, val & MASK32)

    def read_u64(self, va):
        buf, off = self._locate(va, 8)
        return struct.unpack_from("<Q", buf, off)[0]

    def write_u64(self, va, val):
        buf, off = self._locate(va, 8)
        struct.pack_into("<Q", buf, off, val & MASK64)


class _Thread:
    def __init__(self, tid, isa_id, local_xyz, wg_xyz, buf_vas, uniforms, arg_va):
        info = ISA_INFO[isa_id]
        self.tid = tid
        self.isa_id = isa_id
        self.simd = info["simd"]
        self.grf_bytes = info["grf_bytes"]
        self.grf = bytearray(128 * self.grf_bytes)
        self.flags = {0: 0, 1: 0, 2: 0, 3: 0}  # (nr*2 + subnr) -> 32-bit mask
        self.acc = [0] * 32
        self.slm_pending = {}  # byte_addr -> u32 (unflushed SLM writes!)
        self.barrier_signaled = False
        self.waiting_barrier = False
        self.done = False

        lx, ly, lz = local_xyz
        total = lx * ly * lz
        wg_x, wg_y, wg_z = wg_xyz

        # r0: wg_x/y/z + per-gen barrier ID in r0.2
        struct.pack_into("<I", self.grf, 1 * 4, wg_x & MASK32)
        struct.pack_into("<I", self.grf, 6 * 4, wg_y & MASK32)
        struct.pack_into("<I", self.grf, 7 * 4, wg_z & MASK32)
        if isa_id == ISA_GEN9:
            r0_2 = 0x85000000
        elif isa_id == ISA_GEN12:
            r0_2 = 0x35000000
        else:
            r0_2 = 0x42000000 | (tid & 0xFF)
        struct.pack_into("<I", self.grf, 2 * 4, r0_2)

        if isa_id in (ISA_GEN9, ISA_GEN12):
            # CURBE payload: r1 = buf_vas[0..3], r2..r9 = uniforms[0..63], r10.0 = subgroup_id
            for i in range(min(4, len(buf_vas))):
                struct.pack_into("<Q", self.grf, 1 * self.grf_bytes + i * 8, buf_vas[i] & MASK64)
            for i in range(min(64, len(uniforms))):
                struct.pack_into("<I", self.grf, 2 * self.grf_bytes + i * 4, uniforms[i] & MASK32)
            struct.pack_into("<I", self.grf, 10 * self.grf_bytes, tid & MASK32)
        else:
            # COMPUTE_WALKER payload: r1/r2/r3 = UW local_id.x/y/z, r4.0..1 = arg_va
            for k in range(self.simd):
                lin = tid * self.simd + k
                if lin < total:
                    lid_x = lin % lx
                    lid_y = (lin // lx) % ly
                    lid_z = lin // (lx * ly)
                else:
                    lid_x = lid_y = lid_z = 0
                struct.pack_into("<H", self.grf, 1 * self.grf_bytes + k * 2, lid_x & 0xFFFF)
                struct.pack_into("<H", self.grf, 2 * self.grf_bytes + k * 2, lid_y & 0xFFFF)
                struct.pack_into("<H", self.grf, 3 * self.grf_bytes + k * 2, lid_z & 0xFFFF)
            struct.pack_into("<Q", self.grf, 4 * self.grf_bytes, arg_va & MASK64)

        # Initial Per-Channel IP (PcIP) mask: trailing lanes beyond total_lanes are disabled
        self.pcip = [0 if (tid * self.simd + k < total) else 0xFFFFFFFF for k in range(self.simd)]
        self.ip = 0

    def _read_raw(self, byte_off, typ):
        if typ == "UB":
            return self.grf[byte_off]
        if typ == "B":
            return struct.unpack_from("<b", self.grf, byte_off)[0]
        if typ == "UW":
            return struct.unpack_from("<H", self.grf, byte_off)[0]
        if typ == "W":
            return struct.unpack_from("<h", self.grf, byte_off)[0]
        if typ == "UD":
            return struct.unpack_from("<I", self.grf, byte_off)[0]
        if typ == "D":
            return struct.unpack_from("<i", self.grf, byte_off)[0]
        if typ == "UQ":
            return struct.unpack_from("<Q", self.grf, byte_off)[0]
        if typ == "Q":
            return struct.unpack_from("<q", self.grf, byte_off)[0]
        if typ == "HF":
            return f16_to_f32(struct.unpack_from("<H", self.grf, byte_off)[0])
        if typ == "F":
            return struct.unpack_from("<f", self.grf, byte_off)[0]
        if typ == "DF":
            return struct.unpack_from("<d", self.grf, byte_off)[0]
        raise ValueError(f"Unsupported read type {typ}")

    def _write_raw(self, byte_off, typ, val):
        if typ == "UB":
            self.grf[byte_off] = int(val) & 0xFF
        elif typ == "B":
            struct.pack_into("<b", self.grf, byte_off, sext(int(val), 8))
        elif typ == "UW":
            struct.pack_into("<H", self.grf, byte_off, int(val) & 0xFFFF)
        elif typ == "W":
            struct.pack_into("<h", self.grf, byte_off, sext(int(val), 16))
        elif typ == "UD":
            struct.pack_into("<I", self.grf, byte_off, int(val) & MASK32)
        elif typ == "D":
            struct.pack_into("<i", self.grf, byte_off, sext(int(val), 32))
        elif typ == "UQ":
            struct.pack_into("<Q", self.grf, byte_off, int(val) & MASK64)
        elif typ == "Q":
            struct.pack_into("<q", self.grf, byte_off, sext(int(val), 64))
        elif typ == "HF":
            struct.pack_into("<H", self.grf, byte_off, f32_to_f16_bits(float(val)))
        elif typ == "F":
            if isinstance(val, tuple) and val[0] == "BITS":
                struct.pack_into("<I", self.grf, byte_off, val[1] & MASK32)
            else:
                struct.pack_into("<I", self.grf, byte_off, f32_to_u32(float(val)))
        elif typ == "DF":
            struct.pack_into("<d", self.grf, byte_off, float(val))
        else:
            raise ValueError(f"Unsupported write type {typ}")

    def read_src_lane(self, src, k, align16):
        typ = src["type"]
        if src["file"] == "IMM":
            imm = src["imm"]
            if typ == "F":
                return u32_to_f32(imm)
            if typ == "HF":
                return f16_to_f32(imm)
            if typ == "D":
                return sext(imm, 32)
            if typ == "W":
                return sext(imm, 16)
            if typ == "UW":
                return imm & 0xFFFF
            if typ == "UD":
                return imm & MASK32
            if typ == "UV":
                return (imm >> ((k & 7) * 4)) & 0xF
            if typ == "V":
                return sext((imm >> ((k & 7) * 4)) & 0xF, 4)
            if typ == "VF":
                b = (imm >> ((k & 3) * 8)) & 0xFF
                if (b & 0x7F) == 0:
                    return -0.0 if (b & 0x80) else 0.0
                sign = -1.0 if (b & 0x80) else 1.0
                exp = ((b >> 4) & 7) - 3
                mant = 1.0 + (b & 0xF) / 16.0
                return sign * math.ldexp(mant, exp)
            return imm

        if src["file"] == "ARF":
            nr = src["nr"]
            if nr == ARF_NULL:
                return 0.0 if typ in FLOAT_TYPES else 0
            if nr == ARF_ACCUMULATOR:
                return self.acc[k]
            if nr == ARF_FLAG:
                fidx = (src.get("subnr", 0) // 2) & 3
                return self.flags[fidx]
            return 0

        tbytes = TYPE_BYTES[typ]
        if align16:
            if src.get("rep_ctrl", 0):
                boff = src["nr"] * self.grf_bytes + src.get("subnr", 0)
            else:
                swiz = (src.get("swizzle", 0xE4) >> (2 * (k & 3))) & 3
                boff = src["nr"] * self.grf_bytes + src.get("subnr", 0) + (k // 4) * 16 + swiz * tbytes
        else:
            vs = src.get("vstride", 0)
            w = max(1, src.get("width", 1))
            hs = src.get("hstride", 0)
            if vs == 0xFF:
                vs = w * hs
            elem = (k // w) * vs + (k % w) * hs
            boff = src["nr"] * self.grf_bytes + src.get("subnr", 0) + elem * tbytes

        val = self._read_raw(boff, typ)
        if src.get("abs", 0):
            if typ in FLOAT_TYPES:
                val = u32_to_f32(f32_to_u32(val) & 0x7FFFFFFF)
            else:
                val = abs(val)
        if src.get("neg", 0):
            if typ in FLOAT_TYPES:
                val = u32_to_f32(f32_to_u32(val) ^ 0x80000000)
            else:
                val = -val
        return val

    def write_dst_lane(self, dst, k, val, align16, saturate):
        if dst is None:
            return
        if dst["file"] == "ARF":
            if dst["nr"] == ARF_ACCUMULATOR:
                self.acc[k] = int(val)
            elif dst["nr"] == ARF_FLAG:
                fidx = (dst.get("subnr", 0) // 2) & 3
                self.flags[fidx] = int(val) & MASK32
            return
        if align16 and not ((dst.get("writemask", 0xF) >> (k & 3)) & 1):
            return
        typ = dst["type"]
        tbytes = TYPE_BYTES[typ]
        hs = max(1, dst.get("hstride", 1))
        boff = dst["nr"] * self.grf_bytes + dst.get("subnr", 0) + k * hs * tbytes
        if saturate:
            if typ in FLOAT_TYPES:
                f = float(val)
                if math.isnan(f) or f < 0.0:
                    val = 0.0
                elif f > 1.0:
                    val = 1.0
                else:
                    val = f
            elif typ == "UD":
                val = max(0, min(MASK32, int(val)))
            elif typ == "D":
                val = max(-0x80000000, min(0x7FFFFFFF, int(val)))
            elif typ == "UW":
                val = max(0, min(0xFFFF, int(val)))
            elif typ == "UB":
                val = max(0, min(0xFF, int(val)))
        self._write_raw(boff, typ, val)


def _eval_cmp(a, b, cmod, is_float):
    if is_float:
        if cmod == COND_UN:
            return math.isnan(a) or math.isnan(b)
        if math.isnan(a) or math.isnan(b):
            return cmod == COND_NZ
    if cmod == COND_ZE:
        return a == b
    if cmod == COND_NZ:
        return a != b
    if cmod == COND_GT:
        return a > b
    if cmod == COND_GE:
        return a >= b
    if cmod == COND_LT:
        return a < b
    if cmod == COND_LE:
        return a <= b
    return False


def _pred_mask(th, ins, exec_mask):
    pc = ins["pred_ctrl"]
    if pc == PRED_NONE:
        return exec_mask
    fidx = (ins["flag_nr"] * 2 + ins["flag_subnr"]) & 3
    fval = th.flags[fidx]
    coff = ins["chan_offset"]
    es = ins["exec_size"]
    if pc == PRED_NORMAL:
        m = 0
        for k in range(es):
            bit = (fval >> (coff + k)) & 1
            if ins["pred_inv"]:
                bit ^= 1
            if bit:
                m |= (1 << k)
        return exec_mask & m
    # ANY / ALL reductions
    is_all = pc in (PRED_ALLV, PRED_ALL2H, PRED_ALL4H, PRED_ALL8H, PRED_ALL16H, PRED_ALL32H) or (th.isa_id == ISA_XE2 and pc == 3)
    active_bits = [((fval >> (coff + k)) & 1) for k in range(es) if (exec_mask >> k) & 1]
    res = all(active_bits) if is_all else any(active_bits)
    if ins["pred_inv"]:
        res = not res
    return exec_mask if res else 0


def _atomic_u32(old, op, val, desired=0):
    if op == AOP_ADD:
        return (old + val) & MASK32
    if op == AOP_SUB:
        return (old - val) & MASK32
    if op == AOP_AND:
        return (old & val) & MASK32
    if op == AOP_OR:
        return (old | val) & MASK32
    if op == AOP_XOR:
        return (old ^ val) & MASK32
    if op == AOP_MOV:
        return val & MASK32
    if op == AOP_INC:
        return (old + 1) & MASK32
    if op == AOP_DEC:
        return (old - 1) & MASK32
    if op == AOP_UMIN:
        return min(old, val)
    if op == AOP_UMAX:
        return max(old, val)
    if op == AOP_IMIN:
        return min(sext(old, 32), sext(val, 32)) & MASK32
    if op == AOP_IMAX:
        return max(sext(old, 32), sext(val, 32)) & MASK32
    if op == AOP_CMPWR:
        return (desired & MASK32) if old == (val & MASK32) else old
    raise ValueError(f"Unsupported u32 atomic op {op}")


def _atomic_f32(old_u32, op, val_u32, desired_u32=0):
    old_f = u32_to_f32(old_u32)
    val_f = u32_to_f32(val_u32)
    if op == AOP_FADD:
        return f32_to_u32(old_f + val_f)
    if op == AOP_FMIN:
        return f32_to_u32(min(old_f, val_f))
    if op == AOP_FMAX:
        return f32_to_u32(max(old_f, val_f))
    if op == AOP_FCMPWR:
        return desired_u32 if old_u32 == val_u32 else old_u32
    raise ValueError(f"Unsupported f32 atomic op {op}")


def _lsc_to_aop(lsc_op):
    return {
        LSC_OP_ATOMIC_INC: AOP_INC, LSC_OP_ATOMIC_DEC: AOP_DEC,
        LSC_OP_ATOMIC_ADD: AOP_ADD, LSC_OP_ATOMIC_SUB: AOP_SUB,
        LSC_OP_ATOMIC_MIN: AOP_IMIN, LSC_OP_ATOMIC_MAX: AOP_IMAX,
        LSC_OP_ATOMIC_UMIN: AOP_UMIN, LSC_OP_ATOMIC_UMAX: AOP_UMAX,
        LSC_OP_ATOMIC_CMPXCHG: AOP_CMPWR, LSC_OP_ATOMIC_AND: AOP_AND,
        LSC_OP_ATOMIC_OR: AOP_OR, LSC_OP_ATOMIC_XOR: AOP_XOR,
        LSC_OP_ATOMIC_STORE: AOP_MOV,
    }.get(lsc_op)


def _lsc_to_faop(lsc_op):
    return {
        LSC_OP_ATOMIC_FADD: AOP_FADD, LSC_OP_ATOMIC_FMIN: AOP_FMIN,
        LSC_OP_ATOMIC_FMAX: AOP_FMAX, LSC_OP_ATOMIC_FCMPXCHG: AOP_FCMPWR,
    }.get(lsc_op)


def _exec_send(th, ins, mem, slm):
    s = ins["send"]
    sfid = s["sfid"]
    desc = s["desc"]
    gb = th.grf_bytes
    es = ins["exec_size"]
    coff = ins["chan_offset"]

    if s["eot"]:
        th.done = True
        return

    # Compute active lane mask for SEND
    if ins["no_mask"]:
        active = (1 << es) - 1
    else:
        active = 0
        for k in range(es):
            if coff + k < th.simd and th.pcip[coff + k] == th.ip:
                active |= (1 << k)
    active = _pred_mask(th, ins, active)

    # Gateway Barrier
    if sfid == SFID_MESSAGE_GATEWAY and (desc & 0x7) == 4:
        s0_nr = ins["srcs"][0]["nr"]
        m0_2 = struct.unpack_from("<I", th.grf, s0_nr * gb + 8)[0]
        exp_m0_2 = {
            ISA_GEN9: 0x85000000,
            ISA_GEN12: 0x35000000,
            ISA_XE: 0x42420000,
            ISA_XE2: 0x42420100,
        }[th.isa_id]
        assert m0_2 == exp_m0_2, f"{ISA_INFO[th.isa_id]['name']}: barrier m0.2=0x{m0_2:08x}, expected 0x{exp_m0_2:08x}!"
        th.barrier_signaled = True
        return

    # HDC0 (Gen9/Gen12): Memory Fence
    if sfid == SFID_HDC0:
        mt = (desc >> 14) & 0x1F
        if mt == HDC0_MEMORY_FENCE:
            for addr, val in th.slm_pending.items():
                struct.pack_into("<I", slm, addr, val & MASK32)
            th.slm_pending.clear()
            if ins["dst"]["file"] == "GRF" and s["rlen"] > 0:
                struct.pack_into("<I", th.grf, ins["dst"]["nr"] * gb, 1)
            return
        raise NotImplementedError(f"Unhandled HDC0 msg_type {mt}")

    # HDC1 (Gen9/Gen12): SLM & A64 Global Memory
    if sfid == SFID_HDC1:
        bti = desc & 0xFF
        mt = (desc >> 14) & 0x1F
        s0_base = ins["srcs"][0]["nr"] * gb
        if s["is_split"] and len(ins["srcs"]) > 1:
            data_base = ins["srcs"][1]["nr"] * gb
        else:
            # Non-split SEND: data follows address (2 GRFs for A64, 1 GRF for A32/SLM)
            addr_grfs = 2 if mt >= 0x10 else 1
            data_base = (ins["srcs"][0]["nr"] + addr_grfs) * gb
        dst_base = ins["dst"]["nr"] * gb if ins["dst"]["file"] == "GRF" else -1

        if bti == 254 and mt in (HDC1_UNTYPED_READ, HDC1_UNTYPED_WRITE, HDC1_UNTYPED_ATOMIC, HDC1_UNTYPED_ATOMIC_FLOAT):
            for k in range(es):
                if not ((active >> k) & 1):
                    continue
                addr = struct.unpack_from("<I", th.grf, s0_base + k * 4)[0]
                if mt == HDC1_UNTYPED_READ:
                    val = th.slm_pending[addr] if addr in th.slm_pending else struct.unpack_from("<I", slm, addr)[0]
                    if dst_base >= 0:
                        struct.pack_into("<I", th.grf, dst_base + k * 4, val)
                elif mt == HDC1_UNTYPED_WRITE:
                    val = struct.unpack_from("<I", th.grf, data_base + k * 4)[0]
                    th.slm_pending[addr] = val
                elif mt == HDC1_UNTYPED_ATOMIC:
                    aop = (desc >> 8) & 0xF
                    val = struct.unpack_from("<I", th.grf, data_base + k * 4)[0]
                    des = struct.unpack_from("<I", th.grf, data_base + gb + k * 4)[0] if aop == AOP_CMPWR else 0
                    old = struct.unpack_from("<I", slm, addr)[0]
                    struct.pack_into("<I", slm, addr, _atomic_u32(old, aop, val, des))
                    if dst_base >= 0 and s["rlen"] > 0:
                        struct.pack_into("<I", th.grf, dst_base + k * 4, old)
            return

        # A64 global memory
        for k in range(es):
            if not ((active >> k) & 1):
                continue
            va = struct.unpack_from("<Q", th.grf, s0_base + k * 8)[0]
            if mt in (HDC1_A64_UNTYPED_READ, HDC1_A64_SCATTERED_READ):
                val = mem.read_u32(va)
                if dst_base >= 0:
                    struct.pack_into("<I", th.grf, dst_base + k * 4, val)
            elif mt in (HDC1_A64_UNTYPED_WRITE, HDC1_A64_SCATTERED_WRITE):
                val = struct.unpack_from("<I", th.grf, data_base + k * 4)[0]
                mem.write_u32(va, val)
            elif mt == HDC1_A64_UNTYPED_ATOMIC:
                aop = (desc >> 8) & 0xF
                val = struct.unpack_from("<I", th.grf, data_base + k * 4)[0]
                des = struct.unpack_from("<I", th.grf, data_base + gb + k * 4)[0] if aop == AOP_CMPWR else 0
                old = mem.read_u32(va)
                mem.write_u32(va, _atomic_u32(old, aop, val, des))
                if dst_base >= 0 and s["rlen"] > 0:
                    struct.pack_into("<I", th.grf, dst_base + k * 4, old)
            elif mt == HDC1_A64_UNTYPED_ATOMIC_FLOAT:
                aop = (desc >> 8) & 0xF
                val = struct.unpack_from("<I", th.grf, data_base + k * 4)[0]
                des = struct.unpack_from("<I", th.grf, data_base + gb + k * 4)[0] if aop == AOP_FCMPWR else 0
                old = mem.read_u32(va)
                mem.write_u32(va, _atomic_f32(old, aop, val, des))
                if dst_base >= 0 and s["rlen"] > 0:
                    struct.pack_into("<I", th.grf, dst_base + k * 4, old)
            else:
                raise NotImplementedError(f"Unhandled HDC1 msg_type 0x{mt:x}")
        return

    # LSC UGM (15) & SLM (14) on Xe / Xe2
    if sfid in (SFID_UGM, SFID_SLM):
        ld = decode_lsc_desc(th.isa_id, desc)
        op = ld["op"]
        if op == LSC_OP_FENCE:
            for addr, val in th.slm_pending.items():
                struct.pack_into("<I", slm, addr, val & MASK32)
            th.slm_pending.clear()
            if ins["dst"]["file"] == "GRF" and s["rlen"] > 0:
                struct.pack_into("<I", th.grf, ins["dst"]["nr"] * gb, 1)
            return

        s0_base = ins["srcs"][0]["nr"] * gb
        s1_base = ins["srcs"][1]["nr"] * gb if len(ins["srcs"]) > 1 else 0
        dst_base = ins["dst"]["nr"] * gb if ins["dst"]["file"] == "GRF" else -1
        is_a64 = ld["addr_size"] == LSC_ADDR_SIZE_A64
        is_d64 = ld["data_size"] == LSC_DATA_SIZE_D64
        ebytes = 8 if is_d64 else 4
        is_cmask = op in (LSC_OP_LOAD_CMASK, LSC_OP_STORE_CMASK)
        vec = bin(ld["cmask"]).count("1") if is_cmask else LSC_VECT_ELEMS[ld["vect_size"]]
        comp_stride = max(gb, es * ebytes)

        if op in (LSC_OP_LOAD, LSC_OP_LOAD_CMASK) and ld["transpose"]:
            # Transpose scalar/block load from lane 0 address
            va0 = struct.unpack_from("<Q" if is_a64 else "<I", th.grf, s0_base)[0]
            for c in range(vec):
                if is_d64:
                    v = mem.read_u64(va0 + c * 8) if sfid == SFID_UGM else struct.unpack_from("<Q", slm, va0 + c * 8)[0]
                    struct.pack_into("<Q", th.grf, dst_base + c * 8, v)
                else:
                    v = mem.read_u32(va0 + c * 4) if sfid == SFID_UGM else (
                        th.slm_pending[va0 + c * 4] if (va0 + c * 4) in th.slm_pending else struct.unpack_from("<I", slm, va0 + c * 4)[0]
                    )
                    struct.pack_into("<I", th.grf, dst_base + c * 4, v)
            return

        for k in range(es):
            if not ((active >> k) & 1):
                continue
            addr = struct.unpack_from("<Q" if is_a64 else "<I", th.grf, s0_base + k * (8 if is_a64 else 4))[0]
            if op in (LSC_OP_LOAD, LSC_OP_LOAD_CMASK):
                for c in range(vec):
                    if sfid == SFID_UGM:
                        v = mem.read_u64(addr + c * 8) if is_d64 else mem.read_u32(addr + c * 4)
                    else:
                        a = addr + c * ebytes
                        v = th.slm_pending[a] if a in th.slm_pending else struct.unpack_from("<I", slm, a)[0]
                    if dst_base >= 0:
                        struct.pack_into("<Q" if is_d64 else "<I", th.grf, dst_base + c * comp_stride + k * ebytes, v)
            elif op in (LSC_OP_STORE, LSC_OP_STORE_CMASK):
                for c in range(vec):
                    v = struct.unpack_from("<Q" if is_d64 else "<I", th.grf, s1_base + c * comp_stride + k * ebytes)[0]
                    if sfid == SFID_UGM:
                        if is_d64:
                            mem.write_u64(addr + c * 8, v)
                        else:
                            mem.write_u32(addr + c * 4, v)
                    else:
                        th.slm_pending[addr + c * 4] = v
            else:
                aop = _lsc_to_aop(op)
                faop = _lsc_to_faop(op)
                val = struct.unpack_from("<I", th.grf, s1_base + k * 4)[0]
                des = struct.unpack_from("<I", th.grf, s1_base + comp_stride + k * 4)[0] if op in (LSC_OP_ATOMIC_CMPXCHG, LSC_OP_ATOMIC_FCMPXCHG) else 0
                old = mem.read_u32(addr) if sfid == SFID_UGM else struct.unpack_from("<I", slm, addr)[0]
                new_v = _atomic_u32(old, aop, val, des) if aop is not None else _atomic_f32(old, faop, val, des)
                if sfid == SFID_UGM:
                    mem.write_u32(addr, new_v)
                else:
                    struct.pack_into("<I", slm, addr, new_v)
                if dst_base >= 0 and s["rlen"] > 0:
                    struct.pack_into("<I", th.grf, dst_base + k * 4, old)
        return

    if sfid in (SFID_SAMPLER, SFID_RENDER_CACHE, SFID_PIXEL_INTERPOLATOR):
        return  # Stubbed graphics SFIDs
    raise NotImplementedError(f"Unhandled SEND SFID={sfid} desc=0x{desc:08x}")


def _step_thread(th, by_off, mem, slm):
    ins = by_off[th.ip]
    mnem = ins["mnem"]
    fmt = ins["format"]
    es = ins["exec_size"]
    coff = ins["chan_offset"]
    ip = th.ip

    if mnem == "NOP":
        for k in range(th.simd):
            if th.pcip[k] == ip:
                th.pcip[k] = ip + 16
        th.ip = ip + 16
        return

    if mnem == "WAIT" or (mnem == "SYNC" and ins.get("sync_fc") == SYNC_BAR):
        assert th.barrier_signaled, f"{ISA_INFO[th.isa_id]['name']} @0x{ip:x}: WAIT/SYNC.BAR without preceding Gateway barrier SEND!"
        th.barrier_signaled = False
        th.waiting_barrier = True
        for k in range(th.simd):
            if th.pcip[k] == ip:
                th.pcip[k] = ip + 16
        th.ip = ip + 16
        return

    if mnem == "SYNC":
        for k in range(th.simd):
            if th.pcip[k] == ip:
                th.pcip[k] = ip + 16
        th.ip = ip + 16
        return

    # Control-flow instructions (PcIP hardware model)
    if fmt in ("GEN_FORMAT_BRANCH_ONE_SRC", "GEN_FORMAT_BRANCH_TWO_SRC"):
        active = 0
        for k in range(es):
            if coff + k < th.simd and th.pcip[coff + k] == ip:
                active |= (1 << k)
        pmask = _pred_mask(th, ins, active)

        if mnem == "IF":
            for k in range(es):
                if (active >> k) & 1:
                    th.pcip[coff + k] = (ip + 16) if ((pmask >> k) & 1) else (ip + ins["jip"])
            live = [p for p in th.pcip if p != 0xFFFFFFFF]
            th.ip = min(live) if live else ip + 16
            return

        if mnem == "ELSE":
            for k in range(es):
                if (active >> k) & 1:
                    th.pcip[coff + k] = ip + ins["jip"]
            live = [p for p in th.pcip if p != 0xFFFFFFFF]
            th.ip = min(live) if live else ip + 16
            return

        if mnem == "ENDIF":
            for k in range(es):
                if (active >> k) & 1:
                    th.pcip[coff + k] = ip + 16
            live = [p for p in th.pcip if p != 0xFFFFFFFF]
            th.ip = min(live) if live else ip + 16
            return

        if mnem == "BREAK":
            for k in range(es):
                if (active >> k) & 1:
                    th.pcip[coff + k] = (ip + ins["uip"] + 16) if ((pmask >> k) & 1) else (ip + 16)
            live = [p for p in th.pcip if p != 0xFFFFFFFF]
            th.ip = min(live) if live else ip + 16
            return

        if mnem == "CONTINUE":
            for k in range(es):
                if (active >> k) & 1:
                    th.pcip[coff + k] = (ip + ins["uip"]) if ((pmask >> k) & 1) else (ip + 16)
            live = [p for p in th.pcip if p != 0xFFFFFFFF]
            th.ip = min(live) if live else ip + 16
            return

        if mnem == "WHILE":
            loop_tgt = ip + ins["jip"]
            any_loop = False
            for k in range(es):
                if (active >> k) & 1:
                    if (pmask >> k) & 1:
                        th.pcip[coff + k] = loop_tgt
                        any_loop = True
                    else:
                        th.pcip[coff + k] = ip + 16
            if any_loop:
                th.ip = loop_tgt
            else:
                live = [p for p in th.pcip if p != 0xFFFFFFFF]
                th.ip = min(live) if live else ip + 16
            return

        raise NotImplementedError(f"Unhandled CF instruction {mnem} at 0x{ip:x}")

    if fmt == "GEN_FORMAT_SEND":
        _exec_send(th, ins, mem, slm)
        for k in range(th.simd):
            if th.pcip[k] == ip:
                th.pcip[k] = ip + 16
        th.ip = ip + 16
        return

    # Standard ALU / MATH instruction
    if ins["no_mask"]:
        exec_mask = (1 << es) - 1
    else:
        exec_mask = 0
        for k in range(es):
            if coff + k < th.simd and th.pcip[coff + k] == ip:
                exec_mask |= (1 << k)

    # For SEL with predication (cmod == NONE), pred selects src0 vs src1 rather than masking dst!
    is_pred_sel = (mnem == "SEL" and ins["cmod"] == COND_NONE)
    wmask = exec_mask if is_pred_sel else _pred_mask(th, ins, exec_mask)
    sel_pmask = _pred_mask(th, ins, exec_mask) if is_pred_sel else 0

    a16 = bool(ins["align16"])
    dst = ins["dst"]
    srcs = ins["srcs"]
    cmod = ins["cmod"]
    sat = bool(ins["saturate"])
    fidx = (ins["flag_nr"] * 2 + ins["flag_subnr"]) & 3

    # Read all sources BEFORE writing dst (in-place dst == src0 safety!)
    vals0 = [th.read_src_lane(srcs[0], k, a16) if ((wmask >> k) & 1) else 0 for k in range(es)]
    vals1 = [th.read_src_lane(srcs[1], k, a16) if (len(srcs) > 1 and ((wmask >> k) & 1)) else 0 for k in range(es)]
    vals2 = [th.read_src_lane(srcs[2], k, a16) if (len(srcs) > 2 and ((wmask >> k) & 1)) else 0 for k in range(es)]

    is_flt = (srcs[0]["type"] in FLOAT_TYPES) or (dst is not None and dst["type"] in FLOAT_TYPES)

    for k in range(es):
        if not ((wmask >> k) & 1):
            continue
        a = vals0[k]
        b = vals1[k] if len(srcs) > 1 else 0
        c = vals2[k] if len(srcs) > 2 else 0

        if mnem == "MOV":
            if srcs[0]["type"] in FLOAT_TYPES and dst["type"] in INT_TYPES:
                # Intel PRM Vol 7 (MOV) & Mesa brw_from_nir.cpp:982: float->int MOV always truncates toward zero (RTZ)
                r = int(math.trunc(a)) if not math.isnan(a) and not math.isinf(a) else 0
            elif srcs[0]["type"] == "F" and dst["type"] == "F" and not sat:
                # Preserve exact sign bit of -0.0 / +0.0 (e.g. FNEG(+0.0) == -0.0)!
                r = ("BITS", f32_to_u32(a))
            else:
                r = a
            th.write_dst_lane(dst, k, r, a16, sat)
        elif mnem == "NOT":
            th.write_dst_lane(dst, k, ~int(a), a16, sat)
        elif mnem == "ADD":
            r = (float(a) + float(b)) if is_flt else (int(a) + int(b))
            th.write_dst_lane(dst, k, r, a16, sat)
        elif mnem == "ADDC":
            s = (int(a) & MASK32) + (int(b) & MASK32)
            th.acc[k] = (s >> 32) & 1
            th.write_dst_lane(dst, k, s & MASK32, a16, sat)
        elif mnem == "SUBB":
            ua, ub = int(a) & MASK32, int(b) & MASK32
            th.acc[k] = 1 if ua < ub else 0
            th.write_dst_lane(dst, k, (ua - ub) & MASK32, a16, sat)
        elif mnem == "ADD3":
            th.write_dst_lane(dst, k, int(a) + int(b) + int(c), a16, sat)
        elif mnem == "MUL":
            r = (float(a) * float(b)) if is_flt else (int(a) * int(b))
            th.write_dst_lane(dst, k, r, a16, sat)
        elif mnem == "MAC":
            r = (float(th.acc[k]) + float(a) * float(b)) if is_flt else (th.acc[k] + int(a) * int(b))
            th.write_dst_lane(dst, k, r, a16, sat)
        elif mnem == "MACH":
            p = int(a) * int(b)
            th.write_dst_lane(dst, k, (p >> 32) & MASK32, a16, sat)
        elif mnem == "MAD":
            # Intel EU MAD is dst = src0 + src1 * src2!
            r = (float(a) + float(b) * float(c)) if is_flt else (int(a) + int(b) * int(c))
            th.write_dst_lane(dst, k, r, a16, sat)
        elif mnem == "AND":
            th.write_dst_lane(dst, k, int(a) & int(b), a16, sat)
        elif mnem == "OR":
            th.write_dst_lane(dst, k, int(a) | int(b), a16, sat)
        elif mnem == "XOR":
            th.write_dst_lane(dst, k, int(a) ^ int(b), a16, sat)
        elif mnem == "SHL":
            th.write_dst_lane(dst, k, (int(a) << (int(b) & 31)) & MASK32, a16, sat)
        elif mnem == "SHR":
            th.write_dst_lane(dst, k, (int(a) & MASK32) >> (int(b) & 31), a16, sat)
        elif mnem == "ASR":
            th.write_dst_lane(dst, k, sext(int(a), 32) >> (int(b) & 31), a16, sat)
        elif mnem == "BFE":
            width = int(a) & 0x1F
            offset = int(b) & 0x1F
            val = int(c) & MASK32
            if width == 0:
                res = 0
            else:
                res = (val >> offset) & ((1 << width) - 1)
                if dst["type"] in SIGNED_TYPES and (res & (1 << (width - 1))):
                    res -= (1 << width)
            th.write_dst_lane(dst, k, res, a16, sat)
        elif mnem == "RNDD":
            th.write_dst_lane(dst, k, math.floor(float(a)), a16, sat)
        elif mnem == "RNDU":
            th.write_dst_lane(dst, k, math.ceil(float(a)), a16, sat)
        elif mnem == "RNDE":
            th.write_dst_lane(dst, k, round(float(a)), a16, sat)
        elif mnem == "RNDZ":
            th.write_dst_lane(dst, k, math.trunc(float(a)), a16, sat)
        elif mnem == "FRC":
            fa = float(a)
            th.write_dst_lane(dst, k, fa - math.floor(fa), a16, sat)
        elif mnem == "SEL":
            if cmod == COND_NONE:
                pick_a = bool((sel_pmask >> k) & 1)
            else:
                if is_flt and (math.isnan(a) or math.isnan(b)):
                    pick_a = not math.isnan(a)
                else:
                    pick_a = _eval_cmp(a, b, cmod, is_flt)
            th.write_dst_lane(dst, k, a if pick_a else b, a16, sat)
        elif mnem == "CMP":
            res = _eval_cmp(a, b, cmod, srcs[0]["type"] in FLOAT_TYPES)
            bit = 1 << (coff + k)
            if res:
                th.flags[fidx] |= bit
            else:
                th.flags[fidx] &= ~bit
            if dst and dst["file"] == "GRF":
                th.write_dst_lane(dst, k, MASK32 if res else 0, a16, sat)
        elif mnem == "MATH":
            fc = ins["math_fc"]
            fa = float(a)
            if fc == MATH_INV:
                r = math.copysign(math.inf, fa) if fa == 0.0 else (1.0 / fa)
            elif fc == MATH_LOG:
                r = -math.inf if fa == 0.0 else (math.nan if fa < 0.0 else math.log2(fa))
            elif fc == MATH_EXP:
                r = math.pow(2.0, fa)
            elif fc == MATH_SQRT:
                if f32_to_u32(fa) == 0x80000000:
                    r = ("BITS", 0x80000000)
                elif fa == 0.0:
                    r = ("BITS", 0x00000000)
                elif math.isinf(fa) and fa > 0:
                    r = ("BITS", 0x7F800000)
                else:
                    r = math.sqrt(fa) if fa >= 0.0 else math.nan
            elif fc == MATH_RSQ:
                r = math.copysign(math.inf, fa) if fa == 0.0 else (1.0 / math.sqrt(fa) if fa > 0.0 else math.nan)
            elif fc == MATH_SIN:
                r = math.sin(fa)
            elif fc == MATH_COS:
                r = math.cos(fa)
            elif fc == MATH_FDIV:
                fb = float(b)
                r = math.copysign(math.inf, fa) if fb == 0.0 else (fa / fb)
            elif fc == MATH_POW:
                r = math.pow(fa, float(b))
            else:
                raise NotImplementedError(f"Unhandled MATH func {fc}")
            th.write_dst_lane(dst, k, r, a16, sat)
        else:
            raise NotImplementedError(f"Unhandled ALU opcode {mnem} at 0x{ip:x}")

        # Condition modifier on non-CMP/non-SEL ALU instructions
        if cmod != COND_NONE and mnem not in ("CMP", "SEL"):
            bit = 1 << (coff + k)
            # Check dst against 0
            r_val = th.read_src_lane({"file": dst["file"], "type": dst["type"], "nr": dst["nr"], "subnr": dst["subnr"], "vstride": 0, "width": 1, "hstride": 0}, k, a16) if dst else 0
            if _eval_cmp(r_val, 0.0 if is_flt else 0, cmod, is_flt):
                th.flags[fidx] |= bit
            else:
                th.flags[fidx] &= ~bit

    for k in range(th.simd):
        if th.pcip[k] == ip:
            th.pcip[k] = ip + 16
    th.ip = ip + 16


def run_workgroup(code, isa_id, local_xyz, wg_xyz, buf_vas, uniforms, gmem, max_steps=100000):
    """Lint and execute an Intel EU compute workgroup across all SIMD8/SIMD16 threads."""
    insns = lint_shader(code, isa_id)
    by_off = {ins["off"]: ins for ins in insns}

    info = ISA_INFO[isa_id]
    lx, ly, lz = local_xyz
    total_lanes = lx * ly * lz
    simd = info["simd"]
    num_threads = (total_lanes + simd - 1) // simd

    arg_va = None
    arg_block = None
    if isa_id in (ISA_XE, ISA_XE2):
        arg_va = 0x0000_00F0_0000_0000
        arg_block = bytearray(288)
        for i in range(min(4, len(buf_vas))):
            struct.pack_into("<Q", arg_block, i * 8, buf_vas[i] & MASK64)
        for i in range(min(64, len(uniforms))):
            struct.pack_into("<I", arg_block, 32 + i * 4, uniforms[i] & MASK32)

    mem = _MemSpace(gmem, arg_va=arg_va, arg_block=arg_block)
    slm = bytearray(65536)
    threads = [_Thread(tid, isa_id, local_xyz, wg_xyz, buf_vas, uniforms, arg_va) for tid in range(num_threads)]

    steps = 0
    while any(not t.done for t in threads):
        progressed = False
        for t in threads:
            if t.done or t.waiting_barrier:
                continue
            _step_thread(t, by_off, mem, slm)
            steps += 1
            progressed = True
            if steps > max_steps:
                raise RuntimeError(f"{info['name']}: workgroup exceeded {max_steps} steps (infinite loop?)")
        if all(t.done or t.waiting_barrier for t in threads):
            if any(t.waiting_barrier for t in threads):
                for t in threads:
                    if t.waiting_barrier:
                        t.waiting_barrier = False
                        progressed = True
        if not progressed and any(not t.done for t in threads):
            raise RuntimeError(f"{info['name']}: workgroup deadlock at barrier!")

    return {"threads": num_threads, "steps": steps, "insns": len(insns)}


# ---- Self-Calibration against Mesa Spec ----

def _self_test():
    # 1. Verify Mesa field bit positions and SWSB / LSC / SEND 5+5 round-trip
    assert MESA_PROFILES["Pre_Xe"]["fields"]["SEND_SFID"] == [27, 24]
    assert MESA_PROFILES["Xe"]["fields"]["SWSB"] == [15, 8]
    assert MESA_PROFILES["Xe2"]["fields"]["SWSB"] == [17, 8]
    assert MESA_OPCODES["pre_xe"][1]["name"] == "MOV"
    assert MESA_OPCODES["xe"][97]["name"] == "MOV"
    assert MESA_OPCODES["pre_xe"][126]["name"] == "NOP"
    assert MESA_OPCODES["xe"][96]["name"] == "NOP"

    # 2. Verify SWSB decode parity with Mesa gen_encoding.cpp
    assert decode_swsb(ISA_GEN12, True, 0x43, "SEND")["mode"] == "SET"
    assert decode_swsb(ISA_GEN12, False, 0x23, "MOV")["mode"] == "DST"
    assert decode_swsb(ISA_XE, False, 0x09, "ADD") == {"regdist": 1, "pipe": "ALL", "sbid": 0, "mode": "NONE", "raw": 0x09}
    assert decode_swsb(ISA_XE2, True, 0xC5, "SEND") == {"regdist": 0, "pipe": "NONE", "sbid": 5, "mode": "SET", "raw": 0xC5}
    assert decode_swsb(ISA_XE2, False, 0x85, "MOV") == {"regdist": 0, "pipe": "NONE", "sbid": 5, "mode": "DST", "raw": 0x85}

    # 3. Verify LSC fence descriptor 0x0210029f
    ld = decode_lsc_desc(ISA_XE, 0x0210029F)
    assert ld["op"] == LSC_OP_FENCE and ld["mlen"] == 1 and ld["rlen"] == 1

    # 4. Verify minimal valid EOT + NOP shader passes lint on all 4 ISAs
    def pack128(lo, hi):
        return struct.pack("<QQ", lo, hi)

    # Gen9 EOT: opcode=49 (send), SFID=7 ([27:24]), exec_size=8 (3<<21), NoMask (1<<34), dst=ARF 0, src0=r112 (1<<41, 112<<69), DW3=0x82000010
    gen9_eot = pack128(49 | (3 << 21) | (7 << 24) | (1 << 34) | (1 << 41), (112 << 5) | (0x82000010 << 32))
    gen9_nop = pack128(126, 0)
    lint_shader(gen9_eot + gen9_nop * 3, ISA_GEN9)

    # Gen12 EOT: opcode=49, SWSB=0x01, exec_size=3<<16, NoMask=1<<31, EOT=1<<34, dst=ARF 0, src0=GRF r112 (1<<66 | 112<<72), SFID=7<<92, desc=0x02000000 (mlen=1 -> bit 67)
    gen12_eot = pack128(49 | (1 << 8) | (3 << 16) | (1 << 31) | (1 << 34), (1 << 2) | (1 << 3) | (112 << 8) | (7 << 28))
    xe_nop = pack128(96, 0)
    lint_shader(gen12_eot + xe_nop * 3, ISA_GEN12)

    # Xe EOT: SFID=3 (Gateway)
    xe_eot = pack128(49 | (1 << 8) | (3 << 16) | (1 << 31) | (1 << 34), (1 << 2) | (1 << 3) | (112 << 8) | (3 << 28))
    lint_shader(xe_eot + xe_nop * 3, ISA_XE)

    # Xe2 EOT: exec_size=4<<18 (SIMD16), SWSB=1<<8, NoMask=1<<31, EOT=1<<34, SFID=3<<92
    xe2_eot = pack128(49 | (1 << 8) | (4 << 18) | (1 << 31) | (1 << 34), (1 << 2) | (1 << 3) | (112 << 8) | (3 << 28))
    lint_shader(xe2_eot + xe_nop * 3, ISA_XE2)

    # 5. Negative linter test: Xe EOT with SWSB=0 MUST fail (Wa_14013672992)
    bad_xe_eot = pack128(49 | (3 << 16) | (1 << 31) | (1 << 34), (1 << 2) | (1 << 3) | (112 << 8) | (3 << 28))
    try:
        lint_shader(bad_xe_eot + xe_nop * 3, ISA_XE)
        raise RuntimeError("Linter failed to reject Wa_14013672992 SWSB=0 EOT!")
    except AssertionError:
        pass

    src_tag = "live Mesa JSON/Python" if MESA_LIVE_LOADED else "embedded Mesa fallback"
    print(f"PASS: intel_eu_emu.py calibrated ({src_tag}) across Gen9, Gen12, Xe, Xe2")


if __name__ == "__main__":
    _self_test()
