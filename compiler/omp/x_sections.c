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

/* x_sections.c -- complete */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <assert.h>
#include "ast_free.h"
#include "ast_xform.h"
#include "ast_assorted.h"
#include "ast_copy.h"
#include "x_sections.h"
#include "x_clauses.h"
#include "x_reduction.h"
#include "symtab.h"
#include "ompi.h"

int count_statments(aststmt st)
{
	return ((st->type == STATEMENTLIST) ? count_statments(st->u.next) + 1 : 1);
}


/* For each SECTION construct, it creates a "case" statement to be
 * inserted into the xform_sections()-produced "switch" statement.
 */
static
aststmt statement_cases(aststmt st, int nsec)
{
	aststmt cases = NULL;

	if (st->type == STATEMENTLIST)
	{
		cases = statement_cases(st->u.next, nsec - 1);
		st = st->body;
	}
	assert(st->type == OMPSTMT);
	assert(st->u.omp->type == DCSECTION);

	st = Case(numConstant(nsec - 1), BlockList(st->u.omp->body, Break()));
	if (cases == NULL)
		cases = st;
	else
		cases = BlockList(cases, st);
	return (cases);
}


/* Makes "case" statements out of the "section" regions; the last
 * section is special in that it may contain lastprivate assignments.
 */
static
aststmt sections_cases(aststmt body, int nsec, aststmt lasts)
{
	aststmt st = NULL;

	if (lasts == NULL)
		return (statement_cases(body, nsec));

	/* Keep the last case to inject the lastprivate assignments */
	if (body->type == STATEMENTLIST)
	{
		st = statement_cases(body->u.next, nsec - 1);
		body = body->body;
	}
	assert(body->type == OMPSTMT);
	assert(body->u.omp->type == DCSECTION);

	lasts = Case(
	          numConstant(nsec - 1),
	          Block3(body->u.omp->body, lasts, Break())
	        );
	return (st == NULL ? lasts : BlockList(st, lasts));
}


/* Handled within xform_ompcon_body of DCSECTIONS case.
 */
void xform_section(aststmt *t)
{
	ast_ompcon_xform(&((*t)->u.omp));
}


/* possible clauses:
 *   private, firstprivate, lastprivate, reduction, nowait
 *
 * The body is:
 *    Compound( OmpStmt(section) ) or Compound( BlockList )
 * where the BlockList is only OmpStmt(section)s.
 *
 * Two different transformations are provided:
 *   a) the standard one where the generated code simply asks for the next
 *      unexecuted section; this avoids passing parameters but requires the 
 *      runtime to keep the state (altcode: false)
 *   b) the alterative, the call for the next section to execute
 *      always carries the last executed section plus the total number of
 *      sections as its parameters; while the runtime can still do any 
 *      scheduling desired, it is now possible to schedule all sections 
 *      without keeping any state at all (albeit in a unsophisticated 
 *      round-robin fashion only) -- this helps in devices such as OpenCL 
 *      where keeping state may no be easy or even possible.s (altcode: true) 
 */
