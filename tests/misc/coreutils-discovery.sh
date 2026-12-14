#!/bin/sh
# Verify the --list, --count, --search and --info options
# of the coreutils multi-call binary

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

. "${srcdir=.}/tests/init.sh"; path_prepend_ ./src
print_ver_ coreutils

cp -s "$(cmd_exe coreutils)" blah || skip_ 'multicall binary is disabled'

# The programs built into this binary, taken from the generated header
# rather than from the binary itself.
sed -n 's/^SINGLE_BINARY_PROGRAM("\(.*\)", [a-z_0-9]*)$/\1/p' \
  "$abs_top_builddir/src/coreutils.h" > names || framework_failure_
test -s names || framework_failure_
LC_ALL=C sort names > exp-sorted || framework_failure_

# --list prints exactly the built-in programs, one per line.
coreutils --list > list 2>err || fail=1
compare /dev/null err || fail=1
LC_ALL=C sort list > list-sorted || framework_failure_
compare exp-sorted list-sorted || fail=1

# --count agrees with both the header and --list.
echo $(wc -l < names) > exp || framework_failure_
coreutils --count > out 2>err || fail=1
compare exp out || fail=1
compare /dev/null err || fail=1
echo $(wc -l < list) > exp || framework_failure_
compare exp out || fail=1

# Repeating --count is allowed, as repeating --list is.
coreutils --count --count > out2 || fail=1
compare out out2 || fail=1

# Every listed program is found by --search and --info,
# and the 'install' entry is selectable by that name.
while IFS= read -r name; do
  printf '%s: available\n' "$name" > exp || framework_failure_
  coreutils --search="$name" > out 2>err || fail=1
  compare exp out || fail=1
  compare /dev/null err || fail=1
  printf 'Program: %s\nStatus: available\n' "$name" > exp ||
    framework_failure_
  coreutils --info="$name" > out 2>err || fail=1
  compare exp out || fail=1
  compare /dev/null err || fail=1
done < names

if grep '^install$' names > /dev/null; then
  echo 'install: available' > exp || framework_failure_
  coreutils --search install > out || fail=1
  compare exp out || fail=1
  coreutils install --version > exp || fail=1
  coreutils --coreutils-prog=install --version > out || fail=1
  compare exp out || fail=1
fi

# Names are matched exactly: no prefixes, no case folding, no aliases.
# Not finding a name is reported on stdout with exit status 1.
for name in no-such-program INSTALL inst ginstall 'a b' ''; do
  case $name in
    no-such-program|INSTALL|inst|ginstall) q=$name ;;
    *) q="'$name'" ;;
  esac
  printf '%s: not available\n' "$q" > exp || framework_failure_
  returns_ 1 coreutils --search="$name" > out 2>err || fail=1
  compare exp out || fail=1
  compare /dev/null err || fail=1
  printf 'Program not found: %s\n' "$q" > exp || framework_failure_
  returns_ 1 coreutils --info="$name" > out 2>err || fail=1
  compare exp out || fail=1
  compare /dev/null err || fail=1
done

# The internal name 'ginstall' still selects install, as before.
if grep '^install$' names > /dev/null; then
  coreutils ginstall --version > /dev/null || fail=1
fi

# Missing option arguments and unknown options are usage errors.
for opt in search info; do
  cat <<EOF > exp || framework_failure_
coreutils: option '--$opt' requires an argument
Try 'coreutils --help' for more information.
EOF
  returns_ 1 coreutils --$opt > out 2>err || fail=1
  compare /dev/null out || fail=1
  compare exp err || fail=1
done
returns_ 1 coreutils --no-such-option > out 2>err || fail=1
compare /dev/null out || fail=1
grep "unrecognized option '--no-such-option'" err > /dev/null || fail=1

# Only one query may be given.
cat <<EOF > exp || framework_failure_
coreutils: only one of --list, --count, --search or --info may be specified
Try 'coreutils --help' for more information.
EOF
for args in '--list --count' '--count --list' '--count --search=true' \
            '--search=true --info=true' '--search=true --search=true' \
            '--info=true --list'; do
  returns_ 1 coreutils $args > out 2>err || fail=1
  compare /dev/null out || fail=1
  compare exp err || fail=1
done

# The new queries take no operands.
for args in '--count x' '--search=true x' '--info=true x' '--count -- x'; do
  cat <<EOF > exp || framework_failure_
coreutils: extra operand 'x'
Try 'coreutils --help' for more information.
EOF
  returns_ 1 coreutils $args > out 2>err || fail=1
  compare /dev/null out || fail=1
  compare exp err || fail=1
done

# Long option abbreviations work as for other programs.
coreutils --cou > out || fail=1
echo $(wc -l < names) > exp || framework_failure_
compare exp out || fail=1

# --help documents the options.
coreutils --help > out || fail=1
for opt in --list --count --search=NAME --info=NAME; do
  grep -e " $opt\$" out > /dev/null || { echo "no $opt in --help"; fail=1; }
done
coreutils --version > /dev/null || fail=1

# The options belong to the dispatcher only: a link named after
# a built-in passes them to that program, and other names are rejected.
if grep '^true$' names > /dev/null; then
  ln -s blah true || framework_failure_
  ./true --count > out 2>err || fail=1
  compare /dev/null out || fail=1
  compare /dev/null err || fail=1
fi
echo "coreutils: unknown program 'blah'" > exp || framework_failure_
returns_ 1 ./blah --count > out 2>err || fail=1
compare /dev/null out || fail=1
compare exp err || fail=1
ln -s blah "gcoreutils$EXEEXT" || framework_failure_
"./gcoreutils$EXEEXT" --count > out || fail=1
echo $(wc -l < names) > exp || framework_failure_
compare exp out || fail=1

# Write errors are diagnosed.
if test -w /dev/full && test -c /dev/full; then
  returns_ 1 coreutils --count > /dev/full 2>/dev/null || fail=1
  returns_ 1 coreutils --search=true > /dev/full 2>/dev/null || fail=1
fi

Exit $fail
