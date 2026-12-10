#!/bin/sh
# Test that install --link=TYPE protects sources and existing destinations.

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

mkfifo_or_skip_ fifo

echo source-data > src || framework_failure_
chmod 600 src || framework_failure_
touch -d '2001-02-03 04:05:06' src || framework_failure_
echo other-data > other || framework_failure_

id_of() { stat -c %d:%i "$1"; }
attrs_of() { stat -c '%a %u %g %Y %s' "$1" && cksum < "$1"; }
src_attrs=$(attrs_of src) || framework_failure_

types='hard symbolic absolute relative mixed'

# Create a socket named $1, if possible.
make_socket()
{
  perl -MIO::Socket::UNIX -e \
    'IO::Socket::UNIX->new (Local => $ARGV[0], Listen => 1) or exit 1' \
    "$1" 2>/dev/null
  test -S "$1" && return 0
  python3 -c 'import socket, sys
socket.socket (socket.AF_UNIX).bind (sys.argv[1])' "$1" 2>/dev/null
  test -S "$1"
}

# List every file below the current directory, with its inode number,
# so that any file that is created, removed or replaced is noticed.
# Omit the file that diagnostics are redirected to.
snapshot() { ls -AiR . | grep -v ' err$'; }

# An existing regular file and an existing symbolic link,
# which failed installations must leave alone.
echo sentinel > sentinel || framework_failure_
ln -s other sentinel-sym || framework_failure_
sentinel_id=$(id_of sentinel) || framework_failure_
sentinel_sym_id=$(id_of sentinel-sym) || framework_failure_
check_sentinels()
{
  test "$(cat sentinel)" = sentinel || return 1
  test "$(id_of sentinel)" = "$sentinel_id" || return 1
  test "$(readlink sentinel-sym)" = other || return 1
  test "$(id_of sentinel-sym)" = "$sentinel_sym_id" || return 1
  test "$(cat other)" = other-data || return 1
}


# ---- A source must be an existing regular file, or lead to one.

mkdir a-dir || framework_failure_
ln -s nowhere dangling || framework_failure_
ln -s loop loop || framework_failure_
ln -s a-dir to-dir || framework_failure_
ln -s fifo to-fifo || framework_failure_
ln -s src to-src-file || framework_failure_

if make_socket sock; then
  ln -s sock to-sock || framework_failure_
else
  echo "$0: cannot create a socket; skipping the tests that need one" >&2
  rm -f sock || framework_failure_
fi

# Try to install the unusable source $2 with the link type $1.
check_bad_source()
{
  returns_ 1 ginstall -l $1 "$2" new-dest 2>err || return 1
  test -s err || return 1
  test -e new-dest || test -L new-dest && return 1

  # Existing destinations are not replaced.
  returns_ 1 ginstall -l $1 "$2" sentinel 2>/dev/null || return 1
  returns_ 1 ginstall -l $1 -T "$2" sentinel-sym 2>/dev/null || return 1
  check_sentinels || return 1

  # Leading directories are not created.
  returns_ 1 ginstall -D -l $1 "$2" no-dir/a/dest 2>/dev/null || return 1
  returns_ 1 ginstall -D -l $1 -t no-dir/a "$2" 2>/dev/null || return 1
  test -e no-dir && return 1
  return 0
}

touch err || framework_failure_
before=$(snapshot) || framework_failure_
for type in $types; do
  # A trailing slash requires a directory, and an empty name
  # names nothing.
  for bad in missing dangling loop a-dir to-dir fifo to-fifo /dev/null \
             src/ src// to-src-file/ ''; do
    check_bad_source $type "$bad" \
      || { echo "failed: $type '$bad'" >&2; fail=1; }
  done
  if test -S sock; then
    for bad in sock to-sock; do
      check_bad_source $type $bad || { echo "failed: $type $bad" >&2; fail=1; }
    done
  fi

  # Likewise for an empty destination or target directory,
  # and for a missing destination with a trailing slash.
  returns_ 1 ginstall -l $type src '' 2>/dev/null || fail=1
  returns_ 1 ginstall -l $type -t '' src 2>/dev/null || fail=1
  returns_ 1 ginstall -l $type src no-dir/ 2>/dev/null || fail=1
  returns_ 1 ginstall -l $type src other no-dir/ 2>/dev/null || fail=1
  test -e no-dir && fail=1
