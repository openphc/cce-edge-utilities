package org.openphc.cce.demo.console;

import java.net.URI;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.util.UriComponentsBuilder;

import tools.jackson.databind.JsonNode;

/** The HMIS stubs' API (stubs/hmis-stub/README.md), and ONIX's callers. */
@Component
public class Stubs {

    static final String FLAG_PATH = "/sygnal/deviation/flag";

    private final RestClient client;

    public Stubs() {
        SimpleClientHttpRequestFactory requests = new SimpleClientHttpRequestFactory();
        requests.setConnectTimeout(Duration.ofSeconds(2));
        requests.setReadTimeout(Duration.ofSeconds(15));
        this.client = RestClient.builder().requestFactory(requests).build();
    }

    /** Every referral the stub placed or answered, with the messages sent on it. */
    public JsonNode referrals(String stubUrl) {
        return client.get().uri(stubUrl + "/referrals").retrieve().body(JsonNode.class);
    }

    /** What the stub's ONIX routed to it on one path, oldest first. */
    public JsonNode received(String stubUrl, String path) {
        URI uri = UriComponentsBuilder.fromUriString(stubUrl).path("/received").queryParam("path", path)
                .build().toUri();
        return client.get().uri(uri).retrieve().body(JsonNode.class);
    }

    /** Places a new referral: a scenario of {@code confirm} alone. */
    public JsonNode place(String stubUrl, String scenario) {
        URI uri = UriComponentsBuilder.fromUriString(stubUrl).path("/scenarios/{id}").buildAndExpand(scenario).toUri();
        return client.post().uri(uri).retrieve().body(JsonNode.class);
    }

    /**
     * Sends one message on a referral the seeker's stub placed, from whichever side sends it: the
     * stub sends the provider's through the provider's stub, so that each facility's ONIX signs its own.
     *
     * @return the stub's record of it: {@code ok}, and ONIX's {@code answer}
     */
    public JsonNode send(String stubUrl, String referral, String action, String lifecycleState) {
        Map<String, String> body = new LinkedHashMap<>();
        body.put("action", action);
        if (lifecycleState != null) {
            body.put("lifecycleState", lifecycleState);
        }
        URI uri = UriComponentsBuilder.fromUriString(stubUrl).path("/referrals/{id}/messages")
                .buildAndExpand(referral).toUri();
        return client.post().uri(uri).contentType(MediaType.APPLICATION_JSON).body(body).retrieve()
                .body(JsonNode.class);
    }

    /** Posts a message to an ONIX caller; answers ONIX's acknowledgement. */
    public JsonNode call(String url, JsonNode message) {
        return client.post().uri(URI.create(url)).contentType(MediaType.APPLICATION_JSON).body(message).retrieve()
                .body(JsonNode.class);
    }
}
