package test

import (
	"errors"
	"net"
	"testing"

	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"

	infrav1 "github.com/beskar7/beskar7/api/v1beta2"

	"github.com/beskar7/dev-env/boot/server"
)

const testMAC = "02:00:00:00:00:01"

func testHost(name, state, macs string) infrav1.PhysicalHost {
	return infrav1.PhysicalHost{
		ObjectMeta: metav1.ObjectMeta{
			Name:        name,
			Namespace:   "mgmt",
			Annotations: map[string]string{server.BootMACAnnotation: macs},
		},
		Status: infrav1.PhysicalHostStatus{State: state},
	}
}

func TestMatchHost(t *testing.T) {
	mac, err := net.ParseMAC(testMAC)
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name    string
		hosts   []infrav1.PhysicalHost
		want    string
		wantErr error
	}{
		{
			name:  "claimed host, mixed notation",
			hosts: []infrav1.PhysicalHost{testHost("fake-1", infrav1.StateInspecting, "02-00-00-00-00-01")},
			want:  "fake-1",
		},
		{
			name:  "second MAC in a list",
			hosts: []infrav1.PhysicalHost{testHost("fake-1", infrav1.StateInUse, "aa:bb:cc:dd:ee:ff, 02:00:00:00:00:01")},
			want:  "fake-1",
		},
		{
			name:  "unclaimed host in an onboarding run",
			hosts: []infrav1.PhysicalHost{testHost("fake-1", infrav1.StateOnboarding, testMAC)},
			want:  "fake-1",
		},
		{
			name:    "available host is never booted",
			hosts:   []infrav1.PhysicalHost{testHost("fake-1", infrav1.StateAvailable, testMAC)},
			wantErr: server.ErrHostNotFound,
		},
		{
			name:    "invalid annotation",
			hosts:   []infrav1.PhysicalHost{testHost("fake-1", infrav1.StateInUse, "${MAC}")},
			wantErr: server.ErrHostNotFound,
		},
		{
			name: "two claimed hosts declare the MAC",
			hosts: []infrav1.PhysicalHost{
				testHost("fake-1", infrav1.StateInUse, testMAC),
				testHost("fake-2", infrav1.StateDeploying, testMAC),
			},
			wantErr: server.ErrHostAmbiguous,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := server.MatchHost(tt.hosts, mac)
			if tt.wantErr != nil {
				if !errors.Is(err, tt.wantErr) {
					t.Fatalf("got error %v, want %v", err, tt.wantErr)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if got.Name != tt.want {
				t.Fatalf("got host %s, want %s", got.Name, tt.want)
			}
		})
	}
}
