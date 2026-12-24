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
# This file must be processed by meson

# -----
# meson.build file for the ompicc driver
# -----

ompicc_sources = [
	'ompicc.c',
	'options.c',
	'help.c',
	'kernels.c',
	'mapper.c',
	'mal/mal_scan.c',
	'mal/mal_graph.c',
	'mal/mal_parse.c',
]

common_sources = [
	'../common/str.c',
	'../common/keyval.c',
	'../common/roff_config.c',
	'../common/assorted.c',
]

incdir = include_directories(['../common', 'mal', '.'])

# We only need this dependency in order to run the system preprocessor
# in a way that enables pragma macro replacement; otherwise we cannot
# support macro expansion within OpenMP directives.
omp = dependency('openmp', required: false)
if omp.found()
	userprog_cppflags += ' -fopenmp'   # is this universal?
endif

#message('C preprocessor/compiler flags: ' + get_option('c_args'))
#message('C linker flags: ' + get_option('c_link_args'))

defstopass = [
	['CPPcmd', find_program('cpp').full_path()],
	['CCcmd', cc.get_id()],
	['PreprocFlags', userprog_cppflags],
	['CompileFlags', userprog_cflags],
	['LinkFlags', userprog_ldflags],
	['LTOopt', lto_opt],
	['NoLTOopt', no_lto_opt]
]
defs = []
foreach d : defstopass
	defs += ['-D' + d.get(0) + '="' + d.get(1) + '"']
endforeach

ompicc_link_args = ['-rdynamic']
if static_build
	ompicc_link_args += ['-static']
endif

executable(
	pkg_name + 'cc',
	ompicc_sources + common_sources,
	include_directories: incdir,
	c_args: defs,
	link_args: ompicc_link_args,
	install: true,
	dependencies: omp # just for pragma macro replacement,
)
