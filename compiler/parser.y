%{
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

/* parser.y */

/*
 * 2010/11/10:
 *   dropped OpenMP-specific for parsing; fewer rules, less code
 * 2009/05/11:
 *   added AUTO schedule type
 * 2009/05/03:
 *   added ATNODE ompix clause
 */

#include <unistd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <stdarg.h>
#include <ctype.h>
#include <assert.h>
#include "scanner.h"
#include "ompi.h"
#include "ast.h"
#include "symtab.h"
#include "codetargs.h"
#include "ast_free.h"
#include "ast_copy.h"
#include "ast_vars.h"
#include "ast_print.h"
#include "ast_arith.h"
#include "x_clauses.h"
#include "str.h"

void    check_for_unknown_identifier(astexpr e);
void    check_uknown_var(char *name);
void    parse_error(int exitvalue, char *format, ...);
void    parse_warning(char *format, ...);
void    yyerror(const char *s);
void    check_for_main_and_declare(astspec s, astdecl d);
void    add_declaration_links(astspec s, astdecl d);
astdecl fix_known_typename(astspec s);
void    check_schedule(ompclsubt_e sched, intvec_t mods);
char    *strdupcat(char *first, char *second, int freethem);
int     mk_dirname_modifier(char *dirname);
int     check_data_reduction_modifiers(intvec_t v);
int     check_map_clause_modifiers(intvec_t);

aststmt pastree = NULL;       /* The generated AST */
aststmt pastree_stmt = NULL;  /* For when parsing statment strings */
astexpr pastree_expr = NULL;  /* For when parsing expression strings */
int     checkDecls = 1;       /* 0 when scanning strings (no context check) */
int     tempsave;
int     isTypedef  = 0;       /* To keep track of typedefs */
int     suDepth = 0;   /* To tell appart struct/union decls from their fields */

char    *parsingstring;       /* For error reporting when parsing string */

int     __has_target = 0;

//TODO this is not 100% correct (e.g. if returns lies in a dead code area).
/* Return and goto statements that lead outside the outlined region constitute
 * programmer errors and so we should stop the compilation. When simply 
 * analyzing vars (and not outlining) we ignore this rule.
 */
int     errorOnReturn = 0;
%}

%union {
  char      name[2048];  /* A general string */
  int       type;        /* A general integer */
  char     *string;      /* A dynamically allocated string (only for 2 rules) */
  symbol    symb;        /* A symbol */
  astexpr   expr;        /* An expression node in the AST */
  astspec   spec;        /* A declaration specifier node in the AST */
  astdecl   decl;        /* A declarator node in the AST */
  aststmt   stmt;        /* A statement node in the AST */
  asmop     asmo;        /* An asm operand */
  ompcon    ocon;        /* An OpenMP construct */
  ompdir    odir;        /* An OpenMP directive */
  ompclause ocla;        /* An OpenMP clause */
  omparrdim oasd;        /* An array section dimension/slice */
  ompxli    oxli;        /* OpenMP extended list items (ids/array secitons) */
  intvec_t  ivec;        /* integer vector */

  oxcon     xcon;        /* OMPi extensions */
  oxdir     xdir;
  oxclause  xcla;
}

//%expect 1       /* This is a S/R conflict due to optional attributes... */
//%error-verbose  /* deprecated */
//%define parse.error verbose

/* Start-symbol tokens (trick from bison manual) */
%token START_SYMBOL_EXPRESSION START_SYMBOL_BLOCKLIST START_SYMBOL_TRANSUNIT
%type <type> start_trick

/* C tokens */
%token <name> IDENTIFIER TYPE_NAME CONSTANT STRING_LITERAL
%token <name> PTR_OP INC_OP DEC_OP LEFT_OP RIGHT_OP LE_OP GE_OP EQ_OP NE_OP
%token <name> AND_OP OR_OP MUL_ASSIGN DIV_ASSIGN MOD_ASSIGN ADD_ASSIGN
%token <name> SUB_ASSIGN LEFT_ASSIGN RIGHT_ASSIGN AND_ASSIGN
%token <name> XOR_ASSIGN OR_ASSIGN SIZEOF ALIGNOF TYPEOF

%token <name> TYPEDEF EXTERN STATIC AUTO REGISTER RESTRICT
%token <name> CHAR SHORT INT LONG SIGNED UNSIGNED FLOAT DOUBLE
%token <name> CONST VOLATILE VOID INLINE
%token <name> UBOOL UCOMPLEX UIMAGINARY
%token <name> STRUCT UNION ENUM ELLIPSIS

%token <name> CASE DEFAULT IF ELSE SWITCH WHILE DO FOR
%token <name> GOTO CONTINUE BREAK RETURN

/* Hacks */
%token <name> __BUILTIN_VA_ARG __BUILTIN_OFFSETOF __BUILTIN_TYPES_COMPATIBLE_P
              __ATTRIBUTE__ __ASM__ PRAGMA_OTHER

/* OpenMP tokens */
%token <name> PRAGMA_OMP OMP_THREADPRIVATE OMP_PARALLEL OMP_SECTIONS
%token <name> OMP_NOWAIT OMP_ORDERED OMP_SCHEDULE OMP_STATIC OMP_DYNAMIC
%token <name> OMP_GUIDED OMP_RUNTIME OMP_AUTO OMP_SECTION OMP_AFFINITY
%token <name> OMP_SINGLE OMP_MASTER OMP_CRITICAL OMP_BARRIER OMP_ATOMIC
%token <name> OMP_FLUSH OMP_PRIVATE OMP_FIRSTPRIVATE
%token <name> OMP_LASTPRIVATE OMP_SHARED OMP_DEFAULT OMP_NONE OMP_REDUCTION
%token <name> OMP_COPYIN OMP_NUMTHREADS OMP_COPYPRIVATE OMP_FOR OMP_IF
       /* added @ OpenMP 3.0 */
%token <name> OMP_TASK OMP_UNTIED OMP_TASKWAIT OMP_COLLAPSE
       /* added @ OpenMP 3.1 */
%token <name> OMP_FINAL OMP_MERGEABLE OMP_TASKYIELD OMP_READ OMP_WRITE
%token <name> OMP_CAPTURE OMP_UPDATE OMP_MIN OMP_MAX
       /* added @ OpenMP 4.0 */
%token <name> OMP_PROCBIND OMP_CLOSE OMP_SPREAD OMP_SIMD OMP_INBRANCH
%token <name> OMP_NOTINBRANCH OMP_UNIFORM OMP_LINEAR OMP_ALIGNED OMP_SIMDLEN
%token <name> OMP_SAFELEN OMP_DECLARE OMP_TARGET OMP_TARGETDATA 
%token <name> OMP_TARGETUPDATE OMP_DEVICE OMP_MAP
%token <name> OMP_ALLOC OMP_TO OMP_FROM OMP_TOFROM OMP_END OMP_TEAMS
%token <name> OMP_DISTRIBUTE OMP_NUMTEAMS OMP_THREADLIMIT OMP_DISTSCHEDULE
%token <name> OMP_DEPEND OMP_IN OMP_OUT OMP_INOUT OMP_TASKGROUP OMP_SEQ_CST
%token <name> OMP_CANCEL OMP_INITIALIZER OMP_CANCELLATIONPOINT
%token <name> OMP_DECLARETARGET OMP_ENDDECLARETARGET
       /* added @ OpenMP 4.5 */
%token <name> OMP_HINT OMP_SOURCE OMP_SINK OMP_RELEASE OMP_DELETE OMP_ALWAYS
%token <name> OMP_IS_DEVICE_PTR OMP_USE_DEVICE_PTR OMP_TARGETENTERDATA
%token <name> OMP_TARGETEXITDATA OMP_PRIORITY OMP_TASKLOOP OMP_THREADS OMP_LINK
%token <name> OMP_DEFAULTMAP OMP_SCALAR OMP_MONOTONIC OMP_NONMONOTONIC
       /* added @ OpenMP 5.0 */
%token <name> OMP_INREDUCTION OMP_TASKREDUCTION OMP_INSCAN OMP_REQUIRES 
%token <name> OMP_REVERSE_OFFLOAD OMP_UNIFIED_ADDRESS OMP_UNIFIED_SHARED_MEMORY
%token <name> OMP_ATOMIC_DEFAULT_MEM_ORDER OMP_ACQ_REL OMP_ACQUIRE OMP_RELAXED 
%token <name> OMP_DYNAMIC_ALLOCATORS
       /* added @ OpenMP 5.1 */	
%token <name> OMP_PRIMARY OMP_MASKED OMP_FILTER OMP_COMPARE OMP_WEAK OMP_FAIL
%token <name> OMP_ERROR OMP_COMPILATION OMP_EXECUTION OMP_SEVERITY OMP_FATAL 
%token <name> OMP_WARNING OMP_MESSAGE OMP_AT

/* new-directive.sh:tokens */
/* new-clause.sh:tokens */

/* C non-terminals */
%type <symb>   enumeration_constant
%type <string> string_literal
%type <expr>   primary_expression
%type <expr>   postfix_expression
%type <expr>   argument_expression_list
%type <expr>   unary_expression
%type <type>   unary_operator
%type <expr>   cast_expression
%type <expr>   multiplicative_expression
%type <expr>   additive_expression
%type <expr>   shift_expression
%type <expr>   relational_expression
%type <expr>   equality_expression
%type <expr>   AND_expression
%type <expr>   exclusive_OR_expression
%type <expr>   inclusive_OR_expression
%type <expr>   logical_AND_expression
%type <expr>   logical_OR_expression
%type <expr>   conditional_expression
%type <expr>   assignment_expression
%type <type>   assignment_operator
%type <expr>   expression
%type <expr>   constant_expression
%type <stmt>   declaration
%type <spec>   declaration_specifiers
%type <decl>   init_declarator_list
%type <decl>   init_declarator
%type <spec>   storage_class_specifier
%type <spec>   type_specifier
%type <spec>   struct_or_union_specifier
%type <type>   struct_or_union
%type <decl>   struct_declaration_list
%type <decl>   struct_declaration
%type <spec>   specifier_qualifier_list
%type <decl>   struct_declarator_list
%type <decl>   struct_declarator
%type <spec>   enum_specifier
%type <spec>   enumerator_list
%type <spec>   enumerator
%type <spec>   type_qualifier
%type <spec>   function_specifier
%type <decl>   declarator
%type <decl>   declarator_and_maybe_attributes
%type <decl>   declarator_and_maybe_attributes_asm
%type <decl>   direct_declarator
%type <spec>   pointer
%type <spec>   type_qualifier_list
%type <decl>   parameter_type_list
%type <decl>   parameter_list
%type <decl>   parameter_declaration
%type <decl>   identifier_list
%type <decl>   type_name
%type <decl>   abstract_declarator
%type <decl>   direct_abstract_declarator
%type <symb>   typedef_name
%type <expr>   initializer
%type <expr>   initializer_list
%type <expr>   designation
%type <expr>   designator_list
%type <expr>   designator
%type <stmt>   statement
%type <stmt>   statement_for_labeled
%type <stmt>   labeled_statement
%type <stmt>   compound_statement
%type <stmt>   block_item_list
%type <stmt>   block_item
%type <stmt>   expression_statement
%type <stmt>   selection_statement
%type <stmt>   iteration_statement
%type <stmt>   iteration_statement_for
%type <stmt>   jump_statement
%type <stmt>   translation_unit
%type <stmt>   external_declaration
%type <stmt>   function_definition
%type <stmt>   normal_function_definition
%type <stmt>   oldstyle_function_definition
%type <stmt>   declaration_list

/* non-C */
%type <expr>   labellist
%type <expr>   asm_clobbers
%type <asmo>   asm_inoperand
%type <asmo>   asm_input
%type <asmo>   asm_outoperand
%type <asmo>   asm_output
%type <spec>   asm_qualifier
%type <spec>   asm_qualifiers
%type <stmt>   asm_stmtrest
%type <stmt>   asm_statement
%type <spec>   asm_asmname
%type <spec>   attribute_optseq
%type <spec>   attribute_seq
%type <spec>   attribute

/* OpenMP non-terminals */
%type <ocon>   openmp_construct
%type <ocon>   openmp_directive
%type <stmt>   structured_block
%type <ocon>   parallel_construct
%type <odir>   parallel_directive
%type <ocla>   parallel_clause_optseq
%type <ocla>   parallel_clause
%type <ocla>   unique_parallel_clause
%type <ocon>   for_construct
%type <ocla>   for_clause_optseq
%type <odir>   for_directive
%type <ocla>   for_clause
%type <ocla>   unique_for_clause
%type <type>   schedule_kind
%type <ocon>   sections_construct
%type <ocla>   sections_clause_optseq
%type <odir>   sections_directive
%type <ocla>   sections_clause
%type <stmt>   section_scope
%type <stmt>   section_sequence
%type <odir>   section_directive
%type <ocon>   single_construct
%type <ocla>   single_clause_optseq
%type <odir>   single_directive
%type <ocla>   single_clause
%type <ocon>   parallel_for_construct
%type <ocla>   parallel_for_clause_optseq
%type <odir>   parallel_for_directive
%type <ocla>   parallel_for_clause
%type <ocon>   parallel_sections_construct
%type <ocla>   parallel_sections_clause_optseq
%type <odir>   parallel_sections_directive
%type <ocla>   parallel_sections_clause
%type <ocon>   master_construct
%type <odir>   master_directive
%type <ocon>   critical_construct
%type <odir>   critical_directive
%type <symb>   region_phrase
%type <odir>   barrier_directive
%type <ocon>   atomic_construct
%type <odir>   atomic_directive
%type <odir>   flush_directive
%type <decl>   flush_vars
%type <ocon>   ordered_construct
%type <odir>   ordered_directive_full
%type <odir>   threadprivate_directive
%type <ocla>   procbind_clause
%type <decl>   variable_list
%type <decl>   thrprv_variable_list
%type <ocla>   num_threads_clause
%type <ocla>   copyin_clause
%type <ocla>   nowait_clause
%type <ocla>   ordered_clause
%type <ocla>   schedule_clause
    /* added @ OpenMP V3.0 */
%type <ocon>   task_construct
%type <odir>   task_directive
%type <ocla>   task_clause_optseq
%type <ocla>   task_clause
%type <ocla>   unique_task_clause
%type <odir>   taskwait_directive
%type <odir>   taskyield_directive
%type <ocla>   data_default_clause
%type <ocla>   data_privatization_clause
%type <ocla>   data_privatization_in_clause
%type <ocla>   data_privatization_out_clause
%type <ocla>   data_sharing_clause
%type <ocla>   data_reduction_clause
    /* added @ OpenMP V3.1 */
%type <ocla>   atomic_clause_optseq
%type <ocla>   atomic_clause
    /* added @ OpenMP V4.0 */
%type <stmt>   declaration_definition
%type <stmt>   function_statement
%type <stmt>   declarations_definitions_seq
%type <ocon>   simd_construct
%type <odir>   simd_directive
%type <ocla>   simd_clause_optseq
%type <ocla>   simd_clause
%type <ocla>   unique_simd_clause
%type <ocon>   declare_simd_construct
%type <ocla>   seq_cst_clause
//TODO declare_simd_directive_seq
%type <odir>   declare_simd_directive
%type <ocla>   declare_simd_clause_optseq
%type <ocla>   declare_simd_clause
%type <ocon>   for_simd_construct
%type <odir>   for_simd_directive
%type <ocla>   for_simd_clause_optseq
%type <ocla>   for_simd_clause
%type <ocla>   safelen_clause
%type <ocon>   parallel_for_simd_construct
%type <odir>   parallel_for_simd_directive
%type <ocla>   parallel_for_simd_clause_optseq
%type <ocla>   parallel_for_simd_clause
%type <ocon>   target_data_construct
%type <odir>   target_data_directive
%type <ocla>   target_data_clause_optseq
%type <ocla>   target_data_clause
%type <ocla>   device_clause
%type <ocla>   map_clause
%type <type>   map_modifier
%type <type>   map_type
%type <ocon>   target_construct
%type <odir>   target_directive
%type <ocla>   target_clause_optseq
%type <ocla>   target_clause
%type <ocla>   unique_target_clause
%type <odir>   target_update_directive
%type <ocla>   target_update_clause_seq
%type <ocla>   target_update_clause
%type <ocla>   motion_clause
%type <ocon>   teams_construct
%type <odir>   teams_directive
%type <ocla>   teams_clause_optseq
%type <ocla>   teams_clause
%type <ocla>   unique_teams_clause
%type <ocla>   numteams_args
%type <ocla>   thread_limit_clause
%type <ocon>   distribute_construct
%type <odir>   distribute_directive
%type <ocla>   distribute_clause_optseq
%type <ocla>   distribute_clause
%type <ocla>   unique_distribute_clause
%type <ocon>   distribute_simd_construct
%type <odir>   distribute_simd_directive
%type <ocla>   distribute_simd_clause_optseq
%type <ocla>   distribute_simd_clause
%type <ocon>   distribute_parallel_for_construct
%type <odir>   distribute_parallel_for_directive
%type <ocla>   distribute_parallel_for_clause_optseq
%type <ocla>   distribute_parallel_for_clause
%type <ocon>   distribute_parallel_for_simd_construct
%type <odir>   distribute_parallel_for_simd_directive
%type <ocla>   distribute_parallel_for_simd_clause_optseq
%type <ocla>   distribute_parallel_for_simd_clause
%type <ocon>   target_teams_construct
%type <odir>   target_teams_directive
%type <ocla>   target_teams_clause_optseq
%type <ocla>   target_teams_clause
%type <ocon>   target_parallel_construct
%type <odir>   target_parallel_directive
%type <ocla>   target_parallel_clause_optseq
%type <ocla>   target_parallel_clause
%type <ocon>   target_parallel_for_construct
%type <ocla>   target_parallel_for_clause_optseq
%type <odir>   target_parallel_for_directive
%type <ocla>   target_parallel_for_clause
%type <ocon>   teams_distribute_construct
%type <odir>   teams_distribute_directive
%type <ocla>   teams_distribute_clause_optseq
%type <ocla>   teams_distribute_clause
%type <ocon>   teams_distribute_simd_construct
%type <odir>   teams_distribute_simd_directive
%type <ocla>   teams_distribute_simd_clause_optseq
%type <ocla>   teams_distribute_simd_clause
%type <ocon>   target_teams_distribute_construct
%type <odir>   target_teams_distribute_directive
%type <ocla>   target_teams_distribute_clause_optseq
%type <ocla>   target_teams_distribute_clause
%type <ocon>   target_teams_distribute_simd_construct
%type <odir>   target_teams_distribute_simd_directive
%type <ocla>   target_teams_distribute_simd_clause_optseq
%type <ocla>   target_teams_distribute_simd_clause
%type <ocon>   teams_distribute_parallel_for_construct
%type <odir>   teams_distribute_parallel_for_directive
%type <ocla>   teams_distribute_parallel_for_clause_optseq
%type <ocla>   teams_distribute_parallel_for_clause
%type <ocon>   target_teams_distribute_parallel_for_construct
%type <odir>   target_teams_distribute_parallel_for_directive
%type <ocla>   target_teams_distribute_parallel_for_clause_optseq
%type <ocla>   target_teams_distribute_parallel_for_clause
%type <ocon>   teams_distribute_parallel_for_simd_construct
%type <odir>   teams_distribute_parallel_for_simd_directive
%type <ocla>   teams_distribute_parallel_for_simd_clause_optseq
%type <ocla>   teams_distribute_parallel_for_simd_clause
%type <ocon>   target_teams_distribute_parallel_for_simd_construct
%type <odir>   target_teams_distribute_parallel_for_simd_directive
%type <ocla>   target_teams_distribute_parallel_for_simd_clause_optseq
%type <ocla>   target_teams_distribute_parallel_for_simd_clause
%type <ocla>   unique_single_clause
%type <ocla>   aligned_clause
%type <ocla>   linear_clause
%type <expr>   optional_expression
%type <ocla>   uniform_clause
%type <ocla>   inbranch_clause
%type <ocon>   declare_target_construct
%type <odir>   declare_target_directive
%type <odir>   end_declare_target_directive
%type <ocla>   to_clause
%type <ocla>   from_clause
%type <type>   dependence_type
%type <ocon>   taskgroup_construct
%type <odir>   taskgroup_directive
%type <odir>   cancel_directive
%type <odir>   cancellation_point_directive
%type <ocla>   construct_type_clause
%type <type>   reduction_identifier
%type <type>   reduction_type_list // TODO
%type <ocla>   initializer_clause_opt
%type <ocla>   depend_clause
%type <ocla>   if_clause
%type <ocla>   collapse_clause
%type <oxli>   variable_array_section_list
%type <oxli>   varid_or_array_section
%type <oasd>   array_section_slice_list
%type <oasd>   array_section_slice
%type <type>   procbind_policy
    /* added @ OpenMP V4.5 */
%type <odir>   ordered_directive_standalone
%type <oxli>   funcname_variable_array_section_list
%type <oxli>   funcvarid_or_array_section
%type <odir>   declare_target_directive_v45
%type <ocla>   declare_target_clause_optseq
%type <ocla>   unique_declare_target_clause
%type <ocla>   decltarg_to_clause_args
%type <ocla>   link_clause_args
%type <odir>   target_enter_data_directive
%type <ocla>   target_enter_data_clause_seq
%type <ocla>   target_enter_data_clause
%type <odir>   target_exit_data_directive
%type <ocla>   target_exit_data_clause_seq
%type <ocla>   target_exit_data_clause
%type <ocla>   defaultmap_clause
%type <ocla>   use_device_ptr_clause
%type <ocla>   is_device_ptr_clause
%type <ocla>   hint_clause
%type <ocla>   ordered_clause_optseq_full
%type <ocla>   ordered_clause_type_full
%type <ocla>   ordered_clause_optseq_standalone
%type <ocla>   ordered_clause_depend_sink
%type <type>   schedule_mod
%type <ivec>   schedule_mod_seq
%type <expr>   sink_vec
%type <expr>   sink_vec_elem
%type <ivec>   map_modifier_seq
%type <ocla>   release_clause
    /* added @ OpenMP V5.0 */
%type <ocla>   inreduction_clause
%type <ocla>   taskreduction_clause
%type <ocla>   taskgroup_clause_optseq
%type <ivec>   data_reduction_modifier_seq
%type <type>   data_reduction_modifier
%type <odir>   requires_directive
%type <ocla>   requires_clause_optseq
%type <ocla>   unique_requires_clause
%type <ocla>   atomic_default_mem_order_clause
%type <ocla>   memory_order_clause
%type <ocla>   acq_rel_clause
%type <ocla>   acquire_clause
%type <ocla>   relaxed_clause
%type <ocla>   reverse_offload_clause
%type <ocla>   unified_address_clause
%type <ocla>   unified_shared_memory_clause
%type <ocla>   dynamic_allocators_clause
%type <type>   defmemorder_type
    /* added @ OpenMP V5.1 */
