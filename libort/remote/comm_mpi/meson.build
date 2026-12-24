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

# variables inherited from above:
#   commlib_name, commlib_dir

comm_sources = ['comm.c']
comm_headers = include_directories(['..', '.', '../..', '../../../common'])
comm_cflags = [
	'-g',
]
comm_ldflags = []

libcomm = static_library(
	'comm',
	comm_sources,
	include_directories: comm_headers,
	c_args: comm_cflags,
	link_args: comm_ldflags,
	install: true,
	install_dir: commlib_dir,
)

install_data('commconf.' + commlib_name, install_dir: commlib_dir)

# Copy to default_comm/ dir, too; libcomm.a is copied in parent build file
if defaultcommlib
	install_data(
		'commconf.' + commlib_name,
		rename: 'commconf.default_comm',
		install_dir: pkg_libdir / 'default_comm',
	)
endif
