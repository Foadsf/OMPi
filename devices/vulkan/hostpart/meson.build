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

# MODULE: vulkan
#   PART: host-interface dynamic library

# variables inherited from above:
#   module_name, module_dir

# -----
# Just list your files in the hostpart_sources array (comma-separated).
# Compiled files go to hostpart_sources; utility, non-compiled files go to hostpart_data.
# -----
hostpart_sources = ['modmain.c', 'vkgpu.c', 'context.c']

# -----
# Also, specify the include directories, CFLAGS and LDFLAGS
# -----
hostpart_headers = include_directories(['../../../common', '..', '.'])
hostpart_cflags = [
	'-Wno-unknown-pragmas', 
	'-g'
]
hostpart_ldflags = ['-lvulkan']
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

hostpart_data = []
install_data(hostpart_data, install_dir: module_dir)
