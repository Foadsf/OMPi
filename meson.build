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

# ---------------------------------
# Central meson.build file for OMPi
# ---------------------------------

# Must first run the version-producing script...
project('ompi', 'c',
	version: run_command(meson.current_source_dir() / 'gen-version', check: true).stdout().strip(),
	meson_version : '>=0.58.0',
	default_options : [
		run_command(meson.current_source_dir() / 'gen-defopt', 'optimization', check: true).stdout().strip(),
		run_command(meson.current_source_dir() / 'gen-defopt', 'warning_level', check: true).stdout().strip(),
		run_command(meson.current_source_dir() / 'gen-defopt', 'debug', check: true).stdout().strip()
	],
	license: 'GPLv2'
)

# Standard vars
pkg_name           = meson.project_name()
pkg_prefix         = get_option('prefix')
pkg_libdir         = get_option('libdir') / pkg_name   # relative to prefix
pkg_libdir_abspath = pkg_prefix / pkg_libdir           # full (absolute) path

fs = import('fs')               # We need this module to check for files
sysos = build_machine.system()  # Get OS and system compiler
cc = meson.get_compiler('c')
in_git_repo = fs.is_dir('.git')

# Flags for ompicc to always employ when compiling user programs
standard_cflags = [
	'-Wno-unused-function', '-Wno-unused-label',
	'-Wno-unused-result', '-Wno-unused-variable',
]

# Project-wide compilation options
if (cc.has_argument('-fno-strict-aliasing'))
	add_project_arguments('-fno-strict-aliasing', language: 'c')
	standard_cflags += [ '-O2', '-fno-strict-aliasing' ]
else
	add_project_arguments('-O1', language: 'c')
	standard_cflags += [ '-O1' ]
endif

# Flags to pass to ompicc when compiling user programs:
# this is a union of what the user configured when building ompi and
# the standard_cflags above.
userprog_cppflags = get_option('c_args')
userprog_cflags   = get_option('c_args')
userprog_ldflags  = get_option('c_link_args')

# Add any standard flags missing from userprog ones
foreach cflag : standard_cflags
	if (not userprog_cflags.contains(cflag) and cc.has_argument(cflag))
		userprog_cflags += [ cflag ]
	endif
endforeach

# stuff that will go to the configuration header file; we need to add
# them to a meson configuration data object which will later by output
# to the config.h file; everything is explicit since meson does not
# use config.h.in files.
confvals = configuration_data()

#-----
# Hard-coded config stuff
#-----

confvals.set_quoted('PKG_NAME', pkg_name)
confvals.set_quoted('PKG_VERSION', meson.project_version())
confvals.set_quoted('PKG_INSTALL_PREFIX', pkg_prefix)
confvals.set_quoted('PKG_BINDIR', get_option('bindir'))
confvals.set_quoted('PKG_BINDIR_ABSPATH', pkg_prefix / get_option('bindir'))
confvals.set_quoted('PKG_LIBDIR', pkg_libdir)
confvals.set_quoted('PKG_LIBDIR_ABSPATH', pkg_prefix / pkg_libdir)
confvals.set_quoted('PKG_INCLUDEDIR', get_option('includedir'))
confvals.set_quoted('PKG_INCLUDEDIR_ABSPATH', pkg_prefix / get_option('includedir'))

confvals.set_quoted('OmpiCcName', pkg_name + 'cc')

#-----
# Options: ORT host libs
#-----

# The default is pthreads but the sly user may have used -Dortlib=<empty>
ortlibs = get_option('ortlib')
if ortlibs == []
	ortlibs = [ 'pthreads' ]
endif
ortlibstring = ''
foreach eelib : ortlibs
	if (not fs.is_file('libort/ee_' + eelib + '/ee.h')) or  \
	   (not fs.is_file('libort/ee_' + eelib + '/ortconf.' + eelib))
		error('\n>> cannot find ee.h or ortconf.' + eelib + ' in libort/ee_' \
		      + eelib + '/\n>> (check the -Dortlib option)')
	endif
	ortlibstring += ' ' + eelib
endforeach
message('Building with', ortlibs, 'host libraries')
confvals.set_quoted('ORTLIBS_CONFIG', ortlibstring.strip(), description: 'The built host libraries')

# whether we will build the default eelib or not
defaultlib = get_option('defaultlib')

#-----
# Options: ORT device modules
#-----

