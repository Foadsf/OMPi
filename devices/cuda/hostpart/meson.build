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
#   PART: host-interface dynamic library

# variables inherited from above:
#   module_name, module_dir

hostpart_sources = ['context.c', 'cudautils.c', 'modmain.c', 'ptx.c', 'stream.c']

hostpart_headers = include_directories(['/usr/local/cuda/include', '../../../common', '..', '.'])
hostpart_cflags = ['-Wno-unknown-pragmas', '-g']
hostpart_ldflags = ['-g', '-L/usr/local/cuda/lib64', '-lcuda']
if cc.has_link_argument('-rdynamic')
	hostpart_ldflags += ['-rdynamic']
endif
if cc.has_link_argument('-lrt')
	hostpart_ldflags += ['-lrt']
endif

hostpart_so = shared_module(
	'hostpart',
	hostpart_sources,
	sources: ['../../../common/rt_common.c'],
	include_directories: hostpart_headers,
	c_args: hostpart_cflags,
	link_args: hostpart_ldflags,
	dependencies: dependency('threads'),
	name_prefix: '',
	install: true,
	install_dir: module_dir,
)
