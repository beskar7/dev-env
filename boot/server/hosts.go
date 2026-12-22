package server

import (
	"context"
	"errors"
	"fmt"
	"net"
	"strings"

	corev1 "k8s.io/api/core/v1"
	"k8s.io/apimachinery/pkg/types"
	"sigs.k8s.io/controller-runtime/pkg/client"

	infrav1 "github.com/beskar7/beskar7/api/v1beta2"
)

const (
	// BootMACAnnotation lists the MACs a PhysicalHost PXE boots from, separated by commas or spaces.
	BootMACAnnotation = "dev.beskar7.io/boot-mac-address"
	// bootstrapTokenSecretSuffix and bootNonceKey name the Secret and key Beskar7 writes the boot nonce to.
	bootstrapTokenSecretSuffix = "-bootstrap-token"
	bootNonceKey               = "plaintext-boot-nonce"
)

// bootableStates are the PhysicalHost states in which Beskar7 has minted a nonce and expects a network boot.
var bootableStates = map[string]bool{
	infrav1.StateInUse:      true,
	infrav1.StateInspecting: true,
	infrav1.StateDeploying:  true,
	infrav1.StateCleaning:   true,
	infrav1.StateOnboarding: true,
}

var (
	ErrHostNotFound  = errors.New("no bootable PhysicalHost declares this MAC")
	ErrHostAmbiguous = errors.New("several bootable PhysicalHosts declare this MAC")
	errNoBootNonce   = errors.New("bootstrap-token Secret has no boot nonce")
)

// bootTarget is a resolved host and the nonce that authorizes its next boot.
type bootTarget struct {
	Host  types.NamespacedName
	Nonce string
}

type hostResolver struct {
	client client.Client
}

// resolve finds the single bootable PhysicalHost that declares mac and reads its current boot nonce.
func (r hostResolver) resolve(ctx context.Context, mac net.HardwareAddr) (bootTarget, error) {
	var hosts infrav1.PhysicalHostList
	if err := r.client.List(ctx, &hosts); err != nil {
		return bootTarget{}, fmt.Errorf("list PhysicalHosts: %w", err)
	}
	host, err := MatchHost(hosts.Items, mac)
	if err != nil {
		return bootTarget{}, err
	}

	var secret corev1.Secret
	key := client.ObjectKey{Namespace: host.Namespace, Name: host.Name + bootstrapTokenSecretSuffix}
	if err := r.client.Get(ctx, key, &secret); err != nil {
		return bootTarget{}, fmt.Errorf("get Secret %s: %w", key, err)
	}
	nonce := string(secret.Data[bootNonceKey])
	if nonce == "" {
		return bootTarget{}, fmt.Errorf("%w: %s", errNoBootNonce, key)
	}
	return bootTarget{Host: client.ObjectKeyFromObject(host), Nonce: nonce}, nil
}

// MatchHost returns the single bootable host that declares mac in its BootMACAnnotation.
func MatchHost(hosts []infrav1.PhysicalHost, mac net.HardwareAddr) (*infrav1.PhysicalHost, error) {
	var found *infrav1.PhysicalHost
	for i := range hosts {
		host := &hosts[i]
		if !bootableStates[host.Status.State] || !declaresMAC(host, mac) {
			continue
		}
		if found != nil {
			return nil, fmt.Errorf("%w: %s and %s", ErrHostAmbiguous,
				client.ObjectKeyFromObject(found), client.ObjectKeyFromObject(host))
		}
		found = host
	}
	if found == nil {
		return nil, ErrHostNotFound
	}
	return found, nil
}

func declaresMAC(host *infrav1.PhysicalHost, mac net.HardwareAddr) bool {
	fields := strings.FieldsFunc(host.Annotations[BootMACAnnotation], func(r rune) bool {
		return r == ',' || r == ' ' || r == '\t' || r == '\n'
	})
	for _, field := range fields {
		declared, err := net.ParseMAC(field)
		if err == nil && declared.String() == mac.String() {
			return true
		}
	}
	return false
}
