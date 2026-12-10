#!/bin/sh
# Test install --link=TYPE with source and destination on different
# file systems, in particular that the mixed type falls back to a
# symbolic link then, and only then.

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
getlimits_

cleanup_()
{
  t=$other_partition_tmpdir
  test -n "$t" && { chmod -R 700 "$t"; rm -rf "$t"; }
}
. "$abs_srcdir/tests/other-fs-tmpdir"
odir=$other_partition_tmpdir

cwd=$(pwd -P) || framework_failure_
ocanon=$(cd "$odir" && pwd -P) || framework_failure_

echo source-data > src || framework_failure_
chmod 640 src || framework_failure_
touch -d '2001-02-03 04:05:06' src || framework_failure_
ln -s src alias || framework_failure_
echo other-data > "$odir/osrc" || framework_failure_

# The helper above compares device numbers.  Make sure that
# hard links really cannot be made between the two directories.
ln src "$odir/ln-probe" 2>/dev/null \
  && skip_ "hard links from . to $odir are possible"

id_of() { stat -c %d:%i "$1"; }
attrs_of() { stat -c '%a %u %g %Y %s %h' "$1" && cksum < "$1"; }
src_attrs=$(attrs_of src) || framework_failure_

# Check that the symbolic link $1 contains exactly $2,
# and leads to the same file as $3.
check_link()
{
  test -L "$1" || return 1
  test "$(readlink "$1")" = "$2" || return 1
  test "$(stat -L -c %d:%i "$1")" = "$(stat -L -c %d:%i "$3")" || return 1
}


# ---- On the same file system, mixed makes a hard link.

echo old-data > same-old || framework_failure_
ginstall -v -l mixed src same-new > out || fail=1
ginstall -v -l m src same-new >> out || fail=1
ginstall -v --link=mixed src same-old >> out || fail=1
cat <<\EOF > exp || framework_failure_
created hard link 'same-new' => 'src'
kept existing hard link 'same-new' => 'src'
replaced 'same-old' with hard link to 'src'
EOF
compare exp out || fail=1
for f in same-new same-old; do
  test -f $f && test ! -L $f || fail=1
  test "$(id_of $f)" = "$(id_of src)" || fail=1
done
src_attrs=$(attrs_of src) || framework_failure_


# ---- On another file system, hard fails and creates nothing.

returns_ 1 ginstall -l hard src "$odir/hard-new" 2>err || fail=1
grep "cannot create hard link.*$EXDEV" err >/dev/null || { cat err; fail=1; }
returns_ 1 ginstall -l h -t "$odir" src 2>/dev/null || fail=1
test -e "$odir/hard-new" || test -L "$odir/hard-new" && fail=1
test -e "$odir/src" || test -L "$odir/src" && fail=1

# Leading directories that -D created before the failure remain.
returns_ 1 ginstall -D -l hard src "$odir/hard-D/sub/dest" 2>/dev/null \
  || fail=1
test -d "$odir/hard-D/sub" || fail=1
test "$(ls -A "$odir/hard-D/sub")" = '' || fail=1


# ---- On another file system, mixed makes an absolute symbolic link.

ginstall -l mixed src "$odir/mixed-new" > out 2> err || fail=1
compare /dev/null out || fail=1
compare /dev/null err || fail=1
check_link "$odir/mixed-new" "$cwd/src" src || fail=1
compare src "$odir/mixed-new" || fail=1

# As with absolute, the link is to the canonical name of the source.
ginstall -l m ./alias "$odir/mixed-alias" || fail=1
check_link "$odir/mixed-alias" "$cwd/src" src || fail=1
ginstall -D --link=mixed -t "$odir/mixed-D/sub" src alias || fail=1
check_link "$odir/mixed-D/sub/src" "$cwd/src" src || fail=1
check_link "$odir/mixed-D/sub/alias" "$cwd/src" src || fail=1

# In the other direction too.
ginstall -l mixed "$odir/osrc" mixed-here || fail=1
check_link mixed-here "$ocanon/osrc" "$odir/osrc" || fail=1

# -v and --debug report the fallback and its reason, and what was
# then done.
ginstall -v -l mixed src "$odir/v-new" > out || fail=1
ginstall -v -l mixed src "$odir/v-new" >> out || fail=1
ginstall --debug -l mixed alias "$odir/v-new" >> out || fail=1
note="not creating hard link '$odir/v-new' =>"
cat <<EOF > exp || framework_failure_
$note 'src': $EXDEV; making a symbolic link
created symbolic link '$odir/v-new' -> '$cwd/src'
$note 'src': $EXDEV; making a symbolic link
kept existing symbolic link '$odir/v-new' -> '$cwd/src'
link type: mixed, source 'alias' resolves to '$cwd/src'
$note 'alias': $EXDEV; making a symbolic link
kept existing symbolic link '$odir/v-new' -> '$cwd/src'
EOF
compare exp out || fail=1


# ---- Existing destinations on another file system:
# hard fails and leaves them alone, mixed replaces just that entry.

