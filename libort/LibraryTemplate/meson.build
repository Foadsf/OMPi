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
# meson.build file for the XXX eelib
# -----

# Just specify the 3 thingies:
eelib_name = 'XXX'
eelib_sources = ['othr.c']
eelib_cflags = ['-pthread']

#
# Code below should be identical in all eelibs; no need to touch it.
#

foreach s : ort_sources
	eelib_sources += '../' + s # fix paths
endforeach

instdir = pkg_libdir / eelib_name

libort = static_library(
	'ort',
	eelib_sources,
	include_directories: include_directories(['../../../common', '..', '.']),
	c_args: [
		'-Wno-unknown-pragmas',
		'-Wno-maybe-uninitialized',
		eelib_cflags,
	],
	install: true,
	install_dir: instdir,
)

install_data('ortconf.' + eelib_name, install_dir: instdir)

# Copy to default/ dir, too; libort.a is copied in parent build file
if defaultlib
	install_data(
		'ortconf.' + eelib_name,
		rename: 'ortconf.default',
		install_dir: pkg_libdir / 'default',
	)
endif
