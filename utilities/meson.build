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
# meson.build file for the utilities
# -----

ompiconf_sources = [ 'ompiconf.c', 'modules.c' ]

common_sources = [
	'../common/str.c',
	'../common/keyval.c',
	'../common/roff_config.c',
	'../common/assorted.c' ]

incdir = include_directories([ '../common', '.' ])

ompiconf_link_args = ['-rdynamic']
if static_build
	ompiconf_link_args += ['-static']
endif


# build ompiconf
executable(pkg_name + 'conf',
	ompiconf_sources + common_sources,
	include_directories: incdir,
	c_args: ['-Wno-maybe-uninitialized'],
	link_args: ompiconf_link_args,
	dependencies: libdl_dep,
	install: true
)

# copy user's config file to installation directory
cf = fs.expanduser('~') / '.ompi_remote_devices'
if fs.is_file(cf)
	install_data(cf, install_dir : pkg_libdir)
endif

# install bash autocompletion files (ompicc / ompiconf)
install_data(['autocomplete-ompicc.sh', 'autocomplete-ompiconf.sh'], 
	rename : [pkg_name + 'cc', pkg_name + 'conf'],
	install_dir : fs.expanduser('~') / '.local/share/bash-completion/completions'
)

