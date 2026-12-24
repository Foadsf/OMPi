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

/* x_task.c -- too big a transformation to be part of ast_xfrom */

#include <string.h>
#include "ast_xform.h"
#include "ast_copy.h"
#include "ast_free.h"
#include "ast_renlabs.h"
#include "x_task.h"
#include "x_clauses.h"
#include "x_target.h"
#include "ompi.h"
#include "outline.h"
#include "ast_assorted.h"
#include "sem.h"
#include "x_arrays.h"
#include "x_reduction.h"


vartype_t xt_implicitDefault(setelem(vars) s, void *arg)
{
	stentry orig = symtab_get(stab, s->key, IDNAME);
	if ((orig->scopelevel == 0 && closest_parallel_scope < 0) ||
	    orig->scopelevel <= closest_parallel_scope ||
	    orig->isthrpriv)
		return DCT_BYREF;
	return DCT_BYVALUE;
}


/* Produces an array initialized with the dependence addresses */
aststmt xt_assemble_deps(ompcon t, int *nin, int *nout, int *ninout)
{
	static set(xlitems) indeps = NULL, outdeps = NULL, inoutdeps = NULL;
	setelem(xlitems)    e;
	astexpr             inits = NULL;

	set_init(xlitems, &indeps);
	set_init(xlitems, &outdeps);
	set_init(xlitems, &inoutdeps);
	
	xc_ompcon_get_xlitems(t, OCDEPEND, OC_in, indeps);
	xc_ompcon_get_xlitems(t, OCDEPEND, OC_out, outdeps);
	xc_ompcon_get_xlitems(t, OCDEPEND, OC_inout, inoutdeps);
	
	*nin    = set_size(indeps);
	*nout   = set_size(outdeps);
	*ninout = set_size(inoutdeps);
	if (*nout + *nin + *ninout == 0)
		return NULL;
	
	if (*nout)
	{
		e = outdeps->first;
		inits = xc_xlitem_baseaddress(e->value.xl);
		e = e->next;
		for (; e; e = e->next)
			inits = CommaList(inits, xc_xlitem_baseaddress(e->value.xl));
	}
	if (*nin)
	{
		e = indeps->first;
		if (!inits)
		{
			inits = xc_xlitem_baseaddress(e->value.xl);
			e = e->next;
		}
		for (; e; e = e->next)
			inits = CommaList(inits, xc_xlitem_baseaddress(e->value.xl));
	}
	if (*ninout)
	{
		e = inoutdeps->first;
		if (!inits)
		{
			inits = xc_xlitem_baseaddress(e->value.xl);
			e = e->next;
		}
		for (; e; e = e->next)
			inits = CommaList(inits, xc_xlitem_baseaddress(e->value.xl));
	}
	inits = BracedInitializer(inits);
	
	/* void *DEPARRAY[] = <inits>; */
	return 
		Declaration(
		  Declspec(SPEC_void), 
		  InitDecl(
		    Declarator(
		      Declspec(SPEC_star), 
		      ArrayDecl(IdentifierDecl(Symbol(DEPARRAY)), NULL, NULL)
		    ), 
		    inits
		  )
		);
}


/* Generate minimal, non-optimized tasking code 
 * @param ifexpr    Copy of the expression in the if() clause, if any. 
 *                  Must be freed if not needed.
 * @param finalexpr Copy of the expression in the final() clause, if any.
 *                  Must be freed if not needed.
 * @param mergeable True of the construct has a mergeable clause.
 * @param hasdeps   True if the construct has dependence clauses.
 * @param body      Copy of the construct body. 
 *                  Must be freed if not needed.
 * 
 * @return The final statment for the replacemnt code.
 */
aststmt gencode_noopt(astexpr ifexpr, astexpr finalexpr, bool mergeable,
                      bool hasdeps, aststmt body, outcome_t *op)
{
	if (ifexpr) ast_expr_free(ifexpr);
	if (finalexpr) ast_expr_free(finalexpr);
	if (body) ast_stmt_free(body);
	return ( op->replacement ); 
}


/* Generate optimized, fast tasking code; con: code duplication
 * @param ifexpr    Copy of the expression in the if() clause, if any. 
 *                  Must be freed if not needed.
 * @param finalexpr Copy of the expression in the final() clause, if any.
 *                  Must be freed if not needed.
 * @param mergeable True of the construct has a mergeable clause.
 * @param hasdeps   True if the construct has dependence clauses.
 * @param body      Copy of the construct body. 
 *                  Must be freed if not needed.
 * 
 * @return The final statment for the replacemnt code.
 */