# Here we have the option of finding all subdirs of devices/ through
# an external script; we choose to just list all modules... 
# Two special modules may also be present.
all_modules = [ 'cuda', 'opencl', 'vulkan' ]
if in_git_repo==true
	if fs.is_dir('devices/proc2')
		all_modules += [ 'proc2' ]
		proc2_have_support = true
		proc2_req_ldflags = ['-rdynamic']
	endif
	if fs.is_dir('devices/proc2l')
		all_modules += [ 'proc2l' ]
		proc2l_have_support = true
		proc2l_req_ldflags = ['-rdynamic']
	endif
endif
# new-module.sh:allmodules

# The following code snippets check the support status of all modules. 
# If a module is supported, the snippet should set <module>_have_support 
# to true. The required user program linker flags (LDFLAGS) for the modules to 
# function properly, should be listed in <module>_req_ldflags, comma-separated.
# All *_have_support and *_req_ldflags variables are automatically processed in
# the next step.

# CUDA support
cuda_have_support = false
if cc.has_function('cuInit', args: '-lcuda')
	confvals.set('HAVE_CUDA', 1, description : 'CUDA support provided')
	cuda_have_support = true
	cuda_req_ldflags = ['-rdynamic']
endif

# OpenCL support 
opencl_have_support = false
if cc.has_function('clGetPlatformIDs', args: '-lOpenCL')
	confvals.set('HAVE_OPENCL', 1, description : 'OpenCL support provided')
	opencl_have_support = true
	opencl_req_ldflags = ['-rdynamic']
endif

# Vulkan support
vulkan_have_support = false
if cc.has_function('vkCreateInstance', args: '-lvulkan')
	confvals.set('HAVE_VULKAN', 1, description : 'Vulkan support provided')
	vulkan_have_support = true
	vulkan_req_ldflags = ['-rdynamic']
endif
# new-module.sh:modulesupport

# Now check which modules the user selected and which ones can actually be supported
modules_to_check = get_option('modules')
if modules_to_check.length() == 1 and modules_to_check[0] == 'tryall'
	modules_to_check = all_modules
endif
modulestring = ''
modules = []
foreach m : modules_to_check
	# Check <module>_have_support variable, e.g. cuda_have_support
	supported = get_variable(m + '_have_support', false)

	# Get linker flags required by the module
	ldflags = get_variable(m + '_req_ldflags', [])

	if (not supported)
		continue
	endif

	modulestring += ' ' + m
	modules += [ m ]

	foreach l : ldflags
		if (not userprog_ldflags.contains(l))
			userprog_ldflags += [ l ]
		endif
	endforeach
endforeach

if (modules != [])
	message('Building with', modules, 'device modules')
endif
confvals.set_quoted('MODULES_CONFIG', modulestring.strip(), description: 'The built device modules')

#-----
# Options: cluster stuff (remote offloading, etc)
#-----

# MPI support; this may be forced to TRUE depending on the other options
mpi_have_support = false
if get_option('mpi')==true
	confvals.set('MPI_ENABLED', 1, description: 'Enable MPI support')
	mpi_have_support = true
endif

# Enable kernel bundling by default if not @ git repo
if (get_option('kernel-bundling')=='true') or \
   (get_option('kernel-bundling')=='auto' and (not in_git_repo))
	confvals.set('ENABLE_KERNEL_BUNDLING', 1, description: 'Enable kernel bundling')
	message('Enabling kernel file bundling')
endif

# LTO/NoLTO options
lto_opt = ''
no_lto_opt = ''
if cc.has_argument('-fno-lto')
	no_lto_opt = '-fno-lto'
endif

