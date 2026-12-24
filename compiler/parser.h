/* A Bison parser, made by GNU Bison 3.7.4.  */

/* Bison interface for Yacc-like parsers in C

   Copyright (C) 1984, 1989-1990, 2000-2015, 2018-2020 Free Software Foundation,
   Inc.

   This program is free software: you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation, either version 3 of the License, or
   (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program.  If not, see <http://www.gnu.org/licenses/>.  */

/* As a special exception, you may create a larger work that contains
   part or all of the Bison parser skeleton and distribute that work
   under terms of your choice, so long as that work isn't itself a
   parser generator using the skeleton or a modified version thereof
   as a parser skeleton.  Alternatively, if you modify or redistribute
   the parser skeleton itself, you may (at your option) remove this
   special exception, which will cause the skeleton and the resulting
   Bison output files to be licensed under the GNU General Public
   License without this special exception.

   This special exception was added by the Free Software Foundation in
   version 2.2 of Bison.  */

/* DO NOT RELY ON FEATURES THAT ARE NOT DOCUMENTED in the manual,
   especially those whose name start with YY_ or yy_.  They are
   private implementation details that can be changed or removed.  */

#ifndef YY_YY_COMPILER_PARSER_H_INCLUDED
# define YY_YY_COMPILER_PARSER_H_INCLUDED
/* Debug traces.  */
#ifndef YYDEBUG
# define YYDEBUG 0
#endif
#if YYDEBUG
extern int yydebug;
#endif

