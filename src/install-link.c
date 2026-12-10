/* install-link.c -- install files by linking, for 'install --link=TYPE'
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

/* The policy implemented here is deliberately conservative, as a link
   shares its source rather than copying it:

   - A source must resolve to a regular file, and no attribute of any
     file is changed.
   - An existing destination is replaced only if it is a regular file
     or a symbolic link, and only by the rename-based helpers of
     force-link.c, so that a failure leaves it intact.
   - A destination is never replaced if it is the source, or if it is
     a symbolic link that the source's name is resolved through, as
     that would lose the source.
   - The mixed type falls back from a hard link to a symbolic link
     only for EXDEV, never for any other error, and never to a copy.  */

#include <config.h>
#include <stdio.h>
#include <sys/types.h>

#include "system.h"
#include "install-link.h"

#include "areadlink.h"
#include "assure.h"
#include "canonicalize.h"
#include "fcntl--.h"
#include "filenamecat.h"
#include "force-link.h"
#include "relpath.h"
#include "targetdir.h"
#include "xgetcwd.h"

/* The names of the link types, as accepted on the command line.
   Each type's full name precedes its single-letter alias.  */
static struct
{
  char const *name;
  enum link_type type;
} const link_type_table[] =
{
  {"hard", LINK_HARD},
  {"symbolic", LINK_SYMBOLIC},
  {"absolute", LINK_ABSOLUTE},
  {"relative", LINK_RELATIVE},
  {"mixed", LINK_MIXED},
  {"h", LINK_HARD},
  {"s", LINK_SYMBOLIC},
  {"a", LINK_ABSOLUTE},
  {"r", LINK_RELATIVE},
  {"m", LINK_MIXED}
};

enum link_type
link_type_from_arg (char const *arg)
{
  /* Unlike argmatch, require an exact match: abbreviations other
     than the listed aliases are rejected, and letters are not
     combined as they are in some other implementations.  */
  for (idx_t i = 0; i < countof (link_type_table); i++)
    if (streq (arg, link_type_table[i].name))
      return link_type_table[i].type;
  return LINK_NONE;
}

static char const *
link_type_name (enum link_type type)
{
  for (idx_t i = 0; i < countof (link_type_table); i++)
    if (link_type_table[i].type == type)
      return link_type_table[i].name;
  unreachable ();
}

/* An upper bound on the symbolic links traversed when resolving one
   source.  It need not match the kernel's limit, as it only guards
   against file systems that change under us.  */
enum { LINK_HOPS_MAX = 100 };

/* What is known about a source operand.  */
struct link_source
{
  struct stat st;       /* Status of the file the operand resolves to.  */
  char *canon;          /* That file's canonical absolute name.  */
  char **via;           /* Canonical names of the symbolic links that
                           are traversed when resolving the operand.  */
  idx_t n_via;
  idx_t n_via_alloc;
};

/* What is known about a destination.  */
struct link_dest
{
  int dirfd;            /* The directory containing the destination,
                           or -1 if that directory does not exist.  */
  bool dirfd_owned;     /* Whether to close DIRFD when done.  */
  char const *base;     /* The destination's name relative to DIRFD.  */
  char *dir;            /* The directory's name, as derived from the
                           destination's name.  */
  char *canon_dir;      /* The directory's canonical absolute name,
                           or NULL if not yet needed.  */
  char *entry;          /* The canonical absolute name of the
                           destination's directory entry, or NULL if
                           not yet needed.  */
  bool exists;          /* Whether the directory entry exists.  */
  struct stat st;       /* If EXISTS, its status, not following a
                           symbolic link.  */
};

enum link_action
{
  LINK_FAIL,            /* Diagnosed; do nothing.  */
  LINK_CREATE,          /* The destination does not exist.  */
  LINK_REPLACE,         /* Replace the existing destination.  */
  LINK_KEEP             /* The destination is already as requested.  */
};

/* Return the working directory at the time of the first call, or NULL
   with errno set.  This must first be called before any directory is
   created, as creating ancestors can change the working directory.  */
static char const *
initial_cwd (void)
{
  static char *cwd;
  if (! cwd)
    cwd = xgetcwd ();
  return cwd;
}

static void
source_free (struct link_source *s)
{
  free (s->canon);
  for (idx_t i = 0; i < s->n_via; i++)
    free (s->via[i]);
  free (s->via);
}

