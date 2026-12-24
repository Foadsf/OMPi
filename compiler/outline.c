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

#include <stdlib.h>
#include <assert.h>
#include <string.h>
#include "ast_copy.h"
#include "ast_free.h"
#include "ast_print.h"
#include "ast_show.h"
#include "ast_xform.h"
#include "ast_vars.h"
#include "ast_xformrules.h"
#include "ompi.h"
#include "str.h"
#include "symtab.h"
#include "builder.h"
#include "codetargs.h"
#include "x_clauses.h"
#include "x_reduction.h"
#include "x_target.h"
#include "x_thrpriv.h"
#include "ast_types.h"
#include "x_arrays.h"
#include "x_decltarg.h"
#include "outline.h"

/* outline.c -- code outlining infrastructure.
 * 
 * A given statement gets moved (outlined) to a new function and the 
 * original statement is replaced by call to the new function, plus any
 * required glue code.
 * 
 * The variables used in the original site, are passed appropriately 
 * to the new function in two possible ways: 
 *   - a single argument: a struct with fields that contain all required values
 *   - multiple arguments to the new function, one for each of the variables
 * 
 * The first way is what is implemented below; it is the most suitable one if 
 * the outlined function is going to be a thread function.
 *
 * Some facilities exist for the second way (which, of course, is not suitable
 * for thread functions) for the shake of completeness.
 */


/* Options for the call-way handlers */
typedef struct _handler_parameters
{
	/* Input fields 
	 */
	
		// If true, the arguments are passed through a single struct to the function
	bool      structbased;
	
		// A symbol containing the name of the struct instance
	symbol    structName;

		// True if the struct variable is a pointer. Required so that "." or "->" 
	  // is used to access the fields
	bool      repl_structVarIsPointer;
		// The device used for device data environment variables
	astexpr   deviceexpr; // remove it and add ompcon type
		
		// A pointer to the outline options
	outline_opts_t *oo;

	/* Output fields regarding the replacement code
	 */
	
		// The struct fields
	astdecl   structFields;
		/* Statements after the declarations and before the function call */
	aststmt   replBefcall;
		// Statments to copy the results from the struct to the original vars
	aststmt   repl_Uponreturn;
		/* (non-structbased) Declarations @ top of replacement code */
 	aststmt   replDecls;
		/* (non-structbased) The function call arguments (ns) */
	astexpr   replCallargs;

	/* Output fields regarding the generated function
	 */
	
		// Declarations of variables in the new function
	aststmt   funcDecls;
		/* Statements after the declarations and before the main body */
	aststmt   funcBefcode;
		// Copy results back to the struct in the new functions
	aststmt   funcAftcode;
		// Variables to be pointerized when moving the original code to the function
	set(vars) func_Mkptrs;
		/* (non-structbased) The function parameters (ns) */
	astdecl   func_params;
} handopts_t;


#define MAX_VARNAME_LEN 128

#define NS_BYCOPY_ARRAY_PREFIX "_bycopy_"
#define NS_BYNAME_PREFIX       "_byname_"
#define NS_THRPRIV_PREFIX      "_thrprv_"
#define NS_MAPPED_PREFIX       "_medadr_"


static symbol prefix_name_symbol(char *name, char *prefix)
{
	static char newname[MAX_VARNAME_LEN];
	snprintf(newname, MAX_VARNAME_LEN-1, "%s%s", prefix, name);
	return Symbol(newname);
}


static void add_comment(aststmt *stmt, char *comment)
{
	*stmt = (*stmt == NULL) ? verbit(comment) : BlockList(*stmt, verbit(comment));
}


astexpr add_cast(astexpr expr, astspec spec, astdecl decl, bool mkptr)
{
	void (*adjust)(astdecl) = codetarg_get_adjuster(xformingFor, ADJ_DECLARATION);
	astdecl ctn = Casttypename(
		ast_spec_copy_nosc(spec),
		ast_xt_concrete_to_abstract_declarator(
			mkptr ? decl_topointer(ast_decl_copy(decl)) : ast_decl_copy(decl)
		)
	);

	if (adjust) 
		adjust(ctn);
	return CastedExpr(ctn, expr);
}


/**
 * Creates the struct fields
 *
 * @param e  The original variable
 * @param pt If set turn the struct field into a pointer
 */
static void struct_field(stentry e, handopts_t *hp, bool pt)
{
	astspec sp;
	
	if (hp->oo->userType)
		sp = Speclist_right(Usertype(Symbol(hp->oo->userType)),
	                     ast_spec_copy_nosc(e->spec));
	else
		sp = ast_spec_copy_nosc(e->spec);

	/* If transforming for OpenCL code target, pointer-to-pointer variables
	 * cause problem in kernel parameters and calls to _dev_med2dev_addr
	 * which accepts plain pointer; so we must trick the OpenCL compiler
	 * by declaring a plain pointer.
	 */
	if (pt && xformingTarget && hp->deviceexpr && decl_ispointer(e->decl) && 
	    xformingFor == CODETARGID(opencl))
		pt = false;
	astdecl tmp =
	  StructfieldDecl(
	    sp,
	    pt ?
	      decl_topointer(
	        (threadmode && e->isthrpriv) ?  /* cause of changed name */
	         decl_rename(xform_clone_declonly(e),e->key) : xform_clone_declonly(e)
	      ) :
	      xform_clone_declonly(e)
	  );
	hp->structFields = (hp->structFields  == NULL) ?
	                     tmp :
	                     StructfieldList(hp->structFields, tmp);
}


/**
 * Creates an offset struct field (used only for targets)
 *
 * @param e  The original variable
 * @param hp The handler parameters
 */
static void struct_field_offset(stentry e, handopts_t *hp)
{
	astdecl tmp =
		StructfieldDecl(
			Speclist_right(Declspec(SPEC_unsigned), Declspec(SPEC_long)),
			Declarator(NULL, IdentifierDecl(targstruct_offsetname(e->key)))
	  );
	hp->structFields = (hp->structFields  == NULL) ?
	                     tmp :
	                     StructfieldList(hp->structFields , tmp);
}


/* * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                 *
 * Actions for constructing the replacement code   *
 *                                                 *
 * * * * * * * * * * * * * * * * * * * * * * * * * */


/*
 * Standard struct-based construction
 */


/**
 * Handles struct field initialization for variables that are byref, byname or
 * threadprivate. The struct field is a reference to the original variable
 *
 * Called from byref_handler(), out_handle_reduction() and byname_handler()
 */
static void byref_replcode(stentry orig, handopts_t *hp)
{
	astexpr left, right;

	// structvar[->|.]id = &id;
	// If structInitFromPointer: struct->var
	// Else:                     struct.var
	if (hp->repl_structVarIsPointer)
		left = PtrField(Identifier(hp->structName), orig->key);
	else
		left = DotField(Identifier(hp->structName), orig->key);

	// If threadprivate:  var
	// Else:              &var
	if (threadmode && orig->isthrpriv)
		right = Identifier(orig->key); /* 'cause it is already a pointer */
	else
		right = UOAddress(Identifier(orig->key));

	//left = right;
	hp->replBefcall = BlockList(hp->replBefcall, AssignStmt(left, right));
}


/**
 * Handles struct field initialization for variables that are byref, byname or
 * threadprivate. The struct field is a reference to the original variable
 *
 * Called from byref_handler(), out_handle_reduction() and byname_handler()
 *
 * The difference from byref_replcode() is that a copy of the referenced
 * variable is created and pushed, which is afterwards poped and used to 
 * update the original variable.
 *
 * For the moment, it is necessary in CUDA code generation when transforming
 * parallel constructs and __shared__ memory must be utilized.
 */
static void byref_replcode_copyptr(stentry orig, handopts_t *hp)
{
	astexpr left, right;
	aststmt after = NULL;

	// structvar[->|.]id = &id;
	// If structInitFromPointer: struct->var
	// Else:                     struct.var
	if (hp->repl_structVarIsPointer)
		left = PtrField(Identifier(hp->structName), orig->key);
	else
		left = DotField(Identifier(hp->structName), orig->key);

	// If threadprivate:  var
	// Else: _dev_push_shared(&var, sizeof(var))
	if ((threadmode && orig->isthrpriv))
		right = Identifier(orig->key); /* 'cause it is already a pointer */
	else 
	{
		astdecl temp = decl_topointer(ast_decl_copy(orig->decl));
		right = CastedExpr(
		          Casttypename(
		            ast_spec_copy_nosc(orig->spec),
		            ast_xt_concrete_to_abstract_declarator(temp)
		          ),
		          FunctionCall(
		            IdentName(hp->oo->byref_copyto_func),
		            Comma2(
		              UOAddress(Identifier(orig->key)),
		              Sizeof(Identifier(orig->key))
		            )
		          )
		        );
		after = Expression(
		          FunctionCall(
		            IdentName(hp->oo->byref_copyfrom_func),
		            Comma2(
		              UOAddress(Identifier(orig->key)),
		              Sizeof(Identifier(orig->key))
		            )
							)
		        );
		free(temp);
	}
	
	//left = right;
	hp->replBefcall = BlockList(hp->replBefcall, AssignStmt(left, right));
	// call function to pop value (LIFO)
	if (after)
		hp->repl_Uponreturn = hp->repl_Uponreturn ?
		     BlockList(after, hp->repl_Uponreturn) : after;
}


/**
 * Handles struct field initialization for variables that are bycopy.
 * The value of the variable is copied in the struct.
 * Called from handle_byval()
 */
