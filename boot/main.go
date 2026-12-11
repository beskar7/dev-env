// Command boot-service runs the dev-only boot server, see package server.
package main

import (
	"context"
	"errors"
	"flag"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"k8s.io/apimachinery/pkg/runtime"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"

	infrav1 "github.com/beskar7/beskar7/api/v1beta2"

	"github.com/beskar7/dev-env/boot/server"
)

const (
	defaultListenAddress = ":8080"
	defaultBeskar7API    = "https://capb7-controller-manager.capb7-system.svc:8082"
	defaultCANamespace   = "capb7-system"
	defaultCASecret      = "capb7-webhook-server-cert"
	defaultInspectorDir  = "/inspector"
	defaultImagesDir     = "/images"
	shutdownTimeout      = 10 * time.Second
	readHeaderTimeout    = 5 * time.Second
)

type options struct {
	listenAddress string
	beskar7API    string
	caNamespace   string
	caSecret      string
	inspectorDir  string
	imagesDir     string
}

func parseOptions() options {
	var o options
	flag.StringVar(&o.listenAddress, "listen-address", defaultListenAddress, "HTTP listen address")
	flag.StringVar(&o.beskar7API, "beskar7-api", defaultBeskar7API, "base URL of the Beskar7 callback server")
	flag.StringVar(&o.caNamespace, "ca-namespace", defaultCANamespace, "namespace of the Beskar7 serving cert Secret")
	flag.StringVar(&o.caSecret, "ca-secret", defaultCASecret, "Beskar7 serving cert Secret whose ca.crt is trusted")
	flag.StringVar(&o.inspectorDir, "inspector-dir", defaultInspectorDir, "directory holding vmlinuz and initrd.img")
	flag.StringVar(&o.imagesDir, "images-dir", defaultImagesDir, "writable directory OS images are uploaded to and served from")
	flag.Parse()
	return o
}

func main() {
	log := slog.New(slog.NewTextHandler(os.Stderr, nil))
	if err := run(log, parseOptions()); err != nil {
		log.Error("boot service failed", "error", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger, o options) error {
	scheme := runtime.NewScheme()
	if err := clientgoscheme.AddToScheme(scheme); err != nil {
		return err
	}
	if err := infrav1.AddToScheme(scheme); err != nil {
		return err
	}
	cfg, err := ctrl.GetConfig()
	if err != nil {
		return err
	}
	kube, err := client.New(cfg, client.Options{Scheme: scheme})
	if err != nil {
		return err
	}

	srv := server.New(server.Params{
		Log:          log,
		Client:       kube,
		Beskar7API:   o.beskar7API,
		CANamespace:  o.caNamespace,
		CASecret:     o.caSecret,
		InspectorDir: o.inspectorDir,
		ImagesDir:    o.imagesDir,
	})
	httpServer := &http.Server{
		Addr:              o.listenAddress,
		Handler:           srv.Routes(),
		ReadHeaderTimeout: readHeaderTimeout,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	errCh := make(chan error, 1)
	go func() { errCh <- httpServer.ListenAndServe() }()
	log.Info("boot service listening", "address", o.listenAddress, "beskar7API", o.beskar7API)

	select {
	case err := <-errCh:
		return err
	case <-ctx.Done():
	}
	shutdownCtx, cancel := context.WithTimeout(context.Background(), shutdownTimeout)
	defer cancel()
	if err := httpServer.Shutdown(shutdownCtx); err != nil && !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
