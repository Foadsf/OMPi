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

# MODULE: cuda

subdir('devpart')
subdir('devpart-noomp')
subdir('hostpart')

cudasmversion = executable(
	'cuda-smversion',
	'cuda-smversion.c',
	include_directories: ['/usr/local/cuda/include'],
	c_args: [],
	link_args: ['-L/usr/local/cuda/lib64', '-lcuda'],
	dependencies: dependency('cuda'),
	install: true,
	install_dir: module_dir,
)

chmod = find_program('chmod')
install_data(['cuda-compile.sh', 'rules.mal'], install_dir: module_dir)