aststmt gencode_fast(astexpr ifexpr, astexpr finalexpr, bool mergeable,
                      bool hasdeps, aststmt body, outcome_t *op)
{
	aststmt fast, res, vardecls, varinits;
	astexpr infinalexpr, fastifcond;
	
	/* Save omp_in_final() value only in the ultra-fast case */
	infinalexpr = mergeable ? IdentName("_ompinfinal"):Call0_expr("omp_in_final");

	/* Here is the "fast" path:
	 *   {
	 *     <possible local declarations / initializations>
	 *     if (needed)
	 *       _ort_task_immediate_start(...)
	 *     <original code (body)>
	 *     if (needed)
	 *       _ort_task_immediate_end(...)
	 *   }
	 */
	if (!mergeable)
		fast = Block3(
		         Expression(    /* _itn = _ort_task_immediate_start(<finalexpr>); */
		           Assignment(IdentName("_itn"), ASS_eq,
		                      Call_expr(
		                        "_ort_task_immediate_start",
		                        finalexpr ? finalexpr : ZeroExpr()
		                      ))
		         ),
		         body,         /* _ort_task_immediate_end(_itn); */
		         Call_stmt("_ort_task_immediate_end", IdentName("_itn"))
		       );
	else /* mergeable */
		if (hasdeps && !ifexpr)
			fast = body;
		else
			fast = Block3(
			         If(
			           UnaryOperator(UOP_lnot, ast_expr_copy(infinalexpr)),
			           Expression( /* _itn = _ort_task_immediate_start(<finalexpr>); */
			             Assignment(IdentName("_itn"), ASS_eq,
			                        Call_expr(
		                            "_ort_task_immediate_start",
			                          finalexpr ? finalexpr : ZeroExpr()
			                        ))
			           ),
			           NULL
			         ),
			         body,
			         If(
			           UnaryOperator(UOP_lnot, ast_expr_copy(infinalexpr)),
			           Call_stmt("_ort_task_immediate_end", IdentName("_itn")),
			           NULL
			         )
			       );
	
	/* When we have dependencies, immediate execution of the task
	 * can only be started when all dependencies are satisfied. 
	 * We guarantee this with an explicit #taskwait for my child tasks
	 * (this task will be a sibling of my other tasks...).
	 */
	if (ifexpr && hasdeps)
		fast = BlockList(
		         If(UnaryOperator(UOP_lnot, ast_expr_copy(infinalexpr)),
		            FuncCallStmt("_ort_taskwait", ZeroExpr()),
		            NULL),
		         fast
		       );
	
	/* Insert local declarations in the top of the fast path */
	vardecls = out_inline_firstprivate(op->usedvars[DCT_BYVALUE], &varinits);
	if (vardecls)
	{
		if (varinits)
			vardecls = BlockList(vardecls, varinits);
		fast = BlockList(vardecls, fast);
	}
	vardecls = out_inline_private(op->usedvars[DCT_PRIVATE]);
	if (vardecls)
		fast = BlockList(vardecls, fast);

	/* Insert declaration: "void *_itn;" */
	if (!mergeable || !hasdeps || ifexpr)
		fast = BlockList(
		         Declaration(
		           Declspec(SPEC_void),
		           Declarator(Declspec(SPEC_star), IdentifierDecl(Symbol("_itn")))
		         ),
		         fast
		       );

	/* Compound */
	fast = Compound(fast);

	/* Form the selection condition in order to combine slow & fast paths */
	fastifcond = ast_expr_copy(infinalexpr);
	if (ifexpr)
		fastifcond = BinaryOperator(
		               BOP_lor,
		               UnaryOperator(UOP_lnot, Parenthesis(ifexpr)),
		               fastifcond
		             );
	if (!hasdeps)             /* Don't check for throttling otherwise */
		fastifcond = BinaryOperator(
		               BOP_lor,
		               fastifcond,
		               Call0_expr("_ort_task_throttling")
		             );
	res = If(fastifcond, fast, op->replacement);

	/* If needed, insert the infinal value at the top */
	if (mergeable)
		res = Compound(
		       BlockList(
		         Declaration(
		           Declspec(SPEC_int),
		           InitDecl(
		             Declarator(NULL, IdentifierDecl(Symbol("_ompinfinal"))),
		             Call0_expr("omp_in_final")
		           )
		         ),
		         res
		       )
		     );
		
	ast_expr_free(infinalexpr);
	return res;
}


