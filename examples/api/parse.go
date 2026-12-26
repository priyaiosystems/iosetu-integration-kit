package main

import (
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func main() {
	base := strings.TrimRight(os.Getenv("IOSETU_URL"), "/")
	if base == "" {
		base = "http://localhost:8080"
	}
	input := os.Getenv("AL3_FILE")
	if input == "" {
		input = "policy.AL3"
	}
	data, err := os.ReadFile(input)
	if err != nil {
		fail("read input: %v", err)
	}
	req, err := http.NewRequest(http.MethodPost, base+"/v1/parse", strings.NewReader(string(data)))
	if err != nil {
		fail("build request: %v", err)
	}
	req.Header.Set("Content-Type", "application/octet-stream")
	req.Header.Set("Accept", "application/json")
	client, err := buildHTTPClient(os.Getenv("IOSETU_CA_BUNDLE"))
	if err != nil {
		fail("configure TLS: %v", err)
	}
	client.Timeout = 60 * time.Second
	resp, err := client.Do(req)
	if err != nil {
		fail("request failed: %v", err)
	}
	body, err := io.ReadAll(resp.Body)
	closeErr := resp.Body.Close()
	if err != nil {
		fail("read response: %v", err)
	}
	if closeErr != nil {
		fail("close response: %v", closeErr)
	}
	if resp.StatusCode != http.StatusOK {
		fail("IOSetu returned HTTP %d; response body omitted to avoid logging sensitive details", resp.StatusCode)
	}
	validation := resp.Header.Get("X-IOSetu-Validation-Status")
	errors := resp.Header.Get("X-IOSetu-Error-Count")
	warnings := resp.Header.Get("X-IOSetu-Warning-Count")
	if validation == "" || errors == "" || warnings == "" {
		fail("validation headers missing or incomplete")
	}
	if !strings.EqualFold(validation, "true") {
		fail("input failed validation: errors=%s; warnings=%s; use /v1/validate for details", errors, warnings)
	}
	out := strings.TrimSuffix(filepath.Base(input), filepath.Ext(input)) + ".json"
	if err := writeOutput(out, body); err != nil {
		fail("publish output: %v", err)
	}
	fmt.Printf("HTTP %d; validation=%s; errors=%s; warnings=%s; wrote %s\n", resp.StatusCode, strings.ToLower(validation), errors, warnings, out)
}

func writeOutput(out string, body []byte) error {
	tmpFile, err := os.CreateTemp(filepath.Dir(out), "."+filepath.Base(out)+".*.tmp")
	if err != nil {
		return fmt.Errorf("create temporary output: %w", err)
	}
	tmp := tmpFile.Name()
	published := false
	defer func() {
		if !published {
			_ = os.Remove(tmp)
		}
	}()
	if err := tmpFile.Chmod(0600); err != nil {
		_ = tmpFile.Close()
		return fmt.Errorf("secure temporary output: %w", err)
	}
	if _, err := tmpFile.Write(body); err != nil {
		_ = tmpFile.Close()
		return fmt.Errorf("write temporary output: %w", err)
	}
	if err := tmpFile.Sync(); err != nil {
		_ = tmpFile.Close()
		return fmt.Errorf("sync temporary output: %w", err)
	}
	if err := tmpFile.Close(); err != nil {
		return fmt.Errorf("close temporary output: %w", err)
	}
	if err := os.Rename(tmp, out); err != nil {
		return fmt.Errorf("rename temporary output: %w", err)
	}
	published = true
	return nil
}

func fail(format string, args ...any) { fmt.Fprintf(os.Stderr, format+"\n", args...); os.Exit(1) }

func buildHTTPClient(caBundle string) (*http.Client, error) {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	if caBundle != "" {
		pem, err := os.ReadFile(caBundle)
		if err != nil {
			return nil, fmt.Errorf("read IOSETU_CA_BUNDLE: %w", err)
		}
		roots, err := x509.SystemCertPool()
		if err != nil || roots == nil {
			roots = x509.NewCertPool()
		}
		if ok := roots.AppendCertsFromPEM(pem); !ok {
			return nil, fmt.Errorf("IOSETU_CA_BUNDLE contains no valid PEM CA certificates")
		}
		transport.TLSClientConfig = &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12}
	}
	return &http.Client{Transport: transport}, nil
}
