package main

import "testing"

func TestParseInstanceRecord(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want instanceRecord
		ok   bool
	}{
		{
			name: "current",
			in:   "123 1795887430 393991\n",
			want: instanceRecord{PID: 123, Sec: 1795887430, Usec: 393991},
			ok:   true,
		},
		{
			name: "current without newline",
			in:   "123 1795887430 393991",
			want: instanceRecord{PID: 123, Sec: 1795887430, Usec: 393991},
			ok:   true,
		},
		{
			name: "extra field",
			in:   "123 1795887430 393991 extra\n",
		},
		{
			name: "usec out of range",
			in:   "123 1795887430 1000000\n",
		},
		{
			name: "zero start",
			in:   "1 0 0\n",
		},
		{
			name: "negative pid",
			in:   "-1 1 1\n",
		},
		{
			name: "zero pid",
			in:   "0 1 1\n",
		},
		{
			name: "negative start",
			in:   "123 -1 0\n",
		},
		{
			name: "legacy hex",
			in:   "417 deadbeef\n",
			want: instanceRecord{PID: 417, BootID: "deadbeef", Legacy: true},
			ok:   true,
		},
		{
			name: "legacy pid-1 start",
			in:   "417 1795887430.393991\n",
			want: instanceRecord{PID: 417, BootID: "1795887430.393991", Legacy: true},
			ok:   true,
		},
		{
			name: "legacy not hex",
			in:   "417 abc\n",
		},
		{
			name: "legacy bad fraction",
			in:   "417 1795887430.3939\n",
		},
		{
			name: "empty",
			in:   "",
		},
		{
			name: "garbage",
			in:   "garbage\n",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, ok := parseInstanceRecord([]byte(tt.in))
			if ok != tt.ok {
				t.Fatalf("parseInstanceRecord(%q) ok = %v, want %v", tt.in, ok, tt.ok)
			}
			if got != tt.want {
				t.Errorf("parseInstanceRecord(%q) = %+v, want %+v", tt.in, got, tt.want)
			}
		})
	}
}
