/* PS5-specific launcher support. */

#include <errno.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

#include <sys/mman.h>

#include "platform.h"
#include "report.h"

int sceKernelSetProcessName(const char *name);

void
platform_raise_privileges(pid_t pid) {
  intptr_t rootvnode;

  /* Run as root outside the sandbox so /data and the network are reachable. */
  if ((rootvnode = kernel_get_root_vnode())) {
    kernel_set_proc_rootdir(pid, rootvnode);
    kernel_set_proc_jaildir(pid, 0);
  }
  kernel_set_ucred_uid(pid, 0);
  kernel_set_ucred_ruid(pid, 0);
  kernel_set_ucred_svuid(pid, 0);
  kernel_set_ucred_rgid(pid, 0);
  kernel_set_ucred_svgid(pid, 0);
}

void
platform_set_process_name(const char *name) {
  sceKernelSetProcessName(name);
}

size_t
platform_page_size(void) {
  /* The PS5 kernel has always used 16 KiB pages, and every PS5 payload that
   * has run confirms it. Do not replace it with a libc answer without a
   * console test: the loader rounds every segment and sets AT_PAGESZ from
   * it. */
  return 0x4000;
}

int
platform_make_executable(void *addr, size_t len) {
  uintptr_t start = (uintptr_t)addr;

  /* kernel_mprotect rewrites the protection of the whole kernel map entry
   * that contains the address, so first let a regular mprotect split the
   * text range off into an entry of its own. */
  if (mprotect((void *)start, len, PROT_READ)) {
    report_log("launcher: mprotect(R): %s", strerror(errno));
    return -1;
  }
  if (kernel_mprotect(-1, start, len, PROT_READ | PROT_EXEC)) {
    report_log("launcher: kernel_mprotect(RX) failed");
    return -1;
  }
  return 0;
}