/* Token kinds.  */
#ifndef YYTOKENTYPE
# define YYTOKENTYPE
  enum yytokentype
  {
    YYEMPTY = -2,
    YYEOF = 0,                     /* "end of file"  */
    YYerror = 256,                 /* error  */
    YYUNDEF = 257,                 /* "invalid token"  */
    START_SYMBOL_EXPRESSION = 258, /* START_SYMBOL_EXPRESSION  */
    START_SYMBOL_BLOCKLIST = 259,  /* START_SYMBOL_BLOCKLIST  */
    START_SYMBOL_TRANSUNIT = 260,  /* START_SYMBOL_TRANSUNIT  */
    IDENTIFIER = 261,              /* IDENTIFIER  */
    TYPE_NAME = 262,               /* TYPE_NAME  */
    CONSTANT = 263,                /* CONSTANT  */
    STRING_LITERAL = 264,          /* STRING_LITERAL  */
    PTR_OP = 265,                  /* PTR_OP  */
    INC_OP = 266,                  /* INC_OP  */
    DEC_OP = 267,                  /* DEC_OP  */
    LEFT_OP = 268,                 /* LEFT_OP  */
    RIGHT_OP = 269,                /* RIGHT_OP  */
    LE_OP = 270,                   /* LE_OP  */
    GE_OP = 271,                   /* GE_OP  */
    EQ_OP = 272,                   /* EQ_OP  */
    NE_OP = 273,                   /* NE_OP  */
    AND_OP = 274,                  /* AND_OP  */
    OR_OP = 275,                   /* OR_OP  */
    MUL_ASSIGN = 276,              /* MUL_ASSIGN  */
    DIV_ASSIGN = 277,              /* DIV_ASSIGN  */
    MOD_ASSIGN = 278,              /* MOD_ASSIGN  */
    ADD_ASSIGN = 279,              /* ADD_ASSIGN  */
    SUB_ASSIGN = 280,              /* SUB_ASSIGN  */
    LEFT_ASSIGN = 281,             /* LEFT_ASSIGN  */
    RIGHT_ASSIGN = 282,            /* RIGHT_ASSIGN  */
    AND_ASSIGN = 283,              /* AND_ASSIGN  */
    XOR_ASSIGN = 284,              /* XOR_ASSIGN  */
    OR_ASSIGN = 285,               /* OR_ASSIGN  */
    SIZEOF = 286,                  /* SIZEOF  */
    ALIGNOF = 287,                 /* ALIGNOF  */
    TYPEOF = 288,                  /* TYPEOF  */
    TYPEDEF = 289,                 /* TYPEDEF  */
    EXTERN = 290,                  /* EXTERN  */
    STATIC = 291,                  /* STATIC  */
    AUTO = 292,                    /* AUTO  */
    REGISTER = 293,                /* REGISTER  */
    RESTRICT = 294,                /* RESTRICT  */
    CHAR = 295,                    /* CHAR  */
    SHORT = 296,                   /* SHORT  */
    INT = 297,                     /* INT  */
    LONG = 298,                    /* LONG  */
    SIGNED = 299,                  /* SIGNED  */
    UNSIGNED = 300,                /* UNSIGNED  */
    FLOAT = 301,                   /* FLOAT  */
    DOUBLE = 302,                  /* DOUBLE  */
    CONST = 303,                   /* CONST  */
    VOLATILE = 304,                /* VOLATILE  */
    VOID = 305,                    /* VOID  */
    INLINE = 306,                  /* INLINE  */
    UBOOL = 307,                   /* UBOOL  */
    UCOMPLEX = 308,                /* UCOMPLEX  */
    UIMAGINARY = 309,              /* UIMAGINARY  */
    STRUCT = 310,                  /* STRUCT  */
    UNION = 311,                   /* UNION  */
    ENUM = 312,                    /* ENUM  */
    ELLIPSIS = 313,                /* ELLIPSIS  */
    CASE = 314,                    /* CASE  */
    DEFAULT = 315,                 /* DEFAULT  */
    IF = 316,                      /* IF  */
    ELSE = 317,                    /* ELSE  */
    SWITCH = 318,                  /* SWITCH  */
    WHILE = 319,                   /* WHILE  */
    DO = 320,                      /* DO  */
    FOR = 321,                     /* FOR  */
    GOTO = 322,                    /* GOTO  */
    CONTINUE = 323,                /* CONTINUE  */
    BREAK = 324,                   /* BREAK  */
    RETURN = 325,                  /* RETURN  */
    __BUILTIN_VA_ARG = 326,        /* __BUILTIN_VA_ARG  */
    __BUILTIN_OFFSETOF = 327,      /* __BUILTIN_OFFSETOF  */
    __BUILTIN_TYPES_COMPATIBLE_P = 328, /* __BUILTIN_TYPES_COMPATIBLE_P  */
    __ATTRIBUTE__ = 329,           /* __ATTRIBUTE__  */
    __ASM__ = 330,                 /* __ASM__  */
    PRAGMA_OTHER = 331,            /* PRAGMA_OTHER  */
    PRAGMA_OMP = 332,              /* PRAGMA_OMP  */
    OMP_THREADPRIVATE = 333,       /* OMP_THREADPRIVATE  */
    OMP_PARALLEL = 334,            /* OMP_PARALLEL  */
    OMP_SECTIONS = 335,            /* OMP_SECTIONS  */
    OMP_NOWAIT = 336,              /* OMP_NOWAIT  */
    OMP_ORDERED = 337,             /* OMP_ORDERED  */
    OMP_SCHEDULE = 338,            /* OMP_SCHEDULE  */
    OMP_STATIC = 339,              /* OMP_STATIC  */
    OMP_DYNAMIC = 340,             /* OMP_DYNAMIC  */
    OMP_GUIDED = 341,              /* OMP_GUIDED  */
    OMP_RUNTIME = 342,             /* OMP_RUNTIME  */
    OMP_AUTO = 343,                /* OMP_AUTO  */
    OMP_SECTION = 344,             /* OMP_SECTION  */
    OMP_AFFINITY = 345,            /* OMP_AFFINITY  */
    OMP_SINGLE = 346,              /* OMP_SINGLE  */
    OMP_MASTER = 347,              /* OMP_MASTER  */
    OMP_CRITICAL = 348,            /* OMP_CRITICAL  */
    OMP_BARRIER = 349,             /* OMP_BARRIER  */
    OMP_ATOMIC = 350,              /* OMP_ATOMIC  */
    OMP_FLUSH = 351,               /* OMP_FLUSH  */
    OMP_PRIVATE = 352,             /* OMP_PRIVATE  */
    OMP_FIRSTPRIVATE = 353,        /* OMP_FIRSTPRIVATE  */
    OMP_LASTPRIVATE = 354,         /* OMP_LASTPRIVATE  */
    OMP_SHARED = 355,              /* OMP_SHARED  */
    OMP_DEFAULT = 356,             /* OMP_DEFAULT  */
    OMP_NONE = 357,                /* OMP_NONE  */
    OMP_REDUCTION = 358,           /* OMP_REDUCTION  */
    OMP_COPYIN = 359,              /* OMP_COPYIN  */
    OMP_NUMTHREADS = 360,          /* OMP_NUMTHREADS  */
    OMP_COPYPRIVATE = 361,         /* OMP_COPYPRIVATE  */
    OMP_FOR = 362,                 /* OMP_FOR  */
    OMP_IF = 363,                  /* OMP_IF  */
    OMP_TASK = 364,                /* OMP_TASK  */
    OMP_UNTIED = 365,              /* OMP_UNTIED  */
    OMP_TASKWAIT = 366,            /* OMP_TASKWAIT  */
    OMP_COLLAPSE = 367,            /* OMP_COLLAPSE  */
    OMP_FINAL = 368,               /* OMP_FINAL  */
    OMP_MERGEABLE = 369,           /* OMP_MERGEABLE  */
    OMP_TASKYIELD = 370,           /* OMP_TASKYIELD  */
    OMP_READ = 371,                /* OMP_READ  */
    OMP_WRITE = 372,               /* OMP_WRITE  */
    OMP_CAPTURE = 373,             /* OMP_CAPTURE  */
    OMP_UPDATE = 374,              /* OMP_UPDATE  */
    OMP_MIN = 375,                 /* OMP_MIN  */
    OMP_MAX = 376,                 /* OMP_MAX  */
    OMP_PROCBIND = 377,            /* OMP_PROCBIND  */
    OMP_CLOSE = 378,               /* OMP_CLOSE  */
    OMP_SPREAD = 379,              /* OMP_SPREAD  */
    OMP_SIMD = 380,                /* OMP_SIMD  */
    OMP_INBRANCH = 381,            /* OMP_INBRANCH  */
    OMP_NOTINBRANCH = 382,         /* OMP_NOTINBRANCH  */
    OMP_UNIFORM = 383,             /* OMP_UNIFORM  */
    OMP_LINEAR = 384,              /* OMP_LINEAR  */
    OMP_ALIGNED = 385,             /* OMP_ALIGNED  */
    OMP_SIMDLEN = 386,             /* OMP_SIMDLEN  */
    OMP_SAFELEN = 387,             /* OMP_SAFELEN  */
    OMP_DECLARE = 388,             /* OMP_DECLARE  */
    OMP_TARGET = 389,              /* OMP_TARGET  */
    OMP_TARGETDATA = 390,          /* OMP_TARGETDATA  */
    OMP_TARGETUPDATE = 391,        /* OMP_TARGETUPDATE  */
    OMP_DEVICE = 392,              /* OMP_DEVICE  */
    OMP_MAP = 393,                 /* OMP_MAP  */
    OMP_ALLOC = 394,               /* OMP_ALLOC  */
    OMP_TO = 395,                  /* OMP_TO  */
    OMP_FROM = 396,                /* OMP_FROM  */
    OMP_TOFROM = 397,              /* OMP_TOFROM  */
    OMP_END = 398,                 /* OMP_END  */
    OMP_TEAMS = 399,               /* OMP_TEAMS  */
    OMP_DISTRIBUTE = 400,          /* OMP_DISTRIBUTE  */
    OMP_NUMTEAMS = 401,            /* OMP_NUMTEAMS  */
    OMP_THREADLIMIT = 402,         /* OMP_THREADLIMIT  */
    OMP_DISTSCHEDULE = 403,        /* OMP_DISTSCHEDULE  */
    OMP_DEPEND = 404,              /* OMP_DEPEND  */
    OMP_IN = 405,                  /* OMP_IN  */
    OMP_OUT = 406,                 /* OMP_OUT  */
    OMP_INOUT = 407,               /* OMP_INOUT  */
    OMP_TASKGROUP = 408,           /* OMP_TASKGROUP  */
    OMP_SEQ_CST = 409,             /* OMP_SEQ_CST  */
    OMP_CANCEL = 410,              /* OMP_CANCEL  */
    OMP_INITIALIZER = 411,         /* OMP_INITIALIZER  */
    OMP_CANCELLATIONPOINT = 412,   /* OMP_CANCELLATIONPOINT  */
    OMP_DECLARETARGET = 413,       /* OMP_DECLARETARGET  */
    OMP_ENDDECLARETARGET = 414,    /* OMP_ENDDECLARETARGET  */
    OMP_HINT = 415,                /* OMP_HINT  */
    OMP_SOURCE = 416,              /* OMP_SOURCE  */
    OMP_SINK = 417,                /* OMP_SINK  */
    OMP_RELEASE = 418,             /* OMP_RELEASE  */
    OMP_DELETE = 419,              /* OMP_DELETE  */
    OMP_ALWAYS = 420,              /* OMP_ALWAYS  */
    OMP_IS_DEVICE_PTR = 421,       /* OMP_IS_DEVICE_PTR  */
    OMP_USE_DEVICE_PTR = 422,      /* OMP_USE_DEVICE_PTR  */
    OMP_TARGETENTERDATA = 423,     /* OMP_TARGETENTERDATA  */
    OMP_TARGETEXITDATA = 424,      /* OMP_TARGETEXITDATA  */
    OMP_PRIORITY = 425,            /* OMP_PRIORITY  */
    OMP_TASKLOOP = 426,            /* OMP_TASKLOOP  */
    OMP_THREADS = 427,             /* OMP_THREADS  */
    OMP_LINK = 428,                /* OMP_LINK  */
    OMP_DEFAULTMAP = 429,          /* OMP_DEFAULTMAP  */
    OMP_SCALAR = 430,              /* OMP_SCALAR  */
    OMP_MONOTONIC = 431,           /* OMP_MONOTONIC  */
    OMP_NONMONOTONIC = 432,        /* OMP_NONMONOTONIC  */
    OMP_INREDUCTION = 433,         /* OMP_INREDUCTION  */
    OMP_TASKREDUCTION = 434,       /* OMP_TASKREDUCTION  */
    OMP_INSCAN = 435,              /* OMP_INSCAN  */
    OMP_REQUIRES = 436,            /* OMP_REQUIRES  */
    OMP_REVERSE_OFFLOAD = 437,     /* OMP_REVERSE_OFFLOAD  */
    OMP_UNIFIED_ADDRESS = 438,     /* OMP_UNIFIED_ADDRESS  */
    OMP_UNIFIED_SHARED_MEMORY = 439, /* OMP_UNIFIED_SHARED_MEMORY  */
    OMP_ATOMIC_DEFAULT_MEM_ORDER = 440, /* OMP_ATOMIC_DEFAULT_MEM_ORDER  */
    OMP_ACQ_REL = 441,             /* OMP_ACQ_REL  */
    OMP_ACQUIRE = 442,             /* OMP_ACQUIRE  */
    OMP_RELAXED = 443,             /* OMP_RELAXED  */
    OMP_DYNAMIC_ALLOCATORS = 444,  /* OMP_DYNAMIC_ALLOCATORS  */
    OMP_PRIMARY = 445,             /* OMP_PRIMARY  */
    OMP_MASKED = 446,              /* OMP_MASKED  */
    OMP_FILTER = 447,              /* OMP_FILTER  */
    OMP_COMPARE = 448,             /* OMP_COMPARE  */
    OMP_WEAK = 449,                /* OMP_WEAK  */
    OMP_FAIL = 450,                /* OMP_FAIL  */
    OMP_ERROR = 451,               /* OMP_ERROR  */
    OMP_COMPILATION = 452,         /* OMP_COMPILATION  */
    OMP_EXECUTION = 453,           /* OMP_EXECUTION  */
    OMP_SEVERITY = 454,            /* OMP_SEVERITY  */
    OMP_FATAL = 455,               /* OMP_FATAL  */
    OMP_WARNING = 456,             /* OMP_WARNING  */
    OMP_MESSAGE = 457,             /* OMP_MESSAGE  */
    OMP_AT = 458,                  /* OMP_AT  */
    PRAGMA_OMPIX = 459,            /* PRAGMA_OMPIX  */
    OMPIX_TASKDEF = 460,           /* OMPIX_TASKDEF  */
    OMPIX_TASKSYNC = 461,          /* OMPIX_TASKSYNC  */
    OMPIX_UPONRETURN = 462,        /* OMPIX_UPONRETURN  */
    OMPIX_ATNODE = 463,            /* OMPIX_ATNODE  */
    OMPIX_DETACHED = 464,          /* OMPIX_DETACHED  */
    OMPIX_ATWORKER = 465,          /* OMPIX_ATWORKER  */
    OMPIX_TASKSCHEDULE = 466,      /* OMPIX_TASKSCHEDULE  */
    OMPIX_STRIDE = 467,            /* OMPIX_STRIDE  */
    OMPIX_START = 468,             /* OMPIX_START  */
    OMPIX_SCOPE = 469,             /* OMPIX_SCOPE  */
    OMPIX_NODES = 470,             /* OMPIX_NODES  */
    OMPIX_WORKERS = 471,           /* OMPIX_WORKERS  */
    OMPIX_LOCAL = 472,             /* OMPIX_LOCAL  */
    OMPIX_GLOBAL = 473,            /* OMPIX_GLOBAL  */
    OMPIX_HERE = 474,              /* OMPIX_HERE  */
    OMPIX_REMOTE = 475,            /* OMPIX_REMOTE  */
    OMPIX_HINTS = 476,             /* OMPIX_HINTS  */
    OMPIX_TIED = 477,              /* OMPIX_TIED  */
    OMPIX_PROCEXTERN = 478,        /* OMPIX_PROCEXTERN  */
    OMPIX_TAG = 479,               /* OMPIX_TAG  */
    NOELSE = 480,                  /* NOELSE  */
    MULTIATTR = 481                /* MULTIATTR  */
  };
  typedef enum yytokentype yytoken_kind_t;
#endif

/* Value type.  */
#if ! defined YYSTYPE && ! defined YYSTYPE_IS_DECLARED
union YYSTYPE
{
#line 90 "../compiler/parser.y"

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

#line 312 "compiler/parser.h"

};
typedef union YYSTYPE YYSTYPE;
# define YYSTYPE_IS_TRIVIAL 1
# define YYSTYPE_IS_DECLARED 1
#endif


extern YYSTYPE yylval;

int yyparse (void);

#endif /* !YY_YY_COMPILER_PARSER_H_INCLUDED  */