static void bycopy_replcode(stentry  e, handopts_t *hp)
{
	aststmt  stmt;
	char array = e->isarray;

	astexpr structField = hp->repl_structVarIsPointer ?
	                      PtrField(Identifier(hp->structName), e->key) :
	                      DotField(Identifier(hp->structName), e->key);
	if (array)
		// memcpy((void *) structvar[->|.]id, (void *) id, sizeof(id));
		stmt = xc_memcopy(structField, Identifier(e->key),
		                  Sizeof(Identifier(e->key)));
	else
		// structvar[->|.]id = id;
		stmt = AssignStmt(structField, Identifier(e->key));

	hp->replBefcall = BlockList(hp->replBefcall, stmt);
}


/**
 * Handles struct field initialization for variables that are byref to a 
 * local copy. Used only for firstprivate variables in #target constructs.
 * A local copy of the original variable is created and its address is
 * passed on the struct.
 * Called from handle_byval()
 */
static void bylocalcopyref_replcode(stentry e, handopts_t *hp)
{
	aststmt fr;
	astexpr init, 
	        structField = hp->repl_structVarIsPointer ?
	                        PtrField(Identifier(hp->structName), e->key) :
	                        DotField(Identifier(hp->structName), e->key);

	init = FunctionCall(
	         IdentName("_ort_unmappedcopy_dev"), 
	         Comma3(
	           e->isarray ? Identifier(e->key) : UOAddress(Identifier(e->key)),
	           Sizeof(Identifier(e->key)), 
	           ast_expr_copy(hp->deviceexpr)
	         )
	       );        
	hp->replBefcall = BlockList(hp->replBefcall, 
	                                AssignStmt(ast_expr_copy(structField), init));
	/* Free allocation */
	fr = Expression(FunctionCall(
	                  IdentName("_ort_unmappedfree_dev"), 
	                  CommaList(structField,ast_expr_copy(hp->deviceexpr))
	                ));
	hp->repl_Uponreturn = hp->repl_Uponreturn ?
	                         BlockList(hp->repl_Uponreturn, fr) : fr;
}


/**
 * Handles struct field initialization for variables that are in a device data
 * environment
 */
static void repl_ddenv(setelem(vars) s, stentry orig, handopts_t *hp)
{
	astdecl tmp = decl_topointer(ast_decl_copy(orig->decl));
	ompxli  xl;              /* for initializing the offset field */
	astexpr off;
	
	/* xl will be NULL for injected globals like reduction/critical locks */
	xl = (ompxli)( (s->value.clause != OCNOCLAUSE) ? s->value.ptr : orig->pval );
	//assert(!e->isindevenv || xl != NULL);

	add_comment(&hp->replBefcall, "  /* moved to device data environment */");

	// struct[->|.]var = (<spec> *)_ort_host2med_addr(&var, devid);
	hp->replBefcall =
	  BlockList(
	    hp->replBefcall,
	    AssignStmt(
	      hp->repl_structVarIsPointer ?
	      PtrField(Identifier(hp->structName), orig->key) :
	      DotField(Identifier(hp->structName), orig->key),
	      CastedExpr(
	        Casttypename(
	          ast_spec_copy_nosc(orig->spec),
	          ast_xt_concrete_to_abstract_declarator(tmp)
	        ),
	        FunctionCall(
	          IdentName("_ort_host2med_addr"),
	  /* For pointer array sections, pass the pointer, not its address
	     s_ptrarrsec ? Identifier(orig->key) : UOAddress(Identifier(orig->key)) */
	          Comma2(
	            UOAddress(Identifier(orig->key)),
	            hp->deviceexpr ? 
	               ast_expr_copy(hp->deviceexpr) : numConstant(DFLTDEV_ALIAS)
	          )
	        )
	      )
	    )
	  );

	ast_decl_free(tmp);

	/* Offset field initialization (VVD) 
	 */
	if ((!orig->isindevenv && s->value.clause == OCNOCLAUSE) || !xl ||
	    xl->xlitype == OXLI_IDENT)
		off = ZeroExpr();
	else    /* Array section */
		if (xl->dim->next == NULL)   /* Beautify usual small (1-dim) cases */
		{
			if (xl->dim->lb->type == CONSTVAL && atoi(xl->dim->lb->u.str) == 0)
				off = ZeroExpr();
			else
				off = BinaryOperator(BOP_mul, 
				        Parenthesis( ast_expr_copy(xl->dim->lb) ), 
				        Sizeof(Deref(Identifier(s->key)))
				      );
		}
		else
			off = BinaryOperator(BOP_sub, 
			        Parenthesis( CastVoidStar(xc_xlitem_baseaddress(xl)) ),
			        CastVoidStar(Identifier(s->key))
			      );
			/* alternative:
			off = BinaryOperator(BOP_mul, 
			        Parenthesis( 
			          BinaryOperator(BOP_sub, 
			            xc_xlitem_baseaddress(xl), 
			            Identifier(s->key)
			          ) 
			        ),
			        Sizeof(Deref(Identifier(s->key)))
			      );
			*/

	// struct[->|.]_<var>_offset = <expr>
	hp->replBefcall =
	  BlockList(
	    hp->replBefcall,
	    AssignStmt(
	      hp->repl_structVarIsPointer ?
	        PtrField(Identifier(hp->structName),targstruct_offsetname(orig->key)):
	        DotField(Identifier(hp->structName),targstruct_offsetname(orig->key)),
	      off
	    )
	  );
}


/*
 * Non-struct-based construction
 */


/* byref: just pass pointers to the variables */
static void byref_replcode_ns(stentry orig, handopts_t *hp)
{
	astexpr arg;

	/* If threadprivate: var, else: &var
	 * No use in a #target construct (only indirectly, if it contains OpenMP).
	 */
	if (threadmode && orig->isthrpriv)    /* ... it is already a pointer */
		arg = Identifier(prefix_name_symbol(orig->key->name, NS_THRPRIV_PREFIX)); 
	else
		if (!xformingTarget && !inDeclTarget)
			arg = UOAddress(Identifier(orig->key));

	hp->replCallargs = hp->replCallargs ? Comma2(hp->replCallargs, arg) : arg;
}


static void bycopy_replcode_ns(stentry e, handopts_t *hp)
{
	astexpr arg;

	if (e->isarray)   /* Make a copy here and pass address to function */
	{
		symbol  copy = prefix_name_symbol(e->key->name, NS_BYCOPY_ARRAY_PREFIX);
		aststmt stmt;
		
		/* Add declaration: <type> copy[...] -- cloned from e */
		stmt = xform_clone_declaration_nosc(e->key, NULL, false, copy);
		hp->replDecls = hp->replDecls ? BlockList(hp->replDecls, stmt) : stmt;
		/* Add initializer: memcpy((void *) copy, (void *) id, sizeof(id)); */
		stmt = xc_memcopy(Identifier(copy), Identifier(e->key),
		                  Sizeof(Identifier(e->key)));
		hp->replBefcall = hp->replBefcall ? 
		                      BlockList(hp->replBefcall, stmt) : stmt;
		
		arg = Identifier(copy);
	}
	else
		arg = Identifier(e->key);

	hp->replCallargs = hp->replCallargs ? Comma2(hp->replCallargs, arg) : arg;
}


#if 0
static void repl_ddenv_ns(setelem(vars) s, stentry orig, handopts_t *hp)
{
	ompxli  xl;              /* for initializing the offset field */
	astexpr arg;
	
	/* xl will be NULL for injected globals like reduction/critical locks */
	xl = (ompxli)( (s->value.clause != OCNOCLAUSE) ? s->value.ptr : orig->pval );

	arg = FunctionCall(
	        IdentName("_ort_host2med_addr"),
	        Comma2(
	          UOAddress(Identifier(orig->key)),
	          hp->deviceexpr ? 
	             ast_expr_copy(hp->deviceexpr) : numConstant(DFLTDEV_ALIAS)
	        )
	      );
	hp->replCallargs = hp->replCallargs ? Comma2(hp->replCallargs, arg) : arg;

	/* Offset */
	if ((!orig->isindevenv && s->value.clause == OCNOCLAUSE) || !xl ||
	    xl->xlitype == OXLI_IDENT)
		arg = ZeroExpr();
	else    /* Array section */
		if (xl->dim->next == NULL)   /* Beautify usual small (1-dim) cases */
		{
			if (xl->dim->lb->type == CONSTVAL && atoi(xl->dim->lb->u.str) == 0)
				arg = ZeroExpr();
			else
				arg = BinaryOperator(BOP_mul, 
				        Parenthesis( ast_expr_copy(xl->dim->lb) ), 
				        Sizeof(Deref(Identifier(s->key)))
				      );
		}
		else
			arg = BinaryOperator(BOP_sub, 
			        Parenthesis( CastVoidStar(xc_xlitem_baseaddress(xl)) ),
			        CastVoidStar(Identifier(s->key))
			      );
	hp->replCallargs = Comma2(hp->replCallargs, arg);
}
#endif


/* * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                 *
 * Actions for constructing the new function       *
 *                                                 *
 * * * * * * * * * * * * * * * * * * * * * * * * * */


/*
 * Standard struct-based construction
 */


/**
 * Handles declaration and initialization of by reference variables in the
 * outlined function.
 * We initialize a pointer from the reference in the struct
 *
 */
