#!/bin/sh
# Build-time only. Archive builders can supply the original checkout's revision.
revision=${DEFOGGER_COMMIT:-$(git rev-parse --verify HEAD 2>/dev/null || :)}
case "$revision" in
    '') exit 0 ;;
    *[!a-fA-F0-9]*) revision= ;;
esac
if [ "${#revision}" -lt 12 ]; then
    echo 'DEFOGGER_COMMIT must contain at least 12 hexadecimal digits' >&2
    exit 1
fi
printf '%s%.12s\n' '-DDEFOGGER_COMMIT=0x' "$revision"
