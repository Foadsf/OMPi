# Unofficial OMPi fork: fixes for Vulkan kernels

[OMPi](https://paragroup.cse.uoi.gr/wpsite/software/ompi/) is an OpenMP C compiler by the Parallel Processing Group of the University of Ioannina.
It is not Open MPI. **This is not their repository.** It is the 3.5.2 release plus two small fixes, which were written by an AI (Claude) and tested on one or two laptops.

## What is different (branch `vulkan-fixes`)

In OMPi 3.5.2, any C cast in a `target` region stops the kernel from compiling for Vulkan:

```c
#pragma omp target teams distribute parallel for map(from: a[0:N])
for (i = 0; i < N; i++)
    a[i] = (float) i * 0.5f;
```

GLSL, the language OMPi generates for Vulkan, only knows `float(i)`. The commit *Print casts the GLSL way for Vulkan* changes that in
`compiler/ast/ast_print.c`. The output for other targets stays the same.

**Tested** in December 2026: casts to `float`, `double`, `int`, `unsigned`, `unsigned char` and `long` on an Intel Iris Pro 5200, `float` casts on an AMD
Radeon R9 M370X. **Not tested:** casts to pointers or `void`, other GPUs. **Still not working:** `uint32_t` and similar names in Vulkan kernels.

The second fix, *Make room for both push constants*, is in `devices/vulkan/hostpart/vkgpu.c`. OMPi passes two integers to each kernel but told
Vulkan about only one, which the Vulkan rules forbid. Tested on an Intel HD 4400, where kernels gave the right results before and after.

## Build

You need meson, ninja, flex, bison, a C compiler, the Vulkan headers and loader, and glslang.

```
meson setup build --prefix=$HOME/.local/opt/ompi --libdir=lib -Dmodules=vulkan
ninja -C build install
$HOME/.local/opt/ompi/bin/ompicc --devs=vulkan program.c -o program
```

## About the branches

`master` is the authors' own GitHub repository, which stops at version 2.5.0 (2021). `vulkan-fixes` adds the files of their 3.5.2 release archive
as one commit, then the fix. The licence is OMPi's: GPL version 2 or later, see [COPYING](../COPYING). This fork isn't kept up to date automatically.