%type <odir>   error_directive
%type <ocon>   masked_construct
%type <odir>   masked_directive
%type <ocla>   masked_clause_opt
%type <ocla>   filter_clause
%type <ocla>   error_clause_seq
%type <ocla>   error_clause
%type <ocla>   at_clause
%type <ocla>   severity_clause
%type <ocla>   message_clause
%type <type>   at_action
%type <type>   severity_level
%type <type>   fail_memmodel
    /* added @ OpenMP V5.2 */
%type <type>   dirname_modifier
%type <type>   dirname_modifier_opt
%type <expr>   paren_dirnamemod_and_expr /* tricks to handle modifiers */
%type <expr>   paren_dirnamemod_and_optexpr
%type <ocla>   paren_dirnamemod_and_varlist
%type <ocla>   paren_dirnamemod_and_xlist
%type <type>	 paren_dirnamemod_maybe
    /*
clause := clause-name | clause-name( clause-argument-specification )
clause-argument-specification := clause-argument-list | 
                                 modifier-specification-list : clause-argument-list |
                                 clause-argument-list : modifier-specification-list
clause-argument-list := argument-name [, argument-name [, ...]]
modifier-specification-list := modifier-name [, modifier-name [, ...]] 
    */
/* new-directive.sh:types */
/* new-clause.sh:types */
/* TODO
%type <ocon>   taskloop_construct
%type <odir>   taskloop_directive
%type <ocon>   taskloop_simd_construct
%type <odir>   taskloop_simd_directive

%type <ocon>   target_parallel_for_simd_construct
%type <ocla>   target_parallel_for_simd_clause_optseq
%type <odir>   target_parallel_for_simd_directive
%type <ocla>   target_parallel_for_simd_clause

%type <ocon>   target_simd_construct
%type <ocla>   target_simd_clause_optseq
%type <odir>   target_simd_directive
%type <ocla>   target_simd_clause
*/

/*
 * OMPi-extensions
 */

/* Tokens */
%token <name> PRAGMA_OMPIX OMPIX_TASKDEF
%token <name> OMPIX_TASKSYNC OMPIX_UPONRETURN OMPIX_ATNODE OMPIX_DETACHED
%token <name> OMPIX_ATWORKER OMPIX_TASKSCHEDULE OMPIX_STRIDE OMPIX_START
%token <name> OMPIX_SCOPE OMPIX_NODES OMPIX_WORKERS OMPIX_LOCAL OMPIX_GLOBAL
%token <name> OMPIX_HERE OMPIX_REMOTE OMPIX_HINTS
%token <name> OMPIX_TIED OMPIX_PROCEXTERN
%token <name> OMPIX_TAG

/* Non-terminals */
%type <xcon>   ompix_construct
%type <xcon>   ompix_directive
%type <xcon>   ox_taskdef_construct
%type <xdir>   ox_taskdef_directive
%type <xcla>   ox_taskdef_clause_optseq
%type <xcla>   ox_taskdef_clause
%type <decl>   ox_variable_size_list
%type <decl>   ox_variable_size_elem
%type <xcon>   ox_task_construct
%type <xdir>   ox_task_directive
%type <xcla>   ox_task_clause_optseq
%type <xcla>   ox_task_clause
%type <xdir>   ox_tasksync_directive
%type <xdir>   ox_taskschedule_directive
%type <xcla>   ox_taskschedule_clause_optseq
%type <xcla>   ox_taskschedule_clause
%type <type>   ox_scope_spec
%type <xcon>   ox_procextern_construct
%type <xdir>   ox_procextern_directive
%type <decl>   extern_variable_list
%type <xcon>   ox_tag_construct
%type <xdir>   ox_tag_directive
%type <xcla>   ox_tag_clause
%type <ocla>   tag_clause

%right NOELSE ELSE  /* Right assoc. to fix if-then-else shift/reduce conflict */
%right __ATTRIBUTE__ MULTIATTR   /* Fix a similar conflict with attribute seq */

%%

/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *     THE RULES                                                 *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */

start_trick:
    translation_unit                        { /* to avoid warnings */ }
  | START_SYMBOL_EXPRESSION expression      { pastree_expr = $2; }
  | START_SYMBOL_BLOCKLIST block_item_list  { pastree_stmt = $2; }
  | START_SYMBOL_TRANSUNIT translation_unit { pastree_stmt = $2; }
;



/* -------------------------------------------------------------------------
 * ---------- ISO/IEC 9899:1999 A.1 Lexical grammar ------------------------
 * -------------------------------------------------------------------------
 */

/* -------------------------------------------------------------------------
 * ---------- ISO/IEC 9899:1999 A.1.5 Constants ----------------------------
 * -------------------------------------------------------------------------
 */

/* ISO/IEC 9899:1999 6.4.4.3 */
enumeration_constant:
    IDENTIFIER
    {
      symbol s = Symbol($1);
      if (checkDecls)
      {
        if ( symtab_get(stab, s, LABELNAME) )  /* NOT a type name */
          parse_error(-1, "enum symbol '%s' is already in use.", $1);
        symtab_put(stab, s, LABELNAME);
      }
      $$ = s;
    }
;


/* -------------------------------------------------------------------------
 * ---------- ISO/IEC 9899:1999 A.1.6 String literals ----------------------
 * -------------------------------------------------------------------------
 */

/* ISO/IEC 9899:1999 6.4.5 */
string_literal:
    STRING_LITERAL
    {
      $$ = strdup($1);
    }
  | string_literal STRING_LITERAL
    {
      /* Or we could leave it as is (as a SpaceList) */
      if (($1 = realloc($1, strlen($1) + strlen($2))) == NULL)
        parse_error(-1, "string out of memory\n");
      strcpy(($1)+(strlen($1)-1),($2)+1);  /* Catenate on the '"' */
      $$ = $1;
    }
;


/* -------------------------------------------------------------------------
 * ------ ISO/IEC 9899:1999 A.2 Phrase structure grammar -------------------
 * -------------------------------------------------------------------------
 */

/* -------------------------------------------------------------------------
 * ------- ISO/IEC 9899:1999 A.2.1 Expressions -----------------------------
 * -------------------------------------------------------------------------
 */

/*  ISO/IEC 9899:1999 6.5.1 */
primary_expression:
    IDENTIFIER
    {
      symbol  id = Symbol($1);
      stentry e;
      
      /* The parser constructs the original AST; this is the only
       * place it doesn't (actually there is one more place, when replacing
       * the "main" function): threadprivate variables are replaced on the
       * fly by pointers. This makes the job of later stages much smoother,
       * but the produced AST is semantically incorrect.
       *
       * FIXME: handle threadprivate variables better
       */
      if (checkDecls && ((e = symtab_get(stab, id, IDNAME)) != NULL) 
                     && istp(e) && threadmode)
        $$ = Parenthesis(Deref(Identifier(id)));
      else
        $$ = Identifier(id);
    }
  | CONSTANT
    {
      $$ = Constant( strdup($1) );
    }
  | string_literal
    {
      $$ = String($1);
    }
  | '(' expression ')'
    {
      if ($2->type == IDENT || $2->type == CONSTVAL || $2->type == STRING)
        $$ = $2;   /* simplify */
      else
        $$ = Parenthesis($2);
    }
;

/* An expression of the type x() reduces as
 *     postfix_expression -> primary_expression -> IDENTIFIER
 *     postfix_expression -> postfix_expressions '(' ... ')'
 * Thus x is seen as an IDENTIFIER before we get a chance to recognize it as 
 * a function call; consequently if x() is an unknown function, we get an 
 * "unknown identifier" error, although it would be perfectly legal to call
 * an undelcared function in C.
 * To solve this problem, IDENTIFIER does *not* check for unknown symbols;
 * the resolution is done later, at the postfix rules. In there we check 
 * for unknown identifiers when needed; also we take care of unwrapping
 * parentheses, so that ((((IDENTIFIER)))) is correctly recognized.
 * 
 * A cleaner but heavier solution would be to walk the AST after it is 
 * fully constructed, checking for unknown identifiers.
 */
/*  ISO/IEC 9899:1999 6.5.2 */
postfix_expression:
    primary_expression
    {
      /* It may be a simple identifier but don't check at this point */
      $$ = $1;
    }
  | postfix_expression '[' expression ']'
    {
      check_for_unknown_identifier($1);
      $$ = ArrayIndex($1, $3);
    }
  | postfix_expression '(' argument_expression_list ')' 
    {
      /* Don't check; allow for unknown function calls */
      $$ = FunctionCall($1, $3);
    }
  | postfix_expression '.' IDENTIFIER
    {
      check_for_unknown_identifier($1);
      $$ = DotField($1, Symbol($3));
    }
  | postfix_expression PTR_OP IDENTIFIER
    {
      check_for_unknown_identifier($1);
      $$ = PtrField($1, Symbol($3));
    }
    /* The next two are artificial rules, to cover the cases where
     * a struct field name is identical to one of user type names;
     * the scanner returns TYPE_NAME in this case, which would otherwise 
     * cause a syntax error.
     */
  | postfix_expression '.' typedef_name
    {
      check_for_unknown_identifier($1);
      $$ = DotField($1, $3);
    }
  | postfix_expression PTR_OP typedef_name
    {
      check_for_unknown_identifier($1);
      $$ = PtrField($1, $3);
    }
  | postfix_expression INC_OP
    {
      check_for_unknown_identifier($1);
      $$ = PostOperator($1, UOP_inc);
    }
  | postfix_expression DEC_OP
    {
      check_for_unknown_identifier($1);
      $$ = PostOperator($1, UOP_dec);
    }
  | '(' type_name ')' '{' initializer_list '}'
    {
      $$ = CastedExpr($2, BracedInitializer($5));
    }
  | '(' type_name ')' '{' initializer_list ',' '}'
    {
      $$ = CastedExpr($2, BracedInitializer($5));
    }
;