void _sections_xform(aststmt *t, bool altcode)
{
	xform_ompcon_body((*t)->u.omp);
	aststmt   s = (*t)->u.omp->body, parent = (*t)->parent, v,
	          decls, inits = NULL, lasts = NULL, 
	          reds = NULL, redarrinits = NULL, redfree = NULL, 
	          treds = NULL, stmp, arrsecxvars = NULL;
	int       nsec;
	bool      haslast, hasboth, hasred;
	ompclause nw = xc_ompcon_get_clause((*t)->u.omp, OCNOWAIT);
	bool      needbarrier = (nw == NULL &&
	                         xform_implicit_barrier_is_needed((*t)->u.omp));
	char      clabel[22];

	v = ompdir_commented((*t)->u.omp->directive); /* Put directive in comments */

	/*
	 * Preparations
	 */

	/* The name of the label used for canceling. We use line number to avoid
	 * conflicts
	 */
	snprintf(clabel, 22, "CANCEL_sections_%d", (*t)->u.omp->l);

	nsec = count_statments((*t)->u.omp->body->body);   /* Body of the compound */
	
	/* get possibly new variables for array section parameters */
	arrsecxvars = red_arrayexpr_simplify((*t)->u.omp->directive);

	/* Collect all data clause vars - we need to check if any vars
	 * are both firstprivate and lastprivate
	 */
	xc_validate_store_dataclause_vars((*t)->u.omp->directive);
	/* declarations from the collected vars (not the clauses!) */
	decls = xc_stored_vars_declarations(&haslast, &hasboth, &hasred);
	if (arrsecxvars)
		decls = decls ? Block2(arrsecxvars, decls) : arrsecxvars;
	/* initialization statments for firstprivate non-scalar vars */
	if (decls)
		inits = xc_ompdir_fiparray_initializers((*t)->u.omp->directive);
	/* assignments for lastprivate vars */
	if (haslast)
		/* if (hasboth), then we should block here till all threads entered;
		 * but we do the easiest thing: we place a barrier (see below)
		 */
		lasts = xc_ompdir_lastprivate_assignments((*t)->u.omp->directive);
	/* reduction code */
	if (hasred)
	{
		/* Temporary local variables should be kept till the reduction operation
		 * is fully completed; this is guaranteed if after a barrier, so we must
		 * turn off any barrier removals.
		 * TODO: maybe we should re-design reductions...
		 */
		if (!oldReduction)
			needbarrier = true;
		/* Initializers for array reductions */
		redarrinits = red_array_initializers_from_ompstmt(*t);
		if (redarrinits)
			inits = (inits) ? BlockList(inits, redarrinits) : redarrinits;
		/* Code to do the reductions */
		reds = red_generate_code_from_ompstmt(*t);
		/* Possible de-allocations to go after the barrier */
		redfree = red_generate_deallocations_from_ompstmt(*t);
		/* Code for tasking reductions, if any */
		treds = tred_register_from_ompstmt(*t);
		if (treds)
			/* Quick and dirty: barrier + scope just before the actual reductions */
			reds = Block4(
			         verbit("/* end of task reductions scope */"),
			         BarrierCall(OMPIBAR_OMPIADDED), /* OMPi-introduced barrier */
			         Call0_stmt("_ort_taskscope_end"), 
			         reds
			       );
	}
	/* we need 2 more variables (caseid_ and inpar_) */
	stmp = parse_blocklist_string("int caseid_ = -1, inpar_;");
	decls = (decls) ? BlockList(decls, stmp) : stmp;
	/* checks for ditching the implicit barrier */
	if (nw == NULL && !xform_implicit_barrier_is_needed((*t)->u.omp))
		nw = (ompclause) 123;       /* Non-null anyway */

	/*
	 * Do the job
	 */

	(*t)->u.omp->body = NULL;     /* Make it NULL so as to free it easily */
	ast_free(*t);                 /* Get rid of the OmpStmt */

	if (inits)
		decls = BlockList(decls, inits);  /* Append the initialization statements */
	if (treds)
		decls = BlockList(decls, treds);  /* Append task reduction registrations */

	s = Switch(                         /* Create the "switch" out of the body */
	      IdentName("caseid_"),
	      Compound(sections_cases(s->body, nsec, lasts))
	    );

	/* <label>:
	 *   if (inpar_)
	 *     _ort_leaving_sections();
	 */
	stmp = Labeled(Symbol(clabel), If(IdentName("inpar_"),
	                                  Call0_stmt("_ort_leaving_sections"), NULL));

	s = Block3(
	      verbit("for (;;)"),
	      Compound(
	        BlockList(
	          (altcode ? 
	            parse_blocklist_string(
	              "if (inpar_) { if ((caseid_=_ort_get_section_alt(caseid_,%d)) "
	              "< 0) break; } "
	              "       else { if ((++caseid_) >= %d) break; }", nsec, nsec
	            ) :
	            parse_blocklist_string(
	              "if (inpar_) { if ((caseid_=_ort_get_section()) < 0) break; } "
	              "       else { if ((++caseid_) >= %d) break; }", nsec
	            )
						),
	          s
	        )
	      ),
	      hasred ? BlockList(reds, stmp) : stmp
	    );

	if (hasboth)      /* Must make sure all threads have entered */
		s = BlockList(BarrierCall(OMPIBAR_OMPIADDED), s);
	s = Block3(
	      decls,
	      parse_blocklist_string(
	        "if ((inpar_ = (omp_in_parallel() && "
	        "omp_get_num_threads() > 1)) != 0) "
	        "  _ort_entering_sections(%d, %d);", nw ? 1 : 0, nsec),
	      s
	    );

	*t = BlockList(v, s);
	if (needbarrier)
		*t = BlockList(*t, BarrierCall(OMPBAR_IMPLICIT));
	else
		if (!nw)   /* We ditched the barrier; but should at least flush */
			*t = BlockList(*t, Call0_stmt("_ort_fence")); 
	if (redfree)
		*t = BlockList(*t, redfree);

	*t = Compound(*t);
	(*t)->parent = parent;
}


void xform_sections(aststmt *t)
{
	_sections_xform(t, false);
}