static void byref_funccode(stentry e, handopts_t *hp)
{
	aststmt  tmp;

	if (threadmode && e->isthrpriv)
		tmp = tp_declaration(e, e->key,
		                     PtrField(Identifier(hp->structName), e->key), true);
	else
	{
		void (*adjust)(aststmt) = codetarg_get_adjuster(xformingFor, ADJ_VARDECL_STMT);

		// <usertype> <spec> (* var) = struct->var
		tmp = xform_clone_declaration_nosc(
			e->key,
			PtrField(Identifier(hp->structName), e->key),
			true,
			NULL
		);
		if (hp->deviceexpr && adjust)
			adjust(tmp);
		
		if (hp->oo->userType)
			ast_stmt_declordef_addspec(tmp, Usertype(Symbol(hp->oo->userType)));

		set_put(hp->func_Mkptrs, e->key);
	}
	hp->funcDecls = BlockList(hp->funcDecls, tmp);
}


/**
 * Handles declaration and initialization of by reference variables in the
 * outlined function.
 * The difference with byref_funccode() is that a local copy is created for
 * scalar variables, initialized form the original variable and copied 
 * back to it at the end. 
 * Pointers are regular scalars, too, but they are treated differently if 
 * they are used as array sections: different initialization and no copy-back.
 * Implicit zero-length array sections must be given to us (we cannot find it
 * outselves).
 * Finally, #declare-target (link) variables are excluded.
 */
static 
void func_byref_local(setelem(vars) s, stentry  e, handopts_t *hp, bool iszlas)
{
	aststmt stmt;
	astdecl tmpdecl = decl_topointer(ast_decl_copy(e->decl));
	astexpr init;
	ompxli  xl;
	bool    is_ptrarrsec;    /* true if an array section from a pointer */
	void (*adjust)(aststmt) = codetarg_get_adjuster(xformingFor,ADJ_VARDECL_STMT);
	
	if ((threadmode && e->isthrpriv) || !(hp->deviceexpr) || e->isarray || 
	    e->isindevenv == due2DECLTARG)
	{
		byref_funccode(e, hp);
		return;
	}

	/* xl will be NULL for injected globals like reduction/critical locks */
	xl = (ompxli)( (s->value.clause != OCNOCLAUSE) ? s->value.ptr : e->pval );
	//assert(!e->isindevenv || xl != NULL);
	
	is_ptrarrsec = (e->isindevenv || s->value.clause != OCNOCLAUSE) &&
	               xl && xl->xlitype == OXLI_ARRSEC && decl_ispointer(e->decl);

	// ((origtypecase *) struct->var)
	init = add_cast(
		PtrField(Identifier(hp->structName), e->key), 
		e->spec, e->decl, !is_ptrarrsec && !iszlas
	);

#if 0
	/* Local copy optimization disabled because of possible pointers to var.
	 * If there is no ZLAS pointing to this variable, then we could safely
	 * localize it.
	 */
	else
		init = DerefParen(
			       CastedExpr(
			         Casttypename(
			           ast_spec_copy_nosc(e->spec),
			           ast_xt_concrete_to_abstract_declarator(tmpdecl)
			         ),
			         init
			       )
			     );
#endif

	free(tmpdecl);

	// <spec> var = *(init)
	if (!is_ptrarrsec && !iszlas)
	{
		stmt = xform_clone_declaration_nosc(e->key, init, true, NULL);
		set_put(hp->func_Mkptrs, e->key);
	}
	else
		stmt = xform_clone_declaration_nosc(e->key, init, false, NULL);
	if (adjust)
		adjust(stmt);
	
	hp->funcDecls = BlockList(hp->funcDecls, stmt);
	
#if 0
	/* Local copy optimization disabled because of possible pointers to var */
	if (!hp->func_results)
		add_comment(&(hp->func_results), "/* copy back the results */");
	// *(init) = var
	if (!is_ptrarrsec && !iszlas)
		hp->func_results = BlockList(
		                     hp->func_results,
		                     AssignStmt(ast_expr_copy(init), Identifier(e->key))
		                   );
#endif
}


/**
 * Handles declaration and initialization of by value (by copy) variables in the
 * outlined function.
 * The struct has copies of the original variables. In case of array we use a
 * pointer to the struct variable to reserve space
 */
static void bycopy_funccode(stentry e, handopts_t *hp)
{
	astexpr init;
	aststmt stmt;
	void (*adjust)(aststmt) = codetarg_get_adjuster(xformingFor, ADJ_VARDECL_STMT);

	init = PtrField(Identifier(hp->structName), e->key);

	if (e->isarray)
	{
		if (!hp->deviceexpr) 
			init = UOAddress(Parenthesis(init));   // &(struct->var)

		//Use a pointer
		if (hp->deviceexpr)
		{
			// __DEVSPEC <spec> (* var) = &(struct->var)
			stmt = xform_clone_declaration_nosc(e->key, init, true,NULL);
			if (adjust) 
				adjust(stmt);
		}
			
		else
			// <spec> (* var) = &(struct->var)
			stmt = xform_clone_declaration_nosc(e->key, init, true, NULL);
		set_put(hp->func_Mkptrs, e->key);
	}
	else
	{
		if (hp->deviceexpr)
			init = DerefParen(init);  // *(init)
		stmt = xform_clone_declaration_nosc(e->key, init, false, NULL);
	}

	hp->funcDecls = BlockList(hp->funcDecls, stmt);
}


/**
 * Handles declaration and initialization of isdevptr variables in the
 * outlined kernel.
 * Clone of bycopy_funccode(), only for scalars, where the initalizer undergoes
 * address translation.
 */
static void bytranscopy_funccode(stentry e, handopts_t *hp)
{
	astexpr init;
	aststmt stmt;
	void (*adjust)(aststmt) = codetarg_get_adjuster(xformingFor,ADJ_VARDECL_STMT);

	/* The initializer: _dev_med2dev_addr(struct->var) */
	init = PtrField(Identifier(hp->structName), e->key);
	
	if (e->isarray)
		exit_error(1, "is_device_ptr cannot handle arrays ('%s')\n", e->key->name);
	/* <spec> var = <initializer> */
	stmt = xform_clone_declaration_nosc(e->key, init, false, NULL);
	if (decl_ispointer(e->decl) && adjust)
		adjust(stmt);
	hp->funcDecls = BlockList(hp->funcDecls, stmt);
}


/**
 * Handles declaration and initialization of by value (by name) variables in the
 * outlined function.
 * The struct holds references to the original variables so we make a copy.
 */
static void byname_funccode(stentry  e, handopts_t *hp)
{
	astexpr init;
	aststmt stmt;

	// *(struct->var)
	init = DerefParen( PtrField(Identifier(hp->structName), e->key) );

	if (e->isarray)
	{
		//Create a memcopy
		// <spec> var[size]
		stmt = xform_clone_declaration_nosc(e->key, NULL, false, NULL);

		if (hp->funcBefcode == NULL)
			add_comment(&(hp->funcBefcode),
			            "/* byvalue variable initializations */");
		// memcpy((void *) var, (void *) *(struct->var), sizeof(var))
		hp->funcBefcode = 
			BlockList(
			  hp->funcBefcode,
			  xc_memcopy(Identifier(e->key), init, Sizeof(Identifier(e->key)))
			);
	}
	else
		// <spec> var = *(struct->var)
		stmt = xform_clone_declaration_nosc(e->key, init, false, NULL);

	hp->funcDecls = BlockList(hp->funcDecls, stmt);
}


/*
 * Non-struct-based construction
 */


/* Never used for #target constructs */
static void byref_funccode_ns(stentry e, handopts_t *hp)
{
	aststmt stmt = NULL;
	astdecl param;

	if (threadmode && e->isthrpriv)
	{
		param = ParamDecl(ast_spec_copy_nosc(e->spec),   /* has changed name */
		                  decl_rename(ast_decl_copy(e->decl), e->key));
		stmt = tp_declaration(e, e->key,
		                     Identifier(
		                       prefix_name_symbol(e->key->name, 
		                                          NS_BYCOPY_ARRAY_PREFIX)
		                     ),
		                     true);
	}
	else
	{
		param = ParamDecl(ast_spec_copy_nosc(e->spec),
		                  decl_topointer(ast_decl_copy(e->decl)));
		set_put(hp->func_Mkptrs, e->key);
		stmt = NULL;
	}
	hp->func_params = hp->func_params ? 
	                  ParamList(hp->func_params, param) : param;
	if (stmt)
		hp->funcDecls = hp->funcDecls ? 
		                    BlockList(hp->funcDecls, stmt) : stmt;
}


/**
 * Handles declaration and initialization of by value (by copy) variables in the
 * outlined function.
 * We keep the function argument as-is, unless it is a target region, which
 * needs to be locally translated.
 */
static void bycopy_funccode_ns(stentry e, handopts_t *hp)
{
	aststmt stmt = NULL;
	astdecl param;
	void (*adjust)(aststmt) = codetarg_get_adjuster(xformingFor,ADJ_VARDECL_STMT);

	if (hp->deviceexpr)
		param = ParamDecl(ast_spec_copy_nosc(e->spec),
		                  decl_topointer(ast_decl_copy(e->decl)));
		// I think not: set_put(hp->func_Mkptrs, e->key);
	else
		param = ParamDecl(ast_spec_copy_nosc(e->spec), ast_decl_copy(e->decl));
	hp->func_params = hp->func_params ? ParamList(hp->func_params, param) : param;

	if (hp->deviceexpr)
	{
		/* __DEVSPEC <spec> (* var) = (origtypecase *) 
		 *                            _dev_med2dev_addr(param, sizeof(*param))
		 */
		symbol psym = prefix_name_symbol(e->key->name, "_tmp_");
		astexpr init = add_cast( 
		                  Identifier(psym), e->spec, e->decl, true
		               );
		stmt = xform_clone_declaration_nosc(e->key, init, true, NULL);
		if (adjust) 
			adjust(stmt);
	}
	
	if (stmt)
		hp->funcDecls = hp->funcDecls ? 
		                    BlockList(hp->funcDecls, stmt) : stmt;
}


