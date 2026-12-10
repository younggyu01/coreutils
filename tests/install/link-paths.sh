#!/bin/sh
# Test the link contents that install --link=TYPE generates.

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

id_of() { stat -c %d:%i "$1"; }

# Check that the symbolic link $1 contains exactly $2,
# and leads to the same file as $3.
check_link()
{
  test -L "$1" || return 1
  test "$(readlink "$1" && echo .)" = "$(printf '%s\n.' "$2")" || return 1
  test "$(stat -L -c %d:%i "$1")" = "$(id_of "$3")" || return 1
}

mkdir -p tree/src/sub tree/bin/deep || framework_failure_
echo f-data > tree/src/sub/f || framework_failure_
f=tree/src/sub/f


# ---- A relative link is relative to the directory containing it.

ginstall -l relative $f tree/src/sub/same-dir || fail=1
check_link tree/src/sub/same-dir f $f || fail=1
ginstall -l relative $f tree/src/up-1 || fail=1
check_link tree/src/up-1 sub/f $f || fail=1
ginstall -l relative $f tree/up-2 || fail=1
check_link tree/up-2 src/sub/f $f || fail=1
ginstall -l relative $f tree/bin/cousin || fail=1
check_link tree/bin/cousin ../src/sub/f $f || fail=1
ginstall -l relative $f tree/bin/deep/cousin || fail=1
check_link tree/bin/deep/cousin ../../src/sub/f $f || fail=1
ginstall -l relative "$cwd/$f" "$cwd/tree/bin/abs-names" || fail=1
check_link tree/bin/abs-names ../src/sub/f $f || fail=1

# It does not depend on the current directory, or on how the
# source and destination are named.
(cd tree/bin && ginstall -l relative ../src/sub/f deep/from-bin) || fail=1
check_link tree/bin/deep/from-bin ../../src/sub/f $f || fail=1
ginstall -l relative tree/bin/../src/./sub//f tree/bin/deep/../dots || fail=1
check_link tree/bin/dots ../src/sub/f $f || fail=1

# Leading directories created by -D are taken into account.
ginstall -D -l relative $f tree/new1/new2/dest || fail=1
check_link tree/new1/new2/dest ../../src/sub/f $f || fail=1
ginstall -D -l relative -t tree/new3/new4 $f || fail=1
check_link tree/new3/new4/f ../../src/sub/f $f || fail=1
(cd tree/src && ginstall -D -l relative sub/f ../new5/dest) || fail=1
check_link tree/new5/dest ../src/sub/f $f || fail=1
ginstall -D -l relative "$cwd/$f" "$cwd/tree/new6/new7/dest" || fail=1
check_link tree/new6/new7/dest ../../src/sub/f $f || fail=1

# Symbolic links in the names are resolved, so that the link is
# relative to the directory that really contains it.
ln -s tree/bin/deep short || framework_failure_
ln -s tree/src src-alias || framework_failure_
ln -s sub/f tree/src/f-alias || framework_failure_
ginstall -l relative $f short/via-short || fail=1
check_link tree/bin/deep/via-short ../../src/sub/f $f || fail=1
ginstall -l relative -t short src-alias/f-alias || fail=1
check_link tree/bin/deep/f-alias ../../src/sub/f $f || fail=1
ginstall -l relative src-alias/sub/f short/../via-both || fail=1
check_link tree/bin/via-both ../src/sub/f $f || fail=1


# ---- An absolute link contains the canonical name of the source,
# whereas a symbolic link contains the name as given.

ginstall -l absolute tree/bin/../src/./sub//f tree/bin/abs-dots || fail=1
check_link tree/bin/abs-dots "$cwd/tree/src/sub/f" $f || fail=1
ginstall -l absolute src-alias/f-alias tree/bin/abs-alias || fail=1
check_link tree/bin/abs-alias "$cwd/tree/src/sub/f" $f || fail=1
ginstall -l absolute -t short src-alias/sub/f || fail=1
check_link tree/bin/deep/f "$cwd/tree/src/sub/f" $f || fail=1

ginstall -l symbolic tree/bin/../src/./sub//f tree/bin/sym-dots || fail=1
check_link tree/bin/sym-dots "$cwd/tree/bin/../src/./sub//f" $f || fail=1
ginstall -l symbolic src-alias/f-alias tree/bin/sym-alias || fail=1
check_link tree/bin/sym-alias "$cwd/src-alias/f-alias" $f || fail=1

