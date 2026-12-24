package org.openphc.cce.demo.console;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import tools.jackson.databind.JsonNode;

/**
 * Facility B's page: the referrals B's HMIS received, with the patient, the messages B sent on each,
 * the flags A's edge raised against B, and how little B's own edge does with any of it: it sees the
 * messages and tracks none, since the referral is A's.
 */
@Component
public class ProviderPage {

    public record State(String now, SeekerPage.Source hmis, SeekerPage.Source edge, List<Referral> referrals,
            List<FlagThread> flags, EdgeView edgeView) {
    }

    public record Referral(String id, String receivedAt, String patientName, String patientIdentifier,
            List<SeekerPage.Message> messages) {
    }

    /** A deviation as B received it: its flags in order, and the answers B sent from this page. */
    public record FlagThread(String deviationId, String referral, String type, String severity, String expected,
            String observed, String reportedBy, List<Received> flags, List<FlagAnswers.Answer> answers) {
    }

    public record Received(String reporterStatus, String receivedAt) {
    }

    /** B's edge: what it saw, and that it tracks nothing. */
    public record EdgeView(long events, long notTracked, long enrolments, long deviations) {
    }

    private final ConsoleProperties properties;
    private final Stubs stubs;
    private final JdbcClient edge;
    private final SeekerPage seeker;
    private final FlagAnswers answers;

    public ProviderPage(ConsoleProperties properties, Stubs stubs, @Qualifier("databaseB") JdbcClient edge,
            SeekerPage seeker, FlagAnswers answers) {
        this.properties = properties;
        this.stubs = stubs;
        this.edge = edge;
        this.seeker = seeker;
        this.answers = answers;
    }

    public State state() {
        List<Referral> referrals = new ArrayList<>();
        List<FlagThread> flags = new ArrayList<>();
        SeekerPage.Source hmis = SeekerPage.Source.ok();
        try {
            Map<String, List<SeekerPage.Message>> sent = new LinkedHashMap<>();
            for (JsonNode entry : stubs.referrals(properties.b().stubUrl())) {
                List<SeekerPage.Message> messages = new ArrayList<>();
                for (JsonNode m : entry.path("messages")) {
                    messages.add(new SeekerPage.Message(m.path("action").asString(), text(m, "lifecycleState"),
                            seeker.party(m.path("sentBy").asString()), text(m, "sentAt"), text(m, "answer"),
                            m.path("ok").asBoolean()));
                }
                sent.put(entry.path("referral").path("coordinationId").asString(), messages);
            }
            for (JsonNode confirm : stubs.received(properties.b().stubUrl(), "/beckn/confirm")) {
                JsonNode contract = confirm.path("body").path("message").path("contract");
                String id = contract.path("contractAttributes").path("coordinationId").asString();
                JsonNode patient = patient(contract);
                referrals.add(new Referral(id, text(confirm, "receivedAt"),
                        text(patient.path("descriptor"), "name"),
                        text(patient.path("participantAttributes").path("healthIds").path(0), "value"),
                        sent.getOrDefault(id, List.of())));
            }
            referrals.sort(Comparator.comparing(Referral::receivedAt, Comparator.nullsLast(Comparator.reverseOrder())));
            flags = threads(stubs.received(properties.b().stubUrl(), Stubs.FLAG_PATH), true);
        } catch (RuntimeException e) {
            hmis = SeekerPage.Source.down(e);
        }

        EdgeView view = null;
        SeekerPage.Source edgeSource = SeekerPage.Source.ok();
        try {
            view = edge.sql("""
                    select (select count(*) from matcher_event_log) as events,
                           (select count(*) from matcher_event_log where processing_status = 'ZERO_MATCH') as not_tracked,
                           (select count(*) from protocol_instance) as enrolments,
                           (select count(*) from sygnal_deviation) as deviations
                    """).query((row, n) -> new EdgeView(row.getLong("events"), row.getLong("not_tracked"),
                            row.getLong("enrolments"), row.getLong("deviations"))).single();
        } catch (RuntimeException e) {
            edgeSource = SeekerPage.Source.down(e);
        }
        return new State(Instant.now().toString(), hmis, edgeSource, referrals, flags, view);
    }

    /** The flags received, one thread per deviation, newest deviation first. */
    List<FlagThread> threads(JsonNode received, boolean withAnswers) {
        Map<String, FlagThread> threads = new LinkedHashMap<>();
        for (JsonNode flag : received) {
            JsonNode message = flag.path("body").path("message");
            String id = message.path("id").asString();
            FlagThread thread = threads.computeIfAbsent(id, k -> new FlagThread(id, text(message, "transitionRef"),
                    text(message, "deviationType"), text(message, "severity"),
                    text(message.path("expectedState"), "code"), text(message.path("observedState"), "code"),
                    seeker.party(message.path("reportedBy").path("id").asString()), new ArrayList<>(),
                    withAnswers ? answers.of(id) : List.of()));
            thread.flags().add(new Received(text(message, "reporterStatus"), text(flag, "receivedAt")));
        }
        List<FlagThread> list = new ArrayList<>(threads.values());
        list.sort(Comparator.comparing((FlagThread t) -> t.flags().getFirst().receivedAt()).reversed());
        return list;
    }

    private static JsonNode patient(JsonNode contract) {
        for (JsonNode participant : contract.path("participants")) {
            if ("PATIENT".equals(participant.path("participantAttributes").path("participantRole").asString())) {
                return participant;
            }
        }
        return contract.path("no-patient");
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.path(field);
        return value.isString() ? value.asString() : null;
    }
}
