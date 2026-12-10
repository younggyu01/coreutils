#!/bin/sh
# Test the basic operation of install --link=TYPE.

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

# Use a mode other than install's default of 755,
# so that any use of that default would be noticed.
echo source-data > src || framework_failure_
chmod 640 src || framework_failure_
touch -d '2001-02-03 04:05:06' src || framework_failure_
echo other-data > other || framework_failure_
mkdir sub || framework_failure_

id_of() { stat -c %d:%i "$1"; }
attrs_of() { stat -c '%a %u %g %Y %s' "$1" && cksum < "$1"; }
src_attrs=$(attrs_of src) || framework_failure_

# Check that the symbolic link $1 contains exactly $2,
# and leads to the same file as $3.
check_link()
{
  test -L "$1" || return 1
  test "$(readlink "$1")" = "$2" || return 1
  test "$(stat -L -c %d:%i "$1")" = "$(stat -L -c %d:%i "$3")" || return 1
}


# ---- Command line syntax.

# The TYPE argument is required and must match exactly: a full name or
# its single-letter alias, with no other abbreviation, no change of
# case, and no combination of letters.
for type in '' bogus HARD har hardx 'hard ' Symbolic rel hard,relative \
            H S A R M Mixed MIXED mix mixe mixedx sym symb abs ab re \
            hs sh rs sr hm mh hh ss 'h ' ' h' h, x l 1; do
  returns_ 1 ginstall -l "$type" src bad-type 2>err || fail=1
  grep 'invalid argument' err >/dev/null || { cat err; fail=1; }
  returns_ 1 ginstall --link="$type" src bad-type 2>/dev/null || fail=1
  test -e bad-type || test -L bad-type && fail=1
done
returns_ 1 ginstall src no-type -l 2>/dev/null || fail=1
returns_ 1 ginstall src no-type --link 2>/dev/null || fail=1
test -e no-type && fail=1

# Each type has a single-letter alias.
ginstall -l h src alias-h || fail=1
test "$(id_of alias-h)" = "$(id_of src)" && test ! -L alias-h || fail=1
ginstall -ls src alias-s || fail=1
check_link alias-s "$cwd/src" src || fail=1
ginstall --link=a ./src alias-a || fail=1
check_link alias-a "$cwd/src" src || fail=1
ginstall -l r src sub/alias-r || fail=1
check_link sub/alias-r ../src src || fail=1
ginstall --link m src alias-m || fail=1
test "$(id_of alias-m)" = "$(id_of src)" && test ! -L alias-m || fail=1

# The same type may be repeated, however it is spelled,
# but distinct types conflict.
ginstall -l hard --link=hard -lhard src rep-same || fail=1
test "$(id_of rep-same)" = "$(id_of src)" || fail=1
ginstall -l h --link=hard -lh src rep-same-h || fail=1
test "$(id_of rep-same-h)" = "$(id_of src)" || fail=1
ginstall --link=symbolic -l s src rep-same-s || fail=1
check_link rep-same-s "$cwd/src" src || fail=1
ginstall -l a -l absolute src rep-same-a || fail=1
check_link rep-same-a "$cwd/src" src || fail=1
ginstall -l relative -l r src rep-same-r || fail=1
check_link rep-same-r src src || fail=1
ginstall -l m --link=mixed -l m src rep-same-m || fail=1
test "$(id_of rep-same-m)" = "$(id_of src)" || fail=1
returns_ 1 ginstall -l hard --link=symbolic src rep-diff 2>err || fail=1
grep 'conflicting link types' err >/dev/null || { cat err; fail=1; }
returns_ 1 ginstall --link=relative -l absolute src rep-diff 2>/dev/null \
  || fail=1
for pair in 'h s' 's a' 'a r' 'r m' 'm h' 'hard m' 'mixed h' 'a mixed' \
            's h s'; do
  opts=
  for type in $pair; do opts="$opts -l $type"; done
  returns_ 1 ginstall $opts src rep-diff 2>err || fail=1
  grep 'conflicting link types' err >/dev/null || { cat err; fail=1; }
done
test -e rep-diff || test -L rep-diff && fail=1

# The usual getopt conventions apply.
ginstall --lin=hard src abbrev || fail=1
test "$(id_of abbrev)" = "$(id_of src)" || fail=1
ginstall -l symbolic -- src after-dashes || fail=1
check_link after-dashes "$cwd/src" src || fail=1
ginstall src -l relative operand-first || fail=1
check_link operand-first src src || fail=1

# --help describes the option, and --version still works.
ginstall --help > help || fail=1
grep -e '-l, --link=TYPE' help >/dev/null || fail=1
for type in hard symbolic absolute relative mixed; do
  grep "'$type'" help >/dev/null || fail=1
done
grep 'first letter' help >/dev/null || fail=1
ginstall --link=hard --version > /dev/null || fail=1


# ---- Each type creates the expected link, silently.

