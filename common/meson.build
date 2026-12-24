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
# This file must be processed by meson

# -----
# meson.build file for common files
# -----

# Hack to get the config.h file here.
# This is only needed in order to overcome the paranoid meson
# limitation of not supporting outputing configuration files
# to subdirectories...
# TODO: make this work in all OSes.
run_command('mv', meson.project_build_root() + '/config.h-tmp', 'config.h', check: true)

# Also, nstall omp.h header file
install_headers('omp.h')