/*  ISO/IEC 9899:1999 6.5.2 */
argument_expression_list:
    // empty
    {
      $$ = NULL;
    }
  | assignment_expression { $$ = $1; }
  | argument_expression_list ',' assignment_expression
    {
      $$ = CommaList($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.3 */
unary_expression:
    postfix_expression 
    { 
      check_for_unknown_identifier($1);
      $$ = $1; 
    }
  | INC_OP unary_expression
    {
      $$ = PreOperator($2, UOP_inc);
    }
  | DEC_OP unary_expression
    {
      $$ = PreOperator($2, UOP_dec);
    }
  | unary_operator cast_expression
    {
      if ($1 == -1)
        $$ = $2;                    /* simplify */
      else
        $$ = UnaryOperator($1, $2);
    }
  | SIZEOF unary_expression
    {
      $$ = Sizeof($2);
    }
  | SIZEOF '(' type_name ')'
    {
      $$ = Sizeoftype($3);
    }
  | ALIGNOF '(' type_name ')'
    {
      $$ = Alignoftype($3);
    }
  /* The following are hacks to let some functions accept an
   * argument that is a type, not an expression. The "TypeTrick"
   * makes it behave like a "Sizeof", which however when the
   * tree is printed is nothing ("").
   */
  | __BUILTIN_VA_ARG '(' assignment_expression ',' type_name ')'
    {
      $$ = FunctionCall(IdentName("__builtin_va_arg"),
                        CommaList($3, TypeTrick($5)));
    }
  | __BUILTIN_OFFSETOF '(' type_name ',' IDENTIFIER ')'
    {
      $$ = FunctionCall(IdentName("__builtin_offsetof"),
                        CommaList(TypeTrick($3), IdentName($5)));
    }
  | __BUILTIN_TYPES_COMPATIBLE_P '(' type_name ',' type_name ')'
    {
      $$ = FunctionCall(IdentName("__builtin_types_compatible_p"),
                        CommaList(TypeTrick($3), TypeTrick($5)));
    }
;

/*  ISO/IEC 9899:1999 6.5.3 */
unary_operator:
    '&'
    {
      $$ = UOP_addr;
    }
  | '*'
    {
      $$ = UOP_star;
    }
  | '+'
    {
      $$ = -1;         /* Ingore this one */
    }
  | '-'
    {
      $$ = UOP_neg;
    }
  | '~'
    {
      $$ = UOP_bnot;
    }
  | '!'
    {
      $$ = UOP_lnot;
    }
;

/*  ISO/IEC 9899:1999 6.5.4 */
cast_expression:
    unary_expression { $$ = $1; }
  | '(' type_name ')' cast_expression
    {
      $$ = CastedExpr($2, $4);
    }
;

/*  ISO/IEC 9899:1999 6.5.5 */
multiplicative_expression:
    cast_expression { $$ = $1; }
  | multiplicative_expression '*' cast_expression
    {
      $$ = BinaryOperator(BOP_mul, $1, $3);
    }
  | multiplicative_expression '/' cast_expression
    {
      $$ = BinaryOperator(BOP_div, $1, $3);
    }
  | multiplicative_expression '%' cast_expression
    {
      $$ = BinaryOperator(BOP_mod, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.6 */
additive_expression:
    multiplicative_expression { $$ = $1; }
  | additive_expression '+' multiplicative_expression
    {
      $$ = BinaryOperator(BOP_add, $1, $3);
    }
  | additive_expression '-' multiplicative_expression
    {
      $$ = BinaryOperator(BOP_sub, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.7 */
shift_expression:
    additive_expression { $$ = $1; }
  | shift_expression LEFT_OP additive_expression
    {
      $$ = BinaryOperator(BOP_shl, $1, $3);
    }
  | shift_expression RIGHT_OP additive_expression
    {
      $$ = BinaryOperator(BOP_shr, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.8 */
relational_expression:
    shift_expression { $$ = $1; }
  | relational_expression '<' shift_expression
    {
      $$ = BinaryOperator(BOP_lt, $1, $3);
    }
  | relational_expression '>' shift_expression
    {
      $$ = BinaryOperator(BOP_gt, $1, $3);
    }
  | relational_expression LE_OP shift_expression
    {
      $$ = BinaryOperator(BOP_leq, $1, $3);
     }
  | relational_expression GE_OP shift_expression
    {
      $$ = BinaryOperator(BOP_geq, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.9 */
equality_expression:
    relational_expression { $$ = $1; }
  | equality_expression EQ_OP relational_expression
    {
      $$ = BinaryOperator(BOP_eqeq, $1, $3);
    }
  | equality_expression NE_OP relational_expression
    {
      $$ = BinaryOperator(BOP_neq, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.10 */
AND_expression:
    equality_expression { $$ = $1; }
  | AND_expression '&' equality_expression
    {
      $$ = BinaryOperator(BOP_band, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.11 */
exclusive_OR_expression:
    AND_expression { $$ = $1; }
  | exclusive_OR_expression '^' AND_expression
    {
      $$ = BinaryOperator(BOP_xor, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.12 */
inclusive_OR_expression:
    exclusive_OR_expression { $$ = $1; }
  | inclusive_OR_expression '|' exclusive_OR_expression
    {
      $$ = BinaryOperator(BOP_bor, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.13 */
logical_AND_expression:
    inclusive_OR_expression { $$ = $1; }
  | logical_AND_expression AND_OP inclusive_OR_expression
    {
      $$ = BinaryOperator(BOP_land, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.14 */
logical_OR_expression:
    logical_AND_expression { $$ = $1; }
  | logical_OR_expression OR_OP logical_AND_expression
    {
      $$ = BinaryOperator(BOP_lor, $1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.15 */
conditional_expression:
    logical_OR_expression { $$ = $1; }
  | logical_OR_expression '?' expression ':' conditional_expression
    {
      $$ = ConditionalExpr($1, $3, $5);
    }
;

/*  ISO/IEC 9899:1999 6.5.16 */
assignment_expression:
    conditional_expression { $$ = $1; }
  | unary_expression assignment_operator assignment_expression
    {
      $$ = Assignment($1, $2, $3);
    }
;

/*  ISO/IEC 9899:1999 6.5.16 */
assignment_operator:
    '='
    {
      $$ = ASS_eq;  /* Need fix here! */
    }
  | MUL_ASSIGN
    {
      $$ = ASS_mul;
    }
  | DIV_ASSIGN
    {
      $$ = ASS_div;
    }
  | MOD_ASSIGN
    {
      $$ = ASS_mod;
    }
  | ADD_ASSIGN
    {
      $$ = ASS_add;
    }
  | SUB_ASSIGN
    {
      $$ = ASS_sub;
    }
  | LEFT_ASSIGN
    {
      $$ = ASS_shl;
    }
  | RIGHT_ASSIGN
    {
      $$ = ASS_shr;
    }
  | AND_ASSIGN
    {
      $$ = ASS_and;
    }
  | XOR_ASSIGN
    {
      $$ = ASS_xor;
    }
  | OR_ASSIGN
    {
      $$ = ASS_or;
    }
;

/*  ISO/IEC 9899:1999 6.5.17 */
expression:
    assignment_expression { $$ = $1; }
  | expression ',' assignment_expression
    {
      $$ = CommaList($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.6 */
constant_expression:
    conditional_expression { $$ = $1; }
;


/* -------------------------------------------------------------------------
 * ------------ ISO/IEC 9899:1999 A.2.2 Declarations -----------------------
 * -------------------------------------------------------------------------
 */

/*  ISO/IEC 9899:1999 6.7 */
declaration:
    declaration_specifiers ';'
    {
      /* There is a special case which wrongly uses this rule:
       *   typedef xxx already_known_user_type.
       * In this case the already_known_user_type (T) is re-defined,
       * and because T is known, it is not considered as a declarator,
       * but a "typedef_name", and is part of the specifier.
       * We fix it here.
       */
      if (isTypedef && $1->type == SPECLIST)
        $$ = Declaration($1, fix_known_typename($1));
      else
        $$ = Declaration($1, NULL);
      isTypedef = 0;
    }
  | declaration_specifiers init_declarator_list ';'
    {
      $$ = Declaration($1, $2);
      if (checkDecls) add_declaration_links($1, $2);
      isTypedef = 0;

    }
  | threadprivate_directive // OpenMP Version 2.5 ISO/IEC 9899:1999 addition
    {
      $$ = OmpStmt(OmpConstruct(DCTHREADPRIVATE, $1, NULL));
    }
  | /* OpenMP V4.0 */
    declare_simd_construct
    {
      //$$ = OmpStmt(OmpConstruct(DCTHREADPRIVATE, $1, NULL)); TODO
    }
  | declare_target_construct
    {
      $$ = OmpStmt($1);
    }
  | declare_reduction_directive
    {
      //$$ = OmpStmt(OmpConstruct(DCTHREADPRIVATE, $1, NULL)); TODO
    }
  | /* OpenMP v5.0 2.4 page 60 */
    requires_directive
    {
      $$ = OmpStmt(OmpConstruct(DCREQUIRES, $1, NULL));
    }
;

/* ISO/IEC 9899:1999 6.7 */
declaration_specifiers:
    storage_class_specifier { $$ = $1; }
  | storage_class_specifier declaration_specifiers
    {
      $$ = Speclist_right($1, $2);
    }
  | type_specifier { $$ = $1; }
  | type_specifier declaration_specifiers
    {
      $$ = Speclist_right($1, $2);
    }
  | type_qualifier { $$ = $1; }
  | type_qualifier declaration_specifiers
    {
      $$ = Speclist_right($1, $2);
    }
  | function_specifier { $$ = $1; }
  | function_specifier declaration_specifiers
    {
      $$ = Speclist_right($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7 */
init_declarator_list:
    init_declarator { $$ = $1; }
  | init_declarator_list ',' init_declarator
    {
      $$ = DeclList($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7 */
/* This is the only place to come for a full declaration.
 * Other declarator calls are not of particular interest.
 * Also, note that we cannot do it in a parent rule (e.g. in
 * "declaration" since initializers may use variables defined
 * previously, in the same declarator list.
 */
init_declarator:
    declarator_and_maybe_attributes_asm
    {
      astdecl s = decl_getidentifier($1);
      int     declkind = decl_getkind($1);
      stentry e;

      if (!isTypedef && declkind == DFUNC && strcmp(s->u.id->name, "main") == 0)
        s->u.id = Symbol(MAIN_NEWNAME);       /* Catch main()'s declaration */
      if (checkDecls)
      {
        e = symtab_put(stab, s->u.id, (isTypedef) ? TYPENAME :
                                       (declkind == DFUNC) ? FUNCNAME : IDNAME);
        e->isarray = (declkind == DARRAY);
      }
      $$ = $1;
    }
  | declarator_and_maybe_attributes_asm '='
    {
      astdecl s = decl_getidentifier($1);
      int     declkind = decl_getkind($1);
      stentry e;

      if (!isTypedef && declkind == DFUNC && strcmp(s->u.id->name, "main") == 0)
        s->u.id = Symbol(MAIN_NEWNAME);         /* Catch main()'s declaration */
      if (checkDecls)
      {
        e = symtab_put(stab, s->u.id, (isTypedef) ? TYPENAME :
                                       (declkind == DFUNC) ? FUNCNAME : IDNAME);
        e->isarray = (declkind == DARRAY);
      }
    }
    initializer
    {
      $$ = InitDecl($1, $4);
    }
;

/* Function definitions should not include asm name (??) */
declarator_and_maybe_attributes:
    declarator { $$ = $1; }               %prec __ATTRIBUTE__
  | declarator attribute_seq { $$ = $1; } %prec MULTIATTR
;

/* Delcarations may include asm name */
declarator_and_maybe_attributes_asm:
    declarator { $$ = $1; }                                %prec __ATTRIBUTE__
  | declarator attribute_seq { $$ = $1; $$->postspec = $2; } %prec MULTIATTR
	| declarator asm_asmname { $$ = $1; $$->postspec = $2; }
	| declarator asm_asmname attribute_seq 
    { 
      $$ = $1; 
      $$->postspec = Speclist_right($2, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.1 */
storage_class_specifier:
    TYPEDEF
    {
      $$ = StClassSpec(SPEC_typedef);    /* Just a string */
      isTypedef = 1;
    }
  | EXTERN
    {
      $$ = StClassSpec(SPEC_extern);
    }
  | STATIC
    {
      $$ = StClassSpec(SPEC_static);
    }
  | AUTO
    {
      $$ = StClassSpec(SPEC_auto);
    }
  | REGISTER
    {
      $$ = StClassSpec(SPEC_register);
    }
;

/*  ISO/IEC 9899:1999 6.7.2 */
type_specifier:
    VOID
    {
      $$ = Declspec(SPEC_void);
    }
  | CHAR
    {
      $$ = Declspec(SPEC_char);
    }
  | SHORT
    {
      $$ = Declspec(SPEC_short);
    }
  | INT
    {
      $$ = Declspec(SPEC_int);
    }
  | LONG
    {
      $$ = Declspec(SPEC_long);
    }
  | FLOAT
    {
      $$ = Declspec(SPEC_float);
    }
  | DOUBLE
    {
      $$ = Declspec(SPEC_double);
    }
  | SIGNED
    {
      $$ = Declspec(SPEC_signed);
    }
  | UNSIGNED
    {
      $$ = Declspec(SPEC_unsigned);
    }
  | UBOOL
    {
      $$ = Declspec(SPEC_ubool);
    }
  | UCOMPLEX
    {
      $$ = Declspec(SPEC_ucomplex);
    }
  | UIMAGINARY
    {
      $$ = Declspec(SPEC_uimaginary);
    }
  | struct_or_union_specifier { $$ = $1; }
  | enum_specifier { $$ = $1; }
  | typedef_name
    {
      $$ = Usertype($1);
    }
  | TYPEOF '(' conditional_expression ')'
    {
      $$ = TypeofExpr($3);
    }
  | TYPEOF '(' type_name ')'
    {
      $$ = TypeofType($3);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
/* We do not support after-the-closing-brace attributes */
struct_or_union_specifier:
    struct_or_union attribute_optseq '{' { suDepth++; }
             struct_declaration_list '}' { suDepth--; } attribute_optseq
    {
      $$ = SUdecl($1, NULL, $5, $2 && $8 ? Speclist_left($2,$8) : ($2 ? $2:$8));
    }
  | struct_or_union attribute_optseq '{' '}' /* NON-ISO empty (added by SM) */
    {
      $$ = SUdecl($1, NULL, NULL, $2);
    }
  | struct_or_union attribute_optseq IDENTIFIER '{' { suDepth++; }
             struct_declaration_list '}' { suDepth--; } attribute_optseq
    {
      symbol s = Symbol($3);
      $$ = SUdecl($1, s, $6, $2 && $9 ? Speclist_left($2, $9) : ($2 ? $2 : $9));
      /* Well, struct & union names have their own name space, and
       * their own scopes. I.e. they can be re-declared in nested
       * scopes. We don't do any kind of duplicate checks.
       */
      if (checkDecls && suDepth == 0)
        symtab_put(stab, s, SUNAME)->spec = $$;
    }
  /* If we have "typedef struct X X;" then X will become a TYPE_NAME
   * from now on, altough it is also a SUNAME. Thus it won't be matched
   * by the previous rule -- this explains the following one!
   */
  | struct_or_union attribute_optseq typedef_name '{' { suDepth++; }
             struct_declaration_list '}' { suDepth--; } attribute_optseq
    {
      symbol s = $3;
      $$ = SUdecl($1, s, $6, $2 && $9 ? Speclist_left($2, $9) : ($2 ? $2 : $9));
      if (checkDecls && suDepth == 0)
        symtab_put(stab, s, SUNAME)->spec = $$;
    }
  | struct_or_union attribute_optseq IDENTIFIER
    {
      symbol s = Symbol($3);
      $$ = SUdecl($1, s, NULL, $2);
      if (checkDecls && suDepth == 0)
        symtab_put(stab, s, SUNAME)->spec = $$;
    }
  | struct_or_union attribute_optseq typedef_name       /* As above! */
    {
      symbol s = $3;
      $$ = SUdecl($1, s, NULL, $2);
      if (checkDecls && suDepth == 0)
        symtab_put(stab, s, SUNAME)->spec = $$;
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
struct_or_union:
    STRUCT
    {
      $$ = SPEC_struct;
    }
  | UNION
    {
      $$ = SPEC_union;
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
struct_declaration_list:
    struct_declaration { $$ = $1; }
  | struct_declaration_list struct_declaration
    {
      $$ = StructfieldList($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
struct_declaration:
    specifier_qualifier_list struct_declarator_list ';'
    {
      $$ = StructfieldDecl($1, $2);
    }
  | specifier_qualifier_list ';'        /* added rule; just for GCC's shake */
    {
      $$ = StructfieldDecl($1, NULL);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
specifier_qualifier_list:
    type_specifier { $$ = $1; }
  | type_specifier specifier_qualifier_list
    {
      $$ = Speclist_right($1, $2);
    }
  | type_qualifier { $$ = $1; }
  | type_qualifier specifier_qualifier_list
    {
      $$ = Speclist_right($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
struct_declarator_list:
    struct_declarator { $$ = $1; }
  | struct_declarator_list ',' struct_declarator
    {
      $$ = DeclList($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.1 */
struct_declarator:
    declarator_and_maybe_attributes_asm { $$ = $1; }
  | declarator ':' constant_expression
    {
      $$ = BitDecl($1, $3);
    }
  | ':' constant_expression
    {
      $$ = BitDecl(NULL, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.2 */
enum_specifier:
    ENUM attribute_optseq '{' enumerator_list '}'
    {
      $$ = Enumdecl(NULL, $4, $2);
    }
  | ENUM attribute_optseq IDENTIFIER '{' enumerator_list '}'
    {
      symbol s = Symbol($3);

      if (checkDecls)
      {
        if (symtab_get(stab, s, ENUMNAME))
          parse_error(-1, "enum name '%s' is already in use.", $3);
        symtab_put(stab, s, ENUMNAME);
      }
      $$ = Enumdecl(s, $5, $2);
    }
    /* Account for enum names that are identical to user type names */
  | ENUM attribute_optseq typedef_name '{' enumerator_list '}'
    {
      symbol s = $3;

      if (checkDecls)
      {
        if (symtab_get(stab, s, ENUMNAME))
          parse_error(-1, "enum name '%s' is already in use.", s->name);
        symtab_put(stab, s, ENUMNAME);
      }
      $$ = Enumdecl(s, $5, $2);
    }
  | ENUM attribute_optseq '{' enumerator_list ',' '}'
    {
      $$ = Enumdecl(NULL, $4, $2);
    }
  | ENUM attribute_optseq IDENTIFIER '{' enumerator_list ',' '}'
    {
      symbol s = Symbol($3);

      if (checkDecls)
      {
        if (symtab_get(stab, s, ENUMNAME))
          parse_error(-1, "enum name '%s' is already in use.", $3);
        symtab_put(stab, s, ENUMNAME);
      }
      $$ = Enumdecl(s, $5, $2);
    }
  | ENUM attribute_optseq typedef_name '{' enumerator_list ',' '}'
    {
      symbol s = $3;

      if (checkDecls)
      {
        if (symtab_get(stab, s, ENUMNAME))
          parse_error(-1, "enum name '%s' is already in use.", s->name);
        symtab_put(stab, s, ENUMNAME);
      }
      $$ = Enumdecl(s, $5, $2);
    }
  | ENUM attribute_optseq IDENTIFIER
    {
      /*
      if (symtab_get(stab, s, ENUMNAME))
        parse_error(-1, "enum name '%s' is unknown.", $2);
      */
      $$ = Enumdecl(Symbol($3), NULL, $2);
    }
  | ENUM attribute_optseq typedef_name
    {
      /*
      if (symtab_get(stab, s, ENUMNAME))
        parse_error(-1, "enum name '%s' is unknown.", $2);
      */
      $$ = Enumdecl($3, NULL, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.2 */
enumerator_list:
    enumerator { $$ = $1; }
  | enumerator_list ',' enumerator
    {
      $$ = Enumbodylist($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.2.2 */
/* Allow (but ignore) C23 attributes */
enumerator:
    enumeration_constant attribute_optseq
    {
      $$ = Enumerator($1, NULL);
    }
  |  enumeration_constant attribute_optseq '=' constant_expression
    {
      $$ = Enumerator($1, $4);
    }
;

/*  ISO/IEC 9899:1999 6.7.3 */
type_qualifier:
    CONST
    {
      $$ = Declspec(SPEC_const);
    }
  | RESTRICT
    {
      $$ = Declspec(SPEC_restrict);
    }
  | VOLATILE
    {
      $$ = Declspec(SPEC_volatile);
    }
  | attribute { $$ = $1; }
;

/*  ISO/IEC 9899:1999 6.7.4 */
function_specifier:
    INLINE
    {
      $$ = Declspec(SPEC_inline);
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
declarator:
    direct_declarator
    {
      $$ = Declarator(NULL, $1);
    }
  | pointer direct_declarator
    {
      $$ = Declarator($1, $2);
    }
;


/*  ISO/IEC 9899:1999 6.7.5 */
direct_declarator:
    IDENTIFIER
    {
      $$ = IdentifierDecl( Symbol($1) );
    }
  | '(' declarator ')'
    {
      /* Try to simplify a bit: (ident) -> ident */
      if ($2->spec == NULL && $2->decl->type == DIDENT)
        $$ = $2->decl;
      else
        $$ = ParenDecl($2);
    }
  | direct_declarator '[' ']'
    {
      $$ = ArrayDecl($1, NULL, NULL);
    }
  | direct_declarator '[' type_qualifier_list ']'
    {
      $$ = ArrayDecl($1, $3, NULL);
    }
  | direct_declarator '[' assignment_expression ']'
    {
      $$ = ArrayDecl($1, NULL, $3);
    }
  | direct_declarator '[' type_qualifier_list assignment_expression ']'
    {
      $$ = ArrayDecl($1, $3, $4);
    }
  | direct_declarator '[' STATIC assignment_expression ']'
    {
      $$ = ArrayDecl($1, StClassSpec(SPEC_static), $4);
    }
  | direct_declarator '[' STATIC type_qualifier_list assignment_expression ']'
    {
      $$ = ArrayDecl($1, Speclist_right( StClassSpec(SPEC_static), $4 ), $5);
    }
  | direct_declarator '[' type_qualifier_list STATIC assignment_expression ']'
    {
      $$ = ArrayDecl($1, Speclist_left( $3, StClassSpec(SPEC_static) ), $5);
    }
  | direct_declarator '[' '*' ']'
    {
      $$ = ArrayDecl($1, Declspec(SPEC_star), NULL);
    }
  | direct_declarator '[' type_qualifier_list '*' ']'
    {
      $$ = ArrayDecl($1, Speclist_left( $3, Declspec(SPEC_star) ), NULL);
    }
  | direct_declarator '(' parameter_type_list ')'
    {
      $$ = FuncDecl($1, $3);
    }
  | direct_declarator '(' ')'
    {
      $$ = FuncDecl($1, NULL);
    }
  | direct_declarator '(' identifier_list ')'
    {
      $$ = FuncDecl($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
pointer:
    '*'
    {
      $$ = Pointer();
    }
  | '*' type_qualifier_list
    {
      $$ = Speclist_right(Pointer(), $2);
    }
  | '*' pointer
    {
      $$ = Speclist_right(Pointer(), $2);
    }
  | '*' type_qualifier_list pointer
    {
      $$ = Speclist_right( Pointer(), Speclist_left($2, $3) );
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
type_qualifier_list:
    type_qualifier { $$ = $1; }
  | type_qualifier_list type_qualifier
    {
      $$ = Speclist_left($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
parameter_type_list:
    parameter_list { $$ = $1; }
  | parameter_list ',' ELLIPSIS
    {
      $$ = ParamList($1, Ellipsis());
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
parameter_list:
    parameter_declaration { $$ = $1; }
  | parameter_list ',' parameter_declaration
    {
      $$ = ParamList($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
parameter_declaration:
    declaration_specifiers declarator
    {
      $$ = ParamDecl($1, $2);
    }
  | declaration_specifiers
    {
      $$ = ParamDecl($1, NULL);
    }
  | declaration_specifiers abstract_declarator
    {
      $$ = ParamDecl($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.5 */
identifier_list:
    IDENTIFIER
    {
      $$ = IdentifierDecl( Symbol($1) );
    }
  | identifier_list ',' IDENTIFIER
    {
      $$ = IdList($1, IdentifierDecl( Symbol($3) ));
    }
;

/*  ISO/IEC 9899:1999 6.7.6 */
type_name:
    specifier_qualifier_list
    {
      $$ = Casttypename($1, NULL);
    }
  | specifier_qualifier_list abstract_declarator
    {
      $$ = Casttypename($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.6 */
abstract_declarator:
    pointer
    {
      $$ = AbstractDeclarator($1, NULL);
    }
  | direct_abstract_declarator
    {
      $$ = AbstractDeclarator(NULL, $1);
    }
  | pointer direct_abstract_declarator
    {
      $$ = AbstractDeclarator($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.6 */
direct_abstract_declarator:
    '(' abstract_declarator ')'
    {
      $$ = ParenDecl($2);
    }
  | '[' ']'
    {
      $$ = ArrayDecl(NULL, NULL, NULL);
    }
  | direct_abstract_declarator '[' ']'
    {
      $$ = ArrayDecl($1, NULL, NULL);
    }
  | '[' assignment_expression ']'
    {
      $$ = ArrayDecl(NULL, NULL, $2);
    }
  | direct_abstract_declarator '[' assignment_expression ']'
    {
      $$ = ArrayDecl($1, NULL, $3);
    }
  | '[' '*' ']'
    {
      $$ = ArrayDecl(NULL, Declspec(SPEC_star), NULL);
    }
  | direct_abstract_declarator '[' '*' ']'
    {
      $$ = ArrayDecl($1, Declspec(SPEC_star), NULL);
    }
  | '(' ')'
    {
      $$ = FuncDecl(NULL, NULL);
    }
  | direct_abstract_declarator '(' ')'
    {
      $$ = FuncDecl($1, NULL);
    }
  | '(' parameter_type_list ')'
    {
      $$ = FuncDecl(NULL, $2);
    }
  | direct_abstract_declarator '(' parameter_type_list ')'
    {
      $$ = FuncDecl($1, $3);
    }
;

/*  ISO/IEC 9899:1999 6.7.7 */
typedef_name:
    TYPE_NAME
    {
      $$ = Symbol($1);
    }
;

/*  ISO/IEC 9899:1999 6.7.8 */
initializer:
    assignment_expression { $$ = $1; }
  | '{' initializer_list '}'
    {
      $$ = BracedInitializer($2);
    }
  | '{' initializer_list ',' '}'
    {
      $$ = BracedInitializer($2);
    }
;

/*  ISO/IEC 9899:1999 6.7.8 */
initializer_list:
    initializer { $$ = $1; }
  | designation initializer
    {
      $$ = Designated($1, $2);
    }
  | initializer_list ',' initializer
    {
      $$ = CommaList($1, $3);
    }
  | initializer_list ',' designation initializer
    {
      $$ = CommaList($1, Designated($3, $4));
    }
;

/*  ISO/IEC 9899:1999 6.7.8 */
designation:
    designator_list '=' { $$ = $1; }
;

/*  ISO/IEC 9899:1999 6.7.8 */
designator_list:
    designator { $$ = $1; }
  | designator_list designator
    {
      $$ = SpaceList($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.7.8 */
designator:
    '[' constant_expression ']'
    {
      $$ = IdxDesignator($2);
    }
  | '.' IDENTIFIER
    {
      $$ = DotDesignator( Symbol($2) );
    }
  | '.' typedef_name     /* artificial rule */
    {
      $$ = DotDesignator($2);
    }
;


/* -------------------------------------------------------------------------
 * ------------- ISO/IEC 9899:1999 A.2.3 Statements ------------------------
 * -------------------------------------------------------------------------
 */

/*  ISO/IEC 9899:1999 6.8 */
statement:
    labeled_statement { $$ = $1; }
  | compound_statement { $$ = $1; }
  | expression_statement { $$ = $1; }
  | selection_statement { $$ = $1; }
  | iteration_statement { $$ = $1; }
  | jump_statement { $$ = $1; }
  | asm_statement    // Forced to add it (Nov. 2019) { $$ = $1; }
  | openmp_construct // OpenMP Version 2.5 ISO/IEC 9899:1999 addition
    {
      $$ = OmpStmt($1);
      $$->l = $1->l;    /* i.e. it stores the beginning line number */
    }
  | ompix_construct // OMPi extensions
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpixStmt($1);
        $$->l = $1->l;
      #else
        if ($1->type==OX_DCTAG){
          parse_warning("tag construct ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1->body;
        } else {
          $$ = OmpixStmt($1);
          $$->l = $1->l;
        }
      #endif
    }
  | PRAGMA_OTHER
    {
      $$ = Verbatim(strdup($1));
    }    
;


statement_for_labeled:
    statement
    { 
      $$ = $1; 
    }
  | openmp_directive 
    {       
      $$ = OmpStmt($1);
      $$->l = $1->l;
    }
;


/*  ISO/IEC 9899:1999 6.8.1 */
labeled_statement:             /* Allow openmp_directive for CASE and DEFAULT */
    IDENTIFIER ':' attribute_optseq statement  /* attribute_optseq is gobbled */
    {
      $$ = Labeled( Symbol($1), $4 );
    }
  | CASE constant_expression ':' statement_for_labeled
    {
      $$ = Case($2, $4);
    }
  | DEFAULT ':' statement_for_labeled
    {
      $$ = Default($3);
    }
;

/*  ISO/IEC 9899:1999 6.8.2 */
compound_statement:
    '{' '}'
    {
      $$ = Compound(NULL);
    }
  | '{'  { $<type>$ = sc_original_line()-1; scope_start(stab); }
       block_item_list '}'
    {
      $$ = Compound($3);
      scope_end(stab);
      $$->l = $<type>2;     /* Remember the line of { */
    }
;

/*  ISO/IEC 9899:1999 6.8.2 */
block_item_list:
    block_item { $$ = $1; }
  | block_item_list block_item
    {
      $$ = BlockList($1, $2);
      $$->l = $1->l;
    }
;

/*  ISO/IEC 9899:1999 6.8.2 */
block_item:
    declaration { $$ = $1; }
  | statement { $$ = $1; }
  | openmp_directive // OpenMP Version 2.5 ISvO/IEC 9899:1999 addition
    {
      $$ = OmpStmt($1);
      $$->l = $1->l;
    }
  | ompix_directive // ompi extensions
    {
      $$ = OmpixStmt($1);
      $$->l = $1->l;
    }
;

/*  ISO/IEC 9899:1999 6.8.3 */
expression_statement:
    ';'
    {
      $$ = Expression(NULL);
    }
  | expression ';'
    {
      $$ = Expression($1);
      $$->l = $1->l;
    }
;

/*  ISO/IEC 9899:1999 6.8.4 */
selection_statement:
    IF '(' expression ')' statement  %prec NOELSE // force right associativity
    {
      $$ = If($3, $5, NULL);
    }
  | IF '(' expression ')' statement ELSE statement
    {
      $$ = If($3, $5, $7);
    }
  | SWITCH '(' expression ')' statement
    {
      $$ = Switch($3, $5);
    }
;

/*  ISO/IEC 9899:1999 6.8.5 */
/* (VVD) broke off the FOR part */
iteration_statement:
    WHILE '(' expression ')' statement
    {
      $$ = While($3, $5);
    }
  | DO statement WHILE '(' expression ')' ';'
    {
      $$ = Do($2, $5);
    }
  | iteration_statement_for
;

iteration_statement_for:
    FOR '(' ';' ';' ')' statement
    {
      $$ = For(NULL, NULL, NULL, $6);
    }
  | FOR '(' expression ';' ';' ')' statement
    {
      $$ = For(Expression($3), NULL, NULL, $7);
    }
  | FOR '(' ';' expression ';' ')' statement
    {
      $$ = For(NULL, $4, NULL, $7);
    }
  | FOR '(' ';' ';' expression ')' statement
    {
      $$ = For(NULL, NULL, $5, $7);
    }
  | FOR '(' expression ';' expression ';' ')' statement
    {
      $$ = For(Expression($3), $5, NULL, $8);
    }
  | FOR '(' expression ';' ';' expression ')' statement
    {
      $$ = For(Expression($3), NULL, $6, $8);
    }
  | FOR '(' ';' expression ';' expression ')' statement
    {
      $$ = For(NULL, $4, $6, $8);
    }
  | FOR '(' expression ';' expression ';' expression ')' statement
    {
      $$ = For(Expression($3), $5, $7, $9);
    }
  | FOR '(' declaration ';' ')' statement
    {
      $$ = For($3, NULL, NULL, $6);
    }
  | FOR '(' declaration expression ';' ')' statement
    {
      $$ = For($3, $4, NULL, $7);
    }
  | FOR '(' declaration ';' expression ')' statement
    {
      $$ = For($3, NULL, $5, $7);
    }
  | FOR '(' declaration expression ';' expression ')' statement
    {
      $$ = For($3, $4, $6, $8);
    }
;

/*  ISO/IEC 9899:1999 6.8.6 */
jump_statement:
    GOTO IDENTIFIER ';'
    {
      /* We don't keep track of labels -- we leave it to the native compiler */
      $$ = Goto( Symbol($2) );
    }
  | CONTINUE ';'
    {
      $$ = Continue();
    }
  | BREAK ';'
    {
      $$ = Break();
    }
  | RETURN ';'
    {
      //TODO: simple hack, not 100% correct, does not cover goto
      if (errorOnReturn)
        parse_error(1, "return statement not allowed in an outlined region\n");
      $$ = Return(NULL);
    }
  | RETURN expression ';'
    {
      //TODO: simple hack, not 100% correct, does not cover goto
      if (errorOnReturn)
        parse_error(1, "return statement not allowed in an outlined region\n");
      $$ = Return($2);
    }
;


/* -------------------------------------------------------------------------
 * ------ ISO/IEC 9899:1999 A.2.4 External definitions ---------------------
 * -------------------------------------------------------------------------
 */

/*  ISO/IEC 9899:1999 6.9 */
translation_unit:
    external_declaration
    {
      $$ = pastree = $1;
    }
  | translation_unit external_declaration
    {
      $$ = pastree = BlockList($1, $2);
    }
;

/*  ISO/IEC 9899:1999 6.9 */
external_declaration:
    function_definition { $$ = $1; }
  | declaration { $$ = $1; }
    /* Actually, although not in the grammar, we support 1 more option
     * here:  Verbatim
     */
  | ox_taskdef_construct
    {
      $$ = OmpixStmt($1);
    }
  | ox_procextern_construct
    {
      $$ = OmpixStmt($1);
    }
  | PRAGMA_OTHER
    {
      $$ = Verbatim(strdup($1));
    }
;

/*  ISO/IEC 9899:1999 6.9.1 */
/* We open a new scope which encloses the compound statement.
 * In there we will only declare the function parameters.
 * We break the rule into two subrules, for modularity.
 */
function_definition:
    normal_function_definition   { $$ = $1; }
  | oldstyle_function_definition { $$ = $1; }
;

normal_function_definition:
    declaration_specifiers declarator_and_maybe_attributes
    {
      stentry f;
      
      if (isTypedef || $2->decl->type != DFUNC)
        parse_error(1, "function definition cannot be parsed.\n");
      f = symtab_get(stab, decl_getidentifier_symbol($2), FUNCNAME);
      if (f && f->funcdef)
        parse_error(1, "function %s is multiply defined.\n", f->key->name);
      if (f == NULL)
      {
        f = symtab_put(stab, decl_getidentifier_symbol($2), FUNCNAME);
        f->spec = $1;
        f->decl = $2;
      }

      scope_start(stab);
      ast_declare_function_params($2);
    }
    compound_statement
    {
      scope_end(stab);
      check_for_main_and_declare($1, $2);
      $$ = FuncDef($1, $2, NULL, $4);
      symtab_get(stab, decl_getidentifier_symbol($2), FUNCNAME)->funcdef = $$;
    }
  | declarator_and_maybe_attributes /* no return type */
    {
      stentry f;
      
      if (isTypedef || $1->decl->type != DFUNC)
        parse_error(1, "function definition cannot be parsed.\n");
      f = symtab_get(stab, decl_getidentifier_symbol($1), FUNCNAME);
      if (f && f->funcdef)
        parse_error(1, "function %s is multiply defined.\n", f->key->name);
      if (f == NULL)
      {
        f = symtab_put(stab, decl_getidentifier_symbol($1), FUNCNAME);
        f->spec = NULL;
        f->decl = $1;
      }

      scope_start(stab);
      ast_declare_function_params($1);
    }
    compound_statement
    {
      astspec s = Declspec(SPEC_int);  /* return type defaults to "int" */
      stentry f;
      
      scope_end(stab);
      check_for_main_and_declare(s, $1);
      $$ = FuncDef(s, $1, NULL, $3);
      
      f = symtab_get(stab, decl_getidentifier_symbol($1), FUNCNAME);
      if (!f->spec) f->spec = s;
      f->funcdef = $$;
    }
;

oldstyle_function_definition:
    declaration_specifiers declarator_and_maybe_attributes /* oldstyle: params declared seperately */
    {
      stentry f;
      
      if (isTypedef || $2->decl->type != DFUNC)
        parse_error(1, "function definition cannot be parsed.\n");
      f = symtab_get(stab, decl_getidentifier_symbol($2), FUNCNAME);
      if (f && f->funcdef)
        parse_error(1, "function %s is multiply defined.\n", f->key->name);
      if (f == NULL)
      {
        f = symtab_put(stab, decl_getidentifier_symbol($2), FUNCNAME);
        f->spec = $1;
        f->decl = $2;
      }

      scope_start(stab);
      /* Notice here that the function parameters are declared through
       * the declaration_list and we need to do nothing else!
       */
    }
    declaration_list compound_statement
    {
      scope_end(stab);
      check_for_main_and_declare($1, $2);
      $$ = FuncDef($1, $2, $4, $5);
      symtab_get(stab, decl_getidentifier_symbol($2), FUNCNAME)->funcdef = $$;
    }
  | declarator_and_maybe_attributes /* no return type & oldstyle: params declared seperately */
    {
      stentry f;
      
      if (isTypedef || $1->decl->type != DFUNC)
        parse_error(1, "function definition cannot be parsed.\n");
      f = symtab_get(stab, decl_getidentifier_symbol($1), FUNCNAME);
      if (f && f->funcdef)
        parse_error(1, "function %s is multiply defined.\n", f->key->name);
      if (f == NULL)
      {
        f = symtab_put(stab, decl_getidentifier_symbol($1), FUNCNAME);
        f->spec = NULL;
        f->decl = $1;
      }

      scope_start(stab);
      /* Notice here that the function parameters are declared through
       * the declaration_list and we need to do nothing else!
       */
    }
    declaration_list compound_statement
    {
      astspec s = Declspec(SPEC_int);  /* return type defaults to "int" */
      stentry f;

      scope_end(stab);
      check_for_main_and_declare(s, $1);
      $$ = FuncDef(s, $1, $3, $4);
      
      f = symtab_get(stab, decl_getidentifier_symbol($1), FUNCNAME);
      if (!f->spec) f->spec = s;
      f->funcdef = $$;
    }
;

/*  ISO/IEC 9899:1999 6.9.1 */
declaration_list:
    declaration { $$ = $1; }
  | declaration_list declaration
    {
      $$ = BlockList($1, $2);         /* Same as block list */
    }
;


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *     GCC EXTENSIONS RULES                                      *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


/* -------------------------------------------------------------------------
 * ------------ asm: we cannot live happily without it ---------------------
 * -------------------------------------------------------------------------
 */

asm_statement:
    __ASM__ asm_stmtrest 
    {
      ($$ = $2)->u.assem->qualifiers = NULL;
    }
  | __ASM__ asm_qualifiers asm_stmtrest 
    {
      ($$ = $3)->u.assem->qualifiers = $2;
    }
;

asm_stmtrest:
    '(' string_literal ')'
    {
      $$ = BasicAsm(NULL, $2);
    }
  | '(' string_literal ':' asm_output ')'
    {
      $$ = XtendAsm(NULL, $2, $4, NULL, NULL);
    }
  | '(' string_literal ':' asm_output ':' asm_input ')'
    {
      $$ = XtendAsm(NULL, $2, $4, $6, NULL);
    }
  | '(' string_literal ':' asm_output ':' asm_input ':' asm_clobbers ')'
    {
      $$ = XtendAsm(NULL, $2, $4, $6, $8);
    }
  | GOTO '(' string_literal ':' ':' asm_input ':' asm_clobbers ':' labellist ')'
    {
      $$ = XtendAsmGoto($3, $6, $8, $10);
    }
;

asm_qualifiers:
    asm_qualifier { $$ = $1; }
  | asm_qualifiers asm_qualifier
    {
      $$ = Speclist_right($1, $2);
    }
;

asm_qualifier:
    VOLATILE { $$ = Declspec(SPEC_volatile); }
  | INLINE   { $$ = Declspec(SPEC_inline); }
;

asm_output:
    {
      $$ = NULL;
    }
  | asm_outoperand { $$ = $1; }
  | asm_output ',' asm_outoperand
    {
      $$ = XAsmOpList($1, $3);
    }
;

asm_outoperand:
    '[' IDENTIFIER ']' string_literal '(' unary_expression /* lvalue */ ')'
    {
      $$ = XAsmOperand(IdentName($2), $4, $6);
    }
  | string_literal '(' unary_expression /* lvalue */ ')'
    {
      $$ = XAsmOperand(NULL, $1, $3);
    }
;

asm_input:
    {
      $$ = NULL;
    }
  | asm_inoperand { $$ = $1; }
  | asm_input ',' asm_inoperand
    {
      $$ = XAsmOpList($1, $3);
    }
;

asm_inoperand:
    '[' IDENTIFIER ']' string_literal '(' expression ')'
    {
      $$ = XAsmOperand(IdentName($2), $4, $6);
    }
  | string_literal '(' expression ')'
    {
      $$ = XAsmOperand(NULL, $1, $3);
    }
;

asm_clobbers:
    string_literal 
    {
      $$ = String($1);
    }
  | asm_clobbers ',' string_literal 
    {
       $$ = CommaList($1, String($3));
    }
;

labellist:
    IDENTIFIER 
    { 
      $$ = IdentName($1);
    }
  | labellist ',' IDENTIFIER 
    {
       $$ = CommaList($1, IdentName($3));
    }
;

asm_asmname:
    __ASM__ '(' string_literal ')'
    {
      $$ = AsmNameSpec($3);
    }

/* -------------------------------------------------------------------------
 * ------------ attributes                             ---------------------
 * -------------------------------------------------------------------------
 */
 
attribute_optseq:
		// empty
		{
			$$ = NULL;
		}              %prec NOELSE
	|	attribute_seq  
		{
			$$ = $1;
		}              %prec ELSE       // force this rule if __ATTRIBUTE__ met...
;

attribute_seq:
		attribute
		{
			$$ = $1;
		}
	|	attribute_seq attribute
		{
			$$ = Speclist_left($1, $2);
		}
;

attribute:
		__ATTRIBUTE__ 
		{
			if (strlen($1) == 0) parse_error(1, "invalid attribute syntax");
			$$ = AttrSpec(strdup($1));
		}
;


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *     OPENMP RULES                                              *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


/* -------------------------------------------------------------------------
 * --- OpenMP Version 2.5 ISO/IEC 9899:1999 additions begin ----------------
 * -------------------------------------------------------------------------
 */


declaration_definition:
  //From external_declaration
    function_definition { $$ = $1; }
  | declaration { $$ = $1; }
;

// OpenMP V4.0
function_statement: // TODO
    function_definition { $$ = $1; }
    //TODO function declaration
;

// OpenMP V4.0
declarations_definitions_seq:
    declaration_definition { $$ = $1; }
  | declarations_definitions_seq declaration_definition
    {
      $$ = pastree = BlockList($1, $2);
    }
;

openmp_construct:
    parallel_construct { $$ = $1; }
  | for_construct { $$ = $1; }
  | sections_construct { $$ = $1; }
  | single_construct { $$ = $1; }
  | parallel_for_construct { $$ = $1; }
  | parallel_sections_construct { $$ = $1; }
  | master_construct { $$ = $1; }
  | critical_construct { $$ = $1; }
  | atomic_construct { $$ = $1; }
  | ordered_construct { $$ = $1; }
  /* OpenMP V3.0 */
  |  task_construct { $$ = $1; }
  /* OpenMP V4.0 */
  | simd_construct { $$ = $1; }
  | for_simd_construct { $$ = $1; }
  | parallel_for_simd_construct { $$ = $1; }
  | target_data_construct { $$ = $1; }
  | target_construct { $$ = $1; }
  | teams_construct { $$ = $1; }
  | distribute_construct { $$ = $1; }
  | distribute_simd_construct { $$ = $1; }
  | distribute_parallel_for_construct { $$ = $1; }
  | distribute_parallel_for_simd_construct { $$ = $1; }
  | target_teams_construct { $$ = $1; }
  | target_parallel_construct { $$ = $1; }
  | target_parallel_for_construct { $$ = $1; }
  | teams_distribute_construct { $$ = $1; }
  | teams_distribute_simd_construct { $$ = $1; }
  | target_teams_distribute_construct { $$ = $1; }
  | target_teams_distribute_simd_construct { $$ = $1; }
  | teams_distribute_parallel_for_construct { $$ = $1; }
  | target_teams_distribute_parallel_for_construct { $$ = $1; }
  | teams_distribute_parallel_for_simd_construct { $$ = $1; }
  | target_teams_distribute_parallel_for_simd_construct { $$ = $1; }
  /* OpenMP V4.0 2.12.5 page 126 */
  | taskgroup_construct { $$ = $1; }
  /* OpenMP V5.1 2.8 page 104 */
  | masked_construct { $$ = $1; }
  /* new-directive.sh:openmpconstructs */
;

openmp_directive:
        /*
    pomp_construct { $$ = $1; }
  | */
    /* We create constructs out of the next directive-only rules,
     * for uniformity.
     */
    barrier_directive
    {
      $$ = OmpConstruct(DCBARRIER, $1, NULL);
    }
  | flush_directive
    {
      $$ = OmpConstruct(DCFLUSH, $1, NULL);
    }
  | /* OpenMP V3.0 */
    taskwait_directive
    {
      $$ = OmpConstruct(DCTASKWAIT, $1, NULL);
    }
  | /* OpenMP V3.1 */
    taskyield_directive
    {
      $$ = OmpConstruct(DCTASKYIELD, $1, NULL);
    }
  | /* OpenMP V4.0 2.13.1 page 140 */
    cancel_directive
    {
      $$ = OmpConstruct(DCCANCEL, $1, NULL);
    }
  | /* OpenMP V4.0 2.13.2 page 143 */
    cancellation_point_directive
    {
      $$ = OmpConstruct(DCCANCELLATIONPOINT, $1, NULL);
    }
  | /* OpenMP V4.0 2.9.3 page 81 */
    target_update_directive
    {
      $$ = OmpConstruct(DCTARGETUPDATE, $1, NULL);
    }
  | /* OpenMP v4.5, 2.10.2, page 97 */
    target_enter_data_directive
    {
      $$ = OmpConstruct(DCTARGETENTERDATA, $1, NULL);
    }
  | /* OpenMP v4.5, 2.10.3, page 100 */
    target_exit_data_directive
    {
      $$ = OmpConstruct(DCTARGETEXITDATA, $1, NULL);
    }
  | /* OpenMP v5.1, 2.5.4, page 90 */
    error_directive 
    { 
      $$ = OmpConstruct(DCERROR, $1, NULL);
    }
;

structured_block:
    statement { $$ = $1; }
;

parallel_construct:
    parallel_directive structured_block
    {
      $$ = OmpConstruct(DCPARALLEL, $1, $2);
      $$->l = $1->l;
    }
;

parallel_directive:
    PRAGMA_OMP OMP_PARALLEL parallel_clause_optseq '\n'
    {
      $$ = OmpDirective(DCPARALLEL, $3);
    }
;

parallel_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | parallel_clause_optseq parallel_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | parallel_clause_optseq ',' parallel_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

parallel_clause:
    unique_parallel_clause { $$ = $1; }
  | if_clause { $$ = $1; }
  | data_default_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_sharing_clause { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
;

/* Starting with OpenMP v6.0, and because of the ubiquitous presence of the 
 * directive-name modifier there exist lexical conflicts in clauses that
 * accept expression (and other) arguments. The problem is that to parse the 
 * expression correctly, OpenMP must be paused (sc_pause_openmp()) so that 
 * identifiers that have the same name as OpenMP keywords are not recognized 
 * as such. But if OpenMP is paused early (which is in most cases unavoidable
 * due to the 1 lookahead token), the parser cannot recognize the OpenMP
 * directive name tokens. Consequently, we have to use IDENTIFIER tokens
 * and then convert them to directive-name modifiers (mk_dirname_modifier()
 * is used for that purpose). 
 *
 * For the cases where OpenMP does not need to be paused (e.g. clauses with 
 * no or constant arguments), we use the dirname_modifier which uses regular
 * OpenMP tokens.
 */

/* OpenMP v6.0; allow directive-name modifier: 
 * Use an unary node to encode the modifier and the expression itself
 */
paren_dirnamemod_and_expr:
		'(' expression ')'  
		{ 
		  $$ = UnaryOperator(OCM_none, $2);
		}
	| '(' IDENTIFIER ':' expression ')'
	  {
	    $$ = UnaryOperator(mk_dirname_modifier($2), $4);
	  }
;

/* OpenMP v6.0; allow directive-name modifier: 
 * Use an unary node to encode the modifier and an optional expression
 */
paren_dirnamemod_and_optexpr:
		'(' expression ')'  
		{ 
		  $$ = UnaryOperator(OCM_none, $2);
		}
	| '(' IDENTIFIER ':' ')'
	  {
	    $$ = UnaryOperator(mk_dirname_modifier($2), NULL);
	  }
	| '(' IDENTIFIER ':' expression ')'
	  {
	    $$ = UnaryOperator(mk_dirname_modifier($2), $4);
	  }
;

/* OpenMP v6.0; allow directive-name modifier */
paren_dirnamemod_and_varlist:
		'(' variable_list ')'  
		{ 
		  $$ = VarlistClause(OCM_none, $2);                  /* Dummy type */
		}
	| '(' IDENTIFIER ':' variable_list ')'
	  {
	    $$ = VarlistClause(OCM_none, $4);  /* Dummy type */
	    add_modifier($$, mk_dirname_modifier($2));
	  }
;

/* OpenMP v6.0; allow directive-name modifier */
paren_dirnamemod_and_xlist:
		'(' variable_array_section_list ')'  
		{ 
		  $$ = OmpXlistClause(OCM_none, OC_DontCare, $2); /* Dummy type */
		}
	| '(' IDENTIFIER ':' variable_array_section_list ')'
	  {
	    $$ = OmpXlistClause(OCM_none, OC_DontCare, $4); /* Dummy type */
	    add_modifier($$, mk_dirname_modifier($2));
	  }
;

/* directive-name modifier tokens for clauses as per OpenMP v6.0 */
dirname_modifier:
    OMP_PARALLEL          { $$ = DirnameModifier(DCPARALLEL); } 
  | OMP_FOR               { $$ = DirnameModifier(DCFOR); } 
  | OMP_SECTIONS          { $$ = DirnameModifier(DCSECTIONS); } 
  | OMP_SINGLE            { $$ = DirnameModifier(DCSINGLE); } 
  | OMP_CRITICAL          { $$ = DirnameModifier(DCCRITICAL); } 
  | OMP_ATOMIC            { $$ = DirnameModifier(DCATOMIC); } 
  | OMP_ORDERED           { $$ = DirnameModifier(DCORDERED); }
  | OMP_BARRIER           { $$ = DirnameModifier(DCBARRIER); } 
  | OMP_FLUSH             { $$ = DirnameModifier(DCFLUSH); } 
  | OMP_THREADPRIVATE     { $$ = DirnameModifier(DCTHREADPRIVATE); } 
  | OMP_TASK              { $$ = DirnameModifier(DCTASK); } 
  | OMP_TASKWAIT          { $$ = DirnameModifier(DCTASKWAIT); }   
  | OMP_TASKYIELD         { $$ = DirnameModifier(DCTASKYIELD); }  
  | OMP_SIMD              { $$ = DirnameModifier(DCSIMD); } 
  | OMP_DISTRIBUTE        { $$ = DirnameModifier(DCDISTRIBUTE); } 
  | OMP_TARGET            { $$ = DirnameModifier(DCTARGET); } 
  | OMP_TARGETDATA        { $$ = DirnameModifier(DCTARGETDATA); } 
  | OMP_TARGETUPDATE      { $$ = DirnameModifier(DCTARGETUPDATE); } 
  | OMP_DECLARETARGET     { $$ = DirnameModifier(DCDECLARETARGET); } 
  | OMP_CANCEL            { $$ = DirnameModifier(DCCANCEL); } 
  | OMP_CANCELLATIONPOINT { $$ = DirnameModifier(DCCANCELLATIONPOINT); } 
  | OMP_TASKGROUP         { $$ = DirnameModifier(DCTASKGROUP); }
  | OMP_TEAMS             { $$ = DirnameModifier(DCTEAMS); } 
  | OMP_TARGETENTERDATA   { $$ = DirnameModifier(DCTARGETENTERDATA); } 
  | OMP_TARGETEXITDATA    { $$ = DirnameModifier(DCTARGETEXITDATA); } 
  | OMP_REQUIRES          { $$ = DirnameModifier(DCREQUIRES); } 
  | OMP_MASKED	          { $$ = DirnameModifier(DCMASKED); }	
  | OMP_ERROR             { $$ = DirnameModifier(DCERROR); }
/* OMP_MASTER is deprecated as a directive name (albeit old programs may use it)
   but it surely cannot be used as a directive name modifier */ 
;

/* TODO: maybe return an intvec instead? */
/* Optional modifier token */
dirname_modifier_opt:
    /* nothing */        { $$ = OCM_none; }
  | dirname_modifier ':' { $$ = $1; }
;

/* Optional modifier token in parentheses */
paren_dirnamemod_maybe:
		/* empty */                  { $$ = OCM_none; }
	| '(' dirname_modifier ')'     { $$ = $2; }
	| '(' dirname_modifier ':' ')' { $$ = $2; }
;

num_threads_clause:
		OMP_NUMTHREADS { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(NumthreadsClause($3->left), $3->opid);
      free($3);
		}
;

copyin_clause:
    OMP_COPYIN { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCCOPYIN;
      $$ = $3;
		}
;

unique_parallel_clause:
    num_threads_clause { $$ = $1; }
  | copyin_clause { $$ = $1; }
  | procbind_clause { $$ = $1; }
  |  /* Clause added for Aggelo's auto scoping */
    OMP_AUTO { sc_pause_openmp(); } '(' variable_list ')'
    {
      sc_start_openmp();
      $$ = VarlistClause(OCAUTO, $4);
    }
;

for_construct:
    for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCFOR, $1, $2);
    }
;

for_directive:
    PRAGMA_OMP OMP_FOR for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCFOR, $3);
    }
;

for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | for_clause_optseq for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | for_clause_optseq ',' for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

for_clause:
    unique_for_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

nowait_clause:
    OMP_NOWAIT { $$ = PlainClause(OCNOWAIT); }
  | OMP_NOWAIT '(' dirname_modifier ':' ')'
    {
      $$ = add_modifier(PlainClause(OCNOWAIT), $3);
    }
;

unique_for_clause:
    ordered_clause { $$ = $1; }
  | schedule_clause { $$ = $1; }
  | collapse_clause { $$ = $1; }
  | tag_clause { $$ = $1; }
;

ordered_clause:
    OMP_ORDERED
    {
      $$ = PlainClause(OCORDERED);
    }
  | OMP_ORDERED { sc_pause_openmp(); } paren_dirnamemod_and_optexpr
    {
      int n = 0, er = 0;
      sc_start_openmp();
      if ($3->left == NULL)
        $$ = add_modifier(PlainClause(OCORDERED), $3->opid);
			else
			{
	      if (xar_expr_is_constant($3->left))
	      {
	        n = xar_calc_int_expr($3->left, &er);
	        if (er) n = 0;
	      }
	      if (n <= 0)
	        parse_error(1, "invalid number in collapse() clause.\n");
	      $$ = add_modifier(OrderedNumClause(n), $3->opid);
			}
			free($3);
    }
;

schedule_clause:
    OMP_SCHEDULE '(' schedule_mod_seq schedule_kind ')'
    {
      check_schedule($4, $3);
      $$ = ScheduleClause($4, NULL);
      if ($3) 
        $$->modifs = $3;
    }
  | OMP_SCHEDULE '(' schedule_mod_seq schedule_kind { sc_pause_openmp(); } ',' 
        expression ')'
    {
      sc_start_openmp();
      if ($4 == OC_runtime)
        parse_error(1, "\"runtime\" schedules may not have a chunksize.\n");
      check_schedule($4, $3);
      $$ = ScheduleClause($4, $7);
      if ($3) 
        $$->modifs = $3;
    }
  | OMP_SCHEDULE '(' OMP_AFFINITY ','
    {  /* non-OpenMP schedule */
      tempsave = checkDecls;
      checkDecls = 0;   /* Because the index of the loop is usualy involved */
      sc_pause_openmp();
    }
    expression ')'
    {
      sc_start_openmp();
      checkDecls = tempsave;
      $$ = ScheduleClause(OC_affinity, $6);
    }
;

schedule_kind:
    OMP_STATIC { $$ = OC_static; }
  | OMP_DYNAMIC { $$ = OC_dynamic; }
  | OMP_GUIDED { $$ = OC_guided; }
  | OMP_RUNTIME { $$ = OC_runtime; }
  | OMP_AUTO { $$ = OC_auto; }         /* OpenMP 3.0 */
  | error { parse_error(1, "invalid openmp schedule type.\n"); }
;

schedule_mod_seq:
    /* empty */ { $$ = NULL; }
  | schedule_mod ':' 
    { 
      $$ = intvec_new_withelems(1, $1);
    }
  | schedule_mod ',' schedule_mod ':'
    { 
      if ((IsDirnameModifier($1) && IsDirnameModifier($3)) ||
          (!IsDirnameModifier($1) && !IsDirnameModifier($3)))
        parse_error(1, "invalid schedule clause modifiers.\n");
      if (IsDirnameModifier($1))
        $$ = intvec_new_withelems(2, $1, $3);
      else
        $$ = intvec_new_withelems(2, $3, $1); /* prefer direname-modifier 1st */
 		}
;

schedule_mod:
    OMP_MONOTONIC    { $$ = OCM_monotonic; }
  | OMP_NONMONOTONIC { $$ = OCM_nonmonotonic; }
  | dirname_modifier { $$ = $1; }
;

sections_construct:
    sections_directive section_scope
    {
      $$ = OmpConstruct(DCSECTIONS, $1, $2);
    }
;

sections_directive:
    PRAGMA_OMP OMP_SECTIONS sections_clause_optseq '\n'
    {
      $$ = OmpDirective(DCSECTIONS, $3);
    }
;

sections_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | sections_clause_optseq sections_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | sections_clause_optseq ',' sections_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

sections_clause:
    data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

section_scope:
    '{' section_sequence '}'
    {
      $$ = Compound($2);
    }
;

section_sequence:
    structured_block  // 1 shift/reduce conflict here
    {
      /* Make it look like it had a section pragma */
      $$ = OmpStmt( OmpConstruct(DCSECTION, OmpDirective(DCSECTION,NULL), $1) );
    }
  | section_directive structured_block
    {
      $$ = OmpStmt( OmpConstruct(DCSECTION, $1, $2) );
    }
  | section_sequence section_directive structured_block
    {
      $$ = BlockList($1, OmpStmt( OmpConstruct(DCSECTION, $2, $3) ));
    }
;

section_directive:
    PRAGMA_OMP OMP_SECTION '\n'
    {
      $$ = OmpDirective(DCSECTION, NULL);
    }
;

single_construct:
    single_directive structured_block
    {
      $$ = OmpConstruct(DCSINGLE, $1, $2);
    }
;

single_directive:
    PRAGMA_OMP OMP_SINGLE single_clause_optseq '\n'
    {
      $$ = OmpDirective(DCSINGLE, $3);
    }
;

single_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | single_clause_optseq single_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | single_clause_optseq ',' single_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

single_clause:
    unique_single_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

unique_single_clause:
    OMP_COPYPRIVATE { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCCOPYPRIVATE;
      $$ = $3;
		}
;

/* OpenMP V4.0 2.8.1 page 68 */
simd_construct:
    simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCSIMD, $1, $2);
    }
;

/* OpenMP V4.0 2.8.1 page 68 */
simd_directive:
    PRAGMA_OMP OMP_SIMD simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCSIMD, $3);
    }
;

simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | simd_clause_optseq simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | simd_clause_optseq ',' simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP V4.0 2.8.1 page 68 */
simd_clause:
    unique_simd_clause { $$ = $1; }
  | if_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
  | collapse_clause { $$ = $1; }
;

unique_simd_clause:
    safelen_clause { $$ = $1; }
  | linear_clause { $$ = $1; }
  | aligned_clause { $$ = $1; }
;

/* TODO: OpenMP V4.0 2.8.1 page 70 */
safelen_clause:
    OMP_SAFELEN '(' { sc_pause_openmp(); } expression /* CONSTANT */ ')'
    {
      int n = 0, er = 0;
      sc_start_openmp();
      if (xar_expr_is_constant($4))
      {
        n = xar_calc_int_expr($4, &er);
        if (er) n = 0;
      }
      if (n <= 0)
        parse_error(1, "invalid number in simdlen() clause.\n");
      //$$ = CollapseClause(n); //TODO SAFELEN
    }
;

/* TODO: OpenMP V4.0 2.8.2 page 74 */
inbranch_clause:
    OMP_INBRANCH
    {
      //$$ = PlainClause(OCINBRANCH); TODO ast
    }
  | OMP_NOTINBRANCH
    {
      //$$ = PlainClause(OCNOTINBRANCH); TODO ast
    }
;

/* TODO: OpenMP V4.0 2.8.2 page 73 */
uniform_clause:
    OMP_UNIFORM { sc_pause_openmp(); } '(' variable_list ')'
    {
      sc_start_openmp();
      //$$ = VarlistClause(OCUNIFORM, $4); TODO ast
    }
;

/* TODO: OpenMP V4.0 2.14.3.7 page 172 */
linear_clause:
    OMP_LINEAR { sc_pause_openmp(); } '(' variable_list optional_expression ')'
    {
      sc_start_openmp();
      // TODO ast
    }
;

/* TODO: OpenMP V4.0 2.8.1 page 70 and 2.8.2 page 74 */
aligned_clause: //The type of list items appearing in the aligned clause must be array or pointer.
    OMP_ALIGNED { sc_pause_openmp(); } '(' variable_list optional_expression ')'
    {
      sc_start_openmp();
      // TODO ast
    }
;

optional_expression:
    // empty
    {
      $$ = NULL;
    }
  |  ':' expression
    {
      // TODO ast
    }
;

/* OpenMP V4.0 2.8.2 page 72 */
declare_simd_construct: // TODO doesn't seem to be called from anywhere
    declare_simd_directive_seq function_statement
    {
      //$$ = OmpConstruct(DCDECLSIMD, $1, $2); TODO DCDECLSIMD or change it to stmt
    }
;

/* OpenMP V4.0 2.8.2 page 72 */
declare_simd_directive_seq:
    declare_simd_directive
    {
      //TODO
    }
  | declare_simd_directive_seq declare_simd_directive
    {
        //TODO
    }
;

/* OpenMP V4.0 2.8.2 page 72 */
declare_simd_directive:
    PRAGMA_OMP OMP_DECLARE OMP_SIMD declare_simd_clause_optseq '\n'
    {
      //$$ = OmpDirective(DCDECLSIMD, $4); TODO DCDECLSIMD
    }
;

declare_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | declare_simd_clause_optseq declare_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | declare_simd_clause_optseq ',' declare_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP V4.0 2.8.2 page 72 */
declare_simd_clause:
    /* TODO: OpenMP V4.0 2.8.2 page 73 */
    OMP_SIMDLEN '(' expression /* CONSTANT */ ')'
    {
      int n = 0, er = 0;
      if (xar_expr_is_constant($3))
      {
        n = xar_calc_int_expr($3, &er);
        if (er) n = 0;
      }
      if (n <= 0)
        parse_error(1, "invalid number in simdlen() clause.\n");
      //$$ = CollapseClause(n); //TODO SIMDLEN
    }
  | linear_clause { $$ = $1; }
  | aligned_clause { $$ = $1; }
  | uniform_clause { $$ = $1; }
  | inbranch_clause { $$ = $1; }
;

/* OpenMP V4.0 2.8.3 page 76 */
for_simd_construct:
    for_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCFORSIMD, $1, $2);
    }
;

/* OpenMP V4.0 2.8.3 page 76 */
for_simd_directive:
    PRAGMA_OMP OMP_FOR OMP_SIMD for_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCFORSIMD, $4);
    }
;

for_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | for_simd_clause_optseq for_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | for_simd_clause_optseq ',' for_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

for_simd_clause:
    for_clause { $$ = $1; }
  | unique_simd_clause { $$ = $1; }
;

/* OpenMP V4.0 2.10.4 page 100 */
parallel_for_simd_construct:
    parallel_for_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCPARFORSIMD, $1, $2);
    }
;

/* OpenMP V4.0 2.10.4 page 100 */
parallel_for_simd_directive:
    PRAGMA_OMP OMP_PARALLEL OMP_FOR OMP_SIMD parallel_for_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCPARFORSIMD, $5);
    }
;

parallel_for_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | parallel_for_simd_clause_optseq parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | parallel_for_simd_clause_optseq ',' parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

parallel_for_simd_clause:
    parallel_for_clause { $$ = $1; }
  | unique_simd_clause { $$ = $1; }
;

/* OpenMP V4.0 2.9.1 page 77 */
target_data_construct:
    target_data_directive structured_block
    {
      $$ = OmpConstruct(DCTARGETDATA, $1, $2);
      __has_target = 1;
    }
;

/* OpenMP V4.0 2.9.1 page 77 */
target_data_directive:
    PRAGMA_OMP OMP_TARGETDATA target_data_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETDATA, $3);
    }
;

target_data_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_data_clause_optseq target_data_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_data_clause_optseq ',' target_data_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_data_clause:
    device_clause { $$ = $1; }
  | map_clause
    {
      $$ = $1;
      /* OpenMP v4.5, 2.10.1, page 97: must be to/from/tofrom/alloc */
      if ($$->subtype != OC_tofrom && $$->subtype != OC_to && 
          $$->subtype != OC_from   && $$->subtype != OC_alloc)
        parse_error(1, "expected a map type of 'to', 'from', 'tofrom' or 'alloc'\n");
    }
  | if_clause { $$ = $1; }
  | use_device_ptr_clause    /* OpenMP v4.5, 2.10.1, page 96 */ { $$ = $1; }
;

/* OpenMP V4.0 2.9.1-3 77-83 */
device_clause:
    OMP_DEVICE { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(DeviceClause($3->left), $3->opid);
      free($3);
		}
;

/* OpenMP V4.0 2.14.5 page 177 */
/* OpenMP V4.5 2.15.5.1 page 216 */
map_clause:
    OMP_MAP '(' { sc_pause_openmp(); } variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = MapClause(OC_tofrom, $4);
    }
  | OMP_MAP '(' map_modifier_seq { sc_pause_openmp(); } ':' 
                variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = MapClause(check_map_clause_modifiers($3), $6);
      $$->modifs = $3;
    }
;

map_modifier_seq:
    map_modifier { $$ = intvec_new_withelems(1, $1); }
  | map_modifier_seq ',' map_modifier { $$ = intvec_append($1, 1, $3); }
;

/* OpenMP V4.5 2.15.5.1 page 216 */
/* Be ready for more modifiers in the future */
map_modifier:
    OMP_ALWAYS       { $$ = OCM_always; }
  | map_type         { $$ = MaptypeModifier($1); }
  | dirname_modifier { $$ = $1; }
;

/* TODO: this must be converted to a modifier */
/* OpenMP V4.0 2.14.5 page 178 */
map_type:
    OMP_ALLOC { $$ = OC_alloc; }
  | OMP_TO { $$ = OC_to; }
  | OMP_FROM { $$ = OC_from; }
  | OMP_TOFROM { $$ = OC_tofrom; }
  | OMP_RELEASE { $$ = OC_release;  }  /* OpenMP V4.5 2.15.5.1, p. 216 */ 
  | OMP_DELETE { $$ = OC_delete; }     /* OpenMP V4.5 2.15.5.1, p. 216 */
;

/* OpenMP v4.5, 2.10.1, page 96 */
use_device_ptr_clause:
    OMP_USE_DEVICE_PTR { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCUSEDEVPTR;
      $$ = $3;
		}
;

/* OpenMP v4.5, 2.10.4, page 103 */
defaultmap_clause:
    OMP_DEFAULTMAP '(' dirname_modifier_opt OMP_TOFROM ':' OMP_SCALAR ')'
    {
      $$ = add_modifier(PlainClause(OCDEFAULTMAP), $3); /* No params needed */
    }
;

/* OpenMP v4.5, 2.10.4, page 103 */
is_device_ptr_clause:
    OMP_IS_DEVICE_PTR { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCISDEVPTR;
      $$ = $3;
		}
;

/* OpenMP V4.0 2.9.2 page 79 */
target_construct:
    target_directive { $<type>$ = errorOnReturn;  errorOnReturn = 1; } 
    structured_block
    {
      errorOnReturn = $<type>2;
      $$ = OmpConstruct(DCTARGET, $1, $3);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.9.2 page 79 */
target_directive:
    PRAGMA_OMP OMP_TARGET target_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGET, $3);
    }
;

target_clause_optseq:
    /* empty */ { $$ = NULL; }
  | target_clause_optseq target_clause { $$ = OmpClauseList($1, $2); }
  | target_clause_optseq ',' target_clause { $$ = OmpClauseList($1, $3); }
;

target_clause:
    unique_target_clause { $$ = $1; }
  | if_clause { $$ = $1; }
  | depend_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | thread_limit_clause { $$ = $1; }  /* OpenMP v5.1, 2.14.5, page 197 */
;

unique_target_clause:
    device_clause { $$ = $1; }
  | map_clause
    {
      $$ = $1;
      /* OpenMP v4.5, 2.10.4, page 106: must be to/from/tofrom/alloc */
      if ($$->subtype != OC_tofrom && $$->subtype != OC_to && 
          $$->subtype != OC_from   && $$->subtype != OC_alloc)
        parse_error(1, "expected a map type of 'to', 'from', 'tofrom' or 'alloc'\n");
    }
  | defaultmap_clause    { $$ = $1; }  /* OpenMP v4.5, 2.10.4, page 103 */ 
  | is_device_ptr_clause { $$ = $1; }  /* OpenMP v4.5, 2.10.4, page 103 */ 
;

/* OpenMP v4.5, 2.10.2, page 97 */
target_enter_data_directive:
    PRAGMA_OMP OMP_TARGETENTERDATA target_enter_data_clause_seq '\n'
    {
      if (xc_clauselist_get_clause($3, OCMAP, DCIGNORE, false) == NULL)
        parse_error(1, "target enter data directives must contain at least 1 "
                       "map() clause");
      $$ = OmpDirective(DCTARGETENTERDATA, $3);
      __has_target = 1;
    }
;

target_enter_data_clause_seq:
    target_enter_data_clause { $$ = $1; }
  | target_enter_data_clause_seq target_enter_data_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_enter_data_clause_seq ',' target_enter_data_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_enter_data_clause:
    map_clause
    {
      $$ = $1;
      /* OpenMP v4.5, 2.10.2, page 99: must be to/alloc */
      if ($$->subtype != OC_to && $$->subtype != OC_alloc)
        parse_error(1, "expected a map type of 'to' or 'alloc'\n");
    }
  | device_clause { $$ = $1; }
  | if_clause { $$ = $1; }
  | depend_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

/* OpenMP v4.5, 2.10.3, page 100 */
target_exit_data_directive:
    PRAGMA_OMP OMP_TARGETEXITDATA target_exit_data_clause_seq '\n'
    {
      if (xc_clauselist_get_clause($3, OCMAP, DCIGNORE, false) == NULL)
        parse_error(1, "target exit data directives must contain at least 1 "
                       "map() clause");
      $$ = OmpDirective(DCTARGETEXITDATA, $3);
      __has_target = 1;
    }
;

target_exit_data_clause_seq:
    target_exit_data_clause { $$ = $1; }
  | target_exit_data_clause_seq target_exit_data_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_exit_data_clause_seq ',' target_exit_data_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_exit_data_clause:
    map_clause
    {
      $$ = $1;
      /* OpenMP v4.5, 2.10.3, page 102: must be from/release/delete */
      if ($$->subtype != OC_from && $$->subtype != OC_release &&
          $$->subtype != OC_delete)
        parse_error(1, "expected a map type of 'from', 'release' or 'delete'\n");
    }
  | device_clause { $$ = $1; }
  | if_clause     { $$ = $1; }
  | depend_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

/* OpenMP V4.0 2.9.3 page 81 */
target_update_directive:
    PRAGMA_OMP OMP_TARGETUPDATE target_update_clause_seq '\n'
    {
      $$ = OmpDirective(DCTARGETUPDATE, $3);
      __has_target = 1;
    }
;

target_update_clause_seq:
    target_update_clause { $$ = $1; }
  | target_update_clause_seq target_update_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_update_clause_seq ',' target_update_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_update_clause:
    motion_clause { $$ = $1; }
  | device_clause { $$ = $1; }
  | if_clause     { $$ = $1; }
  | depend_clause { $$ = $1; }
  | nowait_clause { $$ = $1; }
;

/* OpenMP v5.1, 2.5.4, page 90 */
error_directive:
		PRAGMA_OMP OMP_ERROR error_clause_seq '\n'
		{
			$$ = OmpDirective(DCERROR, $3);
		}
;

error_clause_seq:
		error_clause {$$ = $1; }
	| error_clause_seq error_clause {$$ = OmpClauseList($1, $2); }
	| error_clause_seq ',' error_clause {$$ = OmpClauseList($1, $3); }
;

error_clause:
    at_clause { $$ = $1; }
  | severity_clause { $$ = $1; }
  | message_clause { $$ = $1; }
;

at_clause:
    OMP_AT '(' dirname_modifier_opt at_action ')' 
    { 
      $$ = add_modifier(AtClause($4), $3);
    }
;

at_action:
    OMP_COMPILATION { $$ = OC_compilation; }
  | OMP_EXECUTION { $$ = OC_execution; }
;

severity_clause:
    OMP_SEVERITY '(' dirname_modifier_opt severity_level ')' 
    { 
      $$ = add_modifier(SeverityClause($4), $3);
    }
;

severity_level:
    OMP_FATAL { $$ = OC_fatal; }
  | OMP_WARNING { $$ = OC_warning; }
;

message_clause:
    OMP_MESSAGE '(' dirname_modifier_opt string_literal ')' 
    { 
      $$ = add_modifier(MessageClause($4), $3); 
    }
;

/* OpenMP 5.1 2.8 page 104 */
filter_clause:
    OMP_FILTER { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(FilterClause($3->left), $3->opid);
      free($3);
		}
;

fail_memmodel:
    OMP_SEQ_CST { $$ = OC_seq_cst; }
  | OMP_ACQUIRE { $$ = OC_acquire; }
  | OMP_RELAXED { $$ = OC_relaxed; }
;

/* new-clause.sh:clauses */
motion_clause:
    to_clause { $$ = $1; }
  | from_clause { $$ = $1; }
;


to_clause:
    OMP_TO { sc_pause_openmp(); } paren_dirnamemod_and_xlist
		{
			sc_start_openmp();
			$3->type = OCTO;
			$$ = $3;
		}
;

from_clause:
    OMP_FROM { sc_pause_openmp(); } paren_dirnamemod_and_xlist
		{
			sc_start_openmp();
			$3->type = OCFROM;
			$$ = $3;
		}
;

/* OpenMP V4.0, 2.9.4, page 83 */
/* OpenMP V4.5, 2.10.6, page 110 (updated) */
declare_target_construct:
    declare_target_directive declarations_definitions_seq 
    end_declare_target_directive
    {
      $$ = OmpConstruct(DCDECLARETARGET, $1, $2);
    }
  | declare_target_directive_v45
    {
      $$ = OmpConstruct(DCDECLARETARGET, $1, NULL);
    }
;

declare_target_directive:
    PRAGMA_OMP OMP_DECLARETARGET'\n'
    {
      $$ = OmpDirective(DCDECLARETARGET, NULL);
    }
;

end_declare_target_directive:
    PRAGMA_OMP OMP_ENDDECLARETARGET'\n'
    {
      //$$ = OmpDirective(DCENDDECLARETARGET, NULL); TODO DCENDDECLARETARGET
    }
;

/* OpenMP V4.5, 2.10.6, page 110 */
declare_target_directive_v45:
    PRAGMA_OMP OMP_DECLARETARGET
         '(' funcname_variable_array_section_list ')' '\n'
    {
      $$ = OmpDirective(DCDECLARETARGET, UpdateClause(OCTO, $4));
    }
  | PRAGMA_OMP OMP_DECLARETARGET declare_target_clause_optseq '\n'
    {
      $$ = OmpDirective(DCDECLARETARGET, $3);
    }
;

/* OpenMP V4.5, 2.10.6, page 110 */
declare_target_clause_optseq:
    unique_declare_target_clause { $$ = $1; }
  | declare_target_clause_optseq unique_declare_target_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | declare_target_clause_optseq ',' unique_declare_target_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP V4.5, 2.10.6, page 110 */
unique_declare_target_clause:
    OMP_TO { sc_pause_openmp(); } decltarg_to_clause_args
    {
      sc_start_openmp();
      $$ = $3;
    }
  | OMP_LINK
    { 
      tempsave = checkDecls;   /* No check--the directive can appear anywhere */
      checkDecls = 0; 
      sc_pause_openmp(); 
    } 
    link_clause_args
    {
      sc_start_openmp();
      checkDecls = tempsave;
      $$ = $3;
    }
;

decltarg_to_clause_args:
		'(' funcname_variable_array_section_list ')'
		{
			$$ = UpdateClause(OCTO, $2);
		}
	| '(' IDENTIFIER ':' funcname_variable_array_section_list ')'
		{
			$$ = UpdateClause(OCTO, $4);
		}
;

link_clause_args:
		'(' variable_array_section_list ')'
		{
			$$ = UpdateClause(OCLINK, $2);
		}
	| '(' IDENTIFIER ':' variable_array_section_list ')'
		{
			$$ = UpdateClause(OCLINK, $4);
		}
;

/* OpenMP V5.0 2.7 page 82
 * OpenMP V4.0 2.9.5 page 86
 */
teams_construct:
    teams_directive structured_block
    {
      $$ = OmpConstruct(DCTEAMS, $1, $2);
    }
;

/* OpenMP V5.0 2.7 page 82
 * OpenMP V4.0 2.9.5 page 86 
 */
teams_directive:
    PRAGMA_OMP OMP_TEAMS teams_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTEAMS, $3);
    }
;

teams_clause_optseq:
    /* empty */ { $$ = NULL; }
  | teams_clause_optseq teams_clause { $$ = OmpClauseList($1, $2); }
  | teams_clause_optseq ',' teams_clause { $$ = OmpClauseList($1, $3); }
;

teams_clause:
    unique_teams_clause { $$ = $1; }
  | data_default_clause { $$ = $1; }
  | data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_sharing_clause { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
  | thread_limit_clause { $$ = $1; }
  /* TODO: allocate() clause */
;

thread_limit_clause:
    /* OpenMP V4.0 2.9.5 page 87 */
    OMP_THREADLIMIT { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(ThreadlimitClause($3->left), $3->opid);
      free($3);
		}
;

numteams_args:
		'(' assignment_expression ')'  
		{ 
		  $$ = NumteamsClause(NULL, $2);
		}
	| '(' assignment_expression ':' assignment_expression ')'
	  {
	    if ($2->type == IDENT && mk_dirname_modifier($2->u.sym->name) != OCM_none)
	      $$ = NumteamsClause(NULL, $4);   /* FIXME: use the modifier */
	    else
	      $$ = NumteamsClause($2, $4);
	  }
	| '(' assignment_expression ',' assignment_expression ':' assignment_expression ')'
	  {
	    if ($2->type == IDENT && mk_dirname_modifier($2->u.sym->name) != OCM_none)
	      $$ = NumteamsClause($4, $6);   /* FIXME: use the modifier */
	    else
	      if ($4->type == IDENT && mk_dirname_modifier($4->u.sym->name) != OCM_none)
	        $$ = NumteamsClause($2, $6);   /* FIXME: use the modifier */
	      else
	        parse_error(1, "incorrect arguements in numteams clause.\n");
	  }
;

unique_teams_clause:
    /* OpenMP V4.0 2.9.5 page 87 */
    /* OpenMP V5.1 2.7 page 82 */
    OMP_NUMTEAMS { sc_pause_openmp(); } numteams_args
    {
      sc_start_openmp();
      $$ = $3;
    }
;

/* OpenMP V4.0 OpenMP V4.0 2.9.6 page 88 */
distribute_construct:
    distribute_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCDISTRIBUTE, $1, $2);
    }
;

/* OpenMP V4.0 OpenMP V4.0 2.9.6 page 88 */
distribute_directive:
    PRAGMA_OMP OMP_DISTRIBUTE distribute_clause_optseq '\n'
    {
      $$ = OmpDirective(DCDISTRIBUTE, $3);
    }
;

distribute_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | distribute_clause_optseq distribute_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | distribute_clause_optseq ',' distribute_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

distribute_clause:
    data_privatization_clause { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | collapse_clause { $$ = $1; }
  | unique_distribute_clause { $$ = $1; }
;

unique_distribute_clause:
    OMP_DISTSCHEDULE '(' dirname_modifier_opt OMP_STATIC ')'
    {
      $$ = add_modifier(DistScheduleClause(OC_static, NULL), $3);
    }
  | OMP_DISTSCHEDULE '(' dirname_modifier_opt OMP_STATIC 
                         { sc_pause_openmp(); } ',' expression ')'
    {
      sc_start_openmp();
      $$ = add_modifier(DistScheduleClause(OC_static, $7), $3);
    }
;

/* OpenMP V4.0 2.9.7 page 91 */
distribute_simd_construct:
    distribute_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCDISTSIMD, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V4.0 2.9.7 page 91 */
distribute_simd_directive:
    PRAGMA_OMP OMP_DISTRIBUTE OMP_SIMD distribute_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCDISTSIMD, $4);
    }
;

distribute_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | distribute_simd_clause_optseq distribute_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | distribute_simd_clause_optseq ',' distribute_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

distribute_simd_clause:
    distribute_clause  { $$ = $1; }
  | unique_simd_clause { $$ = $1; }
  | if_clause          { $$ = $1; }
;

/* OpenMP V4.0 2.9.8 page 92 */
distribute_parallel_for_construct:
    distribute_parallel_for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCDISTPARFOR, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V4.0 2.9.8 page 92 */
distribute_parallel_for_directive:
    PRAGMA_OMP OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR distribute_parallel_for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCDISTPARFOR, $5);
    }
;

distribute_parallel_for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | distribute_parallel_for_clause_optseq distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | distribute_parallel_for_clause_optseq ',' distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

distribute_parallel_for_clause:
    unique_distribute_clause { $$ = $1; }
  | parallel_for_clause      { $$ = $1; }
;

/* OpenMP V4.0 2.9.9 page 94 */
distribute_parallel_for_simd_construct:
    distribute_parallel_for_simd_directive structured_block
    {
      $$ = OmpConstruct(DCDISTPARFORSIMD, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V4.0 2.9.9 page 94  */
distribute_parallel_for_simd_directive:
    PRAGMA_OMP OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR OMP_SIMD 
                                 distribute_parallel_for_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCDISTPARFORSIMD, $6);
    }
;

distribute_parallel_for_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | distribute_parallel_for_simd_clause_optseq distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | distribute_parallel_for_simd_clause_optseq ',' distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

distribute_parallel_for_simd_clause:
    unique_distribute_clause { $$ = $1; }
  | parallel_for_simd_clause { $$ = $1; }
;

/* OpenMP V4.0 2.10.5 page 101 */
target_teams_construct:
    target_teams_directive structured_block //TODO find out if structured-block or iteration-statement
    {
      $$ = OmpConstruct(DCTARGETTEAMS, $1, $2);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.10.5 page 101 */
target_teams_directive:
    PRAGMA_OMP OMP_TARGET OMP_TEAMS target_teams_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETTEAMS, $4);
    }
;

target_teams_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_teams_clause_optseq target_teams_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_teams_clause_optseq ',' target_teams_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_teams_clause:
    teams_clause         { $$ = $1; }
  | unique_target_clause { $$ = $1; }
  | if_clause            { $$ = $1; }
  | depend_clause        { $$ = $1; }
  | nowait_clause        { $$ = $1; }
;

/* OpenMP V4.5 2.11.5 page 203 */
target_parallel_construct:
    target_parallel_directive structured_block 
    {
      $$ = OmpConstruct(DCTARGETPARALLEL, $1, $2);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.5 2.11.5 page 203 */
target_parallel_directive:
    PRAGMA_OMP OMP_TARGET OMP_PARALLEL target_parallel_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETPARALLEL, $4);
    }
;

target_parallel_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_parallel_clause_optseq target_parallel_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_parallel_clause_optseq ',' target_parallel_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_parallel_clause:
    unique_parallel_clause       { $$ = $1; }
  | unique_target_clause         { $$ = $1; }
  | if_clause                    { $$ = $1; }
  | data_default_clause          { $$ = $1; }
  | data_privatization_clause    { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_sharing_clause          { $$ = $1; }
  | data_reduction_clause        { $$ = $1; }
  | depend_clause                { $$ = $1; }
  | nowait_clause                { $$ = $1; }
  | thread_limit_clause          { $$ = $1; }
;

/* OpenMP V4.0 2.10.6 page 102 */
teams_distribute_construct:
    teams_distribute_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTEAMSDIST, $1, $2);
    }
;

/* OpenMP V4.0 2.10.6 page 102 */
teams_distribute_directive:
    PRAGMA_OMP OMP_TEAMS OMP_DISTRIBUTE teams_distribute_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTEAMSDIST, $4);
    }
;

teams_distribute_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | teams_distribute_clause_optseq teams_distribute_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | teams_distribute_clause_optseq ',' teams_distribute_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

teams_distribute_clause:
    unique_teams_clause   { $$ = $1; }
  | data_sharing_clause   { $$ = $1; }
  | data_reduction_clause { $$ = $1; }
  | distribute_clause     { $$ = $1; }
  | thread_limit_clause   { $$ = $1; }
;

/* OpenMP V4.0 2.10.7 page 104 */
teams_distribute_simd_construct:
    teams_distribute_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTEAMSDISTSIMD, $1, $2);
    }
;

/* OpenMP V4.0 2.10.7 page 104 */
teams_distribute_simd_directive:
    PRAGMA_OMP OMP_TEAMS OMP_DISTRIBUTE OMP_SIMD teams_distribute_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTEAMSDISTSIMD, $5);
    }
;

teams_distribute_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | teams_distribute_simd_clause_optseq teams_distribute_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | teams_distribute_simd_clause_optseq ',' teams_distribute_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

teams_distribute_simd_clause:
    unique_teams_clause    { $$ = $1; }
  | data_sharing_clause    { $$ = $1; }
  | data_reduction_clause  { $$ = $1; }
  | distribute_simd_clause { $$ = $1; }
  | thread_limit_clause    { $$ = $1; }
;

/* OpenMP V4.0 2.10.8 page 105 */
target_teams_distribute_construct:
    target_teams_distribute_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTARGETTEAMSDIST, $1, $2);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.10.8 page 105 */
target_teams_distribute_directive:
    PRAGMA_OMP OMP_TARGET OMP_TEAMS OMP_DISTRIBUTE target_teams_distribute_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETTEAMSDIST, $5);
    }
;

target_teams_distribute_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_teams_distribute_clause_optseq target_teams_distribute_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_teams_distribute_clause_optseq ',' target_teams_distribute_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_teams_distribute_clause:
    teams_distribute_clause { $$ = $1; }
  | unique_target_clause    { $$ = $1; }
  | if_clause               { $$ = $1; }
  | depend_clause           { $$ = $1; }
  | nowait_clause           { $$ = $1; }
;

/* OpenMP V4.0 2.10.9 page 106 */
target_teams_distribute_simd_construct:
    target_teams_distribute_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTARGETTEAMSDISTSIMD, $1, $2);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.10.9 page 106 */
target_teams_distribute_simd_directive:
    PRAGMA_OMP OMP_TARGET OMP_TEAMS OMP_DISTRIBUTE OMP_SIMD
    target_teams_distribute_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETTEAMSDISTSIMD, $6);
    }
;

target_teams_distribute_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_teams_distribute_simd_clause_optseq
    target_teams_distribute_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_teams_distribute_simd_clause_optseq ','
    target_teams_distribute_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_teams_distribute_simd_clause:
    teams_distribute_simd_clause { $$ = $1; }
  | unique_target_clause         { $$ = $1; }
  | depend_clause                { $$ = $1; }
  | nowait_clause                { $$ = $1; }
;

/* OpenMP V4.0 2.10.10 page 107 */
teams_distribute_parallel_for_construct:
    teams_distribute_parallel_for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTEAMSDISTPARFOR, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V4.0 2.10.10 page 107 */
teams_distribute_parallel_for_directive:
    PRAGMA_OMP OMP_TEAMS OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR 
    teams_distribute_parallel_for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTEAMSDISTPARFOR, $6);
    }
;

teams_distribute_parallel_for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | teams_distribute_parallel_for_clause_optseq
    teams_distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | teams_distribute_parallel_for_clause_optseq ','
    teams_distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

teams_distribute_parallel_for_clause:
    unique_teams_clause            { $$ = $1; }
  | distribute_parallel_for_clause { $$ = $1; }
  | thread_limit_clause            { $$ = $1; }
;

/* OpenMP V4.0 2.10.11 page 109 */
target_teams_distribute_parallel_for_construct:
    target_teams_distribute_parallel_for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTARGETTEAMSDISTPARFOR, $1, $2);
      $$->l = $1->l;
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.10.11 page 109 */
target_teams_distribute_parallel_for_directive:
    PRAGMA_OMP OMP_TARGET OMP_TEAMS OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR 
                         target_teams_distribute_parallel_for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETTEAMSDISTPARFOR, $7);
    }
;

target_teams_distribute_parallel_for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_teams_distribute_parallel_for_clause_optseq 
    target_teams_distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | target_teams_distribute_parallel_for_clause_optseq ',' 
    target_teams_distribute_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

target_teams_distribute_parallel_for_clause:
    unique_target_clause                 { $$ = $1; }
  | teams_distribute_parallel_for_clause { $$ = $1; }
  | depend_clause                        { $$ = $1; }
  | nowait_clause                        { $$ = $1; }
;

/* OpenMP V4.0 2.10.12 page 110 */
teams_distribute_parallel_for_simd_construct:
    teams_distribute_parallel_for_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTEAMSDISTPARFORSIMD, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V4.0 2.10.12 page 110 */
teams_distribute_parallel_for_simd_directive:
    PRAGMA_OMP OMP_TEAMS OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR OMP_SIMD 
                           teams_distribute_parallel_for_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTEAMSDISTPARFORSIMD, $7);
    }
;

teams_distribute_parallel_for_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | teams_distribute_parallel_for_simd_clause_optseq 
    teams_distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | teams_distribute_parallel_for_simd_clause_optseq ',' 
    teams_distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

teams_distribute_parallel_for_simd_clause:
    unique_teams_clause                 { $$ = $1; }
  | distribute_parallel_for_simd_clause { $$ = $1; }
  | thread_limit_clause                 { $$ = $1; }
;

/* OpenMP V4.0 2.10.13 page 111 */
target_teams_distribute_parallel_for_simd_construct:
    target_teams_distribute_parallel_for_simd_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTARGETTEAMSDISTPARFORSIMD, $1, $2);
      $$->l = $1->l;
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.0 2.10.13 page 111 */
target_teams_distribute_parallel_for_simd_directive:
    PRAGMA_OMP OMP_TARGET OMP_TEAMS OMP_DISTRIBUTE OMP_PARALLEL OMP_FOR OMP_SIMD 
                    target_teams_distribute_parallel_for_simd_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETTEAMSDISTPARFORSIMD, $8);
    }
;

target_teams_distribute_parallel_for_simd_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_teams_distribute_parallel_for_simd_clause_optseq 
    target_teams_distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | target_teams_distribute_parallel_for_simd_clause_optseq ',' 
    target_teams_distribute_parallel_for_simd_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

target_teams_distribute_parallel_for_simd_clause:
    unique_target_clause                      { $$ = $1; }
  | teams_distribute_parallel_for_simd_clause { $$ = $1; }
  | nowait_clause                             { $$ = $1; }
  | depend_clause                             { $$ = $1; }
;

/* OpenMP V4.5 2.11.6 page 131 */
target_parallel_for_construct:
    target_parallel_for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCTARGETPARFOR, $1, $2);
      __has_target = 1;
      codetargs_kernel_add($$);
    }
;

/* OpenMP V4.5 2.11.6 page 131 */
target_parallel_for_directive:
    PRAGMA_OMP OMP_TARGET OMP_PARALLEL OMP_FOR target_parallel_for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTARGETPARFOR, $5);
    }
;

target_parallel_for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | target_parallel_for_clause_optseq target_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | target_parallel_for_clause_optseq ',' target_parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

target_parallel_for_clause:
    unique_target_clause { $$ = $1; }
  | parallel_for_clause  { $$ = $1; }
  | depend_clause        { $$ = $1; }
  | nowait_clause        { $$ = $1; }
;

/* OpenMP V3.0 */
task_construct:
    task_directive structured_block
    {
      $$ = OmpConstruct(DCTASK, $1, $2);
      $$->l = $1->l;
    }
;

/* OpenMP V3.0 */
task_directive:
    PRAGMA_OMP OMP_TASK task_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTASK, $3);
    }
;

/* OpenMP V3.0 */
task_clause_optseq:
    /* empty */ { $$ = NULL; }
  | task_clause_optseq task_clause { $$ = OmpClauseList($1, $2); }
  | task_clause_optseq ',' task_clause { $$ = OmpClauseList($1, $3); }
;

/* OpenMP V3.0 */
task_clause:
    unique_task_clause           { $$ = $1; }
  | if_clause                    { $$ = $1; }
  | data_default_clause          { $$ = $1; }
  | data_privatization_clause    { $$ = $1; }
  | data_privatization_in_clause { $$ = $1; }
  | data_sharing_clause          { $$ = $1; }
  | depend_clause                { $$ = $1; }
  | inreduction_clause           { $$ = $1; }
;


unique_task_clause:
    /* OpenMP V3.0 */
    OMP_FINAL{ sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(FinalClause($3->left), $3->opid);
      free($3);
		}
  | OMP_UNTIED paren_dirnamemod_maybe
    {
      $$ = add_modifier(PlainClause(OCUNTIED), $2);
    }
  | OMP_MERGEABLE paren_dirnamemod_maybe
    {
      $$ = add_modifier(PlainClause(OCMERGEABLE), $2);
    }
  | /* OpenMP V4.5 2.9.1 page 83 */
    OMP_PRIORITY { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(PriorityClause($3->left), $3->opid);
      free($3);
		}
;

/* OpenMP V4.0 2.11.1.1 page 116 */
/* Because the reduction op is not (yet?) stored as a modifier,
 * we have to only keep the dirname modifier (if any).
 * TODO: add reduction ops to rest of modifiers. 
 */
depend_clause:
    OMP_DEPEND '(' dependence_type
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = DependClause($3, $6);
		}
  | OMP_DEPEND '(' dirname_modifier ',' dependence_type 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(DependClause($5, $8), $3);
		}
  | OMP_DEPEND '(' dependence_type ',' dirname_modifier 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(DependClause($3, $8), $5);
    }
;

/* OpenMP V4.0 2.11.1.1 page 116 */
dependence_type:
    OMP_IN { $$ = OC_in; }
  | OMP_OUT { $$ = OC_out; }
  | OMP_INOUT { $$ = OC_inout; }
;

/* OpenMP 5.0 2.19.5.6 page 303 */
/* Because the reduction op is not (yet?) stored as a modifier,
 * we have to only keep the dirname modifier (if any).
 * TODO: add reduction ops to rest of modifiers. 
 */
inreduction_clause:
    OMP_INREDUCTION '(' reduction_identifier
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = InReductionClause($3, $6);
		}
  | OMP_INREDUCTION '(' dirname_modifier ',' reduction_identifier 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(InReductionClause($5, $8), $3);
		}
  | OMP_INREDUCTION '(' reduction_identifier ',' dirname_modifier 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(InReductionClause($3, $8), $5);
    }