ginstall -l hard src-alias/f-alias short/hard || fail=1
test "$(id_of tree/bin/deep/hard)" = "$(id_of $f)" || fail=1


# ---- Relative links survive moving the tree as a whole.
# Absolute ones do not, and hard links do not care.

mv tree moved || framework_failure_
f=moved/src/sub/f
for link in src/sub/same-dir src/up-1 up-2 bin/cousin bin/deep/cousin \
            bin/abs-names bin/deep/from-bin bin/dots new1/new2/dest \
            new3/new4/f new5/dest new6/new7/dest bin/deep/via-short \
            bin/deep/f-alias bin/via-both; do
  test -L moved/$link || fail=1
  compare $f moved/$link || fail=1
  test "$(stat -L -c %d:%i moved/$link)" = "$(id_of $f)" || fail=1
done
check_link moved/bin/deep/cousin ../../src/sub/f $f || fail=1
for link in bin/abs-dots bin/abs-alias bin/deep/f bin/sym-dots; do
  test -L moved/$link || fail=1
  test -e moved/$link && fail=1
done
test "$(id_of moved/bin/deep/hard)" = "$(id_of $f)" || fail=1


# ---- Unusual file names.

nl='
'
mkdir names || framework_failure_
for name in 'sp ace' ' lead-trail ' 'ünï-한글' "new${nl}line" "trail-nl${nl}" \
            '-dash' '--link=hard' 'quo"te'\''s' 'back\slash' '*' '~tilde'; do
  printf '%s\n' "$name" > "names/$name" || framework_failure_
