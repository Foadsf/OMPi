# Unofficial OMPi fork: fixes for GPUs without CUDA

[OMPi](https://paragroup.cse.uoi.gr/wpsite/software/ompi/) is an OpenMP C compiler by the Parallel Processing Group of the University of Ioannina.
It is not Open MPI. **This is not their repository.** It is the 3.5.2 release plus six fixes, which were written by an AI (Claude) and tested on three laptops.

## What is different (branch `vulkan-fixes`)

| Fix | Target | What went wrong in 3.5.2 |
|---|---|---|
| *Print casts the GLSL way for Vulkan* | Vulkan | Any C cast in a `target` region stopped the kernel from compiling. |
| *Resolve typedef names and convert called functions for Vulkan* | Vulkan | `uint32_t`, `size_t` and your own typedef names didn't compile, nor did any `static` function called from a kernel. `const` with a typedef name became `int`. |
| *Keep the declaration of functions that return a typedef type* | all | The compiler crashed on a device function such as `uint32_t f(int x)`. |
| *Make room for longer kernel function names* | OpenCL, Vulkan | The compiler crashed on a file with more than ten `target` regions. |
| *Do not write a size_t into an int* | OpenCL | `target parallel` without `num_threads` overwrote the stack and crashed the program. |
| *Make room for both push constants* | Vulkan | Each kernel gets two integers, but Vulkan was told about only one, which its rules forbid. No visible effect on the GPU tested. |

## Tested in December 2026

* **Intel UHD Graphics 620, OpenCL (Intel driver 23.43) and Vulkan (Mesa 25.2.8):** 20 integer and floating-point types and typedef names, each used directly, in a called function and as `const`: 120 of 120 correct, 71 of 120 with only the first fix.
* **Intel Iris Pro 5200, Vulkan (Mesa 25.2.8):** a small test of casts, `uint32_t`, `const` and a called function with all six fixes.
* **AMD Radeon R9 M370X, Vulkan:** the first fix only.
* **Intel HD 4400, Vulkan (Mesa 25.2.8):** the push constant fix, and a small test of casts and `uint32_t` with all six.

OpenMP features on the UHD 620, results compared with the same sums done without OpenMP:

| | OpenCL | Vulkan |
|---|---|---|
| `teams distribute parallel for`, `collapse`, `atomic`, `target data` | correct | correct |
| `target parallel for` with `schedule(dynamic)` or `schedule(guided)` | correct | doesn't compile |
| `critical` | correct | compiler crashes |
| `reduction` on `target teams distribute parallel for` | kernel doesn't compile, runs on the CPU instead | doesn't compile |
| `reduction` on `target parallel for` | **wrong result, no error** | compiler crashes |
| `parallel for` inside `target teams distribute` | doesn't compile | doesn't compile |

The reductions were tested with three variables at once (integer and `double` sums, `unsigned` minimum); single ones were not tried.

**Other limits:** kernels with `long long` run on the CPU instead with OpenCL (use `long`). With Vulkan, global arrays must be mapped through a pointer, and pointers as function
arguments don't work. **Not tested:** casts to pointers or `void`, CUDA, other GPUs.

## Build

You need meson, ninja, flex, bison, a C compiler, and the Vulkan headers and loader with glslang, or the OpenCL headers and loader.

```
meson setup build --prefix=$HOME/.local/opt/ompi --libdir=lib -Dmodules=vulkan,opencl
ninja -C build install
$HOME/.local/opt/ompi/bin/ompicc --devs=opencl program.c -o program   # or --devs=vulkan
```

## About the branches

`master` is the authors' own GitHub repository, which stops at version 2.5.0 (2021). `vulkan-fixes` adds the files of their 3.5.2 release archive
as one commit, then the fixes. The licence is OMPi's: GPL version 2 or later, see [COPYING](../COPYING). This fork isn't kept up to date automatically.