;

parallel_for_construct:
    parallel_for_directive iteration_statement_for
    {
      $$ = OmpConstruct(DCPARFOR, $1, $2);
      $$->l = $1->l;
    }
;

parallel_for_directive:
    PRAGMA_OMP OMP_PARALLEL OMP_FOR parallel_for_clause_optseq '\n'
    {
      $$ = OmpDirective(DCPARFOR, $4);
    }
;

parallel_for_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | parallel_for_clause_optseq parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $2);
      #else
        if ($2->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $2);
      #endif
    }
  | parallel_for_clause_optseq ',' parallel_for_clause
    {
      #ifdef OMPI_OMP_EXT
        $$ = OmpClauseList($1, $3);
      #else
        if ($3->type==OCTAG){
          parse_warning("tag clause ignored;"
                "activate it by configuring OMPi with -Dext=true\n");
          $$ = $1;
        }else
          $$ = OmpClauseList($1, $3);
      #endif
    }
;

parallel_for_clause:
    unique_parallel_clause        { $$ = $1; }
  | unique_for_clause             { $$ = $1; }
  | if_clause                     { $$ = $1; }
  | data_default_clause           { $$ = $1; }
  | data_privatization_clause     { $$ = $1; }
  | data_privatization_in_clause  { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | data_sharing_clause           { $$ = $1; }
  | data_reduction_clause         { $$ = $1; }
;

parallel_sections_construct:
    parallel_sections_directive section_scope
    {
      $$ = OmpConstruct(DCPARSECTIONS, $1, $2);
      $$->l = $1->l;
    }
;

parallel_sections_directive:
    PRAGMA_OMP OMP_PARALLEL OMP_SECTIONS parallel_sections_clause_optseq '\n'
    {
      $$ = OmpDirective(DCPARSECTIONS, $4);
    }
;

parallel_sections_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | parallel_sections_clause_optseq parallel_sections_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | parallel_sections_clause_optseq ',' parallel_sections_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

parallel_sections_clause:
    unique_parallel_clause        { $$ = $1; }
  | if_clause                     { $$ = $1; }
  | data_default_clause           { $$ = $1; }
  | data_privatization_clause     { $$ = $1; }
  | data_privatization_in_clause  { $$ = $1; }
  | data_privatization_out_clause { $$ = $1; }
  | data_sharing_clause           { $$ = $1; }
  | data_reduction_clause         { $$ = $1; }
;

master_construct:
    master_directive structured_block
    {
      $$ = OmpConstruct(DCMASTER, $1, $2);
    }
;

master_directive:
    PRAGMA_OMP OMP_MASTER '\n'
    {
      $$ = OmpDirective(DCMASTER, NULL);
    }
;

critical_construct:
    critical_directive structured_block
    {
      $$ = OmpConstruct(DCCRITICAL, $1, $2);
    }
;

critical_directive:
    PRAGMA_OMP OMP_CRITICAL '\n'
    {
      $$ = OmpCriticalDirective(NULL, NULL);
    }
  | PRAGMA_OMP OMP_CRITICAL region_phrase '\n'
    {
      $$ = OmpCriticalDirective($3, NULL);
    }
  /* OpenMP V4.5, 2.13.2, p. 149 */
  | PRAGMA_OMP OMP_CRITICAL region_phrase hint_clause '\n'
    {
      $$ = OmpCriticalDirective($3, $4);
    }
;

region_phrase:
    '(' IDENTIFIER ')'
    {
      $$ = Symbol($2);
    }
;

/* OpenMP V4.5, 2.13.2, p. 149 */
hint_clause:
    OMP_HINT { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      sc_start_openmp();
      $$ = add_modifier(HintClause($3->left), $3->opid);
      free($3);
		}
;

barrier_directive:
    PRAGMA_OMP OMP_BARRIER '\n'
    {
      $$ = OmpDirective(DCBARRIER, NULL);
    }
;

/* OpenMP V3.0 */
taskwait_directive:
    PRAGMA_OMP OMP_TASKWAIT '\n'
    {
      $$ = OmpDirective(DCTASKWAIT, NULL);
    }
;

/* OpenMP V4.0 2.12.5 page 126 */
taskgroup_construct: //TODO where is it called from??? Put it on the TODO list
    taskgroup_directive structured_block
    {
      $$ = OmpConstruct(DCTASKGROUP, $1, $2);
    }
;

/* OpenMP V4.0 2.12.5 page 126 */
/* OpenMP V5.0 2.17.6 pgeg 232 */
taskgroup_directive:
    PRAGMA_OMP OMP_TASKGROUP taskgroup_clause_optseq '\n'
    {
      $$ = OmpDirective(DCTASKGROUP, $3);
    }
;

taskgroup_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | taskgroup_clause_optseq taskreduction_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | taskgroup_clause_optseq ',' taskreduction_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP 5.0 2.19.5.5 page 303 */
/* Because the reduction op is not (yet?) stored as a modifier,
 * we have to only keep the dirname modifier (if any).
 * TODO: add reduction ops to rest of modifiers. 
 */
taskreduction_clause:
    OMP_TASKREDUCTION '(' reduction_identifier
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = TaskReductionClause($3, $6);
		}
  | OMP_TASKREDUCTION '(' dirname_modifier ',' reduction_identifier 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(TaskReductionClause($5, $8), $3);
		}
  | OMP_TASKREDUCTION '(' reduction_identifier ',' dirname_modifier 
                     { sc_pause_openmp(); } ':' variable_array_section_list ')'
    {
      sc_start_openmp();
      $$ = add_modifier(TaskReductionClause($3, $8), $5);
    }
