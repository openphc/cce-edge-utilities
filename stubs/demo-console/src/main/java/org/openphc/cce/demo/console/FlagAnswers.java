package org.openphc.cce.demo.console;

import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClientException;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.node.ObjectNode;

/**
 * B's answers to a flag, sent from B's page: {@code sygnal/deviation/on_flag} through B's ONIX's
 * Sygnal caller, as B's HMIS sends it (sygnal-exchange.md section 3.2). B's stub already acknowledges
 * each new deviation by itself; here B resolves or disputes it later. Kept in memory, for the page.
 */
@Component
public class FlagAnswers {

    static final Set<String> STATUSES = Set.of("ACKNOWLEDGED", "RESOLVED", "DISPUTED");
    static final String ON_FLAG = "sygnal/deviation/on_flag";

    public record Answer(String respondentStatus, String sentAt, boolean ok, String detail) {
    }

    private final ConsoleProperties properties;
    private final Stubs stubs;
    private final Map<String, List<Answer>> sent = new ConcurrentHashMap<>();

    public FlagAnswers(ConsoleProperties properties, Stubs stubs) {
        this.properties = properties;
        this.stubs = stubs;
    }

    public List<Answer> of(String deviationId) {
        return List.copyOf(sent.getOrDefault(deviationId, List.of()));
    }

    public void clear() {
        sent.clear();
    }

    /**
     * Answers the latest flag of a deviation that B received: the report with {@code respondentStatus}
     * set, sender and receiver swapped, {@code receiverUri} at A's Sygnal receiver, and the flag's
     * {@code messageId} and {@code transactionId}, by which Sygnal pairs the two.
     */
    public Answer send(String deviationId, String respondentStatus) {
        if (!STATUSES.contains(respondentStatus)) {
            throw new IllegalArgumentException("not a respondent status: " + respondentStatus);
        }
        JsonNode flag = null;
        for (JsonNode received : stubs.received(properties.b().stubUrl(), Stubs.FLAG_PATH)) {
            if (deviationId.equals(received.path("body").path("message").path("id").asString())) {
                flag = received.path("body");
            }
        }
        if (flag == null) {
            throw new IllegalArgumentException("B received no flag of deviation " + deviationId);
        }
        ObjectNode answer = (ObjectNode) flag.deepCopy();
        ObjectNode context = (ObjectNode) answer.get("context");
        String reporter = context.path("senderId").asString();
        context.put("action", ON_FLAG);
        context.put("senderId", properties.b().participantId());
        context.put("receiverId", reporter);
        context.put("receiverUri", properties.a().onixUrl() + "/sygnal/receiver");
        context.put("timestamp", Instant.now().toString());
        ((ObjectNode) answer.get("message")).put("respondentStatus", respondentStatus);

        Answer result;
        try {
            JsonNode ack = stubs.call(properties.b().onixUrl() + "/sygnal/caller/" + ON_FLAG, answer);
            // ONIX answers {"message": {"status": "ACK"}}; Beckn's form is {"message": {"ack": {"status": "ACK"}}}.
            JsonNode message = ack == null ? null : ack.path("message");
            String status = message == null ? null
                    : message.path("status").isString() ? message.path("status").asString()
                    : message.path("ack").path("status").asString(null);
            result = new Answer(respondentStatus, Instant.now().toString(), "ACK".equals(status),
                    "B's ONIX: " + (status == null ? String.valueOf(ack) : status));
        } catch (RestClientException e) {
            result = new Answer(respondentStatus, Instant.now().toString(), false, "B's ONIX: " + e.getMessage());
        }
        sent.computeIfAbsent(deviationId, k -> new ArrayList<>()).add(result);
        return result;
    }
}
