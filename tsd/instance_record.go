package main

import (
	"strconv"
	"strings"
)

// instanceRecord is a parsed tailscale.pid file.
//
// Current records are "pid sec usec", where sec and usec are the process's
// kernel start time. Records written before the start-time check are
// "pid bootid": the old builds stored a hex boot time, and the later fallback
// stored "<sec>.<usec>" for PID 1's start time.
type instanceRecord struct {
	PID    int
	Sec    int64
	Usec   int64
	BootID string
	Legacy bool
}

// parseInstanceRecord parses a pid file. It validates the shape only; whether
// the pid is safe to signal is decided by stopRecordedInstance.
func parseInstanceRecord(b []byte) (instanceRecord, bool) {
	fields := strings.Fields(string(b))
	switch len(fields) {
	case 3:
		pid, err := strconv.Atoi(fields[0])
		if err != nil || pid <= 0 {
			return instanceRecord{}, false
		}
		sec, err := strconv.ParseInt(fields[1], 10, 64)
		if err != nil || sec < 0 {
			return instanceRecord{}, false
		}
		usec, err := strconv.ParseInt(fields[2], 10, 64)
		if err != nil || usec < 0 || usec > 999999 {
			return instanceRecord{}, false
		}
		if sec == 0 && usec == 0 {
			return instanceRecord{}, false
		}
		return instanceRecord{PID: pid, Sec: sec, Usec: usec}, true
	case 2:
		pid, err := strconv.Atoi(fields[0])
		if err != nil || pid <= 0 || !isLegacyBootID(fields[1]) {
			return instanceRecord{}, false
		}
		return instanceRecord{PID: pid, BootID: fields[1], Legacy: true}, true
	default:
		return instanceRecord{}, false
	}
}

// isLegacyBootID reports whether s has one of the shapes earlier versions
// wrote: hex bytes from kern.boottime, or "<sec>.<usec>" from PID 1's start
// time. A record that does not match is ignored, exactly like a mismatch
// against the current boot.
func isLegacyBootID(s string) bool {
	if s == "" {
		return false
	}
	if i := strings.IndexByte(s, '.'); i >= 0 {
		if i == 0 || len(s)-i-1 != 6 {
			return false
		}
		for _, r := range s {
			if r != '.' && (r < '0' || r > '9') {
				return false
			}
		}
		return true
	}
	if len(s)%2 != 0 {
		return false
	}
	for _, r := range s {
		if !(r >= '0' && r <= '9') && !(r >= 'a' && r <= 'f') && !(r >= 'A' && r <= 'F') {
			return false
		}
	}
	return true
}