done
test "$(snapshot)" = "$before" || fail=1
test -p fifo && test -d a-dir || fail=1
test "$(readlink dangling)" = nowhere || fail=1


# ---- Directories and special files are never replaced.

mkdir dest-dir dest-dir/src target || framework_failure_
echo inside > dest-dir/src/inside || framework_failure_
mkfifo dest-fifo target/src || framework_failure_
if test -S sock; then
  mkdir sock-target || framework_failure_
  make_socket dest-sock && make_socket sock-target/src || framework_failure_
fi

before=$(snapshot) || framework_failure_
for type in $types; do
  if test -S sock; then
    returns_ 1 ginstall -l $type src dest-sock 2>err || fail=1
    grep 'cannot replace' err >/dev/null || { cat err; fail=1; }
    returns_ 1 ginstall -l $type -T src dest-sock 2>/dev/null || fail=1
    returns_ 1 ginstall -l $type -t sock-target src 2>/dev/null || fail=1
    test -S dest-sock && test -S sock-target/src || fail=1
  fi

  returns_ 1 ginstall -l $type -T src dest-dir 2>err || fail=1
  grep 'cannot overwrite directory' err >/dev/null || { cat err; fail=1; }
  for dir in / . .. dest-dir/ "$PWD"; do
    returns_ 1 ginstall -l $type -T src "$dir" 2>err || fail=1
    grep 'cannot overwrite directory' err >/dev/null || { cat err; fail=1; }
  done
  returns_ 1 ginstall -l $type src dest-dir 2>err || fail=1
  grep 'cannot overwrite directory' err >/dev/null || { cat err; fail=1; }
  test "$(cat dest-dir/src/inside)" = inside || fail=1

  returns_ 1 ginstall -l $type src dest-fifo 2>err || fail=1
  grep 'cannot replace' err >/dev/null || { cat err; fail=1; }
  returns_ 1 ginstall -l $type -t target src 2>/dev/null || fail=1
  test -p dest-fifo && test -p target/src || fail=1
done
test "$(snapshot)" = "$before" || fail=1


# ---- A failure while replacing leaves the destination intact.

if ! uid_is_privileged_; then
  mkdir ro || framework_failure_
  echo sentinel > ro/file || framework_failure_
  ln -s ../other ro/sym || framework_failure_
  ro_file_id=$(id_of ro/file) || framework_failure_
  ro_sym_id=$(id_of ro/sym) || framework_failure_
  chmod a-w ro || framework_failure_
  before=$(snapshot) || framework_failure_

  for type in $types; do
    returns_ 1 ginstall -l $type src ro/file 2>err || fail=1
    grep 'Permission denied' err >/dev/null || { cat err; fail=1; }
    returns_ 1 ginstall -l $type -T src ro/sym 2>err || fail=1
    grep 'Permission denied' err >/dev/null || { cat err; fail=1; }
    returns_ 1 ginstall -l $type src ro/new 2>/dev/null || fail=1
    returns_ 1 ginstall -l $type -t ro src other 2>/dev/null || fail=1

    test "$(cat ro/file)" = sentinel || fail=1
    test "$(id_of ro/file)" = "$ro_file_id" || fail=1
    test "$(readlink ro/sym)" = ../other || fail=1
    test "$(id_of ro/sym)" = "$ro_sym_id" || fail=1
    # Neither new links nor temporary files are left behind.
    test "$(echo ro/* ro/.[!.]*)" = 'ro/file ro/sym ro/.[!.]*' || fail=1
  done
  test "$(snapshot)" = "$before" || fail=1
  test "$(cat other)" = other-data || fail=1

  chmod u+w ro || framework_failure_
fi


# ---- Replacing a symbolic link does not affect what it points to.

