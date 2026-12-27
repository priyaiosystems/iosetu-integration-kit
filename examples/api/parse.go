package main

import (
	"bytes"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unicode/utf8"
)

func main() {
	base := strings.TrimRight(os.Getenv("IOSETU_URL"), "/")
	if base == "" {
		base = "http://localhost:8080"
	}
	operation := os.Getenv("IOSETU_OPERATION")
	if operation == "" {
		operation = "parse"
	}
	if operation != "parse" && operation != "validate" && operation != "generate" {
		fail("IOSETU_OPERATION must be parse, validate, or generate")
	}
	formats := map[string]string{"application/json": ".json", "application/x-ndjson": ".ndjson", "text/csv": ".csv", "application/x-parquet": ".parquet"}
	accept := os.Getenv("IOSETU_ACCEPT")
	if accept == "" {
		accept = "application/json"
	}
	if operation == "parse" && formats[accept] == "" {
		fail("unsupported IOSETU_ACCEPT")
	}
	input := os.Getenv("AL3_FILE")
	if input == "" {
		input = "policy.AL3"
	}
	contentType := "application/octet-stream"
	if operation == "generate" {
		input = os.Getenv("IOSETU_REQUEST_JSON")
		if input == "" {
			input = "generate-request.json"
		}
		contentType = "application/json"
	}
	data, err := os.ReadFile(input)
	if err != nil {
		fail("read input: %v", err)
	}
	req, err := http.NewRequest(http.MethodPost, base+"/v1/"+operation, bytes.NewReader(data))
	if err != nil {
		fail("build request: %v", err)
	}
	req.Header.Set("Content-Type", contentType)
	if operation != "parse" {
		accept = "application/json"
	}
	req.Header.Set("Accept", accept)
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
	if resp.StatusCode != http.StatusOK && !(operation == "generate" && resp.StatusCode == http.StatusUnprocessableEntity) {
		fail("IOSetu returned HTTP %d; response body omitted to avoid logging sensitive details", resp.StatusCode)
	}
	summary := fmt.Sprintf("HTTP %d", resp.StatusCode)
	var generationResponse []byte
	stem := strings.TrimSuffix(filepath.Base(input), filepath.Ext(input))
	out := stem + ".validate-response.json"
	if operation == "parse" {
		validation := resp.Header.Get("X-IOSetu-Validation-Status")
		errors := resp.Header.Get("X-IOSetu-Error-Count")
		warnings := resp.Header.Get("X-IOSetu-Warning-Count")
		if validation == "" || errors == "" || warnings == "" {
			fail("validation headers missing or incomplete")
		}
		if !strings.EqualFold(validation, "true") {
			fail("input failed validation: errors=%s; warnings=%s; use /v1/validate for details", errors, warnings)
		}
		summary += fmt.Sprintf("; validation=%s; errors=%s; warnings=%s", strings.ToLower(validation), errors, warnings)
		out = stem + formats[accept]
		if accept == "application/json" && !json.Valid(body) {
			fail("invalid JSON parse response; output not published")
		}
	} else if operation == "generate" {
		out = stem + ".AL3"
		if resp.StatusCode == http.StatusOK {
			if !utf8.Valid(body) {
				fail("invalid UTF-8 generation response; output not published")
			}
			generationResponse = body
			var result struct {
				Data       *string `json:"data"`
				Validation struct {
					Valid *bool `json:"valid"`
				} `json:"validation"`
			}
			if err := json.Unmarshal(body, &result); err != nil || result.Data == nil || result.Validation.Valid == nil || !*result.Validation.Valid {
				fail("invalid or unsuccessful generation response; output not published")
			}
			body = []byte(*result.Data)
		}
	}
	if custom := os.Getenv("IOSETU_OUTPUT"); custom != "" {
		out = custom
	}
	if resp.StatusCode == http.StatusUnprocessableEntity {
		out += ".generate-error.json"
	}
	if err := distinctPaths(input, out); err != nil {
		fail("output path: %v", err)
	}
	if generationResponse != nil {
		report := out + ".generate-response.json"
		if err := distinctPaths(input, report); err != nil {
			fail("report path: %v", err)
		}
		if err := distinctPaths(out, report); err != nil {
			fail("report path: %v", err)
		}
		if err := writeOutput(report, generationResponse); err != nil {
			fail("publish report: %v", err)
		}
		fmt.Printf("Wrote generation response %s; inspect warnings\n", report)
	}
	if err := writeOutput(out, body); err != nil {
		fail("publish output: %v", err)
	}
	fmt.Printf("%s; wrote %s\n", summary, out)
	if resp.StatusCode == http.StatusUnprocessableEntity {
		fail("generation was rejected; inspect the saved validation response")
	}
}

// Compare existing aliases as well as resolved parent paths for new files.
func distinctPaths(first, second string) error {
	firstInfo, firstErr := os.Stat(first)
	secondInfo, secondErr := os.Stat(second)
	if firstErr == nil && secondErr == nil && os.SameFile(firstInfo, secondInfo) {
		return fmt.Errorf("paths must differ")
	}
	resolve := func(path string) (string, error) {
		if resolved, err := filepath.EvalSymlinks(path); err == nil {
			return filepath.Abs(resolved)
		}
		parent, err := filepath.EvalSymlinks(filepath.Dir(path))
		if err != nil {
			return "", err
		}
		return filepath.Abs(filepath.Join(parent, filepath.Base(path)))
	}
	a, err := resolve(first)
	if err != nil {
		return err
	}
	b, err := resolve(second)
	if err != nil {
		return err
	}
	if a == b {
		return fmt.Errorf("paths must differ")
	}
	return nil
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
