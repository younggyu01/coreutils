# GNU Coreutils: Command Discovery and Safe Link-Based Installation

GNU Coreutils 시스템 유틸리티 기능 확장 및 안전성 검증
(오픈소스 소프트웨어 수업 최종 프로젝트)

This branch, `course-final`, is a modified GNU coreutils with two
additions.  The original GNU coreutils documentation is in [README](README)
and the license in [COPYING](COPYING) (GPLv3 or later).
**These changes have not been submitted to, reviewed by or approved by
the GNU project.**

- Upstream base: GNU coreutils
  `bdb28261165fecaff836b78c67713476df2e428c` (2026-12-09, v9.12-394),
  gnulib `59e1ab28e5332ab32d2c8059f5d80d8a255dadaa`
- Module B commit: [9961b8de][b]
  "install: add -l,--link=TYPE to make links instead of copies"
- Module A integration commit: [d87a2609][a]
  "all: add --count, --search and --info to the multi-call binary"
- Module A original implementation: [El-jaew/coreutils 9f45026f][orig]
- All changes against the base: [compare][cmp]

[b]: https://github.com/younggyu01/coreutils/commit/9961b8de
[a]: https://github.com/younggyu01/coreutils/commit/d87a2609
[orig]: https://github.com/El-jaew/coreutils/commit/9f45026f
[cmp]: https://github.com/younggyu01/coreutils/compare/bdb28261...d87a2609

## 요약 (Korean summary)

- Module A: multi-call 바이너리 `coreutils`의
  `--count`, `--search=NAME`, `--info=NAME`.
  `--list`는 GNU의 기존 기능이며 우리 기여가 아님.
- Module B: `install -l, --link=TYPE`.
  복사 대신 hard, symbolic, absolute, relative,
  mixed 링크로 설치하며 원본과 기존 목적지를 보호.
- 두 기능을 하나의 소스 트리와 바이너리로 통합하고
  전체 시험으로 회귀가 없음을 확인함.

## 1. Features

### Module A: command discovery in the multi-call binary

