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

# MODULE: opencl

clprecomp_sources = ['clprecomp.c']

clprecomp = executable(
	'clprecomp',
	clprecomp_sources,
	sources: ['hostpart/oclutils.c'],
	c_args: ['-Wno-unknown-pragmas', '-DOMPI_ROOTDIR="' + meson.project_source_root() + '"'],
	include_directories: ['hostpart', '../../common'],
	link_args: ['-lOpenCL'],
	install: false
)

subdir('devpart')
subdir('devpart-nored')
subdir('devpart-noomp')
subdir('hostpart')

install_data(['rules.mal'], install_dir: module_dir)
