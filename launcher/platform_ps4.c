/* PS4-specific launcher support.
 *
 * The SDK's elfldr already raises privileges for a payload it starts, but a
 * payload can also be started by another loader. Do what elfldr does, so the
 * daemon has /data and the network either way. */

#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

#include <sys/mman.h>

#include "platform.h"
#include "report.h"

void
platform_raise_privileges(pid_t pid) {
  unsigned char caps[16];

  if (KERNEL_ADDRESS_ROOTVNODE) {
    kernel_set_proc_rootdir(pid, KERNEL_ADDRESS_ROOTVNODE);
    kernel_set_proc_jaildir(pid, KERNEL_ADDRESS_ROOTVNODE);
  }
  if (KERNEL_ADDRESS_PRISON0) {
    kernel_set_ucred_prison(pid, KERNEL_ADDRESS_PRISON0);
  }

  kernel_set_ucred_uid(pid, 0);
  kernel_set_ucred_ruid(pid, 0);
  kernel_set_ucred_svuid(pid, 0);
  kernel_set_ucred_rgid(pid, 0);
  kernel_set_ucred_svgid(pid, 0);

  if (!kernel_get_ucred_caps(pid, caps)) {
    caps[5] = 0x1c;
    caps[7] = 0x40;
    caps[15] |= 0x40; /* jitshm: executable mappings */
    kernel_set_ucred_caps(pid, caps);
  }

  /* The authid of a system process. Same value elfldr uses. */
  kernel_set_ucred_authid(pid, 0x3801000000000013ULL);
}

void
platform_set_process_name(const char *name) {
  /* PS4's libkernel has no sceKernelSetProcessName; elfldr already names the
   * process "Payload". Nothing to do. */
  (void)name;
}

size_t
platform_page_size(void) {
  long size = sysconf(_SC_PAGESIZE);

  return size > 0 ? (size_t)size : 0x4000;
}

int
platform_make_executable(void *addr, size_t len) {
  unsigned long start = (unsigned long)addr;

  /* The normal path first. It works on a process that already has the jitshm
   * capability, which elfldr gives every payload. */
  if (!mprotect(addr, len, PROT_READ | PROT_EXEC)) {
    return 0;
  }

  /* On firmware where the SDK knows the vmspace layout, this changes the
   * protection through the kernel. Elsewhere it returns ENOSYS, which is why
   * there is a fallback below. */
  if (!mprotect(addr, len, PROT_READ) &&
      !kernel_mprotect(-1, start, len, PROT_READ | PROT_EXEC)) {
    return 0;
  }

  /* Last resort: leave the image writable as well as executable. The console
   * already maps payload text RWX, so this is not a new privilege, only a
   * weaker W^X split for this process. */
  if (!mprotect(addr, len, PROT_READ | PROT_WRITE | PROT_EXEC)) {
    report_log("launcher: text is writable and executable; mprotect(RX) was refused");
    return 0;
  }

  report_log("launcher: could not make the Go program executable: %s", strerror(errno));
  return -1;
}
