package main

import (
	"context"
	"testing"
	"time"
)

// Turning update checks off must clear a release the page already knows
// about, rather than leaving an Install button for a channel the user just
// disabled. The settings handler wakes watchForUpdates through updateNow.
func TestUpdateWatchClearsLatestWhenChecksDisabled(t *testing.T) {
	d := &daemon{logf: t.Logf}
	d.cfg.CheckUpdates = false
	d.latest = releaseInfo{Version: "9.9.9"}
	d.updateNow = make(chan struct{}, 1)

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		d.watchForUpdates(ctx)
		close(done)
	}()
	d.updateNow <- struct{}{}

	deadline := time.Now().Add(2 * time.Second)
	for {
		d.mu.Lock()
		latest := d.latest.Version
		d.mu.Unlock()
		if latest == "" {
			break
		}
		if time.Now().After(deadline) {
			cancel()
			<-done
			t.Fatal("a known release was not cleared after update checks were disabled")
		}
		time.Sleep(10 * time.Millisecond)
	}
	cancel()
	<-done
}
