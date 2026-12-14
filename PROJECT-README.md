# GNU Coreutils: Command Discovery and Safe Link-Based Installation

**GNU Coreutils 시스템 유틸리티 기능 확장 및 안전성 검증** — 오픈소스 소프트웨어 수업 최종 프로젝트

이 브랜치(`course-final`)는 GNU coreutils에 두 기능을 더한 수정판입니다. 원본 GNU coreutils의 안내는 [`README`](README), 라이선스는 [`COPYING`](COPYING)(GPLv3 이상)에 그대로 있습니다. **이 변경은 GNU 프로젝트에 제출되지 않았고, GNU가 검토하거나 승인한 것이 아닙니다.**

| | |
|---|---|
| 기준(upstream) | GNU coreutils `bdb28261165fecaff836b78c67713476df2e428c` (2026-12-09, `v9.12-394`), gnulib `59e1ab28e5332ab32d2c8059f5d80d8a255dadaa` |
| Module B 커밋 | [`9961b8de`](https://github.com/younggyu01/coreutils/commit/9961b8de4e66483bebce385285fc63e411119124) `install: add -l,--link=TYPE to make links instead of copies` |
| Module A 통합 커밋 | [`d87a2609`](https://github.com/younggyu01/coreutils/commit/d87a260965c730ea2df402040c03dd6c5bbbcdef) `all: add --count, --search and --info to the multi-call binary` |
| Module A 원본 | [`El-jaew/coreutils@9f45026f`](https://github.com/El-jaew/coreutils/commit/9f45026f56a4d5dd64b4f8f46453a734009e6678) |
| 전체 변경 | [BASE와 비교](https://github.com/younggyu01/coreutils/compare/bdb28261165fecaff836b78c67713476df2e428c...d87a260965c730ea2df402040c03dd6c5bbbcdef) |

## 1. 기능

### Module A — Command Discovery (`coreutils` multi-call 바이너리)

`--enable-single-binary`로 빌드한 `coreutils` 바이너리가 자기 안에 든 프로그램을 알려 줍니다.

| 옵션 | 동작 | 종료 |
|---|---|---|
| `--list` | 프로그램 이름을 한 줄에 하나 — **upstream 기존 기능**(Issue #223, 이 프로젝트의 기여 아님) | 0 |
| `--count` | 프로그램 수 | 0 |
| `--search=NAME` | `NAME: available` / `NAME: not available` | 0 / 1 |
| `--info=NAME` | `Program: NAME` + `Status: available` / `Program not found: NAME` | 0 / 1 |

네 옵션은 같은 이름 표를 읽어 항상 서로 일치하며, 빌드에서 제외하거나 따로 빌드한 프로그램도 그대로 반영합니다. 이름은 대소문자를 구별해 완전히 같아야 찾습니다. 질의 옵션은 한 번에 하나만 쓸 수 있고(`--list`, `--count`의 반복은 허용) operand를 받지 않습니다.

### Module B — Link-Based Installation (`install -l, --link=TYPE`)

`install`이 파일을 복사하지 않고 링크로 설치합니다([Issue #115](https://github.com/coreutils/coreutils/issues/115)의 제안).

| TYPE | 결과 |
|---|---|
| `hard` (`h`) | hard link |
| `symbolic` (`s`) | 명령줄의 source 이름(상대 이름이면 현재 디렉터리 이름을 앞에 붙임)으로 가는 symbolic link. source 안의 symlink와 `..`는 그대로 둠 |
| `absolute` (`a`) | source가 가리키는 파일의 canonical 절대 경로로 가는 symbolic link |
| `relative` (`r`) | 그 canonical 이름을 링크가 있는 디렉터리 기준 상대 경로로 표현한 symbolic link(만들 수 없으면 절대 경로로 바꾸지 않고 오류) |
| `mixed` (`m`) | hard link, 실제 `linkat`이 `EXDEV`로 실패할 때만 절대 경로 symbolic link |

- 원본 속성을 지킵니다: `-m -o -g -p -s -Z -C -b -S -d` 등 원본을 바꾸거나 복사를 전제로 하는 옵션은 함께 쓸 수 없습니다.
- 모든 operand를 링크를 만들기 전에 검사합니다: 특수 파일 source, source와 같은 파일이 되는 목적지, 다른 operand와 겹치는 목적지 등은 아무것도 만들지 않고 거부합니다.
- 기존 목적지는 임시 링크를 만든 뒤 `rename`으로 교체하며, 실패하면 기존 목적지와 원본을 그대로 둡니다. 만든 뒤 링크가 source의 inode로 가는지 다시 확인합니다. `-D`, `-t`, `-T`, 다중 source는 기존 `install`과 같습니다.
- `--link`를 쓰지 않으면 기존 `install`의 동작은 바뀌지 않습니다.

## 2. 실행 예

```console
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
$ src/coreutils install --link=relative src.txt out/rel.txt && readlink out/rel.txt
../src.txt
$ src/coreutils install -v --link=mixed src.txt /dev/shm/x/mixed.txt     # ext4 → tmpfs
not creating hard link '/dev/shm/x/mixed.txt' => 'src.txt': Invalid cross-device link; making a symbolic link
created symbolic link '/dev/shm/x/mixed.txt' -> '/home/.../src.txt'
$ src/coreutils install --link=hard -m 600 src.txt out/x.txt
install: cannot combine --link (-l) with --mode (-m)
```

## 3. 빌드

**제출용 소스 패키지에서** (권장, 인터넷 불필요): `make dist`로 만든 소스이므로 gcc와 make만 있으면 됩니다.

```sh
./configure --enable-single-binary      # 일반 빌드는 옵션 없이 ./configure
make -j"$(nproc)"
```

**Git 저장소에서** (인터넷 필요: gnulib과 번역 파일을 받음)

```sh
git clone -b course-final https://github.com/younggyu01/coreutils.git
cd coreutils
./bootstrap
./configure --enable-single-binary
make -j"$(nproc)"
```

`bootstrap`에는 autoconf 2.64+, **automake 1.16.2+**, autopoint, bison, gettext, git, gperf, m4, makeinfo/texi2pdf 6.1+, patch, perl, tar, xz, zstd가 필요합니다(`bootstrap.conf`). Ubuntu 20.04 기본 automake(1.16.1)는 너무 오래되어 이 프로젝트는 automake 1.16.5를 따로 설치해 빌드했습니다. 새 시스템에서 위 Git 경로를 처음부터 실행해 보지는 않았고, 같은 PC에서 새로 clone한 트리의 bootstrap·빌드만 확인했습니다.

## 4. 시험

```sh
make check TESTS="tests/misc/coreutils-discovery.sh tests/misc/coreutils.sh \
  tests/install/link-basic.sh tests/install/link-options.sh tests/install/link-safety.sh \
  tests/install/link-paths.sh tests/install/link-cross-device.sh" SUBDIRS=.
make check            # 전체
```

`tests/misc/coreutils-discovery.sh`는 multi-call 빌드에서만 실행되고 일반 빌드에서는 SKIP됩니다(기존 `coreutils.sh`와 같은 조건).

## 5. 검증 결과

모두 제품 커밋 `d87a2609`로 2026-12-14에 실행했습니다(Ubuntu 20.04.6 on WSL2, Linux 6.6, gcc 9.4.0, ext4 + tmpfs, root 아님). SKIP은 PASS로 세지 않았습니다.

| 항목 | 결과 |
|---|---|
| 빌드 | 일반, multi-call 모두 `-Werror`와 GNU 경고 옵션으로 성공, 새 경고 0 |
| 새 시험 | `coreutils-discovery.sh`(검사 지점 54곳) multi-call PASS, 일반 빌드 SKIP. `link-*.sh` 5개 두 빌드 모두 PASS |
| 일반 빌드의 디스패처 | 별도 스크립트 14개 확인 통과(프로그램 0개로 일관) |
| 전체 `make check`, multi-call | `tests/` 817개: PASS 635, SKIP 181, FAIL 1 / gnulib-tests 602개: PASS 497, SKIP 105 |
| 전체 `make check`, 일반 | `tests/` 817개: PASS 636, SKIP 180, FAIL 1 / gnulib-tests 동일 |
| 기존 결과와의 차이 | 기능 추가 전과 비교해 달라진 것은 새 시험 1개뿐 |
| FAIL 1건 | `tests/dd/misc` — 이 환경의 strace 5.5가 `--quiet=all` 옵션을 몰라 생기는 환경 문제로, 기능을 추가하기 전 원본 트리에서도 같습니다 |
| `make syntax-check` | 원본에 이미 있던 `sc_texi_long_option_escaped` 1개만 실패, 새 실패 0 |
| 통합 시연 | 하나의 multi-call 바이너리로 23단계(탐색 → 링크 설치 → 다른 파일시스템 mixed → 일반 복사 → 금지 옵션 거부) 모두 기대대로 |
| Module B 안전성(통합 전 커밋) | 교체 실패 오류 주입 40건, sticky 디렉터리 10건 PASS, Ubuntu 24.04 컨테이너(gcc 13.3) 전체 시험 FAIL 0 |

## 6. 한계

- Linux(ext4, tmpfs; WSL2 Ubuntu 20.04, gcc 9.4)에서 검증했습니다. btrfs/XFS/NFS, SELinux, 다른 OS는 확인하지 않았습니다.
- `install --link`는 안전성 재검사 때문에 작은 파일을 많이 설치할 때 복사보다 1.1~1.6배 느렸습니다(큰 파일은 훨씬 빠름).
- 검사와 링크 생성 사이의 경쟁은 줄였을 뿐 없앤 것이 아닙니다(실수 방지용이며, 적대적인 동시 변경은 범위 밖). canonical 이름이 `PATH_MAX`를 넘는 source는 링크하지 못합니다.
- upstream 최신 master(BASE 이후 22커밋)에는 패치 적용 검사만 했고 빌드하지 않았습니다.
- 영문 `--help`/Texinfo/NEWS 문구는 GNU 메인테이너의 검토를 받지 않았습니다.

## 7. 기여

| 사람 | 작업 |
|---|---|
| 박재원 ([El-jaew](https://github.com/El-jaew)) | Module A 원본 구현 — `--list`, `--count`, `--search`, `--info` ([`9f45026f`](https://github.com/El-jaew/coreutils/commit/9f45026f56a4d5dd64b4f8f46453a734009e6678)) |
| 국영규 ([younggyu01](https://github.com/younggyu01)) | Module B 설계·구현·검증, 요구사항 정본, 두 모듈의 통합(`d87a2609`) |

- Module A 원본은 이 브랜치보다 오래된 upstream 위에서 작성됐습니다. 그 사이 upstream에 공식 `--list`가 들어와, 통합본은 공식 `--list`를 그대로 두고 `--count/--search/--info`의 옵션 이름·출력·종료 코드를 유지한 채 공식 이름 표 위로 옮겼습니다. 오류 처리, 시험, 문서는 통합 과정에서 추가됐습니다.
- Module B와 통합 작업의 구현·시험·문서 작성에는 AI 코딩 보조 도구를 사용했습니다. 요구사항과 설계 결정, 범위 판단, 결과 검토와 커밋 승인은 국영규가 했고, 모든 결과는 위의 빌드·시험으로 확인했습니다.

## 8. 라이선스

GNU coreutils와 같은 GNU General Public License v3 이상입니다([`COPYING`](COPYING)). 새 파일의 저작권 표기는 GNU coreutils의 관례를 따릅니다.
