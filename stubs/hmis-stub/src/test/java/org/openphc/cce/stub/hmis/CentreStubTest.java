package org.openphc.cce.stub.hmis;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Path;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ObjectNode;

/**
 * The stub as the centre, with {@code stub.answerFlags} false (sygnal-exchange.md section 3.3): it
 * takes each escalated flag, answers {@code 200} ACK, records it, and sends no {@code on_flag}.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class CentreStubTest {

    private static final String CENTRE = "centre.example.org";
    private static final JsonMapper JSON = JsonMapper.builder().build();
    private static final Path FLAG = Path.of("../../docs/contracts/examples/deviation-flag--accepted-overdue.json");
    private static final MockHttp ONIX = new MockHttp();
    private static final HttpClient HTTP = HttpClient.newHttpClient();

    @LocalServerPort
    int port;

    @DynamicPropertySource
    static void properties(DynamicPropertyRegistry registry) {
        registry.add("stub.participantId", () -> CENTRE);
        registry.add("stub.onixUrl", () -> ONIX.url().toString());
        registry.add("stub.publicOnixUrl", () -> "https://onix.centre.example.org");
        registry.add("stub.counterParty.id", () -> TestProperties.A);
        registry.add("stub.counterParty.publicOnixUrl", () -> TestProperties.A_PUBLIC.toString());
        registry.add("stub.answerFlags", () -> "false");
    }

    @AfterAll
    static void stop() {
        ONIX.close();
    }

    @Test
    void recordsAnEscalatedFlagAndSendsNoOnFlag() throws Exception {
        ObjectNode flag = (ObjectNode) JSON.readTree(FLAG.toFile());
        ((ObjectNode) flag.get("context")).put("receiverId", CENTRE);

        HttpResponse<String> response = post("/sygnal/deviation/flag", flag);

        assertThat(response.statusCode()).isEqualTo(200);
        assertThat(JSON.readTree(response.body()).path("message").path("status").asString()).isEqualTo("ACK");
        JsonNode received = JSON.readTree(get("/received?path=/sygnal/deviation/flag").body());
        assertThat(received).hasSize(1);
        Thread.sleep(500);
        assertThat(ONIX.requests("/sygnal/caller/sygnal/deviation/on_flag")).isEmpty();
    }

    private HttpResponse<String> post(String path, JsonNode body) throws Exception {
        return HTTP.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body.toString())).build(),
                HttpResponse.BodyHandlers.ofString());
    }

    private HttpResponse<String> get(String path) throws Exception {
        return HTTP.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path)).GET().build(),
                HttpResponse.BodyHandlers.ofString());
    }
}
