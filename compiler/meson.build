#
#  OMPi OpenMP Compiler
#  == Copyright since 2001 the OMPi Team
#  == Dept. of Computer Science & Engineering, University of Ioannina
#
# This file is part of OMPi.
#
# OMPi is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# OMPi is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with OMPi; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
#

# -----
# meson.build file for the OMPi compiler
# -----

# Scanner and parser:
#   if scanner.c/parser.[ch] are included in the sources (e.g. in a
#   distribution tarball), use them directly. Otherwise we must generate them.

if fs.is_file('scanner.c')
	scanner_c = 'scanner.c'
else
	# flex to generate scanner files
	flex = find_program('flex', 'lex')
	scanner_c = custom_target(
		'scanner.c',
		output: ['scanner.c'],
		input: 'scanner.l',
		command: [flex, '--outfile=@OUTPUT0@', '@INPUT@'],
	)
endif

if fs.is_file('parser.c') and fs.is_file('parser.h')
	parser_c = 'parser.c'
else
	# bison to generate parser files
	bison = find_program('bison', 'yacc', 'byacc')
	parser_c = custom_target(
		'parser.c',
		output: ['parser.c', 'parser.h'],
		input: 'parser.y',
		command: [bison, '@INPUT@', '-d', '--output=@OUTPUT0@', '--defines=@OUTPUT1@', '-v'],
	)
endif

# Script to generate ort.defs
ortdefs = custom_target(
	'ort.defs',
	output: ['ort.defs'],
	input: ['../common/ort_defs.h', 'ort.defs.head', 'ort.defs.tail'],
	command: ['gen-ortdefs', '@INPUT@', '@OUTPUT@'],
)

top_sources = [
	'ompi.c',
	'ast.c',
	'symtab.c',
	'autoscope.c',
	'builder.c',
	'callgraph.c',
	'cfg.c',
	'codetargs.c',
	'outline.c',
	'sem.c',
	'tac.c',
]

ast_sources = [
	'ast/ast_free.c',
	'ast/ast_print.c',
	'ast/ast_renlabs.c',
	'ast/ast_copy.c',
	'ast/ast_xform.c',
	'ast/ast_csource.c',
	'ast/ast_vars.c',
	'ast/ast_arith.c',
	'ast/ast_gv.c',
	'ast/ast_show.c',
	'ast/ast_traverse.c',
	'ast/ast_types.c',
	'ast/ast_assorted.c',
	'ast/ast_xformrules.c',
]

omp_sources = [
	'omp/x_arrays.c',
	'omp/x_atomic.c',
	'omp/x_cancel.c',
	'omp/x_cars.c',
	'omp/x_clauserules.c',
	'omp/x_clauses.c',
	'omp/x_combine.c',
	'omp/x_decltarg.c',
	'omp/x_distribute.c',
	'omp/x_for.c',
	'omp/x_loops.c',
	'omp/x_map.c',
	'omp/x_ordered.c',
	'omp/x_parallel.c',
	'omp/x_reduction.c',
	'omp/x_requires.c',
	'omp/x_sections.c',
	'omp/x_shglob.c',
	'omp/x_simd.c',
	'omp/x_single.c',
	'omp/x_target.c',
	'omp/x_task.c',
	'omp/x_teams.c',
	'omp/x_thrpriv.c',
	'omp/x_utilcons.c',
]

omp_dev_sources = [
	# Generic
	'omp/generic/generic.c',

	# CUDA
	'omp/cuda/x_assorted_cu.c',
	'omp/cuda/x_parallel_cu.c',
	'omp/cuda/x_sections_cu.c',
	'omp/cuda/x_target_cu.c',
	'omp/cuda/x_teams_cu.c',
	'omp/cuda/x_distribute_cu.c',
	'omp/cuda/x_task_cu.c',
	'omp/cuda/cuda.c',

	# OpenCL
	'omp/opencl/x_assorted_ocl.c',
	'omp/opencl/x_parallel_ocl.c',
	'omp/opencl/x_sections_ocl.c',
	'omp/opencl/x_target_ocl.c',
	'omp/opencl/x_teams_ocl.c',
	'omp/opencl/opencl.c',

	# Vulkan
	'omp/vulkan/x_assorted_vk.c',
	'omp/vulkan/x_distribute_vk.c',
	'omp/vulkan/x_for_vk.c',
	'omp/vulkan/x_parallel_vk.c',
	'omp/vulkan/x_target_vk.c',
	'omp/vulkan/x_teams_vk.c',
	'omp/vulkan/vulkan.c'
]
# new-codetarg.sh:sources

oxt_sources = ['oxt/ox_xform.c']

common_sources = [
	'../common/str.c',
	'../common/keyval.c',
	'../common/roff_config.c',
	'../common/assorted.c',
	'../common/dg.c',]

ompi_sources = top_sources + ast_sources + omp_sources + omp_dev_sources + oxt_sources + common_sources
incdir = ['../common', 'ast', 'omp', 'oxt', '.']

codetargs = [ 'generic', 'cuda', 'opencl', 'vulkan' ]
# new-codetarg.sh:codetargs

codetargdefs = []
foreach c : codetargs
	incdir += ['omp/' + c]
	# Script to generate <codetarg>.defs from <codetarg>_defs.h
	# codetargdefs += custom_target(
	# 	c + '.defs',
	# 	output: [c + '.defs'],
	# 	input: ['omp/' + c + '/' + c + '_defs.h'],
	# 	command: ['gen-codetargdefs', '@INPUT@', '-m', c, '-o', '@OUTPUT@']
	# )
endforeach

incdir = include_directories(incdir)

ompi_cflags = ['-Wno-unknown-pragmas', '-Wno-maybe-uninitialized']

ompi_link_args = ['-rdynamic']
if static_build
	ompi_link_args += ['-static']
endif

# build _ompi
executable(
	'_' + pkg_name,
	ompi_sources,
	sources: [scanner_c, parser_c, ortdefs] + codetargdefs,
	include_directories: incdir,
	c_args: ompi_cflags,
	link_args: ompi_link_args,
	install: true,
)
