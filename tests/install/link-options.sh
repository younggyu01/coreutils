#!/bin/sh
# Test which options install --link=TYPE accepts and rejects.

# Copyright (C) 2026 Free Software Foundation, Inc.

# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.

# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.

# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

# Note that the tests below use 'ginstall', not install, because
# that's the name of the binary in ../../src.

. "${srcdir=.}/tests/init.sh"; path_prepend_ ./src
print_ver_ ginstall

cwd=$(pwd -P) || framework_failure_

echo source-data > src || framework_failure_
chmod 640 src || framework_failure_
touch -d '2001-02-03 04:05:06' src || framework_failure_
echo sentinel > keep || framework_failure_
ln -s keep keep-sym || framework_failure_

id_of() { stat -c %d:%i "$1"; }
attrs_of() { stat -c '%a %u %g %Y %s' "$1" && cksum < "$1"; }
src_attrs=$(attrs_of src) || framework_failure_
keep_attrs=$(attrs_of keep) || framework_failure_
uid=$(id -u) || framework_failure_
gid=$(id -g) || framework_failure_

# Check that the symbolic link $1 contains exactly $2,
# and leads to the same file as $3.
check_link()
{
  test -L "$1" || return 1
  test "$(readlink "$1")" = "$2" || return 1
  test "$(stat -L -c %d:%i "$1")" = "$(stat -L -c %d:%i "$3")" || return 1
}

# Check that nothing was created, and that existing files are intact.
check_unchanged()
{
  test -e no-dir || test -L no-dir && return 1
  test "$(attrs_of src)" = "$src_attrs" || return 1
  test "$(attrs_of keep)" = "$keep_attrs" || return 1
  test "$(stat -c %h src)" = 1 && test "$(stat -c %h keep)" = 1 || return 1
  test "$(readlink keep-sym)" = keep || return 1
  test "$(echo keep*)" = 'keep keep-sym' || return 1
}


# ---- Options that would change or depend on attributes or contents
# are rejected with every link type, before anything is created.

for type in hard symbolic absolute relative mixed m; do
  for opt in '-m 644' '--mode=u+w' "-o $uid" "--owner=$uid" \
             "-g $gid" "--group=$gid" '-s' '--strip' \
             '--strip-program=true' '-s --strip-program=true' \
             '-p' '--preserve-timestamps' '-C' '--compare' \
             '-Z' '--context' '--context=x:y:z:s0' '--preserve-context' \
             '-b' '--backup' '--backup=numbered' '-S .bak' '--suffix=.bak' \
             '-d'; do

    # With -D, no leading directory may be created.
    returns_ 1 ginstall -D $opt --link=$type src no-dir/sub/dest 2>err \
      || fail=1
    grep 'cannot combine --link' err >/dev/null || { cat err; fail=1; }
    returns_ 1 ginstall -D -l $type $opt -t no-dir/sub src 2>/dev/null \
      || fail=1

    # An existing destination must not be replaced, or backed up.
    returns_ 1 ginstall --link=$type $opt src keep 2>/dev/null || fail=1
    returns_ 1 ginstall $opt -l $type -T src keep-sym 2>/dev/null || fail=1

    check_unchanged || { echo "failed: --link=$type $opt" >&2; fail=1; }
  done
done

# -d is rejected rather than creating its operands.
for type in hard mixed; do
  returns_ 1 ginstall -d --link=$type no-dir no-dir2 2>err || fail=1
  grep 'cannot combine --link' err >/dev/null || { cat err; fail=1; }
  test -e no-dir || test -e no-dir2 && fail=1
done

# The conflict is diagnosed wherever the options appear,
# and even if the link type is itself specified twice.
returns_ 1 ginstall -D src no-dir/dest -m 644 -l s 2>err || fail=1
grep 'cannot combine --link' err >/dev/null || { cat err; fail=1; }
returns_ 1 ginstall -D -l r -p -l relative src no-dir/dest 2>err || fail=1
grep 'cannot combine --link' err >/dev/null || { cat err; fail=1; }
check_unchanged || fail=1

# Other invalid usage is also diagnosed before anything is created.
returns_ 1 ginstall -D -l hard 2>/dev/null || fail=1
returns_ 1 ginstall -D -l hard src 2>err || fail=1
grep 'missing destination file operand' err >/dev/null || { cat err; fail=1; }
returns_ 1 ginstall -D -l hard -T src no-dir/a no-dir/b 2>err || fail=1
grep 'extra operand' err >/dev/null || { cat err; fail=1; }
returns_ 1 ginstall -D -l hard -t no-dir -T src 2>/dev/null || fail=1
returns_ 1 ginstall -D -l hard -t no-dir -t no-dir2 src 2>/dev/null || fail=1
returns_ 1 ginstall -D -l hard --no-such-option src no-dir/a 2>/dev/null \
  || fail=1
