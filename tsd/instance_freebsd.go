//go:build freebsd

package main

import (
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"os"
	"syscall"
	"time"
	"unsafe"
)

// Only one daemon may run: two would share one Tailscale identity and fight
// over it. A new instance first asks the old one to stop through its status
// page, but that page can be unreachable, so the daemon also records its
// process id and a new instance stops whatever process holds it.
//
// Process ids start over after a reboot, and a stale file could then name an
// unrelated process. The file therefore also holds the process's kernel start
// time, and the pid is only trusted when that still matches.

// processStart returns the kernel's start time for pid. On PS4 the
// KERN_PROC_PID record is a 1096-byte FreeBSD 9 kinfo_proc; these are the
// verified offsets of ki_pid and ki_start. It works for PID 1 (the PS4 boot
// process) and for our own payload, and it distinguishes a reboot and PID
// reuse without kern.boottime.
func processStart(pid int) (sec, usec int64, ok bool) {
	mib := [4]int32{1 /* CTL_KERN */, 14 /* KERN_PROC */, 1 /* KERN_PROC_PID */, int32(pid)}
	var buf [1200]byte
	n := uintptr(len(buf))
	_, _, errno := syscall.Syscall6(syscall.SYS___SYSCTL,
		uintptr(unsafe.Pointer(&mib[0])), 4,
		uintptr(unsafe.Pointer(&buf[0])), uintptr(unsafe.Pointer(&n)), 0, 0)
	if errno != 0 || n < 0x160 {
		return 0, 0, false
	}
	if binary.LittleEndian.Uint32(buf[0x48:0x4c]) != uint32(pid) {
		return 0, 0, false
	}
	sec = int64(binary.LittleEndian.Uint64(buf[0x150:0x158]))
	usec = int64(binary.LittleEndian.Uint64(buf[0x158:0x160]))
	if sec == 0 && usec == 0 {
		return 0, 0, false
	}
	return sec, usec, true
}

// bootID identifies the current boot, or is empty if the kernel will not say.
// Old pid files (PS5 builds before this change) contain the raw kern.boottime
// bytes; new pid files use processStart instead. PID 1's start time is a
// usable boot identifier on firmware where kern.boottime is missing.
func bootID() string {
	raw, err := syscall.Sysctl("kern.boottime")
	if err == nil && raw != "" {
		return hex.EncodeToString([]byte(raw))
	}
	if sec, usec, ok := processStart(1); ok {
		return fmt.Sprintf("%d.%06d", sec, usec)
	}
	return ""
}

// stopRecordedInstance stops the daemon named in the pid file, if it is
// still running. It reports the pid it stopped, or 0.
//
// New records are "pid sec usec", where sec/usec is the process's kernel
// start time. The start time is checked whether the pid still belongs to the
// daemon, which protects both against a reboot and against pid reuse inside
// one boot. The old two-field "pid bootid" format is still accepted.
func stopRecordedInstance(pidFile string) int {
	b, err := os.ReadFile(pidFile)
	if err != nil {
		return 0
	}
	rec, ok := parseInstanceRecord(b)
	if !ok || rec.PID <= 1 || rec.PID == os.Getpid() {
		return 0
	}
	if rec.Legacy {
		boot := bootID()
		if boot == "" || rec.BootID != boot {
			return 0
		}
	} else {
		startSec, startUsec, ok := processStart(rec.PID)
		if !ok || rec.Sec != startSec || rec.Usec != startUsec {
			return 0 // pid was reused or the console rebooted
		}
	}
	pid := rec.PID
	// A zombie still answers signal 0. The payload loader reaps its children,
	// so this is only a safety check; if a zombie is left behind, the SIGTERM
	// and SIGKILL below are harmless and the loop just waits out its timeout.
	if syscall.Kill(pid, 0) != nil {
		return 0 // already gone
	}

	syscall.Kill(pid, syscall.SIGTERM)
	for i := 0; i < 40; i++ {
		time.Sleep(250 * time.Millisecond)
		if syscall.Kill(pid, 0) != nil {
			return pid
		}
	}
	syscall.Kill(pid, syscall.SIGKILL)
	time.Sleep(500 * time.Millisecond)
	if syscall.Kill(pid, 0) == nil {
		return 0 // still alive; do not claim it stopped
	}
	return pid
}

// recordInstance writes this process to the pid file.
func recordInstance(pidFile string) error {
	if sec, usec, ok := processStart(os.Getpid()); ok {
		return os.WriteFile(pidFile, []byte(fmt.Sprintf("%d %d %d\n", os.Getpid(), sec, usec)), 0o644)
	}
	boot := bootID()
	if boot == "" {
		// Without a process start or boot id the pid could not be trusted
		// later; the status-page stop path still works.
		os.Remove(pidFile)
		return fmt.Errorf("process start time and kern.boottime are not available")
	}
	return os.WriteFile(pidFile, []byte(fmt.Sprintf("%d %s\n", os.Getpid(), boot)), 0o644)
}
