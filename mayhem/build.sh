#!/usr/bin/env bash
#
# mayhem/build.sh — build cbsd's standalone C helper tools as file-input fuzz targets, plus a
# clean (normal-flags) copy of each for the mayhem/test.sh oracle.
#
# Upstream's Makefile compiles each helper with a bare `$(CC) file.c -o tool && strip`, with no
# CFLAGS hook, so the tools are compiled here directly from the same sources with our flags.
#
#   mayhem/out/fuzz/<tool>  ASan+UBSan (halting) + SanCov (-fsanitize=fuzzer-no-link) + DWARF 3:
#                           the Mayhem targets (raw file-input, `@@`)
#   mayhem/out/test/<tool>  the project's normal flags, used only by mayhem/test.sh
#
# Tools whose input is not a single file (sipcalc reads stdin, updateconf rewrites its file in
# place) get a small front end from mayhem/wrappers/ that calls the tool's own main().
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

OUT="$SRC/mayhem/out"
mkdir -p "$OUT/fuzz" "$OUT/test" "$OUT/obj/fuzz" "$OUT/obj/test"

# Fuzz flags: sanitizers + coverage instrumentation of the tool itself (SanCov, so Mayhem sees
# edges) + DWARF 3 last so it wins over any -g in SANITIZER_FLAGS.
FUZZ_CFLAGS="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS -O1 -D_GNU_SOURCE"
TEST_CFLAGS="-O2 -D_GNU_SOURCE $COVERAGE_FLAGS"

LSAN_OFF=""
case "$SANITIZER_FLAGS" in
  *address*)
    $CC $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.c -o "$OUT/obj/fuzz/lsan_off.o"
    LSAN_OFF="$OUT/obj/fuzz/lsan_off.o" ;;
esac

# build <mode> <name> <ldlibs> [-wrap <wrapper.c>] -- <cflags/sources...>
build() {
  local mode="$1" name="$2" libs="$3"; shift 3
  local wrapper=""
  if [ "$1" = "-wrap" ]; then wrapper="$2"; shift 2; fi
  [ "$1" = "--" ] && shift
  local flags extra=""
  if [ "$mode" = fuzz ]; then flags="$FUZZ_CFLAGS $relax"; extra="$LSAN_OFF"; else flags="$TEST_CFLAGS"; fi
  if [ -n "$wrapper" ]; then
    # The tool's sources keep their own main() under the name tool_main; the wrapper is a
    # separate object so its main is not renamed.
    local objs=() s
    for s in "$@"; do
      case "$s" in
        *.c) local o="$OUT/obj/$mode/${name}_$(basename "$s" .c).o"
             # shellcheck disable=SC2086
             $CC $flags -Dmain=tool_main "${incs[@]}" -c "$s" -o "$o"; objs+=("$o") ;;
      esac
    done
    # shellcheck disable=SC2086
    $CC $flags "$wrapper" "${objs[@]}" $extra $libs -o "$OUT/$mode/$name"
  else
    # shellcheck disable=SC2086
    $CC $flags "${incs[@]}" "$@" $extra $libs -o "$OUT/$mode/$name"
  fi
}

# UBSan relaxations, one tool each, everything else stays halting (only applied when UBSan is on):
#  - efivar: its byte-by-byte variable scan reads every offset through `*(uint32_t *)p`
#    (efivar2.c read_le16/read_le32), so `alignment` fires on the first byte of every input.
#  - sipcalc: IPv4 math shifts signed ints into the sign bit (sub-func.c `1 << 31`, `a << 24`)
#    for any address >= 128.0.0.0 or prefix /1, so `shift-base` fires on nearly every input.
relax_for() {
  case "$SANITIZER_FLAGS" in *undefined*) echo "$1" ;; *) echo "" ;; esac
}

for mode in fuzz test; do
  incs=() relax=""
  build "$mode" elf_tables "-lelf" -- misc/src/elf_tables.c
  relax=$(relax_for -fno-sanitize=alignment)
  build "$mode" efivar "" -- misc/src/efivar2.c
  relax=""
  build "$mode" merge "" -- misc/src/merge.c
  build "$mode" imghelper "" -- tools/src/imghelper.c
  incs=(-Ilib/simplexml)
  build "$mode" dump_iscsi_discovery "" -- misc/src/dump_iscsi_discovery.c lib/simplexml/simplexml.c
  build "$mode" dump_cpu_topology "" -- misc/src/dump_cpu_topology.c lib/simplexml/simplexml.c
  incs=(-Imisc/src/sipcalc) relax=$(relax_for -fno-sanitize=shift-base)
  build "$mode" sipcalc "" -wrap mayhem/wrappers/stdin_main.c -- \
    misc/src/sipcalc/sipcalc.c misc/src/sipcalc/sub-func.c misc/src/sipcalc/sub-output.c \
    misc/src/sipcalc/interface.c
  incs=() relax=""
  build "$mode" updateconf "" -wrap mayhem/wrappers/updateconf_main.c -- misc/src/updateconf.c
done

# cbsdsh (bin/cbsdsh, the dash fork installed as `cbsd`): autotools. Upstream's bin/cbsdsh/build
# runs autoreconf + configure in the source dir (and tracks a generated Makefile there), so the
# tree is copied to a gitignored build dir under mayhem/out/ and built there; DWARF paths are mapped
# back to bin/cbsdsh so backtraces name the real sources. The script comes in on stdin through
# mayhem/wrappers/cbsdsh_main.c. Same configure options as upstream's
# Linux build (--with-libsqlite3 --with-libjq).
build_cbsdsh() {
  local mode="$1" bdir="$OUT/cbsdsh-$1" cflags ldflags libs=""
  if [ "$mode" = fuzz ]; then
    cflags="$FUZZ_CFLAGS"; ldflags="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"; libs="$LSAN_OFF"
  else
    cflags="$TEST_CFLAGS"; ldflags="$COVERAGE_FLAGS"
  fi
  rm -rf "$bdir"
  mkdir -p "$bdir"
  cp -a "$SRC/bin/cbsdsh/." "$bdir/"
  (
    cd "$bdir"
    make distclean >/dev/null 2>&1 || true
    autoreconf -i
    CBSD_PLATFORM=Linux ./configure --with-libsqlite3 --with-libjq \
      CFLAGS="$cflags -fdebug-prefix-map=$bdir=$SRC/bin/cbsdsh" LDFLAGS="$ldflags" LIBS="$libs"
    make -C src -j"$MAYHEM_JOBS"
    # Relink with mayhem/wrappers/cbsdsh_main.c as the entry point: rename main in main.o (newer
    # than main.c, so make does not rebuild it) and add the wrapper object through LIBS.
    $CC $cflags -c "$SRC/mayhem/wrappers/cbsdsh_main.c" -o "$bdir/cbsdsh_main.o"
    objcopy --redefine-sym main=tool_main src/main.o
    rm -f src/dash
    make -C src dash LIBS="$bdir/cbsdsh_main.o $(sed -n 's/^LIBS = //p' src/Makefile)"
  )
  cp "$bdir/src/dash" "$OUT/$mode/cbsdsh"
}
build_cbsdsh fuzz
build_cbsdsh test

ls -l "$OUT/fuzz" "$OUT/test"