static void byname_funccode_ns(stentry  e, handopts_t *hp)
{
	aststmt stmt = NULL, local;
	astdecl param;
	symbol  paramsym = prefix_name_symbol(e->key->name, NS_BYNAME_PREFIX);
	
	if (e->isarray)
	{
//		param = ParamDecl(ast_spec_copy_nosc(e->spec),  /* has changed name */
//		                  decl_rename(ast_decl_copy(e->decl), paramsym));
		param = ParamDecl(ast_spec_copy_nosc(e->spec),  /* has changed name */
		           decl_topointer(decl_rename(ast_decl_copy(e->decl), paramsym)));
		local = xform_clone_declaration_nosc(e->key, NULL, false, NULL);
		/* memcpy(local, param, sizeof(local)); */
		stmt = xc_memcopy(
		         Identifier(e->key), 
		         Deref(Identifier(paramsym)),
		         Sizeof(Identifier(e->key))
		       );
	}
	else
	{
		param = ParamDecl(ast_spec_copy_nosc(e->spec),  /* has changed name */
		             decl_topointer(decl_rename(ast_decl_copy(e->decl), paramsym)));
		/* clone declaration */
		local = xform_clone_declaration_nosc(e->key, Deref(Identifier(paramsym)), 
		                                     false, NULL);
	}

	hp->func_params = hp->func_params ? ParamList(hp->func_params, param) : param;
	hp->funcDecls = hp->funcDecls ? BlockList(hp->funcDecls, local) : local;
	if (stmt)
		hp->funcBefcode = hp->funcBefcode ? 
		                      BlockList(hp->funcBefcode, stmt) : stmt;
}



/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                                     *
 * Handlers coordinating the actions to construct the replacement code *
 * and the new function for each variable call-way.                    *
 *                                                                     *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


static void iterate_set(set(vars) s, handopts_t *hp, char *comment_type,
                        void (*handler)(setelem(vars), stentry, handopts_t *))
{
	setelem(vars) e;

	if (set_isempty(s))
		return;
	if (comment_type)
	{
		char comment[64];
		snprintf(comment, 64, "/* %s variables */", comment_type);
		add_comment(&hp->replBefcall, comment);
		add_comment(&hp->funcDecls, comment);
	}
	for (e = s->first; e; e = e->next)
		handler(e, symtab_get(stab, e->key, IDNAME), hp);
}


/* 
 * normal (non-mapped) variables handlers
 */

static void byref_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	stackelem(ompdirs) o = find_target_parent();

	/* (1) Creation of struct fields */
	struct_field(e, hp, true);

	/* (2) Prepare replacement code */
	if ((hp->oo->byref_type == BYREF_pointer)
	  || (e->scopelevel == 0)
	  || (e->ismap)
	  || (o && !o->data->ismasterworker))
		byref_replcode(e, hp);
	else
		byref_replcode_copyptr(e, hp);

	/* (3) Prepare the outlined function */
	byref_funccode(e, hp);
}


static void byref_handler_ns(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Prepare replacement code */
	byref_replcode_ns(e, hp);

	/* (2) Prepare the outlined function */
	byref_funccode_ns(e, hp);
}


void out_handle_byref(set(vars) s, handopts_t *hp)
{
	iterate_set(s, hp, "byref",  
			            hp->structbased ? byref_handler : byref_handler_ns);
}


static void byname_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Creation of struct fields */
	struct_field(e, hp, true);

	/* (2) Prepare replacement code */
	byref_replcode(e, hp);

	/* (3) Prepare the outlined function */
	byname_funccode(e, hp);
}


static void byname_handler_ns(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Prepare replacement code */
	byref_replcode_ns(e, hp);

	/* (2) Prepare the outlined function */
	byname_funccode_ns(e, hp);
}


static void bycopy_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Creation of struct fields */
	struct_field(e, hp, (hp->deviceexpr && s->value.clause != OCISDEVPTR));

	/* (2) Prepare the replacement code */
	if (hp->deviceexpr && s->value.clause != OCISDEVPTR)
		bylocalcopyref_replcode(e, hp);   /* firstprivate @ targets */
	else
		bycopy_replcode(e, hp);

	/* (3) Prepare the outlined function */
	if (s->value.clause == OCISDEVPTR)
		bytranscopy_funccode(e, hp);   /* OpenMP 4.5; converts the address */
	else
		bycopy_funccode(e, hp);
}


static void bycopy_handler_ns(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Prepare the replacement code */
	if (hp->deviceexpr && s->value.clause != OCISDEVPTR)
		bylocalcopyref_replcode(e, hp);   /* firstprivate @ targets */
	else
		bycopy_replcode_ns(e, hp);

	/* (2) Prepare the outlined function */
	if (s->value.clause == OCISDEVPTR)
		bytranscopy_funccode(e, hp);   /* OpenMP 4.5; converts the address */
	else
		bycopy_funccode_ns(e, hp);
}


static void byscalarcopy_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	if (e->isarray)
		byname_handler(s, e, hp);
	else
		bycopy_handler(s, e, hp);
}


static void byscalarcopy_handler_ns(setelem(vars) s, stentry e, handopts_t *hp)
{
	if (e->isarray)
		byname_handler_ns(s, e, hp);
	else
		bycopy_handler_ns(s, e, hp);
}



/* (VVD): in #target we handle firstprivate (byvalue) similar to bycopy for now.
 * In particular, we create a local copy @ the host (we need to since target
 * is nowadays a task) but we pass its value fully on the struct.
 * The best thing would be to just pass its address and let the kernel
 * initiate a transfer so as to get the copy's value from the host.
 * If we guarantee the mechanism, we will do it...
 * Within the kernel scalars are re-privatized (good) and arrays are
 * used through a pointer to the struct (probably not good). We may need
 * to re-privatize it.
 */
void out_handle_byval(set(vars) s, handopts_t *hp, char byvalue_type)
{
	switch (byvalue_type)
	{
		case BYVAL_byname:
			iterate_set(s, hp, "byvalue", 
			            hp->structbased ? byname_handler : byname_handler_ns);
			break;
		case BYVAL_bycopy:
			iterate_set(s, hp, "byvalue", 
			            hp->structbased ? bycopy_handler : bycopy_handler_ns);
			break;
		default:
			iterate_set(s, hp, "byvalue", 
			        hp->structbased ? byscalarcopy_handler : byscalarcopy_handler_ns);
	}
}


static void private_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	hp->funcDecls = 
		BlockList(hp->funcDecls, 
		          xform_clone_declaration_nosc(s->key, NULL, false, NULL));
}


static void out_handle_private(set(vars) s, handopts_t *hp)
{
	/*
	if (xformingTarget)    // These are map(alloc:) variables
	{
		iterate_set(s, hp, "alloc", alloc_handler);
		return;
	}
	*/
	if (!set_isempty(s))
	{
		add_comment(&(hp->funcDecls), "/* private variables */");
		iterate_set(s, hp, NULL, private_handler);
	}
}


static handopts_t *hpgrve;
astexpr _global_red_var_expr(symbol id)
{
	return Parenthesis(PtrField(Identifier(hpgrve->structName), id));
}
astexpr _global_inred_var_expr(symbol id)
{
	stentry e = symtab_get(stab, id, IDNAME);
	
	if (decl_ispointer(e->decl) || e->isarray)
		return DerefParen(PtrField(Identifier(hpgrve->structName), id));
	else
		return Parenthesis(PtrField(Identifier(hpgrve->structName), id));
}


