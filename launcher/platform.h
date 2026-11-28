/* Console-specific parts of the launcher.
 *
 * The Go program and the loader are the same on both consoles; only the SDK
 * headers, the way privileges are raised and the signal-frame layout differ.
 * Build with -DPLATFORM_PS4 for a PS4 payload, without it for a PS5 payload. */

#pragma once

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#if defined(PLATFORM_PS4)
#include <ps4/kernel.h>

#define PLATFORM_NAME "PS4"
#define PLATFORM_ENV "PS4=1"

/* The tested PS4 firmware has the same 0x30-byte gap before uc_mcontext that
 * the PS5 kernel has. The SDK's C headers do not describe the kernel-built
 * signal frame. */
#define PLATFORM_UCONTEXT_OFFSET 0x30

/* Implemented by the SDK's crt, but not declared in the public header. */
int kernel_mprotect(int pid, unsigned long addr, unsigned long len, int prot);
#else
#include <ps5/kernel.h>

#define PLATFORM_NAME "PS5"
#define PLATFORM_ENV "PS5=1"

/* The PS5 kernel has 0x30 extra bytes before uc_mcontext. */
#define PLATFORM_UCONTEXT_OFFSET 0x30
#endif

/* Run as root outside the sandbox, with the capabilities the loader gives a
 * payload. On PS5 this mirrors what the launcher has always done; on PS4 it
 * mirrors ps4-payload-dev/elfldr, so the payload also works when it was
 * started by a loader that did not raise privileges itself. */
void platform_raise_privileges(pid_t pid);

/* Set the name payload managers show, where the firmware supports it. */
void platform_set_process_name(const char *name);

/* The console's page size. Both Sony kernels use 16 KiB, but ask the kernel
 * instead of trusting a constant. */
size_t platform_page_size(void);

/* Make a range executable. Returns 0 on success, -1 when neither the normal
 * mprotect path nor the firmware-specific one works. */
int platform_make_executable(void *addr, size_t len);