/* Record in S the canonical name of each symbolic link traversed when
   resolving NAME, whether in a directory component or at the end.
   Return true if successful, false with errno set otherwise.

   The kernel and canonicalize_filename_mode do the actual resolution:
   this merely looks at each successively longer prefix of NAME and,
   on finding a symbolic link, substitutes its contents and goes on.  */
static bool
source_collect_links (char const *name, struct link_source *s)
{
  char *file = xstrdup (name);
  idx_t done = 0;       /* Prefix of FILE known to be free of links.  */
  int hops = 0;
  bool ok = true;

  while (ok)
    {
      char *end = file + done;
      while (*end == '/')
        end++;
      if (! *end)
        break;
      while (*end && *end != '/')
        end++;
      char saved = *end;
      *end = '\0';

      struct stat st;
      if (lstat (file, &st) != 0)
        ok = false;
      else if (! S_ISLNK (st.st_mode))
        {
          *end = saved;
          done = end - file;
        }
      else if (LINK_HOPS_MAX <= hops++)
        {
          errno = ELOOP;
          ok = false;
        }
      else
        {
          char *dir = dir_name (file);
          char *canon_dir = canonicalize_filename_mode (dir, CAN_EXISTING);
          char *contents = canon_dir ? areadlink (file) : NULL;
          if (! contents)
            ok = false;
          else
            {
              if (s->n_via == s->n_via_alloc)
                s->via = xpalloc (s->via, &s->n_via_alloc, 1, -1,
                                  sizeof *s->via);
              s->via[s->n_via++] = file_name_concat (canon_dir,
                                                     last_component (file),
                                                     NULL);

              /* Replace the link's name with its contents, and
                 continue with the result's first unexamined part.  */
              *end = saved;
              bool absolute = IS_ABSOLUTE_FILE_NAME (contents);
              idx_t dirlen = absolute ? 0 : strlen (dir) + 1;
              char *resolved = xmalloc (dirlen + strlen (contents)
                                        + strlen (end) + 1);
              char *p = resolved;
              if (! absolute)
                {
                  p = stpcpy (p, dir);
                  *p++ = '/';
                }
              strcpy (stpcpy (p, contents), end);
              free (file);
              file = resolved;
              done = dirlen;
            }
          int saved_errno = errno;
          free (contents);
          free (canon_dir);
          free (dir);
          errno = saved_errno;
        }
    }

  int saved_errno = errno;
  free (file);
  errno = saved_errno;
  return ok;
}

/* Examine the source operand FROM, setting *S.  Return true if FROM
   can be linked to.  Otherwise diagnose the problem and return false.
   Either way, the caller should eventually call source_free (S).  */
static bool
source_examine (char const *from, struct link_source *s)
{
  s->canon = NULL;
  s->via = NULL;
  s->n_via = s->n_via_alloc = 0;

  if (stat (from, &s->st) != 0)
    {
      error (0, errno, _("cannot stat %s"), quoteaf (from));
      return false;
    }
  if (! S_ISREG (s->st.st_mode))
    {
      error (0, 0, _("cannot link to %s: not a regular file"),
             quoteaf (from));
      return false;
    }

  s->canon = canonicalize_filename_mode (from, CAN_EXISTING);
  if (! (s->canon && source_collect_links (from, s)))
    {
      error (0, errno, _("cannot resolve %s"), quoteaf (from));
      return false;
    }

  /* The identity checks below rely on the canonical name denoting
     the file that was examined.  */
  struct stat canon_st;
  if (stat (s->canon, &canon_st) != 0)
    {
      error (0, errno, _("cannot stat %s"), quoteaf (s->canon));
      return false;
    }
  if (! psame_inode (&canon_st, &s->st))
    {
      error (0, 0, _("%s: file changed while resolving its name"),
             quotef (from));
      return false;
    }

  return true;
}

/* Return true if the directory entry with canonical name ENTRY is
   a symbolic link that S's operand is resolved through.  */
static bool
source_uses_link (struct link_source const *s, char const *entry)
{
  for (idx_t i = 0; i < s->n_via; i++)
    if (streq (s->via[i], entry))
      return true;
  return false;
}

static void
dest_free (struct link_dest *d)
{
  if (d->dirfd_owned)
    close (d->dirfd);
  free (d->dir);
  free (d->canon_dir);
  free (d->entry);
}

