package server

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"time"

	corev1 "k8s.io/api/core/v1"
	"sigs.k8s.io/controller-runtime/pkg/client"
)

const (
	bootAPIPath   = "api/v1/boot"
	macQueryParam = "mac"
	caCertKey     = "ca.crt"

	beskar7RequestTimeout = 15 * time.Second
	maxBootScriptBytes    = 64 << 10
)

var errNoCA = errors.New("serving cert Secret has no CA")

// beskar7Client fetches a host's boot script from the Beskar7 boot API.
type beskar7Client struct {
	client      client.Client
	baseURL     string
	caNamespace string
	caSecret    string
}

// bootScript returns the iPXE script Beskar7 renders for target, consuming its nonce.
func (b beskar7Client) bootScript(ctx context.Context, target bootTarget, mac net.HardwareAddr) ([]byte, error) {
	// The CA is read on every boot: cert-manager reissues the self-signed cert, and its CA with it.
	httpClient, err := b.httpClient(ctx)
	if err != nil {
		return nil, err
	}
	bootURL, err := url.JoinPath(b.baseURL, bootAPIPath, target.Host.Namespace, target.Host.Name, target.Nonce)
	if err != nil {
		return nil, fmt.Errorf("build boot URL: %w", err)
	}
	reqURL, err := url.Parse(bootURL)
	if err != nil {
		return nil, fmt.Errorf("parse boot URL: %w", err)
	}
	reqURL.RawQuery = url.Values{macQueryParam: {mac.String()}}.Encode()

	ctx, cancel := context.WithTimeout(ctx, beskar7RequestTimeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL.String(), nil)
	if err != nil {
		return nil, err
	}
	resp, err := httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("fetch boot script: %w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxBootScriptBytes))
	if err != nil {
		return nil, fmt.Errorf("read boot script: %w", err)
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("boot API answered %s", resp.Status)
	}
	return body, nil
}

func (b beskar7Client) httpClient(ctx context.Context) (*http.Client, error) {
	var secret corev1.Secret
	key := client.ObjectKey{Namespace: b.caNamespace, Name: b.caSecret}
	if err := b.client.Get(ctx, key, &secret); err != nil {
		return nil, fmt.Errorf("get Secret %s: %w", key, err)
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(secret.Data[caCertKey]) {
		return nil, fmt.Errorf("%w: %s", errNoCA, key)
	}
	transport := &http.Transport{
		TLSClientConfig:   &tls.Config{RootCAs: pool, MinVersion: tls.VersionTLS12},
		DisableKeepAlives: true,
	}
	return &http.Client{Transport: transport}, nil
}