;

/* OpenMP V3.1 */
taskyield_directive:
    PRAGMA_OMP OMP_TASKYIELD '\n'
    {
      $$ = OmpDirective(DCTASKYIELD, NULL);
    }
;

atomic_construct:
    atomic_directive statement
    {
      $$ = OmpConstruct(DCATOMIC, $1, $2);
    }
;

atomic_directive:
    PRAGMA_OMP OMP_ATOMIC atomic_clause_optseq '\n'
    {
      $$ = OmpDirective(DCATOMIC, $3);
    }
;

atomic_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | atomic_clause_optseq atomic_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | atomic_clause_optseq ',' atomic_clause
    {
      $$ = OmpClauseList($1, $3);
    }
  | atomic_clause_optseq memory_order_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | atomic_clause_optseq ',' memory_order_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

atomic_clause:
    OMP_READ paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCREAD), $2); }
  | OMP_WRITE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCWRITE), $2); }
  | OMP_UPDATE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCUPDATE), $2); }
  | OMP_CAPTURE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCCAPTURE), $2); }
  | OMP_COMPARE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCCOMPARE), $2); }
  | OMP_WEAK paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCWEAK), $2); }
  | OMP_FAIL '(' dirname_modifier_opt fail_memmodel ')' 
    { 
      $$ = add_modifier(FailClause($4), $3);
    }
  | hint_clause    { $$ = $1; }
