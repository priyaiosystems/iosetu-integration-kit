import java.io.IOException;
import java.io.InputStream;
import java.math.BigDecimal;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Set;
import java.util.Map;
import java.util.HashMap;
import java.util.ArrayList;
import java.util.List;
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
        String operation = System.getenv().getOrDefault("IOSETU_OPERATION", "parse");
        if (!Set.of("parse", "validate", "generate").contains(operation)) throw new IOException("IOSETU_OPERATION must be parse, validate, or generate");
        Map<String, String> formats = Map.of("application/json", ".json", "application/x-ndjson", ".ndjson", "text/csv", ".csv", "application/x-parquet", ".parquet");
        String accept = System.getenv().getOrDefault("IOSETU_ACCEPT", "application/json");
        if (operation.equals("parse") && !formats.containsKey(accept)) throw new IOException("Unsupported IOSETU_ACCEPT");
        Path input = Path.of(operation.equals("generate") ? System.getenv().getOrDefault("IOSETU_REQUEST_JSON", "generate-request.json") : System.getenv().getOrDefault("AL3_FILE", "policy.AL3"));
        byte[] data = Files.readAllBytes(input);
        HttpRequest request = HttpRequest.newBuilder(URI.create(base + "/v1/" + operation))
            .timeout(Duration.ofSeconds(60))
            .header("Content-Type", operation.equals("generate") ? "application/json" : "application/octet-stream")
            .header("Accept", operation.equals("parse") ? accept : "application/json")
            .POST(HttpRequest.BodyPublishers.ofByteArray(data)).build();
        HttpClient client = buildClient();
        HttpResponse<byte[]> response = client.send(request, HttpResponse.BodyHandlers.ofByteArray());
        if (response.statusCode() != 200 && !(operation.equals("generate") && response.statusCode() == 422)) throw new IOException("IOSetu returned HTTP " + response.statusCode());
        String summary = "HTTP " + response.statusCode();
        String filename = input.getFileName().toString();
        int dot = filename.lastIndexOf('.');
        String stem = dot > 0 ? filename.substring(0, dot) : filename;
        String defaultOutput = stem + ".validate-response.json";
        byte[] outputBody = response.body();
        if (operation.equals("parse")) {
            String validation = response.headers().firstValue("X-IOSetu-Validation-Status").orElse("");
            String errors = response.headers().firstValue("X-IOSetu-Error-Count").orElse("");
            String warnings = response.headers().firstValue("X-IOSetu-Warning-Count").orElse("");
            if (validation.isEmpty() || errors.isEmpty() || warnings.isEmpty()) throw new IOException("Validation headers missing or incomplete");
            if (!validation.equalsIgnoreCase("true")) throw new IOException("Input failed validation: errors=" + errors + "; warnings=" + warnings + "; use /v1/validate for details");
            summary += "; validation=" + validation.toLowerCase() + "; errors=" + errors + "; warnings=" + warnings;
            defaultOutput = stem + formats.get(accept);
            if (accept.equals("application/json")) Json.parse(outputBody);
        } else if (operation.equals("generate")) {
            defaultOutput = stem + ".AL3";
            if (response.statusCode() == 200) {
                Object parsed = Json.parse(outputBody);
                if (!(parsed instanceof Map<?, ?>)) throw new IOException("Invalid generation response");
                Map<?, ?> result = (Map<?, ?>) parsed;
                Object validation = result.get("validation");
                Object dataValue = result.get("data");
                if (!(validation instanceof Map<?, ?>) || !Boolean.TRUE.equals(((Map<?, ?>) validation).get("valid")) || !(dataValue instanceof String)) {
                    throw new IOException("Invalid or unsuccessful generation response; output not published");
                }
                outputBody = ((String) dataValue).getBytes(StandardCharsets.UTF_8);
            }
        }
        Path output = Path.of(System.getenv().getOrDefault("IOSETU_OUTPUT", defaultOutput));
        if (response.statusCode() == 422) output = Path.of(output.toString() + ".generate-error.json");
        requireDistinct(input, output);
        if (operation.equals("generate") && response.statusCode() == 200) {
            Path report = Path.of(output.toString() + ".generate-response.json");
            requireDistinct(input, report);
            requireDistinct(output, report);
            writeOutput(report, response.body());
            System.out.printf("Wrote generation response %s; inspect warnings%n", report);
        }
        writeOutput(output, outputBody);
        System.out.printf("%s; wrote %s%n", summary, output);
        if (response.statusCode() == 422) throw new IOException("Generation was rejected; inspect the saved validation response");
    }

    private static Path resolveOutput(Path path) throws IOException {
        if (Files.exists(path)) return path.toRealPath();
        return path.toAbsolutePath().getParent().toRealPath().resolve(path.getFileName());
    }

    private static void requireDistinct(Path first, Path second) throws IOException {
        if (resolveOutput(first).equals(resolveOutput(second)) ||
            (Files.exists(first) && Files.exists(second) && Files.isSameFile(first, second))) {
            throw new IOException("Output and response report must differ from the input and each other");
        }
    }

    private static void writeOutput(Path output, byte[] outputBody) throws IOException {
        Path parent = output.toAbsolutePath().getParent();
        Path temporary;
        try {
            temporary = Files.createTempFile(parent, "." + output.getFileName() + ".", ".tmp",
                PosixFilePermissions.asFileAttribute(Set.of(
                    java.nio.file.attribute.PosixFilePermission.OWNER_READ,
                    java.nio.file.attribute.PosixFilePermission.OWNER_WRITE)));
        } catch (UnsupportedOperationException nonPosixFileSystem) {
            temporary = Files.createTempFile(parent, "." + output.getFileName() + ".", ".tmp");
        }
        try {
            Files.write(temporary, outputBody);
            try {
                Files.move(temporary, output.toAbsolutePath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING, java.nio.file.StandardCopyOption.ATOMIC_MOVE);
            } catch (AtomicMoveNotSupportedException | FileAlreadyExistsException unsupported) {
                Files.move(temporary, output.toAbsolutePath(), java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    // Small strict JSON reader keeps these standalone examples dependency-free.
    private static final class Json {
        private final String text;
        private int index;
        private Json(String text) { this.text = text; }
        static Object parse(byte[] bytes) throws IOException {
            String text = StandardCharsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT).decode(ByteBuffer.wrap(bytes)).toString();
            Json reader = new Json(text);
            Object value = reader.value(0);
            reader.space();
            if (reader.index != text.length()) throw new IOException("Trailing JSON data");
            return value;
        }
        private void space() { while (index < text.length() && " \t\r\n".indexOf(text.charAt(index)) >= 0) index++; }
        private IOException invalid() { return new IOException("Invalid JSON response"); }
        private Object value(int depth) throws IOException {
            if (depth > 256) throw invalid();
            space();
            if (index >= text.length()) throw invalid();
            char c = text.charAt(index);
            if (c == '"') return string();
            if (c == '{') {
                index++; Map<String, Object> result = new HashMap<>(); space();
                if (take('}')) return result;
                do {
                    space(); if (index >= text.length() || text.charAt(index) != '"') throw invalid();
                    String key = string(); space(); if (!take(':')) throw invalid();
                    Object value = value(depth + 1);
                    if (result.containsKey(key)) throw invalid();
                    result.put(key, value); space();
                    if (take('}')) return result;
                } while (take(','));
                throw invalid();
            }
            if (c == '[') {
                index++; List<Object> result = new ArrayList<>(); space();
                if (take(']')) return result;
                do { result.add(value(depth + 1)); space(); if (take(']')) return result; } while (take(','));
                throw invalid();
            }
            if (text.startsWith("true", index)) { index += 4; return Boolean.TRUE; }
            if (text.startsWith("false", index)) { index += 5; return Boolean.FALSE; }
            if (text.startsWith("null", index)) { index += 4; return null; }
            int start = index;
            while (index < text.length() && "-+0123456789.eE".indexOf(text.charAt(index)) >= 0) index++;
            String number = text.substring(start, index);
            if (!number.matches("-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?")) throw invalid();
            return new BigDecimal(number);
        }
        private boolean take(char expected) {
            if (index < text.length() && text.charAt(index) == expected) { index++; return true; }
            return false;
        }
        private String string() throws IOException {
            if (!take('"')) throw invalid();
            StringBuilder result = new StringBuilder();
            while (index < text.length()) {
                char c = text.charAt(index++);
                if (c == '"') {
                    String value = result.toString();
                    for (int i = 0; i < value.length(); i++) {
                        char ch = value.charAt(i);
                        if (Character.isHighSurrogate(ch)) {
                            if (++i >= value.length() || !Character.isLowSurrogate(value.charAt(i))) throw invalid();
                        } else if (Character.isLowSurrogate(ch)) throw invalid();
                    }
                    return value;
                }
                if (c < 0x20) throw invalid();
                if (c != '\\') { result.append(c); continue; }
                if (index >= text.length()) throw invalid();
                char escape = text.charAt(index++);
                switch (escape) {
                    case '"': case '\\': case '/': result.append(escape); break;
                    case 'b': result.append('\b'); break;
                    case 'f': result.append('\f'); break;
                    case 'n': result.append('\n'); break;
                    case 'r': result.append('\r'); break;
                    case 't': result.append('\t'); break;
                    case 'u':
                        if (index + 4 > text.length()) throw invalid();
                        String hex = text.substring(index, index + 4);
                        if (!hex.matches("[0-9a-fA-F]{4}")) throw invalid();
                        result.append((char) Integer.parseInt(hex, 16)); index += 4; break;
                    default: throw invalid();
                }
            }
            throw invalid();
        }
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