/* Examine the destination TO, aka TO_DIRFD+TO_RELNAME, setting *D.
   Return true if successful.  Otherwise diagnose the problem and
   return false.  A destination that does not exist is not an error.
   If MISSING_DIR_OK, it is not an error for its directory to not exist
   either; D->dirfd is then negative.  Either way, the caller should
   eventually call dest_free (D).  */
static bool
dest_examine (char const *to, int to_dirfd, char const *to_relname,
              bool missing_dir_ok, struct link_dest *d)
{
  d->dirfd = to_dirfd;
  d->dirfd_owned = false;
  d->base = to_relname;
  d->dir = dir_name (to);
  d->canon_dir = NULL;
  d->entry = NULL;
  d->exists = false;

  if (to_dirfd == AT_FDCWD)
    {
      /* Operate relative to the directory that actually contains the
         destination, so that the entry that is examined is the entry
         that is later replaced.  */
      d->base = last_component (to);
      d->dirfd = open (d->dir, O_PATHSEARCH | O_DIRECTORY);
      if (d->dirfd < 0)
        {
          if (missing_dir_ok && errno == ENOENT)
            return true;
          error (0, errno, _("cannot open directory %s"), quoteaf (d->dir));
          return false;
        }
      d->dirfd_owned = true;
    }

  if (! *d->base && *to)
    {
      /* TO is a root directory.  */
      error (0, 0, _("cannot overwrite directory %s"), quoteaf (to));
      return false;
    }

  if (fstatat (d->dirfd, d->base, &d->st, AT_SYMLINK_NOFOLLOW) == 0)
    d->exists = true;
  else if (errno != ENOENT)
    {
      error (0, errno, _("failed to access %s"), quoteaf (to));
      return false;
    }

  return true;
}

/* Set D->canon_dir to the canonical name of the directory containing
   the destination, checking that it names the directory that is open.
   Return true if successful.  Otherwise diagnose the problem and
   return false.  */
static bool
dest_canonicalize_dir (struct link_dest *d)
{
  if (d->canon_dir)
    return true;

  char *canon_dir = canonicalize_filename_mode (d->dir, CAN_EXISTING);
  if (! canon_dir)
    {
      error (0, errno, _("cannot resolve %s"), quoteaf (d->dir));
      return false;
    }

  struct stat name_st;
  struct stat fd_st;
  if (! (stat (canon_dir, &name_st) == 0 && fstat (d->dirfd, &fd_st) == 0
         && psame_inode (&name_st, &fd_st)))
    {
      error (0, 0, _("%s: directory changed while resolving its name"),
             quotef (d->dir));
      free (canon_dir);
      return false;
    }

  d->canon_dir = canon_dir;
  return true;
}

/* Decide how to install source FROM, described by S, as destination
   TO, described by D, according to O.  Diagnose any reason not to,
   and then return LINK_FAIL.  This sets D->entry if TO exists and
   may be replaced.  For symbolic link types LINK_KEEP is not decided
   here, as that depends on the link contents.  */
static enum link_action
link_check (struct link_options const *o, char const *from, char const *to,
            struct link_source const *s, struct link_dest *d)
{
  if (! d->exists)
    return LINK_CREATE;

  if (S_ISDIR (d->st.st_mode))
    {
      error (0, 0, _("cannot overwrite directory %s"), quoteaf (to));
      return LINK_FAIL;
    }
  if (! (S_ISREG (d->st.st_mode) || S_ISLNK (d->st.st_mode)))
    {
      error (0, 0,
             _("cannot replace %s: not a regular file or symbolic link"),
             quoteaf (to));
      return LINK_FAIL;
    }

  if (! dest_canonicalize_dir (d))
    return LINK_FAIL;
  d->entry = file_name_concat (d->canon_dir, d->base, NULL);

  if (streq (d->entry, s->canon))
    {
      error (0, 0, _("%s and %s are the same file"),
             quoteaf_n (0, from), quoteaf_n (1, to));
      return LINK_FAIL;
    }
  if (source_uses_link (s, d->entry))
    {
      error (0, 0, _("cannot replace %s: source %s depends on it"),
             quoteaf_n (0, to), quoteaf_n (1, from));
      return LINK_FAIL;
    }