;

memory_order_clause:
    seq_cst_clause { $$ = $1; }
  | acq_rel_clause { $$ = $1; }
  | acquire_clause { $$ = $1; }
  | release_clause { $$ = $1; }
  | relaxed_clause { $$ = $1; }
;

seq_cst_clause:
		OMP_SEQ_CST paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCSEQCST), $2); }
;

acq_rel_clause:
		OMP_ACQ_REL paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCACQREL), $2); }
;

acquire_clause:
		OMP_ACQUIRE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCACQUIRE), $2); }
;

release_clause:
		OMP_RELEASE paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCRELEASE), $2); }
;

relaxed_clause:
		OMP_RELAXED paren_dirnamemod_maybe { $$ = add_modifier(PlainClause(OCRELAXED), $2); }
;

/* OpenMP V5.1 2.8 page 104 */
masked_construct:
    masked_directive structured_block
    {
      $$ = OmpConstruct(DCMASKED, $1, $2);
    }
;

masked_directive:
    PRAGMA_OMP OMP_MASKED masked_clause_opt '\n'
    {
      $$ = OmpDirective(DCMASKED, $3);
    }
;

masked_clause_opt:
  // empty
    {
      $$ = NULL;
    }
  | filter_clause { $$ = $1; }	
;

/* OpenMP V5.0 2.4 page 60 */
requires_directive:
    PRAGMA_OMP OMP_REQUIRES requires_clause_optseq '\n'
    {
      $$ = OmpDirective(DCREQUIRES, $3);
      if (stab->scopelevel != 0)
				parse_error(1, "the #requires directive must be at file scope level.\n");
    }