mkdir real-dir real-dir2 || framework_failure_
for type in $types; do
  ln -s other sym-$type || framework_failure_
  ln -s nowhere dangling-$type || framework_failure_
  ln -s self-$type self-$type || framework_failure_
  ln -s real-dir dir-sym-$type || framework_failure_

  for dest in sym-$type dangling-$type self-$type; do
    ginstall -l $type src $dest || fail=1
    compare src $dest || fail=1
  done
  test "$(cat other)" = other-data || fail=1
  test "$(stat -c %h other)" = 1 || fail=1
  test -e nowhere || test -L nowhere && fail=1

  # With -T a symbolic link to a directory is itself replaced;
  # otherwise the file is installed in the directory.
  ginstall -l $type -T src dir-sym-$type || fail=1
  compare src dir-sym-$type || fail=1
  test "$(echo real-dir/*)" = 'real-dir/*' || fail=1
done
ln -s real-dir2 dir-sym || framework_failure_
ginstall -l hard src dir-sym || fail=1
test "$(readlink dir-sym)" = real-dir2 || fail=1
test "$(id_of real-dir2/src)" = "$(id_of src)" || fail=1


# ---- A destination that the source depends on is not replaced.

mkdir dep dep/real || framework_failure_
echo dep-data > dep/file || framework_failure_
echo dep-data > dep/real/file || framework_failure_
ln -s file dep/a1 || framework_failure_
ln -s a1 dep/a2 || framework_failure_
ln -s real dep/dir-alias || framework_failure_
ln dep/file dep/hard-alias || framework_failure_
dep_id=$(id_of dep/file) || framework_failure_

before=$(snapshot) || framework_failure_
for type in $types; do
  # The source itself, however it is named.
  returns_ 1 ginstall -l $type dep/a1 dep/a1 2>err || fail=1
  grep 'depends on it' err >/dev/null || { cat err; fail=1; }
  returns_ 1 ginstall -l $type -t dep dep/a1 2>/dev/null || fail=1
  returns_ 1 ginstall -l $type dep/a2 dep/file 2>err || fail=1
  grep 'are the same file' err >/dev/null || { cat err; fail=1; }

  # A symbolic link in the middle of a chain.
  returns_ 1 ginstall -l $type -T dep/a2 dep/a1 2>err || fail=1
  grep 'depends on it' err >/dev/null || { cat err; fail=1; }

  # A symbolic link to a directory leading to the source.
  returns_ 1 ginstall -l $type -T dep/dir-alias/file dep/dir-alias 2>err \
    || fail=1
  grep 'depends on it' err >/dev/null || { cat err; fail=1; }

  test "$(readlink dep/a1)" = file || fail=1
  test "$(readlink dep/a2)" = a1 || fail=1
  test "$(readlink dep/dir-alias)" = real || fail=1
  test "$(cat dep/file)" = dep-data || fail=1
  test "$(id_of dep/file)" = "$dep_id" || fail=1
  test "$(cat dep/real/file)" = dep-data || fail=1
done
test "$(snapshot)" = "$before" || fail=1

# A destination that is another hard link to the source is what the
# hard and mixed types would create, so they succeed and change nothing.
# It is not replaced with a symbolic link.
ln -s hard-alias dep/to-hard-alias || framework_failure_
for type in hard mixed; do
  ginstall -v -l $type dep/file dep/hard-alias > out || fail=1
  echo "kept existing hard link 'dep/hard-alias' => 'dep/file'" > exp \
    || framework_failure_
  compare exp out || fail=1
  returns_ 1 ginstall -l $type -t dep dep/real/../hard-alias 2>err || fail=1
  grep 'are the same file' err >/dev/null || { cat err; fail=1; }
  ginstall -l $type dep/to-hard-alias dep/file || fail=1
done
for type in symbolic absolute relative; do
  returns_ 1 ginstall -l $type dep/file dep/hard-alias 2>err || fail=1
  grep 'hard link to source' err >/dev/null || { cat err; fail=1; }
  returns_ 1 ginstall -l $type dep/to-hard-alias dep/file 2>err || fail=1
  grep 'hard link to source' err >/dev/null || { cat err; fail=1; }
done
test "$(readlink dep/to-hard-alias)" = hard-alias || fail=1
test "$(cat dep/file)" = dep-data || fail=1
test -f dep/hard-alias && test ! -L dep/hard-alias || fail=1
test "$(id_of dep/hard-alias)" = "$dep_id" || fail=1
test "$(stat -c %h dep/file)" = 2 || fail=1

