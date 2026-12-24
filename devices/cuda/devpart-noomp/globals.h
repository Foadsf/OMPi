/*
  OMPi OpenMP Compiler
  == Copyright since 2001 the OMPi Team
  == Dept. of Computer Science & Engineering, University of Ioannina

  This file is part of OMPi.

  OMPi is free software; you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation; either version 2 of the License, or
  (at your option) any later version.

  OMPi is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with OMPi; if not, write to the Free Software
  Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA.
*/

#ifndef __GLOBALS_H__
#define __GLOBALS_H__

#include <device_launch_parameters.h>
extern int printf(const char *format, ...);

#define MAX_ACTIVE_LEVELS 1

#define TIMES2(c) c, c
#define TIMES3(c) c, c, c

#define __NTHR          (blockDim.x * blockDim.y * blockDim.z)
#define __THRID         (threadIdx.x + (threadIdx.y * blockDim.x))
#define __BLOCKID       (blockIdx.x + blockIdx.y * gridDim.x)
#define __NBLOCKS       (gridDim.x * gridDim.y * gridDim.z)
#define __WARPID        ((__THRID) / warpSize)
#define __NWARPS        (ceilf((__NTHR) / warpSize))
#define __LASTWARP      ((__NTHR - 1) / warpSize)
#define __ISLASTWARP    ((__THRID / warpSize) >= __LASTWARP)
#define __ISWARPMASTER  (((__THRID) % warpSize) == 0)
#define __ISBLOCKMASTER ((__ISWARPMASTER) && (__ISLASTWARP))
#define __ISWORKER      (!(__ISLASTWARP))
#define __ACTIVEWARPS   (ceilf(dev_get_parallel_active_threads() / warpSize))

/* CUDA initialization-related macros */
#define INIT_MASTERWORKER 0
#define INIT_COMBINED     1

typedef struct 
{
	int max_teams;
	int max_threads;
	int nthr;
	int thread_limit;
	int nprocs;
	int device_num;
} cuda_thrinfo_t;

extern __constant__ cuda_thrinfo_t thrinfo;

extern __device__ int  omp_get_thread_num(void);
extern __device__ int  omp_get_num_threads(void);
extern __device__ int  omp_get_max_active_levels(void);
extern __device__ void omp_set_num_threads(int num_threads);
extern __device__ int  omp_is_initial_device(void);
extern __device__ int  omp_get_num_teams(void);
extern __device__ int  omp_get_team_num(void);
extern __device__ int  omp_get_max_threads(void);
extern __device__ int  omp_get_max_teams(void);
extern __device__ int  omp_get_thread_limit(void);
extern __device__ int  omp_get_level(void);
extern __device__ int  omp_get_active_level(void);
extern __device__ int  omp_get_num_procs(void);
extern __device__ int  omp_get_dynamic(void);
extern __device__ int  omp_get_nested(void);
extern __device__ int  omp_in_parallel(void);

#endif