;

requires_clause_optseq:
    unique_requires_clause { $$ = $1; }
  | requires_clause_optseq unique_requires_clause
    {
      $$ = OmpClauseList($1, $2);
    }
  | requires_clause_optseq ',' unique_requires_clause
    {
      $$ = OmpClauseList($1, $3);
    }
;

unique_requires_clause:
    reverse_offload_clause { $$ = $1; }
  | unified_address_clause { $$ = $1; }
  | unified_shared_memory_clause { $$ = $1; }
  | atomic_default_mem_order_clause { $$ = $1; }
  | dynamic_allocators_clause { $$ = $1; }
  | IDENTIFIER   /* FIXME: ??????? */
    {
	    if ((strncmp($1, "ext_", 4) != 0) || (strlen($1) == 4))
	      parse_error(-1, "incorrect requirement clause `%s'.\n", $1);
	    $$ = OmpExtClause(Symbol($1 + 4));
    }
;

reverse_offload_clause:
		OMP_REVERSE_OFFLOAD paren_dirnamemod_maybe
		{
			$$ = add_modifier(PlainClause(OCREVERSEOFFLOAD), $2);
		}
;

unified_address_clause:
		OMP_UNIFIED_ADDRESS paren_dirnamemod_maybe
		{
			$$ = add_modifier(PlainClause(OCUNIFIEDADDRESS), $2);
		}
;

unified_shared_memory_clause:
		OMP_UNIFIED_SHARED_MEMORY paren_dirnamemod_maybe
		{
			$$ = add_modifier(PlainClause(OCUNIFIEDSHAREDMEMORY), $2);
		}
;

dynamic_allocators_clause:
		OMP_DYNAMIC_ALLOCATORS paren_dirnamemod_maybe
		{
			$$ = add_modifier(PlainClause(OCDYNAMICALLOCATORS), $2);
		}
;

defmemorder_type:
		OMP_SEQ_CST
		{
			$$ = OC_seq_cst;
		}
	| OMP_ACQ_REL
		{
			$$ = OC_acq_rel;
		}
	| OMP_RELAXED
		{
			$$ = OC_relaxed;
		}
	| error
		{
			fprintf(stderr, "\t(unknown memory order).\n");
			exit(1);
		}
;

atomic_default_mem_order_clause:
    OMP_ATOMIC_DEFAULT_MEM_ORDER '(' dirname_modifier_opt defmemorder_type ')'
    {
      $$ = add_modifier(AtomicDefaultMemOrderClause($4), $3);
    }
;

flush_directive:
    PRAGMA_OMP OMP_FLUSH '\n'
    {
      $$ = OmpFlushDirective(NULL, NULL);
    }
  | PRAGMA_OMP OMP_FLUSH memory_order_clause '\n'
    {
      if ($3->type == OCRELAXED)
        parse_error(1, "the 'relaxed' memory order clause is not allowed in "
                       "#flush directives.\n");
      $$ = OmpFlushDirective(NULL, $3);
    }
  | PRAGMA_OMP OMP_FLUSH flush_vars '\n'
    {
      $$ = OmpFlushDirective($3, NULL);
    }
  | PRAGMA_OMP OMP_FLUSH flush_vars memory_order_clause '\n'
    {
      if ($3 != NULL)
        parse_error(1, "if a variable list is given, no memory order clauses "
                       "are allowed\n\tin a #flush directive.\n");
      if ($4->type == OCRELAXED)
        parse_error(1, "the 'relaxed' memory order clause is not allowed in "
                       "#flush directives.\n");
      $$ = OmpFlushDirective(NULL, $4);
    }
;

flush_vars:
    '(' ')' 
    { 
      $$ = NULL; 
    }
  | '(' { sc_pause_openmp(); } variable_list ')'
    {
      sc_start_openmp();
      $$ = $3;
    }
;

ordered_construct:
    ordered_directive_full structured_block
    {
      $$ = OmpConstruct(DCORDERED, $1, $2);
    }
  | ordered_directive_standalone
    {
      $$ = OmpConstruct(DCORDERED, $1, NULL);
    }
;

ordered_directive_full:
    PRAGMA_OMP OMP_ORDERED ordered_clause_optseq_full '\n'
    {
      $$ = OmpDirective(DCORDERED, $3);
    }
;

ordered_directive_standalone:
		/* depend(source) deprecated in v5.2 (doacross used instead) */
    PRAGMA_OMP OMP_ORDERED OMP_DEPEND '(' dirname_modifier_opt OMP_SOURCE ')' '\n'
    {
      $$ = OmpDirective(DCORDERED, add_modifier(DependClause(OC_source,NULL), $5));
    }
  | PRAGMA_OMP OMP_ORDERED ordered_clause_optseq_standalone '\n'
    {
      $$ = OmpDirective(DCORDERED, $3);
    }
;

/* OpenMP V4.5 2.13.8, p. 166 */
ordered_clause_optseq_full:
    // empty
    {
      $$ = NULL;
    }
  | ordered_clause_optseq_full ordered_clause_type_full
    {
      $$ = OmpClauseList($1, $2);
    }
  | ordered_clause_optseq_full ',' ordered_clause_type_full
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP V4.5 2.13.8, p. 166 */
ordered_clause_type_full:
    OMP_THREADS paren_dirnamemod_maybe 
    { 
      $$ = add_modifier(PlainClause(OCTHREADS), $2); 
    }
  | OMP_SIMD paren_dirnamemod_maybe { /* TODO */ }
;

/* OpenMP V4.5 2.13.8, p. 166 */
ordered_clause_optseq_standalone:
    ordered_clause_depend_sink { $$ = $1; }
  | ordered_clause_optseq_standalone ordered_clause_depend_sink
    {
      $$ = OmpClauseList($1, $2);
    }
  | ordered_clause_optseq_standalone ',' ordered_clause_depend_sink
    {
      $$ = OmpClauseList($1, $3);
    }
;

/* OpenMP V4.5 2.13.8, p. 166 */
/* deprecated in v5.2 (doacross used instead) */
ordered_clause_depend_sink:
    OMP_DEPEND '(' OMP_SINK ':' sink_vec ')'
    {
      $$ = DependClause(OC_sink, NULL);
      $$->u.expr = $5;
    }
  | OMP_DEPEND '(' dirname_modifier ',' OMP_SINK ':' sink_vec ')'
    {
      $$ = add_modifier(DependClause(OC_sink, NULL), $3);
      $$->u.expr = $7;
    }
  | OMP_DEPEND '(' OMP_SINK ',' dirname_modifier ':' sink_vec ')'
    {
      $$ = add_modifier(DependClause(OC_sink, NULL), $5);
      $$->u.expr = $7;
    }
; 

sink_vec:
    sink_vec_elem   { $$ = $1; }
  | sink_vec_elem ',' sink_vec
    { 
      $$ = CommaList($1, $3);
    }
;

sink_vec_elem:
    IDENTIFIER
    {
      if (checkDecls)
        check_uknown_var($1);
      $$ = BinaryOperator(BOP_add, IdentName($1), ZeroExpr());
    }
  | IDENTIFIER '+' multiplicative_expression
    {
      if (checkDecls)
        check_uknown_var($1);
      $$ = BinaryOperator(BOP_add, IdentName($1), $3);
    }
  | IDENTIFIER '-' multiplicative_expression
    {
      if (checkDecls)
        check_uknown_var($1);
      $$ = BinaryOperator(BOP_sub, IdentName($1), $3);
    }
;

/* OpenMP V4.0 2.13.1 page 140 */
cancel_directive:
    PRAGMA_OMP OMP_CANCEL construct_type_clause '\n'
    {
      $$ = OmpDirective(DCCANCEL, $3);
    }
  | PRAGMA_OMP OMP_CANCEL construct_type_clause if_clause '\n'
    {
      $$ = OmpDirective(DCCANCEL, OmpClauseList($3, $4));
    }
  | PRAGMA_OMP OMP_CANCEL construct_type_clause ',' if_clause '\n'
    {
      $$ = OmpDirective(DCCANCEL, OmpClauseList($3, $5));
    }
;

construct_type_clause:
    OMP_PARALLEL
    {
      $$ = PlainClause(OCPARALLEL);
    }
  | OMP_SECTIONS
    {
      $$ = PlainClause(OCSECTIONS);
    }
  | OMP_FOR
    {
      $$ = PlainClause(OCFOR);
    }
  | OMP_TASKGROUP
    {
      $$ = PlainClause(OCTASKGROUP);
    }
;

/* OpenMP V4.0 2.13.2 page 143 */
cancellation_point_directive: //TODO not called from anywhere
    PRAGMA_OMP OMP_CANCELLATIONPOINT construct_type_clause '\n'
    {
      $$ = OmpDirective(DCCANCELLATIONPOINT, $3);
    }
;

threadprivate_directive:
    PRAGMA_OMP OMP_THREADPRIVATE { sc_pause_openmp(); } '(' 
                            thrprv_variable_list ')' { sc_start_openmp(); } '\n'
    {
      $$ = OmpThreadprivateDirective($5);
    }
;

/* The same as "variable_list" only it checks if the variables
 * are declared @ the *same* scope level and whether they include the
 * "static" specifier. The original variable is also marked as
 * threadprivate.
 */
thrprv_variable_list:
    IDENTIFIER
    {
      if (checkDecls)
      {
        stentry e = symtab_get(stab, Symbol($1), IDNAME);
        if (e == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $1);
        if (e->scopelevel != stab->scopelevel)
          parse_error(-1, "threadprivate directive appears at different "
                          "scope level\nfrom the one `%s' was declared.\n", $1);
        if (stab->scopelevel > 0)    /* Don't care for globals */
          if (speclist_getspec(e->spec, STCLASSSPEC, SPEC_static) == NULL)
            parse_error(-1, "threadprivate variable `%s' does not have static "
                            "storage type.\n", $1);
        e->isthrpriv = true;   /* Mark */
      }
      $$ = IdentifierDecl( Symbol($1) );
    }
  | thrprv_variable_list ',' IDENTIFIER
    {
      if (checkDecls)
      {
        stentry e = symtab_get(stab, Symbol($3), IDNAME);
        if (e == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $3);
        if (e->scopelevel != stab->scopelevel)
          parse_error(-1, "threadprivate directive appears at different "
                          "scope level\nfrom the one `%s' was declared.\n", $3);
        if (stab->scopelevel > 0)    /* Don't care for globals */
          if (speclist_getspec(e->spec, STCLASSSPEC, SPEC_static) == NULL)
            parse_error(-1, "threadprivate variable `%s' does not have static "
                            "storage type.\n", $3);
        e->isthrpriv = true;   /* Mark */
      }
      $$ = IdList($1, IdentifierDecl( Symbol($3) ));
    }
;

/* OpenMP V4.0 2.15 page 180 */
declare_reduction_directive:
    PRAGMA_OMP OMP_DECLARE OMP_REDUCTION '(' reduction_identifier ':' 
                   reduction_type_list ':' { sc_pause_openmp(); } expression ')' 
                   { sc_start_openmp(); } initializer_clause_opt '\n'
    {
      //$$ = TODO
    }
;

reduction_identifier:
    IDENTIFIER
    {
      parse_error(1, "user-defined reductions are not implemented yet.\n");
      //$$ = OC_identifier TODO
      //Symbol($2);  TODO
    }
  | '+' { $$ = OC_plus; }
  | '*' { $$ = OC_times; }
  | '-' { $$ = OC_minus; }
  | '&' { $$ = OC_band; }
  | '^' { $$ = OC_xor; }
  | '|' { $$ = OC_bor; }
  | AND_OP { $$ = OC_land; }
  | OR_OP { $$ = OC_lor; }
  | OMP_MIN { $$ = OC_min; }
  | OMP_MAX { $$ = OC_max; }
;

reduction_type_list:
    type_specifier
    {
      //TODO
    }
  | reduction_type_list ',' type_specifier
    {
      //TODO
    }
;

initializer_clause_opt:
    // empty
    {
      $$ = NULL;
    }
  | OMP_INITIALIZER '(' IDENTIFIER '=' conditional_expression ')'
    {
        //TODO must check if identifier is omp_priv and that conditional
        //expression contains only omp_priv and omp_orig variables
    }
  | OMP_INITIALIZER '(' IDENTIFIER '(' argument_expression_list ')' ')'
    {
      //TODO in argument_expression_list one of the variables must be &omp_priv
      // TODO check ox_funccall_expression
      //$$ = strcmp($1, "main") ?
      //       FunctionCall(IdentName($1), $3) :
      //       FunctionCall(IdentName(MAIN_NEWNAME), $3);
    }
;

/* new-directive.sh:directives */

data_default_clause:
    OMP_DEFAULT '(' dirname_modifier_opt OMP_SHARED ')'
    {
      $$ = add_modifier(DefaultClause(OC_defshared), $3);
    }
  | OMP_DEFAULT '(' dirname_modifier_opt OMP_NONE ')'
    {
      $$ = add_modifier(DefaultClause(OC_defnone), $3); 
    }
  | /* Clause added for Aggelo's auto scoping */
    OMP_DEFAULT '(' dirname_modifier_opt OMP_AUTO ')'
    {
      $$ = add_modifier(DefaultClause(OC_auto), $3); 
    }
;

data_privatization_clause:
    OMP_PRIVATE { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCPRIVATE;
      $$ = $3;
		}
;

data_privatization_in_clause:
    OMP_FIRSTPRIVATE { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCFIRSTPRIVATE;
      $$ = $3;
		}
;

data_privatization_out_clause:
    OMP_LASTPRIVATE { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCLASTPRIVATE; 
      $$ = $3;
		}
;

data_sharing_clause:
    OMP_SHARED { sc_pause_openmp(); } paren_dirnamemod_and_varlist
    {
      sc_start_openmp();
      $3->type = OCSHARED;
      $$ = $3;
		}
;

/* OpenMP V5.0 2.19.5.4 page 300 */
data_reduction_clause:
    OMP_REDUCTION '(' data_reduction_modifier_seq { sc_pause_openmp(); } 
      ':' variable_array_section_list ')'
    {
      int opid;
      
      sc_start_openmp();
      opid = check_data_reduction_modifiers($3);
      $$ = ReductionClause(opid, $6);
      $$->modifs = $3;
    }
;

data_reduction_modifier_seq:
    data_reduction_modifier
    {
      $$ = intvec_new_withelems(1, $1);
    }
  | data_reduction_modifier_seq ',' data_reduction_modifier
    {
      $$ = intvec_append($1, 1, $3);
    }
;

data_reduction_modifier:
    reduction_identifier { $$ = ReductionidModifier($1); }
  | dirname_modifier 
    { 
      $$ = (UnpackModifier($1) == DCTASK) ? OCM_task : $1; 
    }
  | OMP_DEFAULT   { $$ = OCM_default; }
/*| OMP_TASK      { $$ = OCM_task; } shadowed by dirname modifier */
  | OMP_INSCAN    { $$ = OCM_inscan; }
;


if_clause:
    OMP_IF '(' { sc_pause_openmp(); } expression ')'
    {
      sc_start_openmp();
      $$ = IfClause($4);
    }
  /* OpenMP V4.5 2.12 page 147 */
  | OMP_IF '(' dirname_modifier ':' { sc_pause_openmp(); } expression ')'
    {
      sc_start_openmp();
      $$ = IfClause($6);
      /* TODO: use dirname_modifier */
      $$->modifs = intvec_new_withelems(1, $3);
    }
;

/* OpenMP V3.0 */
collapse_clause:
    OMP_COLLAPSE { sc_pause_openmp(); } paren_dirnamemod_and_expr
    {
      int n = 0, er = 0;
      sc_start_openmp();
      if (xar_expr_is_constant($3->left))
      {
        n = xar_calc_int_expr($3->left, &er);
        if (er) n = 0;
      }
      if (n <= 0)
        parse_error(1, "invalid number in collapse() clause.\n");
      $$ = add_modifier(CollapseClause(n), $3->opid);
      free($3);
    }
;

variable_list:
    IDENTIFIER
    {
      if (checkDecls)
        if (symtab_get(stab, Symbol($1), IDNAME) == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $1);
      $$ = IdentifierDecl( Symbol($1) );
    }
  | variable_list ',' IDENTIFIER
    {
      if (checkDecls)
        if (symtab_get(stab, Symbol($3), IDNAME) == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $3);
      $$ = IdList($1, IdentifierDecl( Symbol($3) ));
    }
;

variable_array_section_list:
    varid_or_array_section { $$ = $1; }
  | variable_array_section_list ',' varid_or_array_section
    {
      ompxli l = $1;
      
      for (; l->next; l = l->next) ;  /* Till the end */
      l->next = $3;
      $$ = $1;
    }
;

varid_or_array_section:
    IDENTIFIER
    {
      if (checkDecls)
        if (symtab_get(stab, Symbol($1), IDNAME) == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $1);
      $$ = PlainXLI( Symbol($1) );
    }
  | IDENTIFIER array_section_slice_list
    {
      if (checkDecls)
        if (symtab_get(stab, Symbol($1), IDNAME) == NULL)
          parse_error(-1, "unknown identifier `%s'.\n", $1);
      $$ = ArraySection( Symbol($1), $2 );
    }
;

/* OpenMP V4.5 2.1 page 27.
 * This is what OpenMP calls an "extended list"; we store it in an xli list;
 * it is only used in the to() clause of the new declare target directives.
 */  
funcname_variable_array_section_list:
    funcvarid_or_array_section { $$ = $1; }
  | funcname_variable_array_section_list ',' funcvarid_or_array_section
    {
      ompxli l = $1;
      
      for (; l->next; l = l->next) ;  /* Till the end */
      l->next = $3;
      $$ = $1;
    }
;

funcvarid_or_array_section:
    IDENTIFIER
    {
      /* No check for known identifiers since constuct can be anywhere */
      $$ = PlainXLI( Symbol($1) );
    }
  | IDENTIFIER array_section_slice_list
    {
      /* No check for known identifiers since constuct can be anywhere */
      $$ = ArraySection( Symbol($1), $2 );
    }
;

array_section_slice_list:
    array_section_slice_list '[' { sc_pause_openmp(); } array_section_slice ']'
    {
      omparrdim d = $1;
      
      sc_start_openmp();
      for (; d->next; d = d->next) ;  /* Till the end */
      d->next = $4;
      $$ = $1;
    }
  | '[' { sc_pause_openmp(); } array_section_slice ']'
    {
      sc_start_openmp();
      $$ = $3;
    }
;

array_section_slice:
    expression ':' expression { $$ = OmpArrDim($1, $3); }
  | expression ':'            { $$ = OmpArrDim($1, NULL); }
  | expression                { $$ = OmpArrDim($1, OneExpr()); }
  | ':' expression            { $$ = OmpArrDim(ZeroExpr(), $2); }
  | ':'                       { $$ = OmpArrDim(ZeroExpr(), NULL); }
 ;

procbind_clause:
    OMP_PROCBIND '(' dirname_modifier_opt procbind_policy ')' 
    { 
      $$ = add_modifier(ProcBindClause($4), $3); 
    }
;

procbind_policy:
    OMP_PRIMARY { $$ = OC_bindprimary; }
  | OMP_MASTER  { $$ = OC_bindprimary; }
  | OMP_CLOSE   { $$ = OC_bindclose; }
  | OMP_SPREAD  { $$ = OC_bindspread; }
  /* Deprecated: OMP_MASTER { $$ = OC_bindprimary; }; also causes a conflict */
  | error
		{
			parse_error(1, "unknown proc_bind policy.\n");
			$$ = OC_bindprimary;  /* Default */
		}
;


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *     OMPi extensions                                           *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */

/* -------------------------------------------------------------------------
 * --- OMPi extensions -----------------------------------------------------
 * -------------------------------------------------------------------------
 */

ompix_directive:
    ox_tasksync_directive
    {
      $$ = OmpixConstruct(OX_DCTASKSYNC, $1, NULL);
    }
  | ox_taskschedule_directive
    {
      $$ = OmpixConstruct(OX_DCTASKSCHEDULE, $1, NULL);
    }
;

ox_tasksync_directive:
    PRAGMA_OMPIX OMPIX_TASKSYNC '\n'
    {
      $$ = OmpixDirective(OX_DCTASKSYNC, NULL);
    }
;

ox_taskschedule_directive:
    PRAGMA_OMPIX OMPIX_TASKSCHEDULE
    {
      scope_start(stab);
    }
    ox_taskschedule_clause_optseq '\n'
    {
      scope_end(stab);
      $$ = OmpixDirective(OX_DCTASKSCHEDULE, $4);
    }
;

ox_taskschedule_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | ox_taskschedule_clause_optseq ox_taskschedule_clause
    {
      $$ = OmpixClauseList($1, $2);
    }
  | ox_taskschedule_clause_optseq ',' ox_taskschedule_clause
    {
      $$ = OmpixClauseList($1, $3);
    }
;

ox_taskschedule_clause:
    OMPIX_STRIDE '(' assignment_expression')'
    {
      $$ = OmpixStrideClause($3);
    }
  | OMPIX_START '(' assignment_expression ')'
    {
      $$ = OmpixStartClause($3);
    }
  | OMPIX_SCOPE '(' ox_scope_spec ')'
    {
      $$ = OmpixScopeClause($3);
    }
  | OMPIX_TIED
    {
      $$ = OmpixPlainClause(OX_OCTIED);
    }
  | OMP_UNTIED
    {
      $$ = OmpixPlainClause(OX_OCUNTIED);
    }
;