# A symbolic link that merely points to the source can be replaced.
ln -s ./file dep/points || framework_failure_
ginstall -l relative dep/file dep/points || fail=1
test "$(readlink dep/points)" = file || fail=1
ginstall -l hard dep/file dep/points || fail=1
test "$(id_of dep/points)" = "$dep_id" || fail=1


# ---- Conflicts among multiple sources are diagnosed before
# anything is created.

mkdir m1 m2 || framework_failure_
echo m1-x > m1/x || framework_failure_
echo m2-x > m2/x || framework_failure_
echo m1-y > m1/y || framework_failure_
echo m2-mid > m2/mid || framework_failure_

for type in $types; do
  # Two sources with the same destination name.
  returns_ 1 ginstall -D -l $type -t no-dir/t m1/y m1/x m2/x 2>err || fail=1
  grep 'destination names conflict' err >/dev/null || { cat err; fail=1; }
  test -e no-dir && fail=1
  mkdir dup-$type || framework_failure_
  returns_ 1 ginstall -l $type -t dup-$type m1/y m1/x m2/x 2>/dev/null \
    || fail=1
  returns_ 1 ginstall -l $type m1/y m1/x m1/x dup-$type 2>/dev/null || fail=1
  test "$(echo dup-$type/*)" = "dup-$type/*" || fail=1

  # A destination that is another source, named via a symbolic link.
  mkdir cross-$type || framework_failure_
  echo cross-x > cross-$type/x || framework_failure_
  ln -s cross-$type/x to-x-$type || framework_failure_
  returns_ 1 ginstall -l $type -t cross-$type m1/y m1/x to-x-$type 2>err \
    || fail=1
  grep 'depends on it' err >/dev/null || { cat err; fail=1; }
  test "$(cat cross-$type/x)" = cross-x || fail=1
  test "$(echo cross-$type/*)" = "cross-$type/x" || fail=1

  # A destination that another source is resolved through.
  mkdir via-$type || framework_failure_
  ln -s ../m1/y via-$type/mid || framework_failure_
  ln -s via-$type/mid top-$type || framework_failure_
  returns_ 1 ginstall -l $type -t via-$type m1/x m2/mid top-$type 2>err \
    || fail=1
  grep 'depends on it' err >/dev/null || { cat err; fail=1; }
  test "$(readlink via-$type/mid)" = ../m1/y || fail=1
  test "$(echo via-$type/*)" = "via-$type/mid" || fail=1

  # An unusable source does not prevent installing the others,
  # but does cause failure.
  mkdir part-$type || framework_failure_
  returns_ 1 ginstall -l $type -t part-$type m1/x missing a-dir m1/y 2>err \
    || fail=1
  grep "cannot stat 'missing'" err >/dev/null || { cat err; fail=1; }
  grep "a-dir.*not a regular file" err >/dev/null || { cat err; fail=1; }
  compare m1/x part-$type/x || fail=1
  compare m1/y part-$type/y || fail=1
  test "$(echo part-$type/*)" = "part-$type/x part-$type/y" || fail=1

  # Likewise for a source that is already in the target directory.
  mkdir own-$type || framework_failure_
  echo own-data > own-$type/own || framework_failure_
  (cd own-$type && returns_ 1 ginstall -l $type -t . own ../m1/y 2>err) \
    || fail=1
  grep 'are the same file' own-$type/err >/dev/null || fail=1
  compare m1/y own-$type/y || fail=1
  test -f own-$type/own && test ! -L own-$type/own || fail=1
  test "$(cat own-$type/own)" = own-data || fail=1

  # If no source is usable, the target directory is not created.
  returns_ 1 ginstall -D -l $type -t no-dir/t missing dangling 2>/dev/null \
    || fail=1
  test -e no-dir && fail=1
done
for f in m1/x m2/x m1/y m2/mid; do
  test -f $f && test ! -L $f && test "$(cat $f)" = "$(echo $f | tr / -)" \
    || fail=1
done


# ---- Nothing above changed the source, or left temporary files.

test "$(attrs_of src)" = "$src_attrs" || fail=1
check_sentinels || fail=1
test "$(find . -name 'Cu*')" = '' || fail=1

Exit $fail
