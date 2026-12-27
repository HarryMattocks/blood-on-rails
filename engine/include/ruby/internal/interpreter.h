#ifndef RBIMPL_INTERPRETER_H
#define RBIMPL_INTERPRETER_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NONNULL(())

void ruby_sysinit(int *argc, char ***argv);

void ruby_init(void);

void* ruby_options(int argc, char** argv);

int ruby_executable_node(void *n, int *status);

int ruby_run_node(void *n);

void ruby_show_version(void);

#ifndef ruby_show_copyright
/** Prints the copyright notice of the CRuby interpreter to stdout. */
void ruby_show_copyright(void);
#endif

#define RUBY_INIT_STACK \
    VALUE variable_in_this_stack_frame; \
    ruby_init_stack(&variable_in_this_stack_frame);

void ruby_init_stack(volatile VALUE *addr);

int ruby_setup(void);

int ruby_cleanup(int ex);

void ruby_finalize(void);

RBIMPL_ATTR_NORETURN()

void ruby_stop(int);

int ruby_stack_check(void);

size_t ruby_stack_length(VALUE **topnotch);

int ruby_exec_node(void *n);

void ruby_script(const char* name);

void ruby_set_script_name(VALUE name);

void ruby_prog_init(void);

void ruby_set_argv(int argc, char **argv);

void *ruby_process_options(int argc, char **argv);

void ruby_init_loadpath(void);

void ruby_incpush(const char *path);

void ruby_sig_finalize(void);

RBIMPL_SYMBOL_EXPORT_END()

#endif
