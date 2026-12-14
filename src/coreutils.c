/* Copyright (C) 2014-2026 Free Software Foundation, Inc.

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

/* coreutils.c aggregates the functionality of every other tool into a single
   binary multiplexed by the value of argv[0]. This is enabled by passing
   --enable-single-binary to configure.

   Written by Alex Deymo <deymo@chromium.org>.  */

#include <config.h>
#include <getopt.h>
#include <stdio.h>
#if HAVE_PRCTL
# include <sys/prctl.h>
#endif

#include "system.h"
#include "quote.h"

#ifdef SINGLE_BINARY
/* Declare the main function on each one of the selected tools.  This name
   needs to match the one passed as CFLAGS on single-binary.mk (generated
   by gen-single-binary.sh). */
# define SINGLE_BINARY_PROGRAM(prog_name_str, main_name) \
  int single_binary_main_##main_name (int, char **);
# include "coreutils.h"
# undef SINGLE_BINARY_PROGRAM
#endif

/* The official name of this program (e.g., no 'g' prefix).  */
#define PROGRAM_NAME "coreutils"

#define AUTHORS \
  proper_name ("Alex Deymo")

enum
{
  LIST_OPTION = CHAR_MAX + 1,
  COUNT_OPTION,
  SEARCH_OPTION,
  INFO_OPTION
};

static struct option const long_options[] =
{
  {"list", no_argument, NULL, LIST_OPTION},
  {"count", no_argument, NULL, COUNT_OPTION},
  {"search", required_argument, NULL, SEARCH_OPTION},
  {"info", required_argument, NULL, INFO_OPTION},
  {GETOPT_HELP_OPTION_DECL},
  {GETOPT_VERSION_OPTION_DECL},
  {NULL, 0, NULL, 0}
};

/* The names of the built-in programs, each followed by a null byte,
   and an empty name at the end.  --list, --count, --search and --info
   all read this one table, so they always agree.  */
static char const program_names[] =
#ifdef SINGLE_BINARY
# define SINGLE_BINARY_PROGRAM(prog_name_str, main_name) prog_name_str "\0"
# include "coreutils.h"
# undef SINGLE_BINARY_PROGRAM
#endif
  "";

/* Print the program names separated by SEP, wrapping at 80 columns for ' '.  */
static void
list_programs (char sep)
{
  char const *names = program_names;

  size_t width = 0;
  for (char const *p = names; *p; )
    {
      size_t len = strlen (p);
      if (sep == ' ' && 80 < width + 1 + len)
        {
          putchar ('\n');
          width = 0;
        }
      if (sep == ' ' || p != names)
        putchar (sep);
      fputs (p, stdout);
      width += len + 1;
      p += len + 1;
    }
  if (*names)
    putchar ('\n');
}

/* Return the number of built-in programs.  */
static size_t
count_programs (void)
{
  size_t count = 0;
  for (char const *p = program_names; *p; p += strlen (p) + 1)
    count++;
  return count;
}

/* Return true if NAME is exactly the name of a built-in program,
   as printed by --list.  */
static bool
search_program (char const *name)
{
  for (char const *p = program_names; *p; p += strlen (p) + 1)
    if (streq (p, name))
      return true;
  return false;
}

/* Print what is known about the program NAME, which is only whether
   it is built in.  Return true if it is.  */
static bool
print_program_info (char const *name)
{
  bool found = search_program (name);
  if (found)
    {
      printf (_("Program: %s\n"), name);
      fputs (_("Status: available\n"), stdout);
    }
  else
    printf (_("Program not found: %s\n"), quotef (name));
  return found;
}

void
usage (int status)
{
  if (status != EXIT_SUCCESS)
    emit_try_help ();
  else
    {
      printf (_("\
Usage: %s PROGRAM_NAME [PARAMETERS]...\n\
  or:  %s OPTION\n"),
              program_name, program_name);
      fputs (_("\
Execute the PROGRAM_NAME built-in program with the given PARAMETERS.\n\
\n"), stdout);
      oputs (_("\
      --list\n\
         list supported programs, one per line\n\
"));
      oputs (_("\
      --count\n\
         print the number of supported programs\n\
"));
      oputs (_("\
      --search=NAME\n\
         print whether NAME is a supported program;\n\
         exit with status 1 if it is not\n\
"));
      oputs (_("\
      --info=NAME\n\
         print the name and status of the supported program NAME;\n\
         exit with status 1 if it is not supported\n\
"));
      oputs (HELP_OPTION_DESCRIPTION);
      oputs (VERSION_OPTION_DESCRIPTION);

#ifdef SINGLE_BINARY
      fputs ("\nSupported programs:\n", stdout);
      list_programs (' ');
#endif

      printf (_("\
\n\
Use: '%s PROGRAM_NAME --help' for individual program help.\n"),
              program_name);
      emit_ancillary_info (PROGRAM_NAME);
    }
  exit (status);
}