for type in hard symbolic absolute relative mixed; do
  ginstall --link=$type src new-$type > out 2> err || fail=1
  compare /dev/null out || fail=1
  compare /dev/null err || fail=1
  compare src new-$type || fail=1
done

# A hard link is the same file as the source.  On a single file
# system that is also what the mixed type makes.
for type in hard mixed; do
  test -f new-$type && test ! -L new-$type || fail=1
  test "$(id_of new-$type)" = "$(id_of src)" || fail=1
done

# The symbolic link types differ only in the link's contents.
check_link new-symbolic "$cwd/src" src || fail=1
check_link new-absolute "$cwd/src" src || fail=1
check_link new-relative src src || fail=1

# The standard file descriptors need not be open.
for type in hard symbolic absolute relative mixed; do
  ginstall -l $type src closed-in-$type <&- || fail=1
  ginstall -l $type src closed-out-$type >&- || fail=1
  ginstall -l $type src closed-all-$type <&- >&- 2>&- || fail=1
  for dest in closed-in-$type closed-out-$type closed-all-$type; do
    compare src $dest || fail=1
    test "$(stat -L -c %d:%i $dest)" = "$(id_of src)" || fail=1
  done
done
check_link closed-all-symbolic "$cwd/src" src || fail=1
check_link closed-all-relative src src || fail=1
test ! -L closed-all-hard && test ! -L closed-all-mixed || fail=1


# ---- Hard links.

# The link count increases by one per link, and nothing else changes.
nlink=$(stat -c %h src) || framework_failure_
ginstall -l hard src hard1 || fail=1
test "$(stat -c %h src)" = $(($nlink + 1)) || fail=1
ginstall -l hard src sub/hard2 || fail=1
test "$(stat -c %h src)" = $(($nlink + 2)) || fail=1
test "$(id_of sub/hard2)" = "$(id_of src)" || fail=1
test "$(attrs_of src)" = "$src_attrs" || fail=1

# A source that is a symbolic link is followed,
# so that the result is a hard link to the regular file.
ln -s src to-src || framework_failure_
ln -s to-src to-to-src || framework_failure_
ginstall -l hard to-to-src hard-follow || fail=1
test -f hard-follow && test ! -L hard-follow || fail=1
test "$(id_of hard-follow)" = "$(id_of src)" || fail=1
test "$(readlink to-to-src)" = to-src || fail=1

# An existing regular file is replaced, not written to.
echo old-data > old || framework_failure_
ln old old-keep || framework_failure_
ginstall -l hard src old || fail=1
test "$(id_of old)" = "$(id_of src)" || fail=1
test "$(cat old-keep)" = old-data || fail=1
test "$(stat -c %h old-keep)" = 1 || fail=1

# An existing symbolic link is replaced, and its referent is untouched.
ln -s other old-sym || framework_failure_
ginstall -l hard src old-sym || fail=1
test ! -L old-sym || fail=1
test "$(id_of old-sym)" = "$(id_of src)" || fail=1
test "$(cat other)" = other-data || fail=1
test "$(stat -c %h other)" = 1 || fail=1

# A distinct name that is already a hard link to the source is kept,
# and is not replaced with a symbolic link.
nlink=$(stat -c %h src) || framework_failure_
for type in hard mixed h m; do
  ginstall -l $type src hard1 > out 2> err || fail=1
  compare /dev/null out || fail=1
  compare /dev/null err || fail=1
done
for type in symbolic absolute relative; do
  returns_ 1 ginstall -l $type src hard1 2>err || fail=1
  grep 'hard link to source' err >/dev/null || { cat err; fail=1; }
done
test -f hard1 && test ! -L hard1 || fail=1
test "$(stat -c %h src)" = "$nlink" || fail=1
test "$(id_of hard1)" = "$(id_of src)" || fail=1

# The source itself is never a valid destination.
for dest in src ./src sub/../src "$cwd/src"; do
  returns_ 1 ginstall -l hard src "$dest" 2>err || fail=1
  grep 'are the same file' err >/dev/null || { cat err; fail=1; }
done
returns_ 1 ginstall -l hard -t . src 2>/dev/null || fail=1
returns_ 1 ginstall -l hard to-src src 2>/dev/null || fail=1
test "$(stat -c %h src)" = "$nlink" || fail=1
test "$(attrs_of src)" = "$src_attrs" || fail=1


# A source need not be readable, as it is not read.  Its mode is not
# changed, not even to the default mode of installed files.
echo locked-data > locked || framework_failure_
touch -d '2001-02-03 04:05:06' locked || framework_failure_
chmod 000 locked || framework_failure_
locked_attrs=$(stat -c '%a %u %g %Y %s' locked) || framework_failure_
for type in hard symbolic absolute relative mixed; do
  ginstall -l $type locked locked-$type > out 2> err || fail=1
  compare /dev/null out || fail=1
  compare /dev/null err || fail=1
  test "$(stat -c '%a %u %g %Y %s' locked)" = "$locked_attrs" || fail=1
