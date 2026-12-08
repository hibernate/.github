// Merge Central's artifact-level metadata before JReleaser deploys the staged repository.
// Uses the Maven installation already on the runner. See jreleaser/jreleaser discussion 1862.
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.time.Duration;
import java.util.Comparator;
import java.util.HexFormat;
import java.util.Objects;

import org.apache.maven.artifact.repository.metadata.Metadata;
import org.apache.maven.artifact.repository.metadata.io.xpp3.MetadataXpp3Reader;
import org.apache.maven.artifact.repository.metadata.io.xpp3.MetadataXpp3Writer;
import org.apache.maven.artifact.versioning.ComparableVersion;

class MergeSnapshotMetadata {
    public static void main(String[] args) throws Exception {
        Path staging = Path.of(args[0]).toRealPath();
        URI repository = URI.create(args[1]);
        String version = args[2];
        HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(20)).build();
        try (var files = Files.walk(staging)) {
            for (Path file : files.filter(p -> p.endsWith("maven-metadata.xml")).toList()) {
                // These files map a single -SNAPSHOT to this build's timestamped binaries.
                if (file.getParent().endsWith(version)) {
                    continue;
                }
                URI url = repository.resolve(staging.toUri().relativize(file.toUri()));
                var request = HttpRequest.newBuilder(url).timeout(Duration.ofSeconds(30)).GET().build();
                var response = client.send(request, HttpResponse.BodyHandlers.ofByteArray());
                if (response.statusCode() == 404) {
                    continue; // First publication of this artifact.
                }
                if (response.statusCode() != 200) {
                    throw new IOException("Cannot merge " + url + ": HTTP " + response.statusCode());
                }
                Metadata remote = new MetadataXpp3Reader().read(new ByteArrayInputStream(response.body()));
                Metadata local;
                try (var stream = Files.newInputStream(file)) {
                    local = new MetadataXpp3Reader().read(stream);
                }
                if (!Objects.equals(remote.getGroupId(), local.getGroupId())
                        || !Objects.equals(remote.getArtifactId(), local.getArtifactId())
                        || remote.getVersion() != null || local.getVersion() != null
                        || (local.getVersioning() != null && remote.getVersioning() == null)) {
                    throw new IOException("Unexpected metadata at " + url);
                }
                remote.merge(local);
                var versions = remote.getVersioning();
                if (versions != null) {
                    // Publishing a maintenance branch must not move latest behind a newer series.
                    versions.setLatest(versions.getVersions().stream()
                            .max(Comparator.comparing(ComparableVersion::new)).orElseThrow());
                }
                try (var output = Files.newOutputStream(file)) {
                    new MetadataXpp3Writer().write(output, remote);
                }
                byte[] bytes = Files.readAllBytes(file);
                for (String algorithm : new String[]{"MD5", "SHA-1", "SHA-256", "SHA-512"}) {
                    String suffix = algorithm.replace("-", "").toLowerCase(java.util.Locale.ROOT);
                    Files.writeString(file.resolveSibling("maven-metadata.xml." + suffix),
                            HexFormat.of().formatHex(MessageDigest.getInstance(algorithm).digest(bytes)));
                }
            }
        }
    }
}