/* Generate optimized, ultra fast tasking code; con: possible code triplication
 * @param ifexpr    Copy of the expression in the if() clause, if any. 
 *                  Must be freed if not needed.
 * @param finalexpr Copy of the expression in the final() clause, if any.
 *                  Must be freed if not needed.
 * @param mergeable True of the construct has a mergeable clause.
 * @param hasdeps   True if the construct has dependence clauses.
 * @param body      Copy of the construct body. 
 *                  Must be freed if not needed.
 * 
 * @return The final statment for the replacemnt code.
 */
static
aststmt gencode_ufast(astexpr ifexpr, astexpr finalexpr, bool mergeable,
                      bool hasdeps, aststmt body, outcome_t *op)
{
	aststmt ufast, fast, vardecls, varinits;
	astexpr fastifcond;
	
	/* We differ only when a mergeable clause is present; even in this case,
	 * we require an if clause or no dependencies.
	 */ 
	if (!mergeable || (hasdeps && !ifexpr))
		return gencode_fast(ifexpr, finalexpr, mergeable, hasdeps, body, op);
	
	/* Here is the code:
	 *   if (ufastifcond)
	 *     <ufastpath>
	 *   else if (fastifcond)
	 *     <fastpath>
	 *   else
	 *     <normalpath>
	 * 
	 * where ufastifcond is "if (omp_in_final())" and fastifcond depends
	 * on the presence of an if clause and dependencies.
	 * 
	 * Here is the "fast" path:
	 *   {
	 *     <possible local declarations / initializations>
	 *     _ort_task_immediate_start(...)
	 *     <original code (body)>
	 *     _ort_task_immediate_end(...)
	 *   }
	 * 
	 * Here is the "ultra fast" path (no declarations at all):
	 *   {
	 *     <original code (body)>
	 *   }
	 */
	ufast = ast_stmt_copy(body);
	ast_stmt_renlabs(ufast);       /* Rename labels */
	
	fast = Block3(
	         Expression( /* _itn = _ort_task_immediate_start(<finalexpr>); */
		         Assignment(
		           IdentName("_itn"), 
		           ASS_eq,
		           Call_expr("_ort_task_immediate_start",
		                     finalexpr ? finalexpr : ZeroExpr())
		         )
		       ),
		       body,                 /* _itn = _ort_task_immediate_end(<_itn>); */
		       Call_stmt("_ort_task_immediate_end", IdentName("_itn"))
		     );
	/* Add a taskwait() if needed */
	if (hasdeps && ifexpr)
		fast = BlockList(Call_stmt("_ort_taskwait", ZeroExpr()), fast);

	/* Insert local declarations in the top of the fast path */
	vardecls = out_inline_firstprivate(op->usedvars[DCT_BYVALUE], &varinits);
	if (vardecls)
	{
		if (varinits)
			vardecls = BlockList(vardecls, varinits);
		fast = BlockList(vardecls, fast);
	}
	vardecls = out_inline_private(op->usedvars[DCT_PRIVATE]);
	if (vardecls)
		fast = BlockList(vardecls, fast);
	
	/* Insert the declaration: "void *_itn;" in the fast path */
	fast = BlockList(
	         Declaration(
	           Declspec(SPEC_void),
	           Declarator(Declspec(SPEC_star), IdentifierDecl(Symbol("_itn")))
	         ),
	         fast
	       );

	/* Compounds */
	ufast = Compound(ufast);
	fast = Compound(fast);

	/* Form the selection condition in order to drive the fast path */
	if (hasdeps)
		fastifcond = UnaryOperator(UOP_lnot, Parenthesis(ifexpr));
	else if (!ifexpr)
		fastifcond = Call0_expr("_ort_task_throttling");
	else
		fastifcond = BinaryOperator(
		               BOP_lor,
		               UnaryOperator(UOP_lnot, Parenthesis(ifexpr)),
		               Call0_expr("_ort_task_throttling")
		             );
	
	return
		If(Call0_expr("omp_in_final"),
			ufast,
			If(fastifcond,
				fast,
				op->replacement
			)
		);
}


/* Produces an expression that calls the outlined function */
static astexpr xt_callsite_xtraargs;
astexpr xt_callsite_expr(symbol func, astexpr funcargs)
{
	/* Add the extra parameters */
	funcargs = funcargs ? CommaList(funcargs, xt_callsite_xtraargs) : 
	                      xt_callsite_xtraargs;
	return Call_expr("_ort_new_task", CommaList(Identifier(func), funcargs));
}