mkdir "$odir/ex" || framework_failure_
echo sentinel > "$odir/ex/reg" || framework_failure_
echo referent > "$odir/ex/referent" || framework_failure_
ln -s referent "$odir/ex/sym" || framework_failure_
ln -s nowhere "$odir/ex/dang" || framework_failure_
listing=$(ls -A "$odir/ex") || framework_failure_
ids=$(stat -c %i "$odir"/ex/*) || framework_failure_

for dest in reg sym dang; do
  returns_ 1 ginstall -l hard -T src "$odir/ex/$dest" 2>err || fail=1
  grep "$EXDEV" err >/dev/null || { cat err; fail=1; }
done
returns_ 1 ginstall -l hard -t "$odir/ex" src other 2>/dev/null || fail=1
test "$(cat "$odir/ex/reg")" = sentinel || fail=1
test "$(readlink "$odir/ex/sym")" = referent || fail=1
test "$(readlink "$odir/ex/dang")" = nowhere || fail=1
test "$(stat -c %i "$odir"/ex/*)" = "$ids" || fail=1
test "$(ls -A "$odir/ex")" = "$listing" || fail=1

for dest in reg sym dang; do
  ginstall -l mixed -T src "$odir/ex/$dest" || fail=1
  check_link "$odir/ex/$dest" "$cwd/src" src || fail=1
done
test "$(cat "$odir/ex/referent")" = referent || fail=1
test "$(stat -c %h "$odir/ex/referent")" = 1 || fail=1
test "$(ls -A "$odir/ex")" = "$listing" || fail=1


# ---- Errors other than EXDEV do not cause a fallback.

if ! uid_is_privileged_; then
  # A directory that cannot be written to.
  mkdir ro || framework_failure_
  echo sentinel > ro/file || framework_failure_
  ro_id=$(id_of ro/file) || framework_failure_
  chmod a-w ro || framework_failure_
  for dest in ro/file ro/new; do
    returns_ 1 ginstall -v -l mixed src $dest > out 2> err || fail=1
    compare /dev/null out || fail=1
    grep "cannot create hard link.*$EACCES" err >/dev/null \
      || { cat err; fail=1; }
    grep -i 'symbolic' err && fail=1
  done
  test "$(cat ro/file)" = sentinel || fail=1
  test "$(id_of ro/file)" = "$ro_id" || fail=1
  test "$(ls -A ro)" = file || fail=1
  chmod u+w ro || framework_failure_

  # Likewise on the other file system, where the fallback is tried
  # but fails: the existing destination is still left alone.
  mkdir "$odir/ro" || framework_failure_
  echo sentinel > "$odir/ro/file" || framework_failure_
  ro_id=$(id_of "$odir/ro/file") || framework_failure_
  chmod a-w "$odir/ro" || framework_failure_
  for dest in file new; do
    returns_ 1 ginstall -l mixed src "$odir/ro/$dest" 2> err || fail=1
    grep "$EACCES" err >/dev/null || { cat err; fail=1; }
  done
  test "$(cat "$odir/ro/file")" = sentinel || fail=1
  test "$(id_of "$odir/ro/file")" = "$ro_id" || fail=1
  test "$(ls -A "$odir/ro")" = file || fail=1
  chmod u+w "$odir/ro" || framework_failure_

  # A file that the system does not let us make hard links to, even
  # though a symbolic link to it could be made.
  eperm_file=
  for f in /etc/passwd /etc/group /etc/hosts; do
    test -f "$f" && test "$(stat -c %d "$f")" = "$(stat -c %d .)" \
      && ! ln "$f" eperm-probe 2>err && grep "$EPERM" err >/dev/null \
      && { eperm_file=$f; break; }
    rm -f eperm-probe
  done
  if test -n "$eperm_file"; then
    echo sentinel > eperm-old || framework_failure_
    for dest in eperm-new eperm-old; do
      returns_ 1 ginstall -v -l mixed "$eperm_file" $dest > out 2> err \
        || fail=1
      compare /dev/null out || fail=1
      grep "cannot create hard link.*$EPERM" err >/dev/null \
        || { cat err; fail=1; }
    done
    test -e eperm-new || test -L eperm-new && fail=1
    test "$(cat eperm-old)" = sentinel || fail=1
  else
    echo "$0: no file that cannot be hard linked to; skipping that part" >&2
  fi
fi


# ---- The symbolic link types work across file systems.

ginstall -l symbolic ./alias "$odir/sym" || fail=1
check_link "$odir/sym" "$cwd/./alias" src || fail=1
ginstall -l absolute alias "$odir/abs" || fail=1
check_link "$odir/abs" "$cwd/src" src || fail=1

ginstall -l relative alias "$odir/rel" || fail=1
rel=$(realpath --relative-to="$ocanon" "$cwd/src") || framework_failure_
case $rel in ../*) ;; *) fail=1;; esac
check_link "$odir/rel" "$rel" src || fail=1
compare src "$odir/rel" || fail=1

ginstall -D -l relative "$odir/osrc" rel-here/sub/dest || fail=1
rel=$(realpath --relative-to="$cwd/rel-here/sub" "$ocanon/osrc") \
  || framework_failure_
check_link rel-here/sub/dest "$rel" "$odir/osrc" || fail=1

# Existing destinations there are replaced as usual.
echo old > "$odir/old-1" || framework_failure_
ln -s nowhere "$odir/old-2" || framework_failure_
ginstall -l relative src "$odir/old-1" || fail=1
ginstall -l symbolic -T src "$odir/old-2" || fail=1
check_link "$odir/old-1" "$(realpath --relative-to="$ocanon" "$cwd/src")" src \
  || fail=1
check_link "$odir/old-2" "$cwd/src" src || fail=1


# ---- Nothing above changed the sources, or left temporary files.

test "$(attrs_of src)" = "$src_attrs" || fail=1
test "$(cat "$odir/osrc")" = other-data || fail=1
test "$(find . "$odir" -name 'Cu*')" = '' || fail=1

Exit $fail
