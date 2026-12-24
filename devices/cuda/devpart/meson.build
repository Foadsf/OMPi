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
#   PART: device-side runtime library

# variables inherited from above:
#   module_name, module_dir

add_languages('cuda', native: false)
add_languages('cuda', native: true)

devpart_sources = [
	'atomic.cu',
	'barrier.cu',
	'critical.cu',
	'devpart.cu',
	'locks.cu',
	'loopsched.cu',
	'parallel.cu',
	'queue.cu',
	'reduction.cu',
	'sections.cu',
	'tasks.cu',
	'worksharing.cu',
]

devpart_headers = include_directories(['..', '.'])
devpart_cflags = ['-m64', '-dc', '-w']

libdevpart = static_library(
	'devpart',
	devpart_sources,
	include_directories: devpart_headers,
	cuda_args: devpart_cflags,
	install: true,
	install_dir: module_dir,
	dependencies: dependency('cuda'),
)

devpart_data = ['MakeKernel.' + module_name]
install_data(devpart_data, install_dir: module_dir)
