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
#   PART: device-side runtime library

# variables inherited from above:
#   module_name, module_dir


# Create the directory if it doesn't exist
clbin_dir = meson.current_build_dir() + '/clbin'
run_command('mkdir', '-p', clbin_dir, check: true)

# Custom target to create all devpart CL binaries (devpart.clbin.*)
devpart = custom_target(
	'clprecomp-devpart-nored',
	input: ['devpart.cl'],
	output: ['dummy'],
	build_by_default: true,
	install: false,
	command: [
		clprecomp,
		'-all', clbin_dir,
		'nored-devpart.clbin',
		'@INPUT@',
	],
	depends: clprecomp
)

# Install all devpart.clbin.* files
install_subdir(
	clbin_dir,
	install_dir: module_dir,
	strip_directory: true
)

devpart_data = ['MakeKernel-nored.' + module_name]
install_data(devpart_data, install_dir: module_dir)