enableremoteoffloading = get_option('remote-offloading')
if enableremoteoffloading
	confvals.set('OMPI_REMOTE_OFFLOADING', 1, description: 'Enable remote OpenMP offloading')

	roffoptions = get_option('roff-options')
	if roffoptions.length() == 1 and roffoptions[0] == 'noopts'
		roffoptions = []
	endif

	# Available options:
	#   -use-static-mpi-procs
	#   -ignore-snapshot
	#   -num-node-workers[=auto | max | positive-integer ]
	#   -num-worker-threads[=auto | max | positive-integer ]

	confvals.set('ROFF_NUM_NODE_WORKER_PROCS', 1, description: 'Number of worker processes to use per node')
	confvals.set('ROFF_NUM_WORKER_THREADS', 1, description: 'Number of threads to use per worker')
	roff_multiple_workers = false
	roff_multiple_threads = false
	foreach option : roffoptions
		if option.contains('=')
			optval = option.split('=')
			opt = optval[0]
			val = optval[1]
			if opt == '-num-node-workers'
				setval = 1
				if val == '0'
					error('roffopts: -num-node-workers can be either \'auto\', \'max\', or a positive integer')
				endif
				if val != 'auto' and val != '1'
					confvals.set('ROFF_MULTIPLE_WORKERS', 1, description: 'Use multiple workers per node')
					roff_multiple_workers = true
					if val == 'max'
						setval = -1
					else
						setval = val
					endif 
				endif
				confvals.set('ROFF_NUM_NODE_WORKER_PROCS', setval, description: 'Number of worker processes to use per node')
			elif opt == '-num-worker-threads'
				setval = 1
				if val == '0'
					error('roffopts: -num-worker-threads can be either \'auto\', \'max\', or a positive integer')
				endif
				if val != 'auto' and val != '1'
					confvals.set('ROFF_WORKER_MULTITHREADING', 1, description: 'Enable multithreaded workers')
					roff_multiple_threads = true
					if val == 'max'
						setval = -1
					else
						setval = val
					endif 
				endif
				confvals.set('ROFF_NUM_WORKER_THREADS', setval, description: 'Number of threads to use per worker')
			else
				error('Unknown remote offloading option:', opt)
			endif
		else
			if option == '-use-static-mpi-procs'
				confvals.set10('ROFF_USE_STATIC_MPI_PROCS', 1, description: 'Avoid MPI dynamic process creation in remote offloading')
			elif option == '-ignore-snapshot'
				confvals.set10('ROFF_IGNORE_CONFIGURATION_SNAPSHOT', 1, description: 'Force use of the homedir configuration file')
			else
				error('Unknown remote offloading option:', option)
			endif
		endif
	endforeach

	if roff_multiple_threads and roff_multiple_workers
		error('Remote offloading options \'-num-node-workers\' and \'-num-worker-threads\' cannot be combined')
	endif

	if roffoptions != []
		message('Building with', roffoptions, 'remote offloading options')
	endif

	# If the configuration is performed by a worker, write configured modules to a text file
	workeraddr = get_option('roff-worker-address')
	if workeraddr != ''
		run_command('utilities/gen-modulefile', workeraddr, modulestring, check: false)
	endif

	# Create sample configuration file for remote offloading
	# TODO: make it work for other shells/OSs
	run_command('utilities/remote_offload_create_config.sh', check : false)

	# Whether we will build the default communication library or not
	defaultcommlib = get_option('defaultcommlib')

	# MPI-specific
	comm_mpi_req_cflags = ['-Wno-lto-type-mismatch']
	comm_mpi_req_ldflags = ['-rdynamic']

	commlibs = get_option('commlib')
	if commlibs == []
		commlibs = [ 'mpi' ] # Default
	endif
	commlibstring = ''
	foreach cl : commlibs
		if (not fs.is_file('libort/remote/comm_' + cl + '/comm.h')) or  \
		   (not fs.is_file('libort/remote/comm_' + cl + '/commconf.' + cl))
			error('\n>> cannot find comm.h or commconf.' + cl + ' in libort/remote/comm_' \
			      + cl + '/\n>> (check the -Dcommlib option)')
		endif
		if (cl == 'mpi')
			mpi_have_support = true
			if cc.has_argument('-flto=auto')
				lto_opt = '-flto=auto'
			endif

			foreach _c : comm_mpi_req_cflags
				if (not userprog_cflags.contains(_c))
					userprog_cflags += [ _c ]
				endif
			endforeach

			foreach _l : comm_mpi_req_ldflags
				if (not userprog_cflags.contains(_l))
					userprog_cflags += [ _l ]
				endif
			endforeach
		endif
		commlibstring += ' ' + cl
	endforeach
	message('Building with', commlibs, 'remote offloading communication libraries')
	confvals.set_quoted('COMMLIBS_CONFIG', commlibstring.strip(), description: 'The built communication libraries')
endif   # enableremoteoffloading

if mpi_have_support==true
	dependency('mpi', language: 'c')
endif

#-----
# Options: other options
#-----

# called with meson ... -Doption=value

# OMPi extensions
if get_option('ext')==true
	# The description actually has no effect, unless some day we switch to
	# a more recent meson version and ditch the config.h.in file...
	confvals.set('OMPI_OMP_EXT', 1, description: 'Allow OMPi extensions')
endif

# Portable build
portable_build = get_option('portable')
if portable_build
	confvals.set('PORTABLE_BUILD', 1, description: 'Portable build of OMPi')
endif

# Static build
static_build = get_option('static')
if static_build
	confvals.set('STATIC_BUILD', 1, description: 'Static build of OMPi')