returns_ 1 ginstall -D -l relative src other no-dir/a 2>/dev/null || fail=1
check_unchanged || fail=1
test -e no-dir2 && fail=1


# ---- Options that remain valid.

for type in hard symbolic absolute relative mixed; do
  # -c is ignored, as usual.
  ginstall -c -l $type src c-$type || fail=1
  compare src c-$type || fail=1

  # -D creates leading directories, with the usual mode.
  ginstall -D -l $type src D-$type/a/b/dest || fail=1
  compare src D-$type/a/b/dest || fail=1
  for d in D-$type D-$type/a D-$type/a/b; do
    test "$(stat -c %a $d)" = 755 || fail=1
  done

  # -D creates a missing target directory.
  ginstall -D -l $type -t Dt-$type/a/b src || fail=1
  compare src Dt-$type/a/b/src || fail=1

  # -t and an existing directory as last operand are equivalent.
  mkdir t-$type d-$type || framework_failure_
  ginstall -l $type -t t-$type src || fail=1
  ginstall --link=$type src d-$type || fail=1
  compare src t-$type/src || fail=1
  compare src d-$type/src || fail=1

  # -T treats the destination as a file name.
  ginstall -T -l $type src T-$type || fail=1
  compare src T-$type || fail=1
  returns_ 1 ginstall -T -l $type src t-$type 2>err || fail=1
  grep 'cannot overwrite directory' err >/dev/null || { cat err; fail=1; }
  test -d t-$type && compare src t-$type/src || fail=1

  # -v reports created directories as well as the link.
  ginstall -v -D -l $type src v-$type/a/dest > out || fail=1
  grep "creating directory 'v-$type/a'" out >/dev/null || fail=1
  case $type in
    hard | mixed) exp="created hard link 'v-$type/a/dest' => 'src'";;
    relative) exp="created symbolic link 'v-$type/a/dest' -> '../../src'";;
    *) exp="created symbolic link 'v-$type/a/dest' -> '$cwd/src'";;
  esac
  test "$(tail -n1 out)" = "$exp" || { cat out; fail=1; }
done

check_link D-symbolic/a/b/dest "$cwd/src" src || fail=1
check_link D-absolute/a/b/dest "$cwd/src" src || fail=1
check_link D-relative/a/b/dest ../../../src src || fail=1
check_link Dt-symbolic/a/b/src "$cwd/src" src || fail=1
check_link Dt-absolute/a/b/src "$cwd/src" src || fail=1
check_link Dt-relative/a/b/src ../../../src src || fail=1
check_link t-relative/src ../src src || fail=1
check_link d-relative/src ../src src || fail=1
check_link T-symbolic "$cwd/src" src || fail=1
check_link T-relative src src || fail=1
check_link v-relative/a/dest ../../src src || fail=1
check_link v-absolute/a/dest "$cwd/src" src || fail=1
for type in hard mixed; do
  for dest in c-$type D-$type/a/b/dest Dt-$type/a/b/src t-$type/src \
              d-$type/src T-$type v-$type/a/dest; do
    test -f $dest && test ! -L $dest || fail=1
    test "$(id_of $dest)" = "$(id_of src)" || fail=1
  done
done


# ---- Which failures leave directories created by -D behind.

# Failures that are detected before anything is done leave nothing:
# option conflicts and invalid usage as tested above, and also
# sources that cannot be installed and conflicts among sources.
mkdir S12-in S12-in/sub || framework_failure_
echo one > S12-in/f || framework_failure_
echo two > S12-in/sub/f || framework_failure_
for type in hard symbolic absolute relative mixed; do
  returns_ 1 ginstall -D -l $type S12-missing no-dir/a/dest 2>/dev/null \
    || fail=1
  returns_ 1 ginstall -D -l $type S12-in no-dir/a/dest 2>/dev/null || fail=1
  returns_ 1 ginstall -D -l $type -t no-dir/a S12-missing S12-in 2>/dev/null \
    || fail=1
  returns_ 1 ginstall -D -l $type -t no-dir/a S12-in/f S12-in/sub/f \
    2>/dev/null || fail=1
  test -e no-dir && fail=1

  # If at least one source can be installed, it is,
  # in a target directory that is created for it.
  returns_ 1 ginstall -D -l $type -t S12-$type/part S12-missing src \
    2>/dev/null || fail=1
  compare src S12-$type/part/src || fail=1
  test "$(ls -A S12-$type/part)" = src || fail=1

  # A failure after the directories were created leaves them, empty,
  # as it does when copying.
  long=$(printf '%0300d' 0) || framework_failure_
  returns_ 1 ginstall -D -l $type src S12-$type/late/a/$long 2>/dev/null \
    || fail=1
  test -d S12-$type/late/a || fail=1
  test "$(ls -A S12-$type/late/a)" = '' || fail=1

  # A leading directory that cannot be created is diagnosed,
  # and those created before it remain.
  touch S12-$type/blocker || framework_failure_
  returns_ 1 ginstall -D -l $type src S12-$type/new/../blocker/x/dest \
    2>/dev/null || fail=1
  test -d S12-$type/new || fail=1
  test -f S12-$type/blocker && test ! -s S12-$type/blocker || fail=1
