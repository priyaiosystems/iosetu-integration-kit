package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"math/big"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestBuildHTTPClientTrustsConfiguredCA(t *testing.T) {
	certificate := makeTestCertificate(t)
	caFile := filepath.Join(t.TempDir(), "ca.pem")
	if err := os.WriteFile(caFile, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: certificate.Raw}), 0600); err != nil {
		t.Fatal(err)
	}
	client, err := buildHTTPClient(caFile)
	if err != nil {
		t.Fatal(err)
	}
	transport := client.Transport.(*http.Transport)
	if transport.TLSClientConfig == nil || transport.TLSClientConfig.RootCAs == nil {
		t.Fatal("configured CA was not added to TLS roots")
	}
	if _, err := certificate.Verify(x509.VerifyOptions{Roots: transport.TLSClientConfig.RootCAs, DNSName: "iosetu.test"}); err != nil {
		t.Fatalf("configured CA should trust certificate hostname: %v", err)
	}
	if _, err := certificate.Verify(x509.VerifyOptions{Roots: transport.TLSClientConfig.RootCAs, DNSName: "wrong.example"}); err == nil {
		t.Fatal("configured CA must not bypass hostname verification")
	}

	defaultClient, err := buildHTTPClient("")
	if err != nil {
		t.Fatal(err)
	}
	defaultTransport := defaultClient.Transport.(*http.Transport)
	if defaultTransport.TLSClientConfig != nil && defaultTransport.TLSClientConfig.RootCAs != nil {
		t.Fatal("default client should use normal system trust roots")
	}
	if _, err := certificate.Verify(x509.VerifyOptions{DNSName: "iosetu.test"}); err == nil {
		t.Fatal("system roots must not trust this private test certificate")
	}
}

func TestBuildHTTPClientRejectsInvalidCABundle(t *testing.T) {
	caFile := filepath.Join(t.TempDir(), "bad.pem")
	if err := os.WriteFile(caFile, []byte("not a certificate"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := buildHTTPClient(caFile); err == nil {
		t.Fatal("expected invalid CA bundle to be rejected")
	}
}

func makeTestCertificate(t *testing.T) *x509.Certificate {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "iosetu.test"},
		DNSNames:              []string{"iosetu.test"},
		NotBefore:             time.Now().Add(-time.Minute),
		NotAfter:              time.Now().Add(time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageCertSign | x509.KeyUsageDigitalSignature,
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	certificate, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	return certificate
}