endif


# CUDA compilation style
if get_option('cuda-jit') == true
	confvals.set('CUDA_KERNEL_EXTENSION', '"ptx"', description: 'CUDA kernel extension')
	confvals.set('CUDA_JIT_COMPILATION', 1, description: 'Enable CUDA JIT compilation')
else
	confvals.set('CUDA_KERNEL_EXTENSION', '"fatbin"', description: 'CUDA kernel extension')
endif

#-----
# System OS and Compiler
#-----

message('Host OS type:', sysos)
confvals.set('__SYSOS_' + sysos, 1, description: 'The host OS type')

syscompiler = mpi_have_support == true ? 'mpicc' : cc.get_id()
message('Host compiler:', syscompiler)

confvals.set('__SYSCOMPILER_' + syscompiler, 1, description: 'The host compiler')
# a) Need to check for MPI support and change to __SYSCOMPILER_mpicc
# b) Need to ditch __SYSCOMPILER_cygwin for _gcc
# c) Maybe change __SYSCOMPILER_ to __SYSCC_

pthreads_dep = dependency('threads', required: true)

# Check for header files
check_headers = [
	'dlfcn.h',
	'inttypes.h',
	'memory.h',
	'stdbool.h',
	'stdint.h',
	'stdlib.h',
	'strings.h',
	'string.h',
	'sys/stat.h',
	'sys/types.h',
	'unistd.h',
]
foreach h : check_headers
	if cc.has_header(h)
		confvals.set('HAVE_' + h.underscorify().to_upper(), 1)
	endif
endforeach

# Checks for types
check_types = [
	['_Bool',                  '#include<stdio.h>',     'HAVE__BOOL'],
	['long long int',          '#include<stdio.h>',     'HAVE_LONG_LONG_INT'],
	['unsigned long long int', '#include<stdio.h>',     'HAVE_UNSIGNED_LONG_LONG_INT'],
	['size_t', '#include<stdio.h>\n#include<stdint.h>', 'HAVE_SIZE_T'],
	['uintptr_t',              '#include<stdint.h>',    'HAVE_UINTPTR_T'],
	['struct timespec',        '#include<time.h>',      'HAVE_TIMESPEC'],
]
foreach t : check_types
	if cc.has_type(t.get(0), prefix : t.get(1))
		confvals.set(t.get(2), 1)
	endif
endforeach

# Define some type sizes
confvals.set('SIZEOF_CHAR_P', cc.sizeof('char*'))
confvals.set('SIZEOF_INT', cc.sizeof('int'))
confvals.set('SIZEOF_LONG', cc.sizeof('long'))

# Checks for functions (config macro/funcname/includes/dependencies)
# TODO: In some systems sched_yield and clock_XXX may require -lrt to work
check_functions = [
	['strncasecmp',          '#include<strings.h>',    [], 'HAVE_STRNCASECMP'],
	['__builtin_ia32_pause', '',                       [], 'HAVE_IA32_PAUSE'],
	['posix_memalign',       '#include<stdlib.h>',     [], 'HAVE_POSIX_MEMALIGN'],
	['realpath',             '#include<stdlib.h>',     [], 'HAVE_REALPATH'],
	['readlink',             '#include<unistd.h>',     [], 'HAVE_READLINK'],
	['gettid',               '#include <sys/types.h>', [], 'HAVE_GETTID'],
	['sched_yield',          '#include<sched.h>',      [], 'HAVE_SCHED_YIELD'],
	['clock_gettime',        '#include<time.h>',       [], 'HAVE_CLOCK_GETTIME'],
	['pthread_getaffinity_np', '#define _GNU_SOURCE\n#include<pthread.h>', [pthreads_dep], 'HAVE_PTHREAD_AFFINITY'],
	['pthread_setconcurrency', '#define _GNU_SOURCE\n#include<pthread.h>', [pthreads_dep], 'HAVE_PTHREAD_SETCONCURRENCY'],
]
foreach f : check_functions
	if cc.has_function(f.get(0), prefix : f.get(1), dependencies: f.get(2))
		confvals.set(f.get(3), 1)
	endif
endforeach

# check for syscall access to gettid
if cc.compiles('''#define _GNU_SOURCE
               #include <unistd.h>
               #include <sys/syscall.h>
               main() { return syscall(SYS_gettid); }''',
               name: 'gettid syscall')
	confvals.set('HAVE_GETTID_SYSCALL', 1)
endif