done
returns_ 1 ginstall -D src S12-copy/late/a/$long 2>/dev/null || fail=1
test -d S12-copy/late/a || fail=1

# The backup environment variables do not enable backups,
# so they neither conflict with --link nor have any effect.
echo old > env-dest || framework_failure_
VERSION_CONTROL=numbered SIMPLE_BACKUP_SUFFIX=.bak \
  ginstall -l hard src env-dest || fail=1
test "$(id_of env-dest)" = "$(id_of src)" || fail=1
test "$(echo env-dest*)" = env-dest || fail=1


# ---- Without --link, files are still copied and attributes set.

ginstall src copy-default || fail=1
test "$(id_of copy-default)" = "$(id_of src)" && fail=1
test "$(stat -c %a copy-default)" = 755 || fail=1
compare src copy-default || fail=1
ginstall -m 600 -p src copy-mode || fail=1
test "$(stat -c '%a %Y' copy-mode)" = "600 $(stat -c %Y src)" || fail=1
ginstall -D --backup=simple --suffix=.orig src copy-default || fail=1
test -f copy-default.orig || fail=1
ginstall -d dir-a/dir-b || fail=1
test -d dir-a/dir-b || fail=1

# The source's link count grew above, but nothing else changed.
test "$(attrs_of src)" = "$src_attrs" || fail=1


# ---- Operands are routed to destinations as when copying.

# Run ginstall with the options $1 and the operands that follow in a
# fresh copy of a fixture.  Print its exit status and the names of all
# the files that then exist.
route()
{
  route_opts=$1; shift
  rm -rf R || framework_failure_
  mkdir R R/d R/d2 || framework_failure_
  echo a > R/a && echo b > R/b && echo x > R/d2/a && echo old > R/old \
    && ln -s d R/dl && ln -s nowhere R/dang && ln R/a R/a-hard \
    || framework_failure_
  (cd R && { ginstall $route_opts "$@" >/dev/null 2>&1; echo "status=$?"; } \
     && find . | sort)
}

# Each line holds the options and operands of one invocation.
# Whether it succeeds, and which files exist afterwards,
# must not depend on whether --link is used, or on the link type.
cat <<\EOF > route-same || framework_failure_
a new
a old
a dang
a d
a d/
a dl
a dl/
-T a new
-T a old
-T a d
-T a dl
-T a dang
-t d a b
-t dl a b
--target-directory=d a
a b d
a b dl/
a b new
a b old
a b dang
-D a n1/n2/dest
-D -t n1/n2 a b
-D a b n1/n2
-D a n1/n2/
a new/
-t missing a
a missing/dest
-t d a missing b
-D -t n1/n2 a missing
-t old a
-D -t old/sub a
-D a old/sub/dest
a a
a ./a
-t . a
missing new
missing old
d new
-T d2/a a
EOF

# These are the intended differences.  When copying, leading
# directories are created even if no source is usable, the first of
# two sources with the same destination name is installed, and another
# hard link to the source is replaced with a copy.
cat <<\EOF > route-differ || framework_failure_
-D missing n1/n2/dest
-D -t n1/n2 missing
-t d a d2/a
EOF

while read args; do
  route '' $args > route-copy || framework_failure_
  for type in hard symbolic absolute relative mixed; do
    route "-l $type" $args > route-link || framework_failure_
    compare route-copy route-link \
      || { echo "routing differs: -l $type $args" >&2; fail=1; }
  done
done < route-same

while read args; do
  route '' $args > route-copy || framework_failure_
  for type in hard symbolic absolute relative mixed; do
    route "-l $type" $args > route-link || framework_failure_
    # Both fail, but only copying leaves something behind.
    grep 'status=1' route-copy >/dev/null \
      && grep 'status=1' route-link >/dev/null || fail=1
    grep -E '^\./(n1|d/a)$' route-copy >/dev/null || fail=1
    grep -E '^\./(n1|d/a)$' route-link >/dev/null && fail=1
  done
done < route-differ

route '' a a-hard > route-copy || framework_failure_
grep 'status=0' route-copy >/dev/null || fail=1
for type in hard mixed; do
  route "-l $type" a a-hard > route-link || framework_failure_
  compare route-copy route-link || fail=1
done
for type in symbolic absolute relative; do
  route "-l $type" a a-hard > route-link || framework_failure_
  grep 'status=1' route-link >/dev/null || fail=1
  sed 1d route-copy > route-copy-files || framework_failure_
  sed 1d route-link > route-link-files || framework_failure_
  compare route-copy-files route-link-files || fail=1
done

Exit $fail