ox_scope_spec:
    OMPIX_NODES
    {
      $$ = OX_SCOPE_NODES;
    }
  | OMPIX_WORKERS
    {
      $$ = OX_SCOPE_WGLOBAL;
    }
  | OMPIX_WORKERS ',' OMPIX_GLOBAL
    {
      $$ = OX_SCOPE_WGLOBAL;
    }
  | OMPIX_WORKERS ',' OMPIX_LOCAL
    {
      $$ = OX_SCOPE_WLOCAL;
    }
;

ompix_construct:
    ox_taskdef_construct { $$ = $1; }
  | ox_task_construct { $$ = $1; }
  | ox_procextern_construct { $$ = $1; }
  | ox_tag_construct { $$ = $1; }
;

/* 1 reduce-reduce here; it's benign but we'll improve it some day.. */
/* 2025-08-20: Add < > to the callback block to stop the conflict */
ox_taskdef_construct:
    ox_taskdef_directive normal_function_definition
    {
      /* Should put the name of the callback function in the stab, too
      if (symtab_get(stab, decl_getidentifier_symbol($2->u.declaration.decl),
            FUNCNAME) == NULL)
        symtab_put(stab, decl_getidentifier_symbol($2->u.declaration.spec),
            FUNCNAME);
      */
      scope_start(stab);   /* re-declare the arguments of the task function */
      ast_declare_function_params($2->u.declaration.decl);
    }
    '<' compound_statement '>'
    {
      scope_end(stab);
      $$ = OmpixTaskdef($1, $2, $5);
      $$->l = $1->l;
    }
  | ox_taskdef_directive normal_function_definition
    {
      $$ = OmpixTaskdef($1, $2, NULL);
      $$->l = $1->l;
    }
;

ox_taskdef_directive:
    PRAGMA_OMPIX OMPIX_TASKDEF
    {
      scope_start(stab);
    }
    ox_taskdef_clause_optseq '\n'
    {
      scope_end(stab);
      $$ = OmpixDirective(OX_DCTASKDEF, $4);
    }
;

ox_taskdef_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | ox_taskdef_clause_optseq ox_taskdef_clause
    {
      $$ = OmpixClauseList($1, $2);
    }
  | ox_taskdef_clause_optseq ',' ox_taskdef_clause
    {
      $$ = OmpixClauseList($1, $3);
    }
;

ox_taskdef_clause:
    OMP_IN '(' ox_variable_size_list')'
    {
      $$ = OmpixVarlistClause(OX_OCIN, $3);
    }
  | OMP_OUT '(' ox_variable_size_list')'
    {
      $$ = OmpixVarlistClause(OX_OCOUT, $3);
    }
  | OMP_INOUT '(' ox_variable_size_list')'
    {
      $$ = OmpixVarlistClause(OX_OCINOUT, $3);
    }
  | OMP_REDUCTION '(' reduction_identifier ':' ox_variable_size_list ')'
    {
      $$ = OmpixReductionClause($3, $5);
    }
;

ox_variable_size_list:
    ox_variable_size_elem { $$ = $1; }
  | ox_variable_size_list ',' ox_variable_size_elem
    {
      $$ = IdList($1, $3);
    }
;

ox_variable_size_elem:
    IDENTIFIER
    {
      $$ = IdentifierDecl( Symbol($1) );
      symtab_put(stab, Symbol($1), IDNAME);
    }
  | IDENTIFIER '[' '?' IDENTIFIER ']'
    {
      if (checkDecls) check_uknown_var($4);
      /* Use extern to differentiate */
      $$ = ArrayDecl(IdentifierDecl( Symbol($1) ), StClassSpec(SPEC_extern),
                     IdentName($4));
      symtab_put(stab, Symbol($1), IDNAME);
    }
  | IDENTIFIER '[' assignment_expression ']'
    {
      $$ = ArrayDecl(IdentifierDecl( Symbol($1) ), NULL, $3);
      symtab_put(stab, Symbol($1), IDNAME);
    }
;

ox_task_construct:
    ox_task_directive IDENTIFIER '(' argument_expression_list ')' ';'
    {
      $$ = OmpixConstruct(OX_DCTASK, $1, 
             FuncCallStmt(strcmp($2, "main") ? $2 : MAIN_NEWNAME, $4));
      $$->l = $1->l;
    }
;

ox_task_directive:
    PRAGMA_OMPIX OMP_TASK ox_task_clause_optseq '\n'
    {
      $$ = OmpixDirective(OX_DCTASK, $3);
    }
;

ox_task_clause_optseq:
    // empty
    {
      $$ = NULL;
    }
  | ox_task_clause_optseq ox_task_clause
    {
      $$ = OmpixClauseList($1, $2);
    }
  | ox_task_clause_optseq ',' ox_task_clause
    {
      $$ = OmpixClauseList($1, $3);
    }
;

ox_task_clause:
    OMPIX_ATNODE '(' '*' ')'
    {
      $$ = OmpixPlainClause(OX_OCATALL);
    }
  | OMPIX_ATNODE '(' assignment_expression ')'
    {
      $$ = OmpixAtnodeClause($3);
    }
  | OMPIX_ATNODE '(' OMPIX_HERE ')'
    {
      $$ = OmpixPlainClause(OX_OCLOCAL);
    }
  | OMPIX_ATNODE '(' OMPIX_REMOTE ')'
    {
      $$ = OmpixPlainClause(OX_OCREMOTE);
    }
  | OMPIX_ATWORKER '(' assignment_expression ')'
    {
      $$ = OmpixAtworkerClause($3);
    }
  | OMPIX_TIED
    {
      $$ = OmpixPlainClause(OX_OCTIED);
    }
  | OMP_UNTIED
    {
      $$ = OmpixPlainClause(OX_OCUNTIED);
    }
  | OMPIX_DETACHED
    {
      $$ = OmpixPlainClause(OX_OCDETACHED);
    }
  | OMP_HINT '(' expression ')'
    {
      $$ = OmpixHintsClause($3);
    }
  | IF '(' expression ')'
    {
      $$ = OmpixIfClause($3);
    }
;

  /* Extern variables in the process model */
ox_procextern_construct:
    ox_procextern_directive
    {
      $$ = OmpixConstruct(OX_DCPROCEXT, $1, NULL);
    }
;

ox_procextern_directive:
    PRAGMA_OMPIX OMPIX_PROCEXTERN 
    { sc_pause_ompix(); } '(' extern_variable_list ')' { sc_start_ompix(); } '\n'
    {
      $$ = OmpixDirective(OX_DCPROCEXT, NULL);
      $$->varlist = $5;
    }
;

extern_variable_list:
    IDENTIFIER
    {
      stentry e = symtab_get(stab, Symbol($1), IDNAME);
      
      if (symtab_get(stab, Symbol($1), IDNAME) == NULL)
        parse_error(-1, "unknown identifier `%s'.\n", $1);
      if (e->scopelevel != 0)
        parse_error(-1, "procshared directive should only be used for global "
                        "variables (%s).\n", $1);
      if (speclist_getspec(e->spec, STCLASSSPEC, SPEC_extern) == NULL)
        parse_warning("variable `%s' is not declared as extern; ignoring\n", $1);
      $$ = IdentifierDecl( Symbol($1) );
    }
  | extern_variable_list ',' IDENTIFIER
    {
      stentry e = symtab_get(stab, Symbol($3), IDNAME);
      
      if (symtab_get(stab, Symbol($3), IDNAME) == NULL)
        parse_error(-1, "unknown identifier `%s'.\n", $3);
      if (e->scopelevel != 0)
        parse_error(-1, "procshared directive should only be used for global "
                        "variables (%s).\n", $3);
      if (speclist_getspec(e->spec, STCLASSSPEC, SPEC_extern) == NULL)
        parse_warning("variable `%s' is not declared as extern; ignoring\n", $3);
      $$ = IdList($1, IdentifierDecl( Symbol($3) ));
    }
;

ox_tag_construct:
    ox_tag_directive openmp_construct
    {
      $$ = OmpixConstruct(OX_DCTAG, $1, OmpStmt($2));
    }
  | ox_tag_directive ompix_construct
    {
      $$ = OmpixConstruct(OX_DCTAG, $1, OmpixStmt($2));
    }
;

ox_tag_directive:
    PRAGMA_OMPIX ox_tag_clause '\n'
    {
      $$ = OmpixDirective(OX_DCTAG, $2);
    }
;

ox_tag_clause:
    OMPIX_TAG '(' string_literal ')'
    {
      $$ = OmpixClause(OX_OCTAG, NULL, String($3));
    }
  | OMPIX_TAG '(' string_literal { sc_pause_ompix(); } ','  expression ')'
    {
      sc_start_ompix();
      $$ = OmpixClause(OX_OCTAG, NULL, CommaList(String($3), $6));
    }
;

tag_clause:
    OMPIX_TAG '(' string_literal ')'
    {
      $$ = TagClause(String($3));
    }
  | OMPIX_TAG '(' string_literal { sc_pause_openmp(); } ','  expression ')'
    {
      sc_start_openmp();
      $$ = TagClause(CommaList(String($3), $6));
    }
;

%%


/* * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * *
 *                                                               *
 *     CODE                                                      *
 *                                                               *
 * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * * */


void yyerror(const char *s)
{
	fprintf(stderr, "(file %s, line %d, column %d):\n\t%s\n",
	                sc_original_file(), sc_original_line(), sc_column(), s);
}


/* Utility function 
 */
char *strdupcat(char *first, char *second, int freethem)
{
	char *res;
	
	if (first == NULL && second == NULL)
		return NULL;
	if (first == NULL) 
		return (freethem) ? second : strdup(second);
	if (second == NULL) 
		return (freethem) ? first : strdup(first);
	if ((res = malloc(strlen(first)+strlen(second)+1)) == NULL)
		parse_error(1, "strdupcat ran out of memory\n");
	sprintf(res, "%s%s", first, second);
	if (freethem)
	{
		free(first);
		free(second);
	}
	return res;
}


/* This checks if e is a (parenthesized) identifier and it is known or not 
 */
void check_for_unknown_identifier(astexpr e)
{
	/* Unwrap parentheses */
	for (; e && e->type == UOP && e->opid == UOP_paren; e = e->left)
		;
	if (e && e->type == IDENT && checkDecls)
		check_uknown_var(e->u.sym->name);
}


/* Check whether the identifier is known or not
 */
void check_uknown_var(char *name)
{
	symbol s = Symbol(name);
	if (symtab_get(stab, s, IDNAME) == NULL &&
			symtab_get(stab, s, LABELNAME) == NULL &&
			symtab_get(stab, s, FUNCNAME) == NULL)
		parse_error(-1, "unknown identifier `%s'.\n", name);
}


/* See the "declaration" rule: if the last element of the list
 * is a user typename, we remove it, and we return it as an
 * identifier declarator.
 * The list should have 3 elements (typedef xxx type).
 */
astdecl fix_known_typename(astspec s)
{
	astspec prev;
	astdecl d;

	if (s->type != SPECLIST || s->u.next->type != SPECLIST) return (NULL);

	for (; s->u.next->type == SPECLIST; prev = s, s = s->u.next)
		;   /* goto last list node */
	if (s->u.next->type != USERTYPE)         /* nope */
		return (NULL);

	prev->u.next = s->body;

	d = Declarator(NULL, IdentifierDecl(s->u.next->name));
	if (checkDecls)
		symtab_put(stab, s->u.next->name, TYPENAME);
	free(s);
	return (d);
}


void check_for_main_and_declare(astspec s, astdecl d)
{
	astdecl n = decl_getidentifier(d);

	assert(d->type == DECLARATOR);
	assert(d->decl->type == DFUNC);

	if (strcmp(n->u.id->name, "main") == 0)
	{
		n->u.id = Symbol(MAIN_NEWNAME);         /* Catch main()'s definition */
		hasMainfunc = 1;

		/* Now check for return type and # parameters */
		/* It d != NULL then its parameters is either (id or idlist) or
		* (paramtype or parmatypelist). If it is a list, assume the
		* standard 2 params, otherwise, we guess the single argument
		* must be the type "void" which means no params.
		* In any case, we always force main have (argc, argv[]).
		*/
		if (d->decl->u.params == NULL || d->decl->u.params->type != DLIST)
			d->decl->u.params =
					ParamList(
						ParamDecl(
							Declspec(SPEC_int),
							Declarator( NULL, IdentifierDecl( Symbol("_argc_ignored") ) )
						),
						ParamDecl(
							Declspec(SPEC_char),
							Declarator(Speclist_right( Pointer(), Pointer() ),
												IdentifierDecl( Symbol("_argv_ignored") ))
						)
					);

		mainfuncRettype = 0; /* int */
		if (s != NULL)
		{
			for (; s->type == SPECLIST && s->subtype == SPEC_Rlist; s = s->u.next)
				if (s->body->type == SPEC && s->body->subtype == SPEC_void)
				{
					s = s->body;
					break;
				};
			if (s->type == SPEC && s->subtype == SPEC_void)
				mainfuncRettype = 1; /* void */
		}
	}
	if (symtab_get(stab, n->u.id, FUNCNAME) == NULL)/* From earlier declaration */
		symtab_put(stab, n->u.id, FUNCNAME);
}


/* For each variable/typename in the given declaration, add pointers in the
 * symbol table entries back to the declaration nodes.
 */
void add_declaration_links(astspec s, astdecl d)
{
	astdecl ini = NULL;

	if (d->type == DLIST && d->subtype == DECL_decllist)
	{
		add_declaration_links(s, d->u.next);
		d = d->decl;
	}
	if (d->type == DINIT) d = (ini = d)->decl;   /* Skip the initializer */
	assert(d->type == DECLARATOR);
	if (d->decl != NULL && d->decl->type != ABSDECLARATOR)
	{
		symbol  t = decl_getidentifier_symbol(d->decl);
		stentry e = isTypedef ?
		            symtab_get(stab,t,TYPENAME) :
		            symtab_get(stab,t,(decl_getkind(d)==DFUNC) ? FUNCNAME : IDNAME);
		e->spec  = s;
		e->decl  = d;
		e->idecl = ini;
	}
}


void  check_schedule(ompclsubt_e sched, intvec_t mods)
{
	if (mods == NULL) return;
	if (intvec_contains(mods, OCM_nonmonotonic) && 
	    sched != OC_dynamic && sched != OC_guided)
		parse_error(1, "nonmonotonic modifier is only allowed in dynamic or "
		                 "guided schedules\n");
}


static void countredids(int *elem, bool isfirst, bool islast, void *arg)
{
	if (isfirst) *((int *) arg) = 0;
	if (IsReductionidModifier(*elem))
		(*((int *) arg))++;
}

static void countdirnamemods(int *elem, bool isfirst, bool islast, void *arg)
{
	if (isfirst) *((int *) arg) = 0;
	if (IsDirnameModifier(*elem))
		(*((int *) arg))++;
}

static void findredid(int *elem, bool isfirst, bool islast, void *arg)
{
	if (IsReductionidModifier(*elem))
		(*((int *) arg)) = *elem;
}

/* Check if correct modifiers were given to a data reduction clause.
 * It returs the reduction operation id.
 */
int check_data_reduction_modifiers(intvec_t v)
{
	int n = 0;
	intvec_iterate(v, countredids, &n);
	if (!v || n != 1)
		parse_error(1, "reduction operator missing from reduction clause.\n");
	intvec_iterate(v, countdirnamemods, &n);
	if (n > 1)
		parse_error(1, "multiple directive name modifiers in reduction clause.\n");
	/* FIXME: we need to check many other things, too like # OCM_default, etc */
	intvec_iterate(v, findredid, &n);
	return UnpackModifier(n);
}


static void countmaptypes(int *elem, bool isfirst, bool islast, void *arg)
{
	if (isfirst) *((int *) arg) = 0;
	if (IsMaptypeModifier(*elem))
		(*((int *) arg))++;
}

static void findmaptype(int *elem, bool isfirst, bool islast, void *arg)
{
	if (IsMaptypeModifier(*elem))
		(*((int *) arg)) = *elem;
}

/* Check if correct modifiers were given to a map clause.
 * It returs the map type.
 */
int check_map_clause_modifiers(intvec_t v)
{
	int n = 0;
	intvec_iterate(v, countdirnamemods, &n);
	if (n > 1)
		parse_error(1, "multiple directive name modifiers in map clause.\n");
	n = 0;
	intvec_iterate(v, countmaptypes, &n);
	switch (n)
	{
		case 0:  return OC_tofrom;     /* default */
		case 1:  intvec_iterate(v, findmaptype, &n);
		         return UnpackModifier(n);
		default: parse_error(1, "multiple map types met in map clause.\n");
	}
	return 0;
}


int mk_dirname_modifier(char *dirname)
{
	if (strcmp(dirname, "parallel") == 0) return DirnameModifier(DCPARALLEL);
	if (strcmp(dirname, "for") == 0) return DirnameModifier(DCFOR);
	if (strcmp(dirname, "sections") == 0) return DirnameModifier(DCSECTIONS);
	if (strcmp(dirname, "single") == 0) return DirnameModifier(DCSINGLE);
	if (strcmp(dirname, "master") == 0) return DirnameModifier(DCMASTER);
	if (strcmp(dirname, "critical") == 0) return DirnameModifier(DCCRITICAL);
	if (strcmp(dirname, "atomic") == 0) return DirnameModifier(DCATOMIC);
	if (strcmp(dirname, "ordered") == 0) return DirnameModifier(DCORDERED);
	if (strcmp(dirname, "barrier") == 0) return DirnameModifier(DCBARRIER);
	if (strcmp(dirname, "flush") == 0) return DirnameModifier(DCFLUSH);
	if (strcmp(dirname, "threadprivate") == 0) return DirnameModifier(DCTHREADPRIVATE);
	if (strcmp(dirname, "task") == 0) return DirnameModifier(DCTASK);
	if (strcmp(dirname, "taskwait") == 0) return DirnameModifier(DCTASKWAIT);
	if (strcmp(dirname, "taskyield") == 0) return DirnameModifier(DCTASKYIELD);
	if (strcmp(dirname, "simd") == 0) return DirnameModifier(DCSIMD);
	if (strcmp(dirname, "distribute") == 0) return DirnameModifier(DCDISTRIBUTE);
	if (strcmp(dirname, "target") == 0) return DirnameModifier(DCTARGET);
	if (strcmp(dirname, "target_data") == 0) return DirnameModifier(DCTARGETDATA);
	if (strcmp(dirname, "target_update") == 0) return DirnameModifier(DCTARGETUPDATE);
	if (strcmp(dirname, "declare_target") == 0) return DirnameModifier(DCDECLARETARGET);
	if (strcmp(dirname, "cancel") == 0) return DirnameModifier(DCCANCEL);
	if (strcmp(dirname, "cancellation_point") == 0) return DirnameModifier(DCCANCELLATIONPOINT);
	if (strcmp(dirname, "taskgroup") == 0) return DirnameModifier(DCTASKGROUP);
	if (strcmp(dirname, "teams") == 0) return DirnameModifier(DCTEAMS);
	if (strcmp(dirname, "target_enter_data") == 0) return DirnameModifier(DCTARGETENTERDATA);
	if (strcmp(dirname, "target_exit_data") == 0) return DirnameModifier(DCTARGETEXITDATA);
	if (strcmp(dirname, "requires") == 0) return DirnameModifier(DCREQUIRES);
	if (strcmp(dirname, "masked") == 0) return DirnameModifier(DCMASKED);
	if (strcmp(dirname, "error") == 0) return DirnameModifier(DCERROR);
	return OCM_none;
}


void parse_error(int exitvalue, char *format, ...)
{
	va_list ap;

	va_start(ap, format);
	fprintf(stderr, "(%s, line %d)\n\t", sc_original_file(), sc_original_line());
	vfprintf(stderr, format, ap);
	va_end(ap);
	if (strcmp(sc_original_file(), "injected_code") == 0)
		fprintf(stderr, "\n>>>>>>>\n%s\n>>>>>>>\n", parsingstring);
	_exit(exitvalue);
}


void parse_warning(char *format, ...)
{
	va_list ap;

	va_start(ap, format);
	fprintf(stderr, "[warning] ");
	vfprintf(stderr, format, ap);
	va_end(ap);
}


aststmt parse_file(char *fname, int *error)
{
	*error = 0;
	if ( (yyin = fopen(fname, "r")) == NULL )
		return (NULL);
	sc_set_filename(fname);      /* Inform the scanner */
	*error = yyparse();
	fclose(yyin);                /* No longer needed */
	return (pastree);
}


#define PARSE_STRING_SIZE 16384


astexpr parse_expression_string(char *format, ...)
{
	static char s[PARSE_STRING_SIZE];
	int    savecD;

	va_list ap;
	va_start(ap, format);
	vsnprintf(s, PARSE_STRING_SIZE-1, format, ap);
	va_end(ap);
	parsingstring = s;
	sc_scan_string(s);
	sc_set_start_token(START_SYMBOL_EXPRESSION);

	savecD = checkDecls;
	checkDecls = 0;         /* Don't check identifiers & don't declare them */
	yyparse();
	checkDecls = savecD;    /* Reset it */
	return ( pastree_expr );
}


aststmt parse_blocklist_string(char *format, ...)
{
	static char s[PARSE_STRING_SIZE];
	int    savecD;

	va_list ap;
	va_start(ap, format);
	vsnprintf(s, PARSE_STRING_SIZE-1, format, ap);
	va_end(ap);
	parsingstring = s;
	sc_scan_string(s);
	sc_set_start_token(START_SYMBOL_BLOCKLIST);

	savecD = checkDecls;
	checkDecls = 0;         /* Don't check identifiers & don't declare them */
	yyparse();
	checkDecls = savecD;    /* Reset it */
	return ( pastree_stmt );
}


aststmt parse_and_declare_blocklist_string(char *format, ...)
{
	static char s[PARSE_STRING_SIZE];
	int    savecD;

	va_list ap;
	va_start(ap, format);
	vsnprintf(s, PARSE_STRING_SIZE-1, format, ap);
	va_end(ap);
	parsingstring = s;
	sc_scan_string(s);
	sc_set_start_token(START_SYMBOL_BLOCKLIST);

	savecD = checkDecls;
	checkDecls = 1;         /* Do check identifiers & do declare them */
	yyparse();
	checkDecls = savecD;    /* Reset it */
	return ( pastree_stmt );
}


aststmt parse_transunit_string(char *format, ...)
{
	static char s[PARSE_STRING_SIZE];
	int    savecD;

	va_list ap;
	va_start(ap, format);
	vsnprintf(s, PARSE_STRING_SIZE-1, format, ap);
	va_end(ap);
	parsingstring = s;
	sc_scan_string(s);
	sc_set_start_token(START_SYMBOL_TRANSUNIT);

	savecD = checkDecls;
	checkDecls = 0;         /* Don't check identifiers & don't declare them */
	yyparse();
	checkDecls = savecD;    /* Reset it */
	return ( pastree_stmt );
}