  if (S_ISREG (d->st.st_mode) && psame_inode (&d->st, &s->st))
    {
      /* TO is another hard link to the source.  That is what a hard
         link installation wants, and with the mixed type it shows
         that no symbolic link is needed.  Do not replace it with a
         symbolic link though, as TO might be the name the user
         thinks of as the source's home.  */
      if (o->type == LINK_HARD || o->type == LINK_MIXED)
        return LINK_KEEP;
      error (0, 0,
             _("cannot replace %s with a symbolic link:"
               " it is a hard link to source %s"),
             quoteaf_n (0, to), quoteaf_n (1, from));
      return LINK_FAIL;
    }

  return LINK_REPLACE;
}

/* Return the contents for a symbolic link of type TYPE to the
   source FROM, described by S, where the link is to be in the
   directory described by D.  The result is malloced.  Return NULL
   after a diagnostic if the contents cannot be determined.  */
static char *
link_contents (enum link_type type, char const *from,
               struct link_source const *s, struct link_dest *d)
{
  char *contents = NULL;

  switch (type)
    {
    case LINK_SYMBOLIC:
      /* Keep the name the user gave, without resolving symbolic links
         or even ".." components, merely making it absolute.  */
      if (IS_ABSOLUTE_FILE_NAME (from))
        contents = xstrdup (from);
      else
        {
          char const *cwd = initial_cwd ();
          if (! cwd)
            {
              error (0, errno, _("cannot get current directory"));
              return NULL;
            }
          contents = file_name_concat (cwd, from, NULL);
        }
      break;

    case LINK_ABSOLUTE:
      contents = xstrdup (s->canon);
      break;

    case LINK_RELATIVE:
      if (! dest_canonicalize_dir (d))
        return NULL;
      {
        /* The result is longest if each byte of the directory's name
           is replaced with "../".  Make room for that, so that
           relpath cannot run out of space and then issue a
           diagnostic of its own, which would name no file.  */
        idx_t size;
        if (ckd_mul (&size, strlen (d->canon_dir), 3)
            || ckd_add (&size, size, strlen (s->canon) + 3))
          xalloc_die ();
        contents = ximalloc (size);

        /* Unlike ln --relative, do not fall back on an absolute name.  */
        bool ok = (relpath (s->canon, d->canon_dir, contents, size)
                   && ! IS_ABSOLUTE_FILE_NAME (contents));
        int err = ok && PATH_MAX <= strlen (contents) ? ENAMETOOLONG : 0;
        if (! ok || err)
          {
            error (0, err, _("cannot make a relative name for %s from %s"),
                   quoteaf_n (0, s->canon), quoteaf_n (1, d->canon_dir));
            free (contents);
            return NULL;
          }
      }
      break;

    case LINK_NONE: case LINK_HARD: case LINK_MIXED: default:
      unreachable ();
    }

  /* Do not create a link that would not lead to the source, e.g.,
     because a directory was renamed in the meantime.  A relative
     name is interpreted relative to the link's directory.  */
  struct stat st;
  if (! (fstatat (d->dirfd, contents, &st, 0) == 0
         && psame_inode (&st, &s->st)))
    {
      error (0, 0, _("cannot link to %s: the name %s does not lead to it"),
             quoteaf_n (0, from), quoteaf_n (1, contents));
      free (contents);
      return NULL;
    }

  return contents;
}

/* An element of a sorted table of file names.  */
struct name_index
{
  char const *name;
  int index;            /* The operand the name belongs to.  */
};

static int
name_index_compare (void const *a, void const *b)
{
  struct name_index const *na = a;
  struct name_index const *nb = b;
  int diff = strcmp (na->name, nb->name);
  return diff ? diff : _GL_CMP (na->index, nb->index);
}

/* Return true, after a diagnostic, if two of the N_SOURCES operands
   SOURCE would be installed under the same name in DIR.  */
static bool
duplicate_destinations (int n_sources, char **source, char const *dir)
{
  struct name_index *base = xnmalloc (n_sources, sizeof *base);
  for (int i = 0; i < n_sources; i++)
    {
      base[i].name = last_component (source[i]);
      base[i].index = i;
    }
  qsort (base, n_sources, sizeof *base, name_index_compare);

  bool duplicate = false;
  for (int i = 1; i < n_sources && !duplicate; i++)
    if (streq (base[i - 1].name, base[i].name))
      {
        error (0, 0,
               _("cannot install both %s and %s into %s:"
                 " destination names conflict"),
               quoteaf_n (0, source[base[i - 1].index]),
               quoteaf_n (1, source[base[i].index]),
               quoteaf_n (2, dir));
        duplicate = true;
      }

  free (base);
  return duplicate;
}

