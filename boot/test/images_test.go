package test

import (
	"crypto/sha256"
	"encoding/hex"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/beskar7/dev-env/boot/server"
)

// newImageServer serves images from dir; the image routes need no Kubernetes client.
func newImageServer(t *testing.T, dir string) *httptest.Server {
	t.Helper()
	srv := server.New(server.Params{Log: slog.New(slog.NewTextHandler(io.Discard, nil)), ImagesDir: dir})
	return httptest.NewServer(srv.Routes())
}

func TestImageUploadAndServe(t *testing.T) {
	dir := t.TempDir()
	ts := newImageServer(t, dir)
	defer ts.Close()

	const content = "not really a disk image"
	sum := sha256.Sum256([]byte(content))
	wantDigest := server.DigestPrefix + hex.EncodeToString(sum[:])

	req, err := http.NewRequest(http.MethodPut, ts.URL+"/images/kairos.raw", strings.NewReader(content))
	if err != nil {
		t.Fatal(err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != http.StatusCreated || strings.TrimSpace(string(body)) != wantDigest {
		t.Fatalf("upload: got %d %q, want 201 %q", resp.StatusCode, body, wantDigest)
	}

	sumFile, err := os.ReadFile(filepath.Join(dir, "kairos.raw"+server.DigestSuffix))
	if err != nil {
		t.Fatal(err)
	}
	if want := hex.EncodeToString(sum[:]) + "  kairos.raw\n"; string(sumFile) != want {
		t.Fatalf("digest file: got %q, want %q", sumFile, want)
	}
	entries, _ := os.ReadDir(dir)
	if len(entries) != 2 {
		t.Fatalf("leftover temp files: %v", entries)
	}

	resp, err = http.Get(ts.URL + "/images/kairos.raw")
	if err != nil {
		t.Fatal(err)
	}
	body, _ = io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || string(body) != content {
		t.Fatalf("download: got %d %q", resp.StatusCode, body)
	}
}

func TestImageNames(t *testing.T) {
	ts := newImageServer(t, t.TempDir())
	defer ts.Close()

	for _, name := range []string{".hidden", "image.raw.sha256", "..%2Fescape"} {
		req, err := http.NewRequest(http.MethodPut, ts.URL+"/images/"+name, strings.NewReader("x"))
		if err != nil {
			t.Fatal(err)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode == http.StatusCreated {
			t.Errorf("PUT %s: accepted, want refused", name)
		}
	}
}