done
n=0; for file in names/*; do n=$(($n + 1)); done
test $n = 11 || framework_failure_

for type in hard symbolic absolute relative mixed; do
  mkdir out-$type out-$type/t || framework_failure_
  for file in names/*; do
    name=${file#names/}
    ginstall -l $type "$file" "out-$type/$name" || fail=1
    ginstall -l $type -t out-$type/t "$file" || fail=1
    case $type in
      hard | mixed)
        test "$(id_of "out-$type/$name")" = "$(id_of "$file")" || fail=1
        test "$(id_of "out-$type/t/$name")" = "$(id_of "$file")" || fail=1;;
      relative)
        check_link "out-$type/$name" "../$file" "$file" || fail=1
        check_link "out-$type/t/$name" "../../$file" "$file" || fail=1;;
      *)
        check_link "out-$type/$name" "$cwd/$file" "$file" || fail=1
        check_link "out-$type/t/$name" "$cwd/$file" "$file" || fail=1;;
    esac
  done
  test "$(ls -A out-$type/t | wc -l)" = "$(ls -A names | wc -l)" || fail=1

  # Names with a leading '-' as operands proper.
  (cd names && ginstall -l $type -- -dash "../out-$type/-operand" \
     && ginstall --link=$type ./--link=hard ../out-$type/dot-slash \
     && ginstall -l $type -t "../out-$type" -- --link=hard) || fail=1
  compare names/-dash out-$type/-operand || fail=1
  compare names/--link=hard out-$type/dot-slash || fail=1
  compare names/--link=hard out-$type/--link=hard || fail=1
done
check_link out-symbolic/-operand "$cwd/names/-dash" names/-dash || fail=1
check_link out-symbolic/dot-slash "$cwd/names/./--link=hard" \
  names/--link=hard || fail=1
check_link out-relative/-operand ../names/-dash names/-dash || fail=1
check_link out-absolute/dot-slash "$cwd/names/--link=hard" \
  names/--link=hard || fail=1
check_link out-relative/--link=hard ../names/--link=hard \
  names/--link=hard || fail=1

# -v quotes such names so that the output is unambiguous.
ginstall -v -l relative "names/new${nl}line" v-nl > out || fail=1
printf '%s\n' \
  "created symbolic link 'v-nl' -> 'names/new'\$'\\n''line'" > exp \
  || framework_failure_
compare exp out || fail=1
check_link v-nl "names/new${nl}line" "names/new${nl}line" || fail=1


# ---- Relative names cannot be used once the current directory
# has been removed, but absolute names still can.

mkdir gone gone-out || framework_failure_
echo gone-data > gone-src || framework_failure_
echo sentinel > gone-out/sentinel || framework_failure_
(
  cd gone || exit 1
  # Some systems do not let the current directory be removed.
  rmdir ../gone 2>/dev/null || exit 0
  for type in hard symbolic absolute relative mixed; do
    returns_ 1 ginstall -l $type ../gone-src "$cwd/gone-out/rel-$type" \
      2>"$cwd/gone-err" || exit 1
    test -s "$cwd/gone-err" || exit 1
    returns_ 1 ginstall -l $type ../gone-src "$cwd/gone-out/sentinel" \
      2>/dev/null || exit 1
    returns_ 1 ginstall -l $type missing "$cwd/gone-out/rel-$type" \
      2>/dev/null || exit 1
    ginstall -l $type "$cwd/gone-src" "$cwd/gone-out/abs-$type" || exit 1
  done
) || fail=1
test "$(cat gone-out/sentinel)" = sentinel || fail=1
test -f gone-out/sentinel && test ! -L gone-out/sentinel || fail=1
if test -d gone; then
  echo "$0: cannot remove the current directory; skipping that part" >&2
  test "$(ls -A gone-out)" = sentinel || fail=1
else
  test "$(echo gone-out/rel-*)" = 'gone-out/rel-*' || fail=1
  for type in hard mixed; do
    test "$(id_of gone-out/abs-$type)" = "$(id_of gone-src)" || fail=1
  done
  check_link gone-out/abs-symbolic "$cwd/gone-src" gone-src || fail=1
  check_link gone-out/abs-absolute "$cwd/gone-src" gone-src || fail=1
  check_link gone-out/abs-relative ../gone-src gone-src || fail=1
fi


# ---- A relative name that would be too long is diagnosed, once.

# From a directory that is 1400 levels down, a relative name needs
# 1400 "../" components, which is more than PATH_MAX on many systems
# even though the name of the directory itself is not.
deep=; i=0
while test $i -lt 1400; do deep=${deep}d/; i=$(($i + 1)); done
echo deep-data > deep-src || framework_failure_
if mkdir -p "$deep" 2>/dev/null \
   && ginstall -l absolute deep-src "${deep}abs" 2>/dev/null; then
  check_link "${deep}abs" "$cwd/deep-src" deep-src || fail=1
  ginstall -l hard deep-src "${deep}hard" || fail=1
  if ginstall -l relative deep-src "${deep}rel" 2>err; then
    echo "$0: long relative names are possible; skipping that part" >&2
    compare deep-src "${deep}rel" || fail=1
  else
    grep 'cannot make a relative name' err >/dev/null || { cat err; fail=1; }
    test "$(wc -l < err)" = 1 || { cat err; fail=1; }
    test -e "${deep}rel" || test -L "${deep}rel" && fail=1
    # An existing destination is left alone.
    returns_ 1 ginstall -l relative deep-src "${deep}abs" 2>/dev/null || fail=1
    check_link "${deep}abs" "$cwd/deep-src" deep-src || fail=1
  fi
else
  echo "$0: cannot use a deep directory; skipping that part" >&2
fi


# ---- A link whose contents would be too long is not created.

# Create a directory whose name is longer than PATH_MAX.  Use 'cd -P'
# as some shells otherwise fail to enter it.
name=$(printf '%0250d' 0) || framework_failure_
cd_long()
{
  d=long; i=0
  while test $i -lt 20; do
    { test -d "$d" || mkdir "$d"; } && cd -P "$d" || return 1
    d=$name; i=$(($i + 1))
  done
}

if (cd_long && echo long-data > file); then
  echo sentinel > long-sentinel || framework_failure_
  # This applies to hard links too, as every link type needs
  # the canonical name of the source in order to check it.
  for type in symbolic absolute relative hard mixed; do
    (cd_long || exit 1
     returns_ 1 ginstall -l $type file "$cwd/long-new-$type" 2>"$cwd/err" \
       && returns_ 1 ginstall -l $type file "$cwd/long-sentinel" 2>/dev/null) \
      || fail=1
    grep 'File name too long' err >/dev/null || { cat err; fail=1; }
    test -e long-new-$type || test -L long-new-$type && fail=1
  done
  test "$(cat long-sentinel)" = sentinel || fail=1
  test -f long-sentinel && test ! -L long-sentinel || fail=1
else
  echo "$0: cannot create a deep directory; skipping that part" >&2
fi

Exit $fail