static void
launch_program (char const *prog_name, int prog_argc, char **prog_argv)
{
  int (*prog_main) (int, char **) = NULL;

  /* Ensure that at least one parameter was passed.  */
  if (!prog_argc || !prog_argv || !prog_argv[0] || !prog_name)
    return;

#ifdef SINGLE_BINARY
  /* Also accept the internal name for "install", as "ginstall"
     was the only accepted --coreutils-prog argument from v8.23 to v9.12.  */
  if (streq (prog_name, "ginstall"))
    prog_name = "install";

  if (false);
  /* Look up the right main program.  */
# define SINGLE_BINARY_PROGRAM(prog_name_str, main_name) \
  else if (streq (prog_name_str, prog_name)) \
    prog_main = single_binary_main_##main_name;
# include "coreutils.h"
# undef SINGLE_BINARY_PROGRAM
#endif

  if (! prog_main)
    return;

#if HAVE_PRCTL && defined PR_SET_NAME
  /* Not being able to set the program name is not a fatal error.  */
  prctl (PR_SET_NAME, last_component (prog_argv[0]));
#endif
#if HAVE_PRCTL && defined PR_SET_MM_ARG_START
  /* Shift the beginning of the command line to prog_argv[0] (if set) so
     /proc/$pid/cmdline reflects a more specific value.  Note one needs
     CAP_SYS_RESOURCE or root privileges for this to succeed.  */
  prctl (PR_SET_MM, PR_SET_MM_ARG_START, prog_argv[0], 0, 0);
#endif

  exit (prog_main (prog_argc, prog_argv));
}

int
main (int argc, char **argv)
{
  /* A login shell can have '-' prepended to argv[0].  */
  char const *invocation = argv[0];
  if (*invocation == '-')
    invocation++;
  char *prog_name = last_component (invocation);
  int optc;

  /* A built-in selected by argv[0] takes precedence over argv[1].  */
  launch_program (prog_name, argc, argv);

  /* Only the dispatcher may select a built-in from its arguments.  */
  bool is_coreutils = (str_endswith (prog_name, PROGRAM_NAME)
                       || (EXEEXT[0]
                           && str_endswith (prog_name, PROGRAM_NAME EXEEXT)));
  size_t nskip = 0;
  if (is_coreutils && argc >= 2)
    {
      char *arg_name = NULL;

      /* --coreutils-prog is deprecated since v9.13.  */
      if (STRPREFIX (argv[1], "--coreutils-prog="))
        {
          nskip = 1;
          arg_name = prog_name = argv[1] + strlen ("--coreutils-prog=");
        }
      else if (STRPREFIX (argv[1], "--coreutils-prog-shebang="))
        {
          nskip = 2;
          prog_name = argv[1] + strlen ("--coreutils-prog-shebang=");
          if (argc >= 3)
            arg_name = last_component (argv[2]);
          else
            arg_name = prog_name;
        }
      else if (argv[1][0] != '-')
        {
          nskip = 1;
          arg_name = prog_name = argv[1];
        }

      if (nskip)
        {
          argv[nskip] = arg_name; /* XXX: Discards any specified path.  */
          launch_program (prog_name, argc - nskip, argv + nskip);
        }
    }

  /* Only process options if calling multi-call binary directly,
     otherwise `foo --version` would succeed.  */
  if (nskip || !is_coreutils)
    {
      fprintf (stderr, _("%s: unknown program %s\n"),
               PROGRAM_NAME, quote (prog_name));
      exit (EXIT_FAILURE);
    }

  /* From here on, we behave like any other coreutils program.  */
  initialize_main (&argc, &argv);
  set_program_name (argv[0]);
  setlocale (LC_ALL, "");
  bindtextdomain (PACKAGE, LOCALEDIR);
  textdomain (PACKAGE);
  atexit (close_stdout);

  bool list = false;
  /* COUNT_OPTION, SEARCH_OPTION or INFO_OPTION, and its argument.  */
  int query = 0;
  char const *query_name = NULL;
  while ((optc = getopt_long (argc, argv, "", long_options, NULL)) != -1)
    switch (optc)
      {
      case LIST_OPTION:
        if (query)
          goto query_conflict;
        list = true;
        break;

      case COUNT_OPTION:
      case SEARCH_OPTION:
      case INFO_OPTION:
        /* Only --list and --count may be repeated.  */
        if (list || (query && (query != optc || optarg)))
          goto query_conflict;
        query = optc;
        query_name = optarg;
        break;

      case_GETOPT_HELP_CHAR;

      case_GETOPT_VERSION_CHAR (PROGRAM_NAME, AUTHORS);

      default:
        usage (EXIT_FAILURE);
      }

  if (list)
    {
      list_programs ('\n');
      return EXIT_SUCCESS;
    }

  if (query && optind < argc)
    {
      error (0, 0, _("extra operand %s"), quote (argv[optind]));
      usage (EXIT_FAILURE);
    }

  switch (query)
    {
    case COUNT_OPTION:
      printf ("%zu\n", count_programs ());
      return EXIT_SUCCESS;

    case SEARCH_OPTION:
      if (search_program (query_name))
        {
          printf (_("%s: available\n"), query_name);
          return EXIT_SUCCESS;
        }
      printf (_("%s: not available\n"), quotef (query_name));
      return EXIT_FAILURE;

    case INFO_OPTION:
      return print_program_info (query_name) ? EXIT_SUCCESS : EXIT_FAILURE;
    }

  usage (EXIT_FAILURE);

 query_conflict:
  error (0, 0, _("only one of --list, --count, --search or --info"
                 " may be specified"));
  usage (EXIT_FAILURE);
}