void out_handle_reduction(set(vars) redvars, handopts_t *hp, aststmt b)
{
	static int    par_red_num = 0;
	static char   prl[128];
	setelem(vars) e;
	stentry       orig;
	ompclsubt_e   op;
	int           isptr, red = 0, tred = 0, inred = 0;
	ompxli        xl;
	astdecl       xlpfields;   /* For arrsecs with non-constant parameters */
	aststmt       xlpfinits;
	static set(xlitems) xlset = NULL;   /* reduction xlitems set form vars set */
	static set(xlitems) txlset = NULL;  /* task mod xlitems set form vars set */
	static set(xlitems) inxlset = NULL; /* in_reduction xlitems set */
	setelem(xlitems) xle;

	/*
	 * Note: Code is generated only for variables that are used inside the block
	 * This may cause issues with custom reduction code
	 */
	if (set_isempty(redvars) || b->type != OMPSTMT)
		return;
		
	/* Count number of plain reductions, task reductions and in_reductions */
	for (e = redvars->first; e; e = e->next)
		if (e->value.clause == OCINREDUCTION)
			inred++;
		else
			if (intvec_contains(e->value.clmods, OCM_task))
				tred++;
	red = set_size(redvars) - inred - tred;
	
	/* Comment */
	add_comment(&hp->replBefcall, "/* reduction variables */");
	add_comment(&hp->funcDecls, "/* reduction variables */");

	/* The name for a new lock that will be used for the reduction */
	snprintf(prl, 128, "_paredlock%d", par_red_num);

	if (oldReduction && red)  /* I.e. only for normal reductions */
	{
		/* Add a global definition for the lock (avoid using omp_lock_t) */
		bld_globalvar_add(Declaration(Speclist_right(
		                                StClassSpec(SPEC_static),
		                                Declspec(SPEC_void)
		                              ),
		                              Declarator(
		                                Pointer(),
		                                IdentifierDecl(Symbol(prl))
		                              )))->isindevenv = due2INJNOMAP; /* unmapped */

		/* Put "_ort_reduction_old_begin(_parelockN);" before the reduction code */
		hp->funcAftcode = FuncCallStmt(
		                     "_ort_reduction_old_begin",
		                     UOAddress(IdentName(prl))
		                   );
	}
	
	/* Start and end task reductions scope if needed */
	if (tred)
	{
		hp->replBefcall = BlockList(hp->replBefcall, tred_register_from_ompstmt(b));
		hp->repl_Uponreturn = hp->repl_Uponreturn ?
		  BlockList(hp->repl_Uponreturn, tred_register_from_ompstmt(b)) : 
		  tred_register_from_ompstmt(b);
	}
	
	if (red) set_init(xlitems, &xlset);
	if (tred) set_init(xlitems, &txlset);
	if (inred) set_init(xlitems, &inxlset);
	for (e = redvars->first; e; e = e->next)
	{
		orig = symtab_get(stab, e->key, IDNAME);
		if (orig->redop)
			op = orig->redop;
		else
			op = e->value.clsubt;               /* Get opid */
		isptr = decl_ispointer(orig->decl);   /* We may have ptr-based reduction */
		xl = (ompxli) e->value.ptr;
		xlpfields = NULL;
		xlpfinits = NULL;
		
		if (e->value.clause == OCREDUCTION || e->value.ismapred)
			xle = set_put(intvec_contains(e->value.clmods, OCM_task) ? txlset : xlset, 
			              e->key);
		else    /* in_reduction */
			xle = set_put(inxlset, e->key);
		xle->value.clause = e->value.clause;
		xle->value.clmods = intvec_copy(e->value.clmods);
		xle->value.clsubt = op;
		xle->value.xl = xl;

		/* (1) Creation of struct fields
		 */
		struct_field(orig, hp, true);
		struct_field_offset(orig, hp);
		
		/* (2) Initialization of struct fields
		 */
		byref_replcode(orig, hp);

		/* (3) Take care for array sections with non-constant parameters */
		arr_section_params_fields_inits(xl, hp->structName, e->key->name, 
		                                &xlpfields, &xlpfinits);
		if (xlpfields)
		{
			/* Add new fields to the struct */
			hp->structFields = (hp->structFields  == NULL) ?
				xlpfields : StructfieldList(hp->structFields, xlpfields);
			/* Add new field initialization statements */
			hp->replBefcall = BlockList(hp->replBefcall, xlpfinits);
			/* Get an array section replacement; we get a memory leak here
			 * since the replacement cannot be freed (since it will get used
			 * late in the generation of reduction code).
			 */
			xl = arr_section_replace_params(xl, hp->structName, e->key->name);
			xle->value.xl = xl;
		}
		
		/* (4) Declaration / initialization of function variables */
		if (orig->isarray || isptr)
		{
			hp->funcDecls = BlockList(       /* No initializer here */
			                  hp->funcDecls,
			                  isptr ?
			                    red_privatize_ptr2arr(e->key,xl,hp->structName) :
		                      xform_clone_declaration_nosc(e->key, NULL, false,NULL)
			                );
			/* We need explicit array initialization here */
			if (hp->funcBefcode == NULL)
				add_comment(&(hp->funcBefcode), "/* array reduction initializers */");
			hp->funcBefcode = BlockList(
			                    hp->funcBefcode,
			                    red_array_initializer(op, orig, xl)
			                  );
		}
		else
			hp->funcDecls = BlockList(
			                  hp->funcDecls,
			                  xform_clone_declaration_nosc(
			                    e->key,
			                    red_scalar_initializer(op, e->key), 
			                    false,
			                    NULL
			                  )
			                );

		/* (5) Reduction code */
		if (oldReduction && red)
			hp->funcAftcode = BlockList(
			                    hp->funcAftcode,
			                    red_generate_code(
			                      op, 
			                      xl,
			                      Parenthesis(
			                        PtrField(Identifier(hp->structName), e->key)
			                      )
			                    )
			                  );
		
		/* TODO
		 * Possibly free any temporary array (sections)
		 * Notice though that this has to be freed *after* the barrier (taskwait(2))
		 * So, it should be placed elsewhere, not here...
		 * Another trick would be to use alloca()-style allocations.
		 * For the moment, we have to do with memory leaks :-(
		 * 
		if ((xlpfinits = red_generate_deallocation(xl)) != NULL)
			hp->func_results = BlockList(hp->func_results, xlpfinits);
		 *
		 */
	}

	/* FIXME: if the set contains only in_reduction vaariables, the following
	 * will produce redundant (and bad) code.
	 */
	if (oldReduction && red)
		/* Put "_ort_reduction_old_end(_parelockN);" after the reduction code */
		hp->funcAftcode = BlockList(
		                    hp->funcAftcode,
		                    FuncCallStmt(
		                      "_ort_reduction_old_end",
		                      UOAddress(IdentName(prl))
		                    )
		                  );
	else
	{
		add_comment(&hp->funcAftcode, "/* reduce */");
		hpgrve = hp;
		if (red)    /* normal reductions */
			hp->funcAftcode = 
				BlockList(
				  hp->funcAftcode, 
				  red_generate_code_from_set(xlset, _global_red_var_expr)
				);
		if (tred)  /* task-modifier reductions (like for/sections) */
		{
			hp->funcBefcode = !hp->funcBefcode ? tred_register_from_ompstmt(b) :
				BlockList(
				  hp->funcBefcode, 
				  tred_register_from_ompstmt(b)
				);
			/* Quick and dirty: barrier + scope just before the actual reductions;
			 * after that reduce all thread copies, as normal.
			 */
			hp->funcAftcode = 
				Block5(
			    hp->funcAftcode,
			    verbit("/* end of task reductions scope */"),
				  BarrierCall(OMPIBAR_OMPIADDED),   /* OMPi-introduced barrier */
				  Call0_stmt("_ort_taskscope_end"),
				  red_generate_code_from_set(txlset, _global_red_var_expr)
				);
		}
		if (inred)
			hp->funcAftcode = 
				BlockList(
				  hp->funcAftcode, 
				  inred_generate_code_from_set(inxlset, _global_inred_var_expr)
				);
	}

	par_red_num++;
}


static void inline_byval_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	aststmt  tmp;

	//If array: <spec> *fip_var = &var, var;
	//else    : <spec> fip_var = var, var = fip_var;*/
	tmp = xc_firstprivate_declaration(e->key);
	hp->funcDecls = hp->funcDecls? BlockList(hp->funcDecls,tmp) : tmp;

	if (e->isarray)
	{
		char flvar[256];
		snprintf(flvar, 255, "_fip_%s", e->key->name);

		//memcpy((void *) var, (void *) *_fip_var, sizeof(var));
		tmp = xc_memcopy(Identifier(e->key),   /* *flvar */
		                 Deref(IdentName(flvar)),
		                 Sizeof(Identifier(e->key))
		                );

		if (hp->funcBefcode == NULL)
			add_comment(&(hp->funcBefcode),
			            "/* inlined byvalue variable initializations */");
		hp->funcBefcode = BlockList(hp->funcBefcode , tmp);
	}
}


/* Produces a list of byvalue declarations. Used for inlining task code
static void out_inline_byval(set(vars) s, handopts_t *hp)
{
	iterate_set(s, hp, "byvalue", inline_byval_handler);
}
 */


aststmt out_inline_firstprivate(set(vars) s, aststmt *varinits)
{
	handopts_t hp = { true, NULL, false, NULL, NULL, NULL, NULL, 
	                 NULL, NULL, NULL, NULL, NULL, NULL, NULL
	               };
	if (!set_isempty(s))
	{
		iterate_set(s, &hp, "byvalue", inline_byval_handler);
		if (varinits)
			*varinits = hp.funcBefcode;
	}
	return (hp.funcDecls);
}


aststmt out_inline_private(set(vars) s)
{
	handopts_t hp = { true, NULL, false, NULL, NULL, NULL, NULL, 
	                 NULL, NULL, NULL, NULL, NULL, NULL, NULL
	               };
	if (!set_isempty(s))
	{
		add_comment(&(hp.funcDecls), "/* inlined private variables */");
		iterate_set(s, &hp, NULL, private_handler);
	}
	return (hp.funcDecls);
}


/* 
 * mapped variables handlers
 */

static void mapall_handler(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Creation of struct fields
	*/
	struct_field(e, hp, true);
	struct_field_offset(e, hp);
	
	/* (2) Initialization of struct fields
	 */
	repl_ddenv(s, e, hp);

	/* (3) Initialization of function variables from struct fields
	 */
	// (VVD) - optimize byref by treating scalars as byvalueresult
	func_byref_local(s, e, hp, false);
}


/* need a bit different treatment for implicit zero-length array sections */
static void mapall_handler_zlas(setelem(vars) s, stentry e, handopts_t *hp)
{
	/* (1) Creation of struct fields
	*/
	struct_field(e, hp, true);
	struct_field_offset(e, hp);
	
	/* (2) Initialization of struct fields
	 */
	repl_ddenv(s, e, hp);

	/* (3) Initialization of function variables from struct fields
	 */
	// (VVD) - optimize byref by treating scalars as byvalueresult
	func_byref_local(s, e, hp, true);
}


void out_handle_mapvars(set(vars) s, handopts_t *hp, char *comment, bool iszlas)
{
	if (iszlas)
		iterate_set(s, hp, comment, mapall_handler_zlas);
	else
		iterate_set(s, hp, comment, mapall_handler);
}


/**
 * Repeats all visible struct/union/enum declarations
 *
 * @param globals   If true only copy globals else only copy non globals
 *
 * @return a copy of the declarations
 */