int
install_link_preflight (struct link_options const *o,
                        int n_sources, char **source,
                        char const *target_directory, int target_dirfd,
                        char const *dest)
{
  affirm (0 < n_sources);

  /* Fail now, rather than after directories are created, if the
     working directory is needed but cannot be determined.  */
  if (o->type == LINK_SYMBOLIC)
    for (int i = 0; i < n_sources; i++)
      if (! IS_ABSOLUTE_FILE_NAME (source[i]) && ! initial_cwd ())
        {
          error (0, errno, _("cannot get current directory"));
          return -1;
        }

  if (target_directory
      && duplicate_destinations (n_sources, source, target_directory))
    return -1;

  int to_dirfd = (target_directory && target_dirfd_valid (target_dirfd)
                  ? target_dirfd : AT_FDCWD);

  struct link_source *src = xnmalloc (n_sources, sizeof *src);
  char **to = xnmalloc (n_sources, sizeof *to);
  char **entry = xnmalloc (n_sources, sizeof *entry);
  bool *ok = xnmalloc (n_sources, sizeof *ok);
  idx_t n_names = 0;

  /* Check each operand on its own.  */
  for (int i = 0; i < n_sources; i++)
    {
      char *relname;
      if (target_directory)
        to[i] = file_name_concat (target_directory,
                                  last_component (source[i]), &relname);
      else
        to[i] = relname = xstrdup (dest);
      entry[i] = NULL;

      ok[i] = source_examine (source[i], &src[i]);
      if (ok[i])
        {
          struct link_dest d;
          ok[i] = (dest_examine (to[i], to_dirfd,
                                 to_dirfd == AT_FDCWD ? to[i] : relname,
                                 true, &d)
                   && link_check (o, source[i], to[i], &src[i], &d)
                      != LINK_FAIL);
          if (ok[i] && d.entry)
            entry[i] = xstrdup (d.entry);
          dest_free (&d);
        }
      if (ok[i])
        n_names += 1 + src[i].n_via;
    }

  /* Check that no existing destination is another operand's source,
     or a symbolic link that another operand is resolved through, as
     replacing it would change or lose that other source.  */
  bool conflict = false;
  if (1 < n_sources)
    {
      struct name_index *name = xnmalloc (n_names + 1, sizeof *name);
      idx_t n = 0;
      for (int i = 0; i < n_sources; i++)
        if (ok[i])
          {
            name[n++] = (struct name_index) { src[i].canon, i };
            for (idx_t j = 0; j < src[i].n_via; j++)
              name[n++] = (struct name_index) { src[i].via[j], i };
          }
      qsort (name, n, sizeof *name, name_index_compare);

      for (int i = 0; i < n_sources && !conflict; i++)
        if (ok[i] && entry[i])
          {
            /* Find the first name not less than ENTRY[I].  As
               link_check succeeded, a match is not operand I's.  */
            idx_t lo = 0;
            idx_t hi = n;
            while (lo < hi)
              {
                idx_t mid = lo + (hi - lo) / 2;
                if (strcmp (name[mid].name, entry[i]) < 0)
                  lo = mid + 1;
                else
                  hi = mid;
              }
            if (lo < n && streq (name[lo].name, entry[i]))
              {
                error (0, 0, _("cannot replace %s: source %s depends on it"),
                       quoteaf_n (0, to[i]),
                       quoteaf_n (1, source[name[lo].index]));
                conflict = true;
              }
          }
      free (name);
    }

  /* Move the installable operands to the front.  */
  int n_ok = 0;
  for (int i = 0; i < n_sources; i++)
    {
      if (ok[i])
        source[n_ok++] = source[i];
      source_free (&src[i]);
      free (to[i]);
      free (entry[i]);
    }
  free (src);
  free (to);
  free (entry);
  free (ok);

  return conflict ? -1 : n_ok;
}

