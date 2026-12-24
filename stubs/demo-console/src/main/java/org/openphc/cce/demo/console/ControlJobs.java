package org.openphc.cce.demo.console;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.List;
import java.util.Set;

import org.springframework.stereotype.Component;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * The jobs that need Docker, which the console has no access to: the server's demo-control service
 * runs them (deploy/demo/console/control.sh). The console writes the job's name to {@code request} in
 * the shared folder; the service takes it, and writes {@code job.json} and {@code job.log} as it runs.
 */
@Component
public class ControlJobs {

    /** reset: a clean demonstration (scripts/acceptance/reset.sh); privacy: AT-9's search. */
    static final Set<String> JOBS = Set.of("reset", "privacy");

    public record Job(String name, String status, String startedAt, String finishedAt, Integer exitCode,
            List<String> log) {
    }

    private final Path dir;
    private final JsonMapper json = JsonMapper.builder().build();

    public ControlJobs(ConsoleProperties properties) {
        this.dir = properties.controlDir();
    }

    public synchronized Job request(String name) {
        if (!JOBS.contains(name)) {
            throw new IllegalArgumentException("no job " + name);
        }
        Job current = current();
        if (current != null && ("queued".equals(current.status()) || "running".equals(current.status()))) {
            throw new IllegalStateException("the " + current.name() + " job is still " + current.status());
        }
        try {
            Path temp = dir.resolve(".request");
            Files.writeString(temp, name + "\n");
            Files.move(temp, dir.resolve("request"), StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            throw new UncheckedIOException("cannot ask demo-control: " + e.getMessage(), e);
        }
        return current();
    }

    /** The job asked for or last run; null if none. */
    public Job current() {
        try {
            Path request = dir.resolve("request");
            if (Files.exists(request)) {
                return new Job(Files.readString(request).trim(), "queued", null, null, null, List.of());
            }
            Path status = dir.resolve("job.json");
            if (!Files.exists(status)) {
                return null;
            }
            JsonNode job = json.readTree(Files.readString(status));
            List<String> log = Files.exists(dir.resolve("job.log"))
                    ? Files.readAllLines(dir.resolve("job.log"), StandardCharsets.UTF_8)
                    : List.of();
            if (log.size() > 300) {
                log = log.subList(log.size() - 300, log.size());
            }
            return new Job(job.path("job").asString(), job.path("status").asString(),
                    job.path("startedAt").asString(null), job.path("finishedAt").asString(null),
                    job.path("exitCode").isNumber() ? job.path("exitCode").asInt() : null, log);
        } catch (IOException | RuntimeException e) {
            return new Job("?", "unknown", null, null, null, List.of(e.getMessage()));
        }
    }
}