aststmt copy_sue_declarations(bool globals)
{
	stentry e;
	aststmt all = NULL, d;

	for (e = stab->top; e; e = e->stacknext)
	{
		if (!globals && e->scopelevel <= 1) break;   /* stop @ globals/funcparams */
		if (globals && e->scopelevel > 0) continue;  /* skip until globals */
		if (e->space == SUNAME || e->space == ENUMNAME)
			if (e->spec)
			{
				d = Declaration(ast_spec_copy_nosc(e->spec), ast_decl_copy(e->decl));
				all = (all) ? BlockList(d, all) : d;
			};
	}
	return (all);
}


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                                     *
 *  Main interface                                                     *
 *                                                                     *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


/**
 * Filter non global and copyin variables
 *
 * @param e the variable to check
 *
 * @return true if the variable is local or copyin
 */
bool set_filter_nonglobals_cpin(setelem(vars) e)
{
	return !(symtab_get(stab, e->key, IDNAME)->scopelevel == 0 && 
		       e->value.clause != OCCOPYIN);
}


void dbg_show_vars(set(vars) s, char *header)
{
	setelem(vars) e;
	fprintf(stderr, "%s\n", header);
	for (e = s->first; e; e = e->next)
		fprintf(stderr, "\t%s\n", e->key->name);
}


static void _outline_make_funcstmt(aststmt b, handopts_t hp, outcome_t *ret)
{
	symbol  structName = hp.oo->structName ? Symbol(hp.oo->structName) : NULL;
	symbol  structType = hp.oo->structType ? Symbol(hp.oo->structType) : NULL;
	symbol  functionName = Symbol(hp.oo->functionName);
	aststmt tmp;
	void    (*funcadjust)(aststmt) = codetarg_get_adjuster(xformingFor, ADJ_FUNCTION);

	ret->func_struct = NULL;

	ret->func_regcode = b;

	/* Add the code for copying results back to the struct (reduction/from) */
	ret->func_aftcode = hp.funcAftcode ? hp.funcAftcode : 
	                                      verbit("/* no other operations */");

	if (hp.funcDecls && hp.oo->usePointers)
	{
		ret->func_decls = hp.funcDecls;
		if (hp.structFields) /* Add the struct to the function */
		{
			// Define the struct & declare
			ret->func_struct = Declaration(
			                   SUdecl(SPEC_struct, structType, hp.structFields,NULL),
			                   InitDecl(
			                     Declarator(
			                       Pointer(),
			                       IdentifierDecl(structName)
			                     ),
			                     CastedExpr(
			                       Casttypename(
			                         SUdecl(SPEC_struct, structType, NULL, NULL),
			                         AbstractDeclarator(Pointer(), NULL)
			                       ),
			                       IdentName("__arg")
			                     )
			                   )
			                 );
			ret->func_decls = BlockList(ret->func_struct, ret->func_decls);
		}
		ret->func_befcode = hp.funcBefcode ? hp.funcBefcode : 
		                                      verbit("/* no initializations */");
	}
	else
	{
		ret->func_decls   = verbit("/* no local declarations */");
		ret->func_struct  = NULL;
		ret->func_befcode = verbit("/* no initializations */");
	}

	/* Repeat all visible non-global struct/union/enum declarations */
	if ((tmp = copy_sue_declarations(COPY_SUE_IGNORE_GLOBALS)) != NULL)
		ret->func_decls = BlockList(tmp, ret->func_decls);

	/* Add a return( (void *) 0 ) statement to avoid warnings */
	ret->func_return = (!hp.oo->usePointers) ? Return(NULL) : Return(NullExpr());
	
	ret->function = Compound(
	                  Block5(ret->func_decls, ret->func_befcode,ret->func_regcode, 
	                         ret->func_aftcode, ret->func_return)
	                );

	/* Define the new function.
	 *   static void *func ( void *__arg ) <body>
	 */
	ret->function = FuncDef(
	                 hp.oo->usePointers ? 
	                   Speclist_right(
	                       StClassSpec(SPEC_static),
	                       Declspec(SPEC_void)
	                   )
	                   : Declspec(SPEC_void),
	                 Declarator(
	                   hp.oo->usePointers ? Pointer() : NULL,
	                   FuncDecl(
	                     IdentifierDecl(functionName),
	                     hp.oo->structbased ?
	                       ParamDecl(
	                         Declspec(SPEC_void),
	                         Declarator(
	                           Pointer(),
	                           IdentifierDecl(Symbol("__arg"))
	                         )
	                       ) :
	                       (xformingFor == CODETARGID(vulkan)) ? NULL : hp.func_params
	                   )
	                 ),
	                 NULL, ret->function
	               );
	
	if (hp.oo->deviceexpr && funcadjust)
		funcadjust(ret->function);
}


static void _outline_make_replcode(aststmt *b, handopts_t hp, outcome_t *ret)
{
	aststmt tmp;
	astexpr tmpexpr;
	symbol  structName = hp.oo->structName ? Symbol(hp.oo->structName) : NULL;
	symbol  structType = hp.oo->structType ? Symbol(hp.oo->structType) : NULL;
	symbol  functionName = Symbol(hp.oo->functionName);
	void    (*sharedadjust)(aststmt) = codetarg_get_adjuster(xformingFor, ADJ_SHARED_STRUCT);

	ret->repl_struct = ret->repl_aftcall = NULL;

	/* Prepare the function call parameters
	 */
	tmpexpr = hp.oo->structbased ?
	            CastVoidStar( // (void *) structVariable/&structVariable/0
	              hp.structFields ?  // structVariable or 0
	              (hp.oo->structInitializer ? // structVariable or &structVariable
	                Identifier(structName) :
	                UOAddress(Identifier(structName))
	              ) :
	              ZeroExpr()
	            ) :
	            hp.replCallargs;

	if (hp.oo->functionCall)	
		ret->repl_funcall = 
			Expression(hp.oo->functionCall(functionName, tmpexpr));
	else
		ret->repl_funcall = FuncCallStmt(functionName->name, tmpexpr);
		
	/* Add any declarations and statements before and after the function call
	 */
	if (hp.structFields)   /* This also means that we are structbased */
	{
		/* Define the struct */
		tmp = Declaration(SUdecl(
		                    SPEC_struct, structType,
		                    ast_decl_copy(hp.structFields), NULL
		                  ),
		                  Declarator(
		                    (hp.oo->structInitializer ? Pointer() : NULL),
		                    IdentifierDecl(structName)
		                  )
						);

		if (!strcmp(hp.oo->structType, "__shvt__") && sharedadjust)
			sharedadjust(tmp);

		ret->repl_struct = ret->repl_decls = tmp;

		tmp = NULL;
		if (hp.oo->structInitializer)  /* initialize struct var if it exists */
			tmp = AssignStmt(Identifier(structName) , hp.oo->structInitializer);
		if (hp.replBefcall)  /* If we only have map(from:) this will be empty */
			tmp = tmp ? BlockList(tmp, hp.replBefcall) : hp.replBefcall;   
		ret->repl_befcall = tmp ? tmp : verbit("/* no initializations */");

		/* Add code to copy back byresult variables */
		ret->repl_aftcall = hp.repl_Uponreturn ? hp.repl_Uponreturn :
		                                        verbit("/* no other operations */");
	}
	else
	{
		if (hp.oo->structbased)
		{
			if (hp.oo->structInitializer)
				ast_expr_free(hp.oo->structInitializer);  // Free since we didn't use it
			ret->repl_decls   = verbit("/* no declarations needed */"); 
			ret->repl_befcall = verbit("/* no initializations */");
		}
		else
		{
			ret->repl_decls   = hp.replDecls ? 
			                   hp.replDecls : verbit("/* no declarations needed */"); 
			ret->repl_befcall = hp.replBefcall ?
			                   hp.replBefcall : verbit("/* no initializations */");
		}
		ret->repl_struct  = NULL;
		ret->repl_aftcall = verbit("/* no other operations */");
	}
	
	ret->replacement = Compound(Block4(ret->repl_decls, ret->repl_befcall, 
	                                   ret->repl_funcall, ret->repl_aftcall));

	ret->replacement->parent = (*b)->parent;
	*b = ret->replacement;
}


static void _outline_handle_vars(aststmt b, handopts_t *hp, set(vars) *usedvars)
{
	static set(vars) byref, byrefNonGlobal = NULL, pointers = NULL;

	// Clear the pointers set
	set_init(vars, &pointers);

	hp->func_Mkptrs = pointers;

	// Declare the private variables
	out_handle_private(usedvars[DCT_PRIVATE], hp);

	// Use the global variables directly or pass them using the new struct
	if (!hp->oo->global_byref_in_struct)
	{
		set_init(vars, &byrefNonGlobal);
		//Don't put global variables in the struct
		set_copy_filtered(byrefNonGlobal, usedvars[DCT_BYREF],
		                 set_filter_nonglobals_cpin);
		byref = byrefNonGlobal;
	}
	else
		byref = usedvars[DCT_BYREF];

	
	// Handle variables passed by reference
	out_handle_byref(byref, hp);
	// Handle variables passed by value
	out_handle_byval(usedvars[DCT_BYVALUE], hp, hp->oo->byvalue_type);

	// Handle reductions
	out_handle_reduction(usedvars[DCT_REDUCTION], hp, hp->oo->thestmt);

	// Mapped variables
	out_handle_mapvars(usedvars[DCT_MAPALLOC], hp, "mapalloc", false);
	out_handle_mapvars(usedvars[DCT_MAPTO], hp, "mapto", false);
	out_handle_mapvars(usedvars[DCT_MAPFROM], hp, "mapfrom", false);
	out_handle_mapvars(usedvars[DCT_MAPTOFROM], hp, "maptofrom", false);
	out_handle_mapvars(usedvars[DCT_DDENV], hp, "mappedalready", false);
	out_handle_mapvars(usedvars[DCT_ZLAS], hp, "zero-length arrsec", true);

	// Change the references to all the variables that are used as pointers
	if (hp->oo->usePointers)
		analyze_pointerize_vars(b, pointers);
}