bool
install_link_one (struct link_options const *o,
                  char const *from, char const *to,
                  int to_dirfd, char const *to_relname)
{
  /* The type of symbolic link to make, or LINK_NONE to make a hard
     link.  The mixed type starts out as the latter.  */
  enum link_type symlink_type = (o->type == LINK_HARD || o->type == LINK_MIXED
                                 ? LINK_NONE : o->type);
  bool ok = false;
  bool replace;
  char *contents = NULL;
  enum link_action action;
  struct link_source s;
  struct link_dest d;
  d.dirfd_owned = false;
  d.dir = d.canon_dir = d.entry = NULL;

  /* Examine the operands again even if install_link_preflight has
     already done so, as earlier operands or newly created ancestor
     directories might have changed the outcome.  */
  if (! (source_examine (from, &s)
         && dest_examine (to, to_dirfd, to_relname, false, &d)))
    goto done;

  action = link_check (o, from, to, &s, &d);
  if (action == LINK_FAIL)
    goto done;

  if (o->debug)
    printf (_("link type: %s, source %s resolves to %s\n"),
            link_type_name (o->type),
            quoteaf_n (0, from), quoteaf_n (1, s.canon));

  /* Use the helpers' rename-based replacement only when TO was seen
     to be replaceable.  If TO has appeared since then, fail with
     EEXIST rather than replace an unexamined file.  */
  replace = action == LINK_REPLACE;

  if (symlink_type == LINK_NONE && action != LINK_KEEP)
    {
      int err = force_linkat (AT_FDCWD, from, d.dirfd, d.base,
                              AT_SYMLINK_FOLLOW, replace, -1);
      if (err == EXDEV && o->type == LINK_MIXED)
        {
          /* Only this error, which says that no hard link to FROM can
             exist in TO's directory, selects a symbolic link.  TO is
             unchanged, as a failed force_linkat leaves it alone.  */
          symlink_type = LINK_ABSOLUTE;
          if (o->verbose)
            printf (_("not creating hard link %s => %s: %s;"
                      " making a symbolic link\n"),
                    quoteaf_n (0, to), quoteaf_n (1, from), strerror (err));
        }
      else if (0 < err)
        {
          error (0, err, _("cannot create hard link %s to %s"),
                 quoteaf_n (0, to), quoteaf_n (1, from));
          goto done;
        }
      else
        action = err < 0 ? LINK_REPLACE : LINK_CREATE;
    }

  if (symlink_type != LINK_NONE)
    {
      contents = link_contents (symlink_type, from, &s, &d);
      if (! contents)
        goto done;

      /* An existing symbolic link with the same contents need not be
         replaced; link_contents has checked that it is valid.  */
      if (replace && S_ISLNK (d.st.st_mode))
        {
          char *old = areadlinkat_with_size (d.dirfd, d.base, d.st.st_size);
          if (old && streq (old, contents))
            action = LINK_KEEP;
          free (old);
        }

      if (action != LINK_KEEP)
        {
          int err = force_symlinkat (contents, d.dirfd, d.base, replace, -1);
          if (0 < err)
            {
              error (0, err, _("cannot create symbolic link %s to %s"),
                     quoteaf_n (0, to), quoteaf_n (1, contents));
              goto done;
            }
          action = err < 0 ? LINK_REPLACE : LINK_CREATE;
        }
    }

  /* Check that a new link leads to the source.  */
  if (action != LINK_KEEP)
    {
      struct stat st;
      int flags = symlink_type == LINK_NONE ? AT_SYMLINK_NOFOLLOW : 0;
      if (! (fstatat (d.dirfd, d.base, &st, flags) == 0
             && psame_inode (&st, &s.st)))
        {
          error (0, 0, _("%s: new link does not lead to %s"),
                 quotef_n (0, to), quoteaf_n (1, from));
          goto done;
        }
    }

  if (o->verbose)
    {
      char const *format;
      if (symlink_type == LINK_NONE)
        format = (action == LINK_CREATE
                  ? _("created hard link %s => %s\n")
                  : action == LINK_REPLACE
                  ? _("replaced %s with hard link to %s\n")
                  : _("kept existing hard link %s => %s\n"));
      else
        format = (action == LINK_CREATE
                  ? _("created symbolic link %s -> %s\n")
                  : action == LINK_REPLACE
                  ? _("replaced %s with symbolic link to %s\n")
                  : _("kept existing symbolic link %s -> %s\n"));
      printf (format, quoteaf_n (0, to),
              quoteaf_n (1, symlink_type == LINK_NONE ? from : contents));
    }

  ok = true;

 done:
  free (contents);
  source_free (&s);
  dest_free (&d);
  return ok;
}