done
for type in hard mixed; do
  test ! -L locked-$type || fail=1
  test "$(id_of locked-$type)" = "$(id_of locked)" || fail=1
done
check_link locked-symbolic "$cwd/locked" locked || fail=1
check_link locked-absolute "$cwd/locked" locked || fail=1
check_link locked-relative locked locked || fail=1
test "$(stat -c '%a %h' locked)" = '0 3' || fail=1
chmod 600 locked || framework_failure_
test "$(cat locked)" = locked-data || fail=1


# ---- Symbolic links to the source's name as given.

# A relative name is made absolute using the current directory,
# without otherwise changing it.
ginstall -l symbolic ./sub/../src sym-dots || fail=1
check_link sym-dots "$cwd/./sub/../src" src || fail=1
compare src sym-dots || fail=1
(cd sub && ginstall -l symbolic ../src ../sym-cd) || fail=1
check_link sym-cd "$cwd/sub/../src" src || fail=1
compare src sym-cd || fail=1

# The current directory's name is its physical name, whatever PWD says.
ln -s sub sub-alias || framework_failure_
(cd sub-alias && PWD=$cwd/sub-alias ginstall -l symbolic ../src ../sym-pwd) \
  || fail=1
check_link sym-pwd "$cwd/sub/../src" src || fail=1

# An absolute name is used as is.
ginstall -l symbolic "$cwd/sub/..//src" sym-abs || fail=1
check_link sym-abs "$cwd/sub/..//src" src || fail=1
compare src sym-abs || fail=1

# A source that is a symbolic link is not resolved, so that the new
# link follows it if it is later changed to point elsewhere.
ln -s src alias || framework_failure_
ginstall -l symbolic alias sym-alias || fail=1
check_link sym-alias "$cwd/alias" src || fail=1
compare src sym-alias || fail=1
ginstall -l absolute alias abs-alias || fail=1
check_link abs-alias "$cwd/src" src || fail=1
ln -nsf other alias || framework_failure_
compare other sym-alias || fail=1
compare src abs-alias || fail=1

# An existing destination is replaced, unless it is already that link.
echo old-data > old2 || framework_failure_
ln old2 old2-keep || framework_failure_
ginstall -l symbolic src old2 || fail=1
check_link old2 "$cwd/src" src || fail=1
test "$(cat old2-keep)" = old-data || fail=1
ln -s other old-sym2 || framework_failure_
ginstall -l relative src old-sym2 || fail=1
check_link old-sym2 src src || fail=1
test "$(cat other)" = other-data || fail=1
ino=$(stat -c %i old-sym2) || framework_failure_
ginstall -l relative src old-sym2 || fail=1
test "$(stat -c %i old-sym2)" = "$ino" || fail=1
check_link old-sym2 src src || fail=1


# ---- -v and --debug report what was done.

echo old-data > v-old || framework_failure_
ginstall -v -l hard src v-hard > out || fail=1
ginstall -v -l hard src v-hard >> out || fail=1
ginstall -v -l hard src v-old >> out || fail=1
ginstall -v -l relative src v-rel >> out || fail=1
ginstall -v -l relative src v-rel >> out || fail=1
ginstall -v -l absolute src v-rel >> out || fail=1
echo old-data > v-old-m || framework_failure_
ginstall -v -l mixed src v-mixed >> out || fail=1
ginstall -v -l m src v-mixed >> out || fail=1
ginstall -v -l mixed src v-old-m >> out || fail=1
cat <<EOF > exp || framework_failure_
created hard link 'v-hard' => 'src'
kept existing hard link 'v-hard' => 'src'
replaced 'v-old' with hard link to 'src'
created symbolic link 'v-rel' -> 'src'
kept existing symbolic link 'v-rel' -> 'src'
replaced 'v-rel' with symbolic link to '$cwd/src'
created hard link 'v-mixed' => 'src'
kept existing hard link 'v-mixed' => 'src'
replaced 'v-old-m' with hard link to 'src'
EOF
compare exp out || fail=1
check_link v-rel "$cwd/src" src || fail=1

ginstall --debug --link=relative to-src sub/dbg > out || fail=1
cat <<EOF > exp || framework_failure_
link type: relative, source 'to-src' resolves to '$cwd/src'
created symbolic link 'sub/dbg' -> '../src'
EOF
compare exp out || fail=1
check_link sub/dbg ../src src || fail=1

# The type is reported by its full name, even if an alias was given.
ginstall --debug -l m to-src sub/dbg-m > out || fail=1
cat <<EOF > exp || framework_failure_
link type: mixed, source 'to-src' resolves to '$cwd/src'
created hard link 'sub/dbg-m' => 'to-src'
EOF
compare exp out || fail=1
test "$(id_of sub/dbg-m)" = "$(id_of src)" || fail=1

# Nothing above changed the source.
test "$(attrs_of src)" = "$src_attrs" || fail=1

Exit $fail
