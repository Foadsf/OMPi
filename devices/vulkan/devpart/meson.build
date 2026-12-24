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
#   PART: device-side runtime library

# variables inherited from above:
#   module_name, module_dir

# Just specify the necessary sources, include directories and CFLAGS. Non-compiled
# files go to devpart_data.
devpart_sources = ['devpart.comp', 'locks.comp', 'loopsched.comp', 'math.comp']
devpart_headers = include_directories(['..', '.'])
devpart_cflags = []

devpart_comp = custom_target(
	'vk-libdevpart',
    input: devpart_sources,
    output: ['libdevpart.comp'],
	build_by_default: true,
	command: [genvklibdevpart, 'libdevpart.comp', '@INPUT@', '@OUTPUT@'],
	install: true,
	install_dir: module_dir
)

devpart_data = ['MakeKernel.' + module_name]
install_data(devpart_data, install_dir: module_dir)