/* Produces the struct-based wrapper for an outlined function, which 
 * initializes the devdata struct from the parameters.
 */
static 
void _outline_make_structs_kwrapper(outline_opts_t op, set(vars) devptrs, 
                                    outcome_t *ret)
{
	aststmt bindstruct;
	aststmt wrapr, body;
	str wrapperName = Strnew();
	aststmt sue = copy_sue_declarations(COPY_SUE_IGNORE_GLOBALS);
	bool emptyde = false;
	
	if (xformingForHOST)
		str_printf(wrapperName, "%swrapper_host_", op.functionName);
	else
		str_printf(wrapperName, "_kernel_wrapper_structs_");

	ret->wrapperName = str_string(wrapperName);

	/* 
	 * (1) Preparations (stmt body + var iteration) 
	 */
	if (ret->repl_struct)
	{
		body = gpuize_struct(ast_copy(ret->repl_struct), 
		                                 set_size(ret->usedvars[DCT_BYVALUE]));
		
		/* Not a pointer */
		ast_spec_free(body->u.declaration.decl->spec);
		body->u.declaration.decl->spec = NULL;

	}
	else
		body = verbit("/* no struct */");

	emptyde = (ret->repl_struct == NULL); // The data environment is empty
	
	// struct <structType> * __dd_tmp = (struct <structType> *) __devdata;
	body = 
	        BlockList(
	          body,
	          Declaration(
	            SUdecl(SPEC_struct, Symbol(op.structType), NULL, NULL), 
	            InitDecl(
	              Declarator(
	                Declspec(SPEC_star), IdentifierDecl(Symbol("__dd_tmp"))
	              ), 
	              UnaryOperator(UOP_paren, 
	                CastedExpr(
	                  Casttypename(SUdecl(SPEC_struct, Symbol(op.structType), NULL, NULL), 
	                  AbstractDeclarator(Declspec(SPEC_star), NULL)), 
	                  IdentName(WRAPPER_ARG_NAME)
	                )
	              )
	            )
	          )
	        );

	prepare_structs_wrapperinits(ret->usedvars, &body);

	/* 
	 * (2) Get the complete kernel wrapper stmt 
	 */
	bindstruct = xformingForHOST ? NULL : decltarg_kernel_struct_code();
    /* void * <wrapperName>(void * __devdata, void * __decl_data) */
	wrapr = BlockList(
	          FuncCallStmt(// _kernelFuncXX_(&_dev_data);
	            op.functionName, 
	            emptyde ? IdentName(WRAPPER_ARG_NAME) : UOAddress(IdentName("_dev_data"))
	          ), 
	          Return(NullExpr())
	        );

	if (bindstruct)
		wrapr = BlockList(// _bindFunc_(__decl_data);
		          Expression(
		            FunctionCall(IdentName("_bindFunc_"), IdentName("__decl_data"))
		          ),
		          wrapr
		        );

    if (body)
		wrapr = BlockList(body, wrapr);
	
	wrapr = FuncDef(
	          Declspec(SPEC_void),
	          Declarator(
	            Pointer(),
	            FuncDecl(
	              IdentifierDecl(Symbol(ret->wrapperName)),
	              (xformingForHOST)
	              ? ParamDecl(
	                     Declspec(SPEC_void),
	                     Declarator(
	                       Pointer(),
	                       IdentifierDecl(Symbol(WRAPPER_ARG_NAME))
	                     )
	                   )
	              : ParamList(
	                  ParamDecl(
	                    Declspec(SPEC_void),
	                    Declarator(
	                      Pointer(), IdentifierDecl(Symbol(WRAPPER_ARG_NAME))
	                    )
	                  ),
	                  ParamDecl(
	                    Declspec(SPEC_void),
	                    Declarator(Pointer(), IdentifierDecl(declstructArg))
	                  )
	                )
	            )
	          ),
	          NULL,
	          Compound(wrapr)
	        );

	if (bindstruct)
	{
		wrapr = BlockList(
			parse_and_declare_blocklist_string("void * _bindFunc_(void *__decl_data);"),
			wrapr
		);
	}

	if (sue)
		wrapr = BlockList(sue, wrapr);

	/* 
	 * (3) Add it to the wrapper stmtlist 
	 */
	ret->wrapper = ret->wrapper ? BlockList(ret->wrapper, wrapr) : wrapr;
}


/*
 * Produces the default wrapper for an outlined function, which initializes the 
 * devdata struct from the parameters:
 *
 *  _dev_data.x = ((origtype *) _dev_med2dev_addr(x, sizeof(*x)) - _x_offset);
 */
static 
void _outline_make_default_kwrapper(outline_opts_t op, set(vars) devptrs, 
                                    outcome_t *ret)
{
	aststmt wrapr, body;
	astdecl wrapr_params, dtmp;
	bool emptyde = false;
	ret->wrapperName = "_kernel_wrapper_default_";

	/* 
	 * (1) Preparations (stmt body + var iteration) 
	 */
	if (ret->repl_struct)
	{
		body = gpuize_struct(ast_copy(ret->repl_struct), 
		                                    set_size(ret->usedvars[DCT_BYVALUE]));
		/* Not a pointer */
		ast_spec_free(body->u.declaration.decl->spec);
		body->u.declaration.decl->spec = NULL;
	}
	else
		body = verbit("/* no struct */");

	wrapr_params = NULL;
	emptyde = (ret->repl_struct == NULL); // The data environment is empty

	prepare_default_wrapperparams(ret->usedvars, &wrapr_params, devptrs);
	prepare_default_wrapperinits(ret->usedvars, &body, op.deviceexpr != NULL);
	
	/* Pass #declare variable pointers as wrapper params */
	if (!set_isempty(declare_variables))
	{
		if (wrapr_params)
			wrapr_params = ParamList(decltarg_gpu_kernel_parameters(), 
											wrapr_params);
		else
			wrapr_params = decltarg_gpu_kernel_parameters();
	}
	
	/* 
	 * (2) Get the kernel wrapper stmt 
	 */
	void (*decladjust)(astdecl) = 
	        codetarg_get_adjuster(xformingFor, ADJ_DECLARATION);
	void (*kerneladjust)(aststmt) = 
	        codetarg_get_adjuster(xformingFor, ADJ_KERNEL_FUNC);
	
	dtmp = ParamDecl(
	         Declspec(SPEC_void), 
	         Declarator(Pointer(), IdentifierDecl(Symbol(WRAPPER_ARG_NAME)))
	       );
		   
	if (decladjust != NULL)
		decladjust(dtmp);

	if (wrapr_params)
		dtmp = ParamList(dtmp, wrapr_params);
	
	wrapr = FuncCallStmt(op.functionName, emptyde ? NullExpr() :
	                                    UOAddress(IdentName(DEVENV_STRUCT_NAME)));

	wrapr = BlockList(FuncCallStmt("_kernel_globals_init", NULL), wrapr);

	/* For OpenCL we need extra stuff to set the deviceid & manage local memory */
	if (xformingFor == CODETARGID(opencl))
	{
		/* Prepend three calls */
		wrapr = Block3(
		          FuncCallStmt("_ort_set_xtrainfo", IdentName("_xtrainfo")),
		          FuncCallStmt("_ort_set_local_mem", IdentName("_localmem")),
		          wrapr
		        );
		/* Pass an extra buffer in front of the normal arguments (@global space) */
		dtmp = ParamList(
			       ParamDecl(
			         Speclist_left(Usertype(Symbol("__global")),Declspec(SPEC_int)),
			         Declarator(Pointer(), IdentifierDecl(Symbol("_xtrainfo")))
			       ),
		         dtmp
		       );
		        
	#if OCL_PASS_LOCALMEM_AS_KERNEL_ARG /* This is when passing),an extra param */
		dtmp = ParamList(
		         ParamDecl(
		           Speclist_right(Usertype(Symbol("__local")), Declspec(SPEC_long)),
		           Declarator(
		             Declspec(SPEC_star), 
		             IdentifierDecl(Symbol("_localmem"))
		           )
		         ), 
		         dtmp
		       );
	#else                         /* This is when declaring within the wrapper */
		wrapr = BlockList(
		          Declaration(
		            Speclist_right(Usertype(Symbol("__local")), Declspec(SPEC_long)), 
		            Declarator(
			            NULL,
			            ArrayDecl(IdentifierDecl(Symbol("_localmem")), NULL, numConstant(1024))
		            )
		          ),
		          wrapr
		        );
	#endif
	}

	/* Add #declare target variable bindings */
	if (!set_isempty(declare_variables))
		wrapr = BlockList(decltarg_gpu_kernel_varinits(), wrapr);
	if (body)
		body = BlockList(body, wrapr);
	else
		body = wrapr;

	wrapr = FuncDef(
	          Declspec(SPEC_void), 
	          Declarator(
	            NULL, FuncDecl(IdentifierDecl(Symbol(ret->wrapperName)), dtmp)
	          ),
	          NULL,
	          Compound(body)
	        );

	if (kerneladjust)
		kerneladjust(wrapr);

	/* 
	 * (3) Add it to the wrapper stmtlist 
	 */
	ret->wrapper = ret->wrapper ? BlockList(ret->wrapper, wrapr) : wrapr;
}


/*
 * Produces a single or multiple wrappers for an outlined function,
 * based on the given options.
 */
