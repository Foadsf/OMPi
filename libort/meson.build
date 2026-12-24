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
# meson.build file for libort
# -----

# variables inherited from above:
#   ortlibs

ort_sources = [
	'ort.c',
	'omp.c',
	'env.c',
	'parallel.c',
	'worksharing.c',
	'thrpriv.c',
	'barrier.c',
	'reduction.c',
	'cancel.c',
	'sysdeps.c',
	'tasks.c',
	'tasks_mem.c',
	'tasks_spw.c',
	'taskdeps.c',
	'target.c',
	'targdenv.c',
	'modules.c',
	'places.c',
	'affinity.c',
	'hostdev.c',
	'loopsched.c',
	'teams.c',

	# remote offloading sources
	'remote/primary.c',
	'remote/node_manager.c',
	'remote/memory.c',
	'remote/workers.c',
	'remote/workercmds.c',

	# runtime common sources
	'../common/rt_common.c',
]

# Maybe we could define this wrt to project's sources root and
# use it everywhere?
common_sources = [
	'../common/str.c',
	# '../common/keyval.c',
	'../common/roff_config.c',
	'../common/assorted.c',
]

ort_sources += common_sources

# build all configured eelibs
cp = find_program('cp')
foreach l : ortlibs
	subdir('ee_' + l)
	if (defaultlib)
		custom_target(
			'copytodefault',
			output: ['libort.a'],
			install: true,
			install_dir: pkg_libdir / 'default',
			command: [cp, libort.full_path(), '@OUTPUT@'],
			depends: libort # from subdir,
		)
		defaultlib = false # make sure only the 1st one is the default
	endif
endforeach

if (enableremoteoffloading)
	subdir('remote')
endif
