import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Set;
import java.util.Collection;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;
import java.time.Duration;

public class Parse {
    public static void main(String[] args) throws Exception {
        String base = System.getenv().getOrDefault("IOSETU_URL", "http://localhost:8080").replaceAll("/+$", "");
        Path input = Path.of(System.getenv().getOrDefault("AL3_FILE", "policy.AL3"));
        byte[] data = Files.readAllBytes(input);
        HttpRequest request = HttpRequest.newBuilder(URI.create(base + "/v1/parse"))
            .timeout(Duration.ofSeconds(60))
            .header("Content-Type", "application/octet-stream")
            .header("Accept", "application/json")
            .POST(HttpRequest.BodyPublishers.ofByteArray(data)).build();
        HttpClient client = buildClient();
        HttpResponse<byte[]> response = client.send(request, HttpResponse.BodyHandlers.ofByteArray());
        if (response.statusCode() != 200) throw new IOException("IOSetu returned HTTP " + response.statusCode());
        String validation = response.headers().firstValue("X-IOSetu-Validation-Status").orElse("");
        String errors = response.headers().firstValue("X-IOSetu-Error-Count").orElse("");
        String warnings = response.headers().firstValue("X-IOSetu-Warning-Count").orElse("");
        if (validation.isEmpty() || errors.isEmpty() || warnings.isEmpty()) throw new IOException("Validation headers missing or incomplete");
        if (!validation.equalsIgnoreCase("true")) throw new IOException("Input failed validation: errors=" + errors + "; warnings=" + warnings + "; use /v1/validate for details");
        String filename = input.getFileName().toString();
        int dot = filename.lastIndexOf('.');
        Path output = Path.of((dot > 0 ? filename.substring(0, dot) : filename) + ".json");
        Path parent = output.toAbsolutePath().getParent();
        Path temporary;
        try {
            temporary = Files.createTempFile(parent, "." + output.getFileName() + ".", ".tmp",
                PosixFilePermissions.asFileAttribute(Set.of(
                    java.nio.file.attribute.PosixFilePermission.OWNER_READ,
                    java.nio.file.attribute.PosixFilePermission.OWNER_WRITE)));
        } catch (UnsupportedOperationException nonPosixFileSystem) {
            // On providers without POSIX attributes (for example Windows), use
            // the provider's private temporary-file ACL/default permissions.
            temporary = Files.createTempFile(parent, "." + output.getFileName() + ".", ".tmp");
        }
        try {
            Files.write(temporary, response.body());
            try {
                Files.move(temporary, output.toAbsolutePath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING, java.nio.file.StandardCopyOption.ATOMIC_MOVE);
            } catch (AtomicMoveNotSupportedException | FileAlreadyExistsException unsupported) {
                Files.move(temporary, output.toAbsolutePath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
        System.out.printf("HTTP %d; validation=%s; errors=%s; warnings=%s; wrote %s%n", response.statusCode(), validation.toLowerCase(), errors, warnings, output);
    }

    private static HttpClient buildClient() throws Exception {
        String caBundle = System.getenv("IOSETU_CA_BUNDLE");
        if (caBundle == null || caBundle.isBlank()) return HttpClient.newHttpClient();

        // Start with the JVM's normal trust roots, then add the supplied PEM CA(s).
        TrustManagerFactory systemTrust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        systemTrust.init((KeyStore) null);
        KeyStore combined = KeyStore.getInstance(KeyStore.getDefaultType());
        combined.load(null, null);
        int index = 0;
        for (var manager : systemTrust.getTrustManagers()) {
            if (manager instanceof javax.net.ssl.X509TrustManager x509) {
                for (Certificate certificate : x509.getAcceptedIssuers()) {
                    combined.setCertificateEntry("system-" + index++, certificate);
                }
            }
        }
        CertificateFactory factory = CertificateFactory.getInstance("X.509");
        try (InputStream input = Files.newInputStream(Path.of(caBundle))) {
            Collection<? extends Certificate> supplied = factory.generateCertificates(input);
            if (supplied.isEmpty()) throw new IOException("IOSETU_CA_BUNDLE contains no certificates");
            for (Certificate certificate : supplied) combined.setCertificateEntry("custom-" + index++, certificate);
        }
        TrustManagerFactory trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(combined);
        SSLContext context = SSLContext.getInstance("TLS");
        context.init(null, trust.getTrustManagers(), new SecureRandom());
        // HttpClient retains its normal endpoint identification (hostname) checks.
        return HttpClient.newBuilder().sslContext(context).build();
    }
}