static 
void _outline_make_kernelwrappers(outline_opts_t op, 
                                  set(vars) devptrs, outcome_t *ret)
{
	switch (op.wrapperType)
	{
		case WRAPPER_default:
			_outline_make_default_kwrapper(op, devptrs, ret);
			break;
		case WRAPPER_structs:
			_outline_make_structs_kwrapper(op, devptrs, ret);
			break;
		case WRAPPER_defstructs: /* do both */
			_outline_make_default_kwrapper(op, devptrs, ret);
			_outline_make_structs_kwrapper(op, devptrs, ret);
			break;
		case WRAPPER_none:
		default:
			break;
	}
}


outcome_t outline(aststmt *b, outline_opts_t oo, set(vars) *usedvars)
{
	symbol     structName = oo.structName ? Symbol(oo.structName) : NULL;
	outcome_t  ret;
	handopts_t  hp = { oo.structbased, structName, (oo.structInitializer != NULL), 
	                  NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 
	                  NULL, NULL, NULL, NULL
	                };

	ret.usedvars = usedvars;
	ret.wrapper = NULL;
	hp.deviceexpr = oo.deviceexpr;
	hp.oo = &oo;

	/* ====================================================
	 * (1) Iterate the used variables and store them to the 
	 *     appropriate sets
	 */
	_outline_handle_vars(*b, &hp, usedvars);

	/* ===================================
	 * (2) Assemble the function statement
	 */
	_outline_make_funcstmt(*b, hp, &ret);

	/* =============================================================
	 * (3) Assemble the replacement code region & do the replacement
	 */
	if (oo.makeReplCode)
		_outline_make_replcode(b, hp, &ret);

	// Last step
	ast_parentize(ret.function);

	return ret;
}


static vartype_t implicitDefaultByRef(setelem(vars) s, void *arg)
{
	return DCT_BYREF;
}

#define USEDVARS_PUT_CLV(x) \
	if (clexpr_var_has_initdecl(x) && xformingFor != CODETARGID(generic) && oo.deviceexpr) \
		set_put_unique(usedvars[DCT_UNSPECIFIED], Symbol(clexpr_var_name(x)));

outcome_t outline_OpenMP(aststmt *ompst, outline_opts_t oo)
{
	setelem(vars) e;
	set(vars)    *usedvars, copyinvars;
	outcome_t     ret;
	aststmt       d, commented_directive;
	str           st1 = Strnew();
	ompclause     def;
	stentry       fdecl;
	set(vars)  devptrs = set_new(vars);

	/* (1) Discover the variables used in block b */
	usedvars = analyze_used_vars(*ompst);

	/* If there are any copyin variables we need to include them no matter
	 * if they are used or not. We use a new set instead of putting them directly 
	 * into usedvars[DCT_BYREF] because xc_ompcon_get_vars doesn't check if the 
	 * variables already exist (it uses set_put() instead of set_put_unique()) 
	 * and we also need to mark them
	 */
	copyinvars = set_new(vars);
	xc_ompcon_get_vars((*ompst)->u.omp, OCCOPYIN, OC_DontCare, copyinvars);
	for (e = copyinvars->first; e; e = e->next)
		set_put_unique(usedvars[DCT_BYREF], e->key)->value.clause = OCCOPYIN;
	set_free_eff(copyinvars, _varselemfree);

	/* (2) Check for default clause */
	def = xc_ompcon_get_clause((*ompst)->u.omp, OCDEFAULT);

	// If default(none) is specified and we have implicit vars throw an error
	if (def&& def->subtype==OC_defnone && !set_isempty(usedvars[DCT_UNSPECIFIED]))
	{
		exit_error(1, "(%s) openmp error:\n\t"
		          "variable `%s' must be explicitely declared as shared/private\n\t"
		          "due to the default(none) clause at line %d.\n",
		          (*ompst)->file->name, usedvars[DCT_UNSPECIFIED]->first->key->name,
		          (*ompst)->u.omp->directive->l);
	}
	else
		if (def && def->subtype == OC_defshared)
			oo.implicitDefault = implicitDefaultByRef;

	USEDVARS_PUT_CLV(CLV_TEAMS_THREAD_LIMIT);
	USEDVARS_PUT_CLV(CLV_NUM_TEAMS_MIN);
	USEDVARS_PUT_CLV(CLV_NUM_TEAMS_MAX);
	USEDVARS_PUT_CLV(CLV_NUM_THREADS);

	/* (3) Move the implicit variables to the appropriate set */
	for (e = usedvars[DCT_UNSPECIFIED]->first; e; e = e->next)
		set_put(usedvars[oo.implicitDefault(e,oo.implicitDefault_args)], e->key)->value = e->value;

	/* (4) Remove the directive from the code */
	oo.thestmt = *ompst;
	d = *ompst;
	*ompst = (*ompst)->u.omp->body;
	(*ompst)->parent = d->parent;

	/* (5) Outline */
	ret = outline(ompst, oo, usedvars);

	/* (6) Put the directive in a comment */
	if (oo.addComment)
	{
		ast_ompdir_print(st1, (d->u.omp->directive));
		commented_directive = (cppLineNo) ?
							BlockList(
								verbit("/* (l%d) %s -- body moved below */",
									d->l, str_string(st1)),
								verbit("# %d \"%s\"", d->l, d->file->name)
							) :
							verbit("/* (l%d) %s -- body moved below */",
									d->l, str_string(st1));
		
			ast_stmt_in_place_prepend(ret.replacement, verbit("/* (l%d) %s */", d->l,
													str_string(st1)));
		ast_stmt_in_place_prepend(ret.func_regcode, commented_directive);
		str_free(st1);
	}

	/* (7) Add the new function to the appropriate output list */
	if (xformingForHOST)
		bld_outfuncs_add(Symbol(oo.functionName), ret.function,
		                 ast_get_enclosing_function(oo.thestmt));
	else
		if (xformingFunc)   /* otherwise we are in #target; see 10) below */
			codetargs_userfunc_add_outfunc(xformingFor, Symbol(oo.functionName), 
			    ret.function, xformingFunc);

	/* (8) Put the function declaration (not definition) in the symbol table */
	fdecl = symtab_insert_global(stab, Symbol(oo.functionName), FUNCNAME);
	fdecl->spec = ret.function->u.declaration.spec;
	fdecl->decl = ret.function->u.declaration.decl;

	if ((xformingTarget && !targetTask && !oo.deviceexpr) || inDeclTarget)
	{
		/* Outlined from a target region: make it a #declared function */
		fdecl->isindevenv = due2DECLTARG; /* could have due2INJECTED but no need */
		decltarg_add_calledfunc(fdecl->key);
		decltarg_bind_id(fdecl);
	}

	get_and_check_device_ptrs(d->u.omp, devptrs);
	
	/* (9) Free the WHOLE directive; unprocessed stuff will be left dangling.
	 *     That's why the ugly target hack.
	 */
	d->u.omp->body = NULL;   /* Make body NULL so as to free d easily */
	if (!xformingTarget)
		ast_free(d);           /* Get rid of the OmpStmt (target does it later) */

	/* (10) If it is a target region, add generated function to the kernel list.
	 *      Notice that when transforming for the host, the function is also 
	 *      added to the builder's output list (see above), so we must use a copy.
	 */
	if (xformingTarget && oo.deviceexpr)
		codetargs_kernel_set_kernelfunc(*xformingTarget, xformingFor, 
		              xformingForHOST ? ast_stmt_copy(ret.function) : ret.function);
	
	if (xformingTarget && !targetTask)
		if (stack_peep(ompdirectives)->data->dirtype == DCPARALLEL
		||  stack_peep(ompdirectives)->data->dirtype == DCTASK
		||  stack_peep(ompdirectives)->data->dirtype == DCTEAMS)
			codetargs_kernel_add_outfunc(*xformingTarget, xformingFor, ret.function);

	if (xformingTarget && oo.makeWrapper)
		_outline_make_kernelwrappers(oo, devptrs, &ret);

	return ret;
}


#if 0
/* Call this to do a plain, non-OpenMP outlining of a code block */
void outline_plain(aststmt *t)
{
	static int plainoutnum = 0;
	static outline_opts_t oo =
	{
		/* structbased             */  false,        
		/* functionName            */  "",           
		/* functionCall  (func)    */  NULL,         
		/* byvalue_type            */  BYVAL_byname, 
		/* byref_type              */  BYREF_pointer,
		/* byref_copyptr (2 funcs) */  NULL, NULL,   
		/* global_byref_in_struct  */  false,        
		/* structName              */  NULL,         
		/* structVariable          */  NULL,         
		/* structInitializer       */  NULL,         
		/* implicitDefault (func)  */  NULL, 
		/* implicitDefault (args)  */  NULL,
		/* deviceexpr              */  NULL,         
		/* addComment              */  true,         
		/* thestmt                 */  NULL,
		/* userType                */  NULL,
		/* usePointers             */  true,
		/* makeReplCode            */  true
	};
	set(vars) *usedvars;
	setelem(vars) e;
	outcome_t  op;
	aststmt    d;

	sprintf(oo.functionName, "_outlined%d", plainoutnum++);
	oo.thestmt = *t;

	/* Discover the variables used in block  */
	usedvars = analyze_used_vars(*t);
	/* Move them to the BYREF set */
	for (e = usedvars[DCT_UNSPECIFIED]->first; e; e = e->next)
		set_put(usedvars[DCT_BYREF], e->key)->value = e->value;

	oo.thestmt = *t;
	d = ast_get_enclosing_function(*t);
	op = outline(t, oo, usedvars);
	ast_stmt_in_place_prepend(d, op.function);  /* Place function wisely */
}
#endif