A `coreutils` binary built with `--enable-single-binary` reports which
programs it contains.

    --list           names of the built-in programs, one per line
                     (existing upstream option, Issue #223; not ours)
    --count          number of built-in programs               exit 0
    --search=NAME    "NAME: available"                         exit 0
                     "NAME: not available"                     exit 1
    --info=NAME      "Program: NAME" and "Status: available"   exit 0
                     "Program not found: NAME"                 exit 1

All four options read the same table of names, so they always agree,
including builds that exclude programs or build some separately.
Names must match exactly (case-sensitive).  Only one query may be given
(repeating `--list` or `--count` is allowed) and queries take no
operands.  In a build without `--enable-single-binary` the options
exist and report no programs.

### Module B: `install -l, --link=TYPE`

`install` makes links instead of copies (proposed in coreutils
[Issue #115](https://github.com/coreutils/coreutils/issues/115)).

    hard      (h)  a hard link
    symbolic  (s)  a symbolic link to SOURCE as named on the command
                   line, prefixed by the current directory if relative
    absolute  (a)  a symbolic link to the canonical absolute name
    relative  (r)  a symbolic link to that canonical name, relative to
                   the link's directory; fails rather than fall back
    mixed     (m)  a hard link, or an absolute symbolic link only when
                   linkat actually fails with EXDEV

- Options that change attributes or only make sense for copies
  (`-m -o -g -p -s -Z -C -b -S -d` and others) are rejected.
- Every operand is checked before any link is made: special-file
  sources, destinations that are the source itself, and destinations
  that overlap other operands are rejected without creating anything.
- An existing destination is replaced by creating a temporary link and
  renaming it over the destination; on failure the destination and the
  source are left unchanged.  The new link is checked to reach the
  source's inode.  `-D`, `-t`, `-T` and multiple sources work as before.
- Without `--link`, `install` behaves exactly as before.

## 2. Examples

    $ src/coreutils --count
    102
    $ src/coreutils --search=install
    install: available
    $ src/coreutils --info=install
    Program: install
    Status: available
    $ src/coreutils install -D -v --link=hard src.txt out/hard.txt
    install: creating directory 'out'
    created hard link 'out/hard.txt' => 'src.txt'
    $ src/coreutils install --link=relative src.txt out/rel.txt
    $ readlink out/rel.txt
    ../src.txt
    $ src/coreutils install --link=hard -m 600 src.txt out/x.txt
    install: cannot combine --link (-l) with --mode (-m)

With `--link=mixed`, installing from ext4 into tmpfs printed
"Invalid cross-device link; making a symbolic link" and created an
absolute symbolic link; on the same file system it made a hard link.

## 3. Building

From the submitted source package (made with `make dist`), only a C
compiler and make are needed, without network access:

    ./configure --enable-single-binary    # or plain ./configure
    make -j"$(nproc)"

From this Git branch (network access is needed for gnulib and
translations):

    git clone -b course-final https://github.com/younggyu01/coreutils.git
    cd coreutils
    ./bootstrap
    ./configure --enable-single-binary
    make -j"$(nproc)"

`./bootstrap` needs the tools listed in `bootstrap.conf`, including
automake 1.16.2 or later.  Ubuntu 20.04 ships automake 1.16.1, so the
project was built with a separately installed automake 1.16.5.  The Git
route was checked with a fresh clone on the development machine, not on
a newly installed system.

## 4. Tests

    make check SUBDIRS=. TESTS="tests/misc/coreutils-discovery.sh \
      tests/misc/coreutils.sh tests/install/link-basic.sh \
      tests/install/link-options.sh tests/install/link-safety.sh \
      tests/install/link-paths.sh tests/install/link-cross-device.sh"
    make check            # everything

`tests/misc/coreutils-discovery.sh` runs only in a multi-call build and
is skipped otherwise, like the existing `tests/misc/coreutils.sh`.

## 5. Results

Run on commit d87a2609 on 2026-12-14: Ubuntu 20.04.6 on WSL2,
Linux 6.6, gcc 9.4.0, ext4 and tmpfs, not as root.  Skipped tests are
not counted as passed.

- Build: normal and multi-call builds with `-Werror` and the GNU
  warning options; no new warnings.
- New tests: `coreutils-discovery.sh` (54 checks) passes in the
  multi-call build and is skipped in the normal build; the five
  `tests/install/link-*.sh` pass in both builds.
- Normal build dispatcher: a separate script confirms 14 behaviours.
- Full `make check`, multi-call build: tests/ 817 scripts, PASS 635,
  SKIP 181, FAIL 1; gnulib-tests 602 scripts, PASS 497, SKIP 105.
- Full `make check`, normal build: tests/ PASS 636, SKIP 180, FAIL 1;
  gnulib-tests the same.
- The only difference from the trees without these changes is the new
  test.  The one failure, `tests/dd/misc`, also fails on the unmodified
  base: the installed strace 5.5 does not know `--quiet=all`.
- `make syntax-check`: only `sc_texi_long_option_escaped` fails, as it
  does on the unmodified base.
- Integrated demonstration: 23 steps with one multi-call binary, from
  discovery to link installation, a cross-file-system mixed link, an
  ordinary copy and a rejected option, all as expected.
- Module B safety (on commit 9961b8de): 40 injected replacement
  failures and 10 kernel-refused replacements left destinations and
  sources unchanged; a clean Ubuntu 24.04 container (gcc 13.3) ran the
  whole test suite with no failures.

## 6. Limitations

- Verified on Linux with ext4 and tmpfs only (WSL2 Ubuntu 20.04,
  gcc 9.4); not on btrfs, XFS, NFS, with SELinux or on other systems.
- Installing many small files with `--link` was 1.1 to 1.6 times slower
  than copying, because of the safety re-checks; large files are much
  faster.
- Races between the checks and the link creation are narrowed, not
  removed; the checks guard against mistakes, not hostile concurrent
  changes.  Sources whose canonical name exceeds `PATH_MAX` cannot be
  linked.
- The changes were only test-applied, not built, on the latest upstream
  master (22 commits after the base).
- The English documentation has not been reviewed by GNU maintainers.

## 7. Contributors

- 박재원 ([El-jaew](https://github.com/El-jaew)): original
  Module A implementation of `--list`, `--count`, `--search` and
  `--info`, [9f45026f][orig].
- 국영규 ([younggyu01](https://github.com/younggyu01)):
  Module B requirements, design, implementation and verification;
  integration of both modules (d87a2609).

The Module A original was written against an older upstream tree.  Since
then upstream added an official `--list`, so the integration keeps that
option and moves `--count`, `--search` and `--info` onto its table of
names, keeping their option names, messages and exit statuses.  Error
handling, tests and documentation were added during integration.

AI coding assistants were used for the implementation, tests, builds
and documentation of Module B and of the integration.  Requirements,
design decisions, scope, review and commit approval were done by
국영규, and every result above comes from the builds and tests
described here.

## 8. License

GNU General Public License version 3 or later, like GNU coreutils
([COPYING](COPYING)).  New files carry the usual GNU coreutils copyright
notice.