# check for hwloc
libhwloc_dep = cc.find_library('hwloc', required: false)
if libhwloc_dep.found() and cc.has_function('hwloc_topology_init', dependencies: libhwloc_dep, 
                                            prefix: '#include <hwloc.h>')
	confvals.set('HAVE_HWLOC', 1)
	userprog_ldflags += ['-lhwloc']
endif

# check for thread local storage
if cc.links('int __thread x; int main() {return ++x;}')
	confvals.set('TLS_KEYWORD', '__thread', description : 'Thread-local storage specifier')
	message('TLS present')
endif


# trick to make it work in meson < 0.62.0
libdl_dep = cc.find_library('dl', required: false)
libdl = cc.has_function('dlopen', dependencies: libdl_dep, prefix: '#include <dlfcn.h>')
if libdl
	confvals.set('HAVE_DLOPEN', 1)
	userprog_ldflags += ['-ldl']
endif

# Check for legacy atomic intrisics; we also need to define the functions as 
# macros so we do it seperately from the others above
if cc.links('int main() {int i,j; j=__sync_bool_compare_and_swap(&i,0,1); return i;}')
 confvals.set('HAVE_ATOMIC_CAS', 1, description : 'Atomic boolean compare & swap')
 message('legacy atomic boolean compare&swap present')
endif
if cc.links('int main() {int i=0; i=__sync_fetch_and_add(&i,1); return i;}')
 confvals.set('HAVE_ATOMIC_FAA', 1, description : 'Atomic fetch & add')
 message('legacy atomic fetch&add present')
endif
if cc.links('int main() {int i=0; i=__sync_fetch_and_and(&i,1); return i;}')
 confvals.set('HAVE_ATOMIC_FABAND', 1, description : 'Atomic fetch & bitwise and')
 confvals.set('_faband', '__sync_fetch_and_and', description : 'FABAND function')
 message('legacy atomic fetch&band present')
endif
if cc.links('int main() {int i=0; i=__sync_fetch_and_or(&i,1); return i;}')
 confvals.set('HAVE_ATOMIC_FABOR', 1, description : 'Atomic fetch & bitwise or')
 confvals.set('_fabor', '__sync_fetch_and_or', description : 'FABOR function')
 message('legacy atomic fetch&bor present')
endif
if cc.links('int main() {int i=0; i=__sync_fetch_and_xor(&i,1); return i;}')
 confvals.set('HAVE_ATOMIC_FAXOR', 1, description : 'Atomic fetch & bitwise xor')
 confvals.set('_faxor', '__sync_fetch_and_xor', description : 'FAXOR function')
 message('legacy atomic fetch&xor present')
endif
if cc.links('int main() {__sync_synchronize(); return 0;}')
 confvals.set('HAVE_MEMBAR', 1, description : 'Memory barrier')
 confvals.set('_mb', '__sync_synchronize', description : 'membar function')
 message('legacy __sync_synchronize membar present')
endif

# new atomics
if cc.links('int main() {__atomic_thread_fence(__ATOMIC_SEQ_CST); return 0;}')
 confvals.set('HAVE_NEW_ATOMICS', 1, description : '__atomic_XXX() built-ins')
 message('modern atomics present')
endif

# other stuff that we have to deal with...
other_stuff = [
	['LT_OBJDIR'],
	['VERSION'],
#   ['__SYSCOMPILER_cygwin'],
#   ['__SYSCOMPILER_mipspro'],
#   ['__SYSCOMPILER_mpicc'],
#   ['__SYSCOMPILER_sun'],
	['inline'],
]

# Convert flag arrays to strings
userprog_cppflags = ' '.join(userprog_cppflags)
userprog_cflags = ' '.join(userprog_cflags)
userprog_ldflags = ' '.join(userprog_ldflags)

# This script is executed after the distribution source has been generated but 
# before it is archived.
update_dist = find_program('utilities/update-dist.sh', required: false)
if update_dist.found()
	meson.add_dist_script(update_dist)
endif

#-----
# Configuration file + subdirectories
#-----

# Output the configuration file.
# Well, we shouldn't need the input file, BUT meson version < 1.3
# puts a "#pragma once" include guard when there is no input file,
# which is unacceptable; v1.3 gives better control but is too recent.
# The output file will next be moved back to the source tree when
# descenting to the common subir.
configure_file(output : 'config.h-tmp',
               input: 'common/config.h.in',
               configuration : confvals,
               #macro_name : '__CONFIG_H__',  # meson >= 1.3
               install: false)

subdir('common')
subdir('compiler')
subdir('libort')
subdir('devices')
subdir('ompicc')
subdir('utilities')