static
void _omp_task(aststmt *t, taskopt_e opt)
{
	static int tasknum = 0;

	aststmt   body_copy, parent, v;
	aststmt   deparray = NULL;                          /* For dependencies */
	astexpr   ifexpr = NULL, finalexpr = NULL, prioexpr = NULL;
	ompclause c;
	bool      untied, mergeable;
	int       nindeps, noutdeps, ninoutdeps;
	outcome_t op;
	char      clabel[22];

	static outline_opts_t oo =
	{
		/* structbased             */  true,              
		/* functionName            */  "",                
		/* functionCall  (func)    */  xt_callsite_expr,  
		/* byvalue_type            */  BYVAL_bycopy,      
		/* byref_type              */  BYREF_pointer,     
		/* byref_copyptr (2 funcs) */  NULL, NULL,        
		/* global_byref_in_struct  */  false,             
		/* structName              */  "__taskenv__",     
		/* structVariable          */  "_tenv",           
		/* structInitializer       */  NULL,              
		/* implicitDefault (func)  */  xt_implicitDefault,
		/* implicitDefault (args)  */  NULL,
		/* deviceexpr              */  NULL,              
		/* addComment              */  false,             
		/* thestmt                 */  NULL,
		/* userType                */  NULL,
		/* usePointers             */  true,
		/* makeReplCode            */  true,  
		/* makeWrapper             */  false,
		/* wrapperType             */  WRAPPER_none
	};

	v = ompdir_commented((*t)->u.omp->directive); /* Put directive in comments */
	
	/* The name of the label used for canceling. We use line number to avoid
	 * conflicts
	 */
	snprintf(clabel, 22, "CANCEL_task_%d", (*t)->u.omp->l);

	/* We insert the label before creating a copy, to prevent doing it twice and
	 * to make sure that the label gets renamed correctly (in case mergeable is
	 * present)
	 */
	if ((*t)->u.omp->body->type == COMPOUND)
		ast_stmt_in_place_append((*t)->u.omp->body->body,
		                         Labeled(Symbol(clabel), Expression(NULL)));
	else
		(*t)->u.omp->body = Compound(
		                      BlockList(
		                        (*t)->u.omp->body,
		                        Labeled(Symbol(clabel), Expression(NULL))
		                      )
		                    );

	body_copy = ast_stmt_copy((*t)->u.omp->body);         /* Keep a full copy */

	/* (1) Take care of special clauses:
	 *     - Check for untied, mergeable, if and final clauses and keep a copy
	 *     - Prepare a dependence array, if corresponding clauses are present
	 */
	if ((c = xc_ompcon_get_clause((*t)->u.omp, OCIF)) != NULL)
		ifexpr = ast_expr_copy(c->u.expr);
	if ((c = xc_ompcon_get_clause((*t)->u.omp, OCFINAL)) != NULL)
		finalexpr = ast_expr_copy(c->u.expr);
	if ((c = xc_ompcon_get_clause((*t)->u.omp, OCPRIORITY)) != NULL)
		prioexpr = ast_expr_copy(c->u.expr);
	untied = (xc_ompcon_get_clause((*t)->u.omp, OCUNTIED) != NULL);
	mergeable = (xc_ompcon_get_clause((*t)->u.omp, OCMERGEABLE) != NULL);
	deparray = xt_assemble_deps((*t)->u.omp, &nindeps, &noutdeps, &ninoutdeps);

	/* (2) Outline
	 */
	sprintf(oo.functionName, "_taskFunc%d_", tasknum++);
	/* (struct structType *) _ort_taskenv_alloc(sizeof(struct), functionName); */
	oo.structInitializer =
	  CastedExpr(
	    Casttypename(
	      SUdecl(SPEC_struct, Symbol(oo.structType), NULL, NULL),
	      AbstractDeclarator(Pointer(), NULL)
	    ),
	    Call_expr(
	      "_ort_taskenv_alloc",
	      CommaList(
	        Sizeoftype(Casttypename(
	                     SUdecl(SPEC_struct, Symbol(oo.structType), NULL, NULL),
	                     NULL
	                   )),
	        IdentName(oo.functionName)
	      )
	    )
	  );
	xt_callsite_xtraargs = 
		Comma8(
			ifexpr ? ast_expr_copy(ifexpr) : ZeroExpr(),           /* if expression */
			finalexpr ? ast_expr_copy(finalexpr) : ZeroExpr(),    /* finalxpression */
			numConstant(untied ? 1 : 0),                       /* tied(0)/untied(1) */
			prioexpr ? ast_expr_copy(prioexpr) : ZeroExpr(),       /* priority expr */
			deparray ? Identifier(Symbol(DEPARRAY)) 
			         : CastedExpr(
			             Casttypename(
			               Declspec(SPEC_void), 
			               AbstractDeclarator(
			                 Speclist_right(
			                   Declspec(SPEC_star), Declspec(SPEC_star)), NULL)
			             ), 
			             ZeroExpr()
			           ),/* dependence array */
			numConstant(noutdeps),                                      /* #outdeps */
			numConstant(nindeps),                                        /* #indeps */
			numConstant(ninoutdeps)                                   /* #inoutdeps */
		);
	oo.thestmt = *t;
	
	op = outline_OpenMP(t, oo);
	
	if (deparray)        /* Add dependence array after the struct declaration */
	{
		if (op.repl_struct)
			ast_stmt_in_place_append(op.repl_struct, deparray);
		else 
			/* Ideal:  ast_compound_insert_statement(op.replacement, deparray);
			 * Fact:   op.replacement is not always a compound.
			 * Result:
			 */
			ast_stmt_in_place_prepend(op.repl_funcall, deparray);
	}
	
	parent = op.replacement->parent;

	/* (3) Generate the code 
	 */
	switch (opt)
	{
		case OPT_NONE: 
			*t = gencode_noopt(ifexpr, finalexpr, mergeable, deparray != NULL,
			                   body_copy, &op);
			break;
		case OPT_FAST:
			*t = gencode_fast(ifexpr, finalexpr, mergeable, deparray != NULL,
			                   body_copy, &op);
			break;
		case OPT_ULTRAFAST:
			*t = gencode_ufast(ifexpr, finalexpr, mergeable, deparray != NULL,
			                   body_copy, &op);
			break;
	}
	*t = BlockList(v, *t);         /* Add comment */
	(*t)->parent = parent;

	//If we used a struct for byref/byvalue variables call _ort_taskenv_free
	if (op.func_struct)
		ast_stmt_in_place_prepend(op.func_return,
		                          FuncCallStmt(
		                            "_ort_taskenv_free",
		                            CommaList(
		                              IdentName(oo.structName),
		                              IdentName(oo.functionName)
		                            )
		                          )
		                         );

	/* Let the runtime know about this function */
	if (processmode)
		bld_autoinits_add(
				Expression(
						FunctionCall(
								IdentName("_ort_register_taskfunc"),
								String(strdup(oo.functionName)) /* FIXME memory leak! */
								)));
}


