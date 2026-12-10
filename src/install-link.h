/* install-link.h -- install files by linking, for 'install --link=TYPE'
   Copyright (C) 2026 Free Software Foundation, Inc.

   This program is free software: you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation, either version 3 of the License, or
   (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program.  If not, see <https://www.gnu.org/licenses/>.  */

#ifndef INSTALL_LINK_H
# define INSTALL_LINK_H

/* How 'install' creates each destination.  LINK_NONE means copying,
   i.e., --link was not specified.  */
enum link_type
{
  LINK_NONE,
  LINK_HARD,            /* hard link to the file SOURCE resolves to */
  LINK_SYMBOLIC,        /* symlink to SOURCE as given, made absolute */
  LINK_ABSOLUTE,        /* symlink to SOURCE's canonical absolute name */
  LINK_RELATIVE,        /* symlink to SOURCE's canonical name, relative
                           to the directory containing the link */
  LINK_MIXED            /* like LINK_HARD, but like LINK_ABSOLUTE if
                           SOURCE is on another file system */
};

/* Options for a link installation.  */
struct link_options
{
  enum link_type type;
  bool verbose;         /* Report each action taken.  */
  bool debug;           /* Also explain how names were resolved.  */
};

/* Return the link type named by ARG, or LINK_NONE if ARG is not
   exactly the name of a link type or its single-letter alias.  */
extern enum link_type
link_type_from_arg (char const *arg)
  _GL_ATTRIBUTE_PURE _GL_ATTRIBUTE_NONNULL ();

/* Examine, without modifying any file, the installation of the
   N_SOURCES operands SOURCE by linking.  If TARGET_DIRECTORY is
   nonnull each destination is the source's last component in that
   directory, which is open as TARGET_DIRFD if that is valid;
   otherwise N_SOURCES is 1 and the destination is DEST.

   Diagnose each operand that cannot be installed and move the others
   to the front of SOURCE, keeping their order.  Return the number of
   operands that can be installed, or -1 (after a diagnostic) if the
   operands conflict with each other so that nothing should be done.  */
extern int
install_link_preflight (struct link_options const *o,
                        int n_sources, char **source,
                        char const *target_directory, int target_dirfd,
                        char const *dest)
  _GL_ATTRIBUTE_NONNULL ((1, 3));

/* Install FROM as TO, aka TO_DIRFD+TO_RELNAME, by making TO a link of
   type O->type.  FROM must resolve to a regular file.  Replace TO
   atomically if it is an existing regular file or symbolic link that
   FROM does not depend on.  Change no attributes of any file.
   With LINK_MIXED, make a symbolic link only if making the hard link
   fails because FROM and TO are on different file systems.
   Return true if TO is now the requested link, false (after a
   diagnostic) otherwise.  */
extern bool
install_link_one (struct link_options const *o,
                  char const *from, char const *to,
                  int to_dirfd, char const *to_relname)
  _GL_ATTRIBUTE_NONNULL ();

#endif
