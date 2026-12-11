package server

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

const (
	routeImageGet  = "GET /images/{file}"
	routeImagePut  = "PUT /images/{file}"
	imageFileParam = "file"

	// DigestSuffix names the sha256sum-format file written next to every uploaded image.
	DigestSuffix = ".sha256"
	// DigestPrefix starts the digest an upload answers with.
	DigestPrefix     = "sha256:"
	uploadTempPrefix = ".upload-"
	imageFileMode    = 0o644
	// maxImageBytes caps one upload.
	maxImageBytes = 64 << 30
)

var errInvalidImageName = errors.New("image name must be a plain file name, not hidden, not ending in " + DigestSuffix)

// validImageName accepts only plain, visible file names, so a request can never leave the images directory.
func validImageName(name string) bool {
	return name != "" &&
		name == filepath.Base(name) &&
		!strings.HasPrefix(name, ".") &&
		!strings.ContainsAny(name, `/\`)
}

func (s *Server) handleImageGet(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue(imageFileParam)
	if !validImageName(name) {
		http.NotFound(w, r)
		return
	}
	f, err := os.Open(filepath.Join(s.images, name))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || info.IsDir() {
		http.NotFound(w, r)
		return
	}
	s.log.Info("image", "file", name, "method", r.Method, "range", r.Header.Get("Range"), "client", r.RemoteAddr)
	http.ServeContent(w, r, name, info.ModTime(), f)
}

func (s *Server) handleImagePut(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue(imageFileParam)
	if !validImageName(name) || strings.HasSuffix(name, DigestSuffix) {
		http.Error(w, errInvalidImageName.Error(), http.StatusBadRequest)
		return
	}
	log := s.log.With("file", name, "client", r.RemoteAddr)
	digest, err := s.storeImage(name, http.MaxBytesReader(w, r.Body, maxImageBytes))
	if err != nil {
		log.Error("store image", "error", err)
		http.Error(w, "upload failed", http.StatusInternalServerError)
		return
	}
	log.Info("stored image", "digest", digest)
	w.Header().Set(headerContentType, contentTypeText)
	w.WriteHeader(http.StatusCreated)
	_, _ = fmt.Fprintln(w, digest)
}

// storeImage streams body to a hidden temp file and renames it into place, so readers never see a partial image.
// It returns the image's digest and writes it next to the image in sha256sum format.
func (s *Server) storeImage(name string, body io.Reader) (string, error) {
	tmp, err := os.CreateTemp(s.images, uploadTempPrefix+name+"-*")
	if err != nil {
		return "", err
	}
	defer os.Remove(tmp.Name())

	hash := sha256.New()
	if _, err := io.Copy(io.MultiWriter(tmp, hash), body); err != nil {
		_ = tmp.Close()
		return "", fmt.Errorf("receive image: %w", err)
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		return "", err
	}
	if err := tmp.Close(); err != nil {
		return "", err
	}
	if err := os.Chmod(tmp.Name(), imageFileMode); err != nil {
		return "", err
	}
	if err := os.Rename(tmp.Name(), filepath.Join(s.images, name)); err != nil {
		return "", err
	}

	sum := hex.EncodeToString(hash.Sum(nil))
	if err := s.writeDigest(name, sum); err != nil {
		return "", err
	}
	return DigestPrefix + sum, nil
}

func (s *Server) writeDigest(name, sum string) error {
	tmp, err := os.CreateTemp(s.images, uploadTempPrefix+name+DigestSuffix+"-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	// sha256sum format, so `sha256sum -c` checks a downloaded copy.
	if _, err := fmt.Fprintf(tmp, "%s  %s\n", sum, name); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Chmod(tmp.Name(), imageFileMode); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), filepath.Join(s.images, name+DigestSuffix))
}