void xform_task(aststmt *t)
{
	xform_ompcon_body((*t)->u.omp);
	_omp_task(t, taskoptLevel);	
}


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *  TASKGROUP                                                    *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


void xform_taskgroup(aststmt *t)
{
	aststmt s, parent, v;
	bool    stlist;   /* See comment in ast_xform.c */
	char    clabel[23];
	symtab  rvars;

	if (empty_bodied_omp(t))
		return;

	int save_tgl = cur_taskgroup_line;
				
	cur_taskgroup_line = (*t)->l;    /* save */
	xform_ompcon_body((*t)->u.omp);

	s = (*t)->u.omp->body;
	parent = (*t)->parent;

	snprintf(clabel, 23, "CANCEL_taskgroup_%d", cur_taskgroup_line);
	
	v = ompdir_commented((*t)->u.omp->directive); /* Put directive in comments */
	stlist = ((*t)->parent->type == STATEMENTLIST ||
						(*t)->parent->type == COMPOUND);

	/* Collect all task reduction vars and register them */
	rvars = xc_validate_store_dataclause_vars((*t)->u.omp->directive);
	if (rvars->top)
		s = Block5(
		      tred_start_taskscope(rvars),
		      Call0_stmt("_ort_entering_taskgroup"),
		      s,                   /* label used for cancel */
		      Labeled(Symbol(clabel), Call0_stmt("_ort_leaving_taskgroup")),
		      Call0_stmt("_ort_taskscope_end")
		    );
	else
		s = Block3(
		      Call0_stmt("_ort_entering_taskgroup"),
		      s,                   /* label used for cancel */
		      Labeled(Symbol(clabel), Call0_stmt("_ort_leaving_taskgroup"))
		    );

	(*t)->u.omp->body = NULL;    /* Make it NULL so as to free it easily */
	ast_free(*t);                /* Get rid of the OmpStmt */

	*t = Block3(v, s, linepragma(s->l + 1 - (!stlist), s->file));
	if (!stlist)
		*t = Compound(*t);
	(*t)->parent = parent;

	cur_taskgroup_line = save_tgl;   /* restore */
}
