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
# meson.build file for remote offloading MPI communication library
# -----

# build all configured commlibs
cp = find_program('cp')
foreach l : commlibs
	commlib_name = l
	commlib_dir = pkg_libdir / l
	subdir('comm_' + l)

	if (defaultcommlib)
		custom_target(
			'copytodefaultcomm',
			output: ['libcomm.a'],
			install: true,
			install_dir: pkg_libdir / 'default_comm',
			command: [cp, libcomm.full_path(), '@OUTPUT@'],
			depends: libcomm # from subdir,
		)
		defaultcommlib = false # make sure only the 1st one is the default
	endif
endforeach

