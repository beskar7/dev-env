// Package server is the dev-only boot server for the fake bare metal hosts: it relays each host's Beskar7 iPXE
// boot script over plain HTTP, serves the inspector, and stores and serves OS images. It stands in for the boot
// infrastructure beskar7#365 settles and is never shipped.
package server

import (
	"errors"
	"log/slog"
	"net"
	"net/http"
	"path/filepath"
	"strings"

	"sigs.k8s.io/controller-runtime/pkg/client"
)

const (
	routeBootScript = "GET /boot.ipxe"
	routeChain      = "GET /chain"
	routeInspector  = "GET /inspector/{file}"
	routeHealthz    = "GET /healthz"

	inspectorFileParam = "file"
	contentTypeText    = "text/plain; charset=utf-8"
	headerContentType  = "Content-Type"
	headerCacheControl = "Cache-Control"
	cacheNoStore       = "no-store"

	// maxKernelLineBytes is what x86 Linux keeps of its cmdline (COMMAND_LINE_SIZE 2048, NUL included); the EFI
	// stub truncates anything longer, so the inspector loses its beskar7.* parameters.
	maxKernelLineBytes = 2047
	ipxeKernelPrefix   = "kernel "

	// bootScript is what dnsmasq hands iPXE: it chains to the per-host script and falls back to the next boot
	// device, the disk, when there is nothing to boot. netX is the NIC iPXE booted from.
	bootScript = `#!ipxe
chain /chain?mac=${netX/mac} || goto failed
:failed
echo No boot script for ${netX/mac}, booting the next device
sleep 5
exit
`
)

// inspectorFiles are the only files served from the inspector directory.
var inspectorFiles = map[string]bool{
	"vmlinuz":    true,
	"initrd.img": true,
}

// Params configures a Server.
type Params struct {
	Log *slog.Logger
	// Client reads PhysicalHosts and Secrets; only the boot script routes use it.
	Client client.Client
	// Beskar7API is the base URL of the Beskar7 callback server.
	Beskar7API string
	// CANamespace and CASecret name the Beskar7 serving cert Secret whose ca.crt is trusted.
	CANamespace string
	CASecret    string
	// InspectorDir holds vmlinuz and initrd.img.
	InspectorDir string
	// ImagesDir is the writable directory OS images are uploaded to and served from.
	ImagesDir string
}

// Server serves boot scripts, the inspector and OS images.
type Server struct {
	log       *slog.Logger
	hosts     hostResolver
	beskar7   beskar7Client
	inspector string
	images    string
}

// New returns a Server configured by p.
func New(p Params) *Server {
	return &Server{
		log:   p.Log,
		hosts: hostResolver{client: p.Client},
		beskar7: beskar7Client{
			client:      p.Client,
			baseURL:     p.Beskar7API,
			caNamespace: p.CANamespace,
			caSecret:    p.CASecret,
		},
		inspector: p.InspectorDir,
		images:    p.ImagesDir,
	}
}

// Routes returns the HTTP handler for every route the Server serves.
func (s *Server) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc(routeBootScript, s.handleBootScript)
	mux.HandleFunc(routeChain, s.handleChain)
	mux.HandleFunc(routeInspector, s.handleInspector)
	mux.HandleFunc(routeImageGet, s.handleImageGet)
	mux.HandleFunc(routeImagePut, s.handleImagePut)
	mux.HandleFunc(routeHealthz, func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) })
	return mux
}

func (s *Server) handleBootScript(w http.ResponseWriter, r *http.Request) {
	s.log.Info("boot script", "client", r.RemoteAddr)
	writeScript(w, []byte(bootScript))
}

func (s *Server) handleChain(w http.ResponseWriter, r *http.Request) {
	mac, err := net.ParseMAC(r.URL.Query().Get(macQueryParam))
	if err != nil {
		http.Error(w, "mac missing or invalid", http.StatusBadRequest)
		return
	}
	log := s.log.With("mac", mac.String(), "client", r.RemoteAddr)

	target, err := s.hosts.resolve(r.Context(), mac)
	if err != nil {
		log.Info("no boot script", "reason", err)
		http.Error(w, err.Error(), chainErrorStatus(err))
		return
	}
	log = log.With("host", target.Host.String())

	script, err := s.beskar7.bootScript(r.Context(), target, mac)
	if err != nil {
		log.Error("relay boot script", "error", err)
		http.Error(w, "boot API failed", http.StatusBadGateway)
		return
	}
	kernelLine := longestKernelLine(script)
	log.Info("relayed boot script", "bytes", len(script), "kernelLineBytes", kernelLine)
	if kernelLine > maxKernelLineBytes {
		log.Warn("kernel cmdline too long, the EFI stub truncates it", "max", maxKernelLineBytes)
	}
	writeScript(w, script)
}

func (s *Server) handleInspector(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue(inspectorFileParam)
	if !inspectorFiles[name] {
		http.NotFound(w, r)
		return
	}
	s.log.Info("inspector file", "file", name, "client", r.RemoteAddr)
	http.ServeFile(w, r, filepath.Join(s.inspector, name))
}

// longestKernelLine returns the length of the longest iPXE kernel line, roughly the kernel cmdline.
func longestKernelLine(script []byte) int {
	longest := 0
	for line := range strings.SplitSeq(string(script), "\n") {
		if strings.HasPrefix(line, ipxeKernelPrefix) {
			longest = max(longest, len(line))
		}
	}
	return longest
}

func chainErrorStatus(err error) int {
	switch {
	case errors.Is(err, ErrHostNotFound):
		return http.StatusNotFound
	case errors.Is(err, ErrHostAmbiguous):
		return http.StatusConflict
	default:
		return http.StatusInternalServerError
	}
}

func writeScript(w http.ResponseWriter, script []byte) {
	w.Header().Set(headerContentType, contentTypeText)
	w.Header().Set(headerCacheControl, cacheNoStore)
	_, _ = w.Write(script)
}
