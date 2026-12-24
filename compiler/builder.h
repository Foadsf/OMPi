/*
  OMPi OpenMP Compiler
  == Copyright since 2001 the OMPi Team
  == Dept. of Computer Science & Engineering, University of Ioannina

  This file is part of OMPi.

  OMPi is free software; you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation; either version 2 of the License, or
  (at your option) any later version.

  OMPi is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with OMPi; if not, write to the Free Software
  Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
*/

/* builder.c -- bits and pieces needed for building the final code */

#ifndef __BUILDER_H__
#define __BUILDER_H__

#include "ompi.h"

typedef struct funclist_ *funclist;
struct funclist_
{
	aststmt  funcdef;        /* The thread/task function */
	aststmt  fromfunc;       /* Must be placed after this function */
	symbol   fname;          /* The name of the thread/task function */
	funclist next;
};

/* Inject code @ top and bottom */
extern void    bld_head_add(aststmt s);
extern void    bld_tail_add(aststmt s);
extern stentry bld_globalvar_add(aststmt s);
#if 0
extern stentry bld_globalvar_add_and_decltarg(aststmt s);
#endif

/* Stuff appended/prepended to the AST to make it transformable */
extern void    bld_prepare_for_xform(aststmt *tree);
extern aststmt bld_top_comment();
extern aststmt bld_add_needed_std_prototypes(aststmt p);
extern aststmt bld_new_main();

extern void bld_outfuncs_add(symbol name, aststmt fd, aststmt curfunc);
extern void bld_outfuncs_xform();
extern void bld_outfuncs_place();

extern void bld_headtail_place(aststmt *tree);

extern void bld_ortinits_add(aststmt st);
extern void bld_autoinits_add(aststmt st);
extern void bld_ctors_build();

#ifdef OMPI_REMOTE_OFFLOADING
	extern void bld_register_roff_snapshot(void);
#endif

extern void bld_register_moduledir(void);
extern void bld_add_requirements(void);

#endif  /* __BUILDER_H__ */
