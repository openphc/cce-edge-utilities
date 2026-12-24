package org.openphc.cce.demo.console;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import tools.jackson.databind.JsonNode;

/**
 * Facility A's page: the referrals A's HMIS placed, the messages on each, and how A's edge tracks it:
 * its steps against the plan's deadlines, the deviations it judged, and the flags it sent.
 */
@Component
public class SeekerPage {

    /** The plan's steps, in the order a referral meets them. */
    static final List<String> STEP_ORDER =
            List.of("placed", "received", "declined", "accepted", "attended", "completed", "cancelled");

    public record State(String now, Source hmis, Source edge, Patient patient, List<Referral> referrals) {
    }

    /** Whether a source answered, and why not. */
    public record Source(boolean up, String error) {
        static Source ok() {
            return new Source(true, null);
        }

        static Source down(RuntimeException e) {
            return new Source(false, e.getClass().getSimpleName() + ": " + e.getMessage());
        }
    }

    public record Patient(String name, String identifier) {
    }

    public record Referral(String id, String placedAt, Tracking tracking, List<Message> messages,
            List<Deviation> deviations) {
    }

    /** The edge's enrolment of the referral; null until the edge has it. */
    public record Tracking(String enrolledAt, String status, String planVersion, List<Step> steps,
            boolean missedShortcut) {
    }

    public record Step(String action, String status, String sla, String due, String done) {
    }

    public record Message(String action, String lifecycleState, String sentBy, String sentAt, String answer,
            boolean ok) {
    }

    public record Deviation(String id, String type, String severity, String step, String expected, String observed,
            String status, String answer, String answeredAt, String escalatedAt, String judgedAt, List<Flag> flags) {
    }

    public record Flag(String receiver, String flag, String status, int attempts, String failure, String createdAt,
            String sentAt) {
    }

    private final ConsoleProperties properties;
    private final Stubs stubs;
    private final JdbcClient edge;

    public SeekerPage(ConsoleProperties properties, Stubs stubs, @Qualifier("databaseA") JdbcClient edge) {
        this.properties = properties;
        this.stubs = stubs;
        this.edge = edge;
    }

    public State state() {
        Map<String, List<Message>> messages = new LinkedHashMap<>();
        Map<String, String> placed = new LinkedHashMap<>();
        Source hmis = Source.ok();
        try {
            for (JsonNode entry : stubs.referrals(properties.a().stubUrl())) {
                String id = entry.path("referral").path("coordinationId").asString();
                List<Message> sent = new ArrayList<>();
                for (JsonNode m : entry.path("messages")) {
                    sent.add(new Message(m.path("action").asString(), text(m, "lifecycleState"),
                            party(m.path("sentBy").asString()), text(m, "sentAt"), text(m, "answer"),
                            m.path("ok").asBoolean()));
                }
                messages.put(id, sent);
                placed.put(id, sent.isEmpty() ? null : sent.getFirst().sentAt());
            }
        } catch (RuntimeException e) {
            hmis = Source.down(e);
        }

        Map<String, Tracking> tracking = new LinkedHashMap<>();
        Map<String, List<Deviation>> deviations = new LinkedHashMap<>();
        Source edgeSource = Source.ok();
        try {
            tracking = tracking();
            deviations = deviations();
        } catch (RuntimeException e) {
            edgeSource = Source.down(e);
        }

        Set<String> ids = new HashSet<>(messages.keySet());
        ids.addAll(tracking.keySet());
        List<Referral> referrals = new ArrayList<>();
        for (String id : ids) {
            Tracking t = tracking.get(id);
            String at = placed.getOrDefault(id, t == null ? null : t.enrolledAt());
            referrals.add(new Referral(id, at, t, messages.getOrDefault(id, List.of()),
                    deviations.getOrDefault(id, List.of())));
        }
        referrals.sort(Comparator.comparing(Referral::placedAt, Comparator.nullsLast(Comparator.reverseOrder())));
        return new State(Instant.now().toString(), hmis, edgeSource,
                new Patient(properties.patient().name(), properties.patient().identifier()), referrals);
    }

    private Map<String, Tracking> tracking() {
        Map<String, List<Step>> steps = new LinkedHashMap<>();
        // The first instance of each step is the plan's, with its deadline; a later one records a state
        // passed through on the way to another.
        edge.sql("""
                select distinct on (s.protocol_instance_id, s.action_id)
                       p.patient_id, s.action_id, s.step_status, s.sla_status, s.due_date, s.completed_at
                  from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
                 order by s.protocol_instance_id, s.action_id, s.created_at, s.id
                """).query(row -> {
                    steps.computeIfAbsent(row.getString("patient_id"), k -> new ArrayList<>())
                            .add(new Step(row.getString("action_id"), row.getString("step_status"),
                                    row.getString("sla_status"), Times.of(row, "due_date"),
                                    Times.of(row, "completed_at")));
                });
        steps.values().forEach(list -> list.sort(Comparator.comparingInt(s -> order(s.action()))));

        Set<String> missable = new HashSet<>(edge.sql("""
                select p.patient_id
                  from step_sla_state_transition t
                  join step_instance s on s.id = t.step_instance_id
                  join protocol_instance p on p.id = s.protocol_instance_id
                 where s.action_id = 'accepted' and s.sla_status = 'OVERDUE' and s.completed_at is null
                   and t.transition_type = 'MISSED_DATE_REACHED' and not t.is_processed
                """).query(String.class).list());

        Map<String, Tracking> tracking = new LinkedHashMap<>();
        edge.sql("""
                select p.patient_id, p.enrolled_at, p.status, d.version
                  from protocol_instance p left join protocol_definition d on d.id = p.protocol_definition_id
                """).query(row -> {
                    String id = row.getString("patient_id");
                    tracking.put(id, new Tracking(Times.of(row, "enrolled_at"), row.getString("status"),
                            row.getString("version"), steps.getOrDefault(id, List.of()), missable.contains(id)));
                });
        return tracking;
    }

    private Map<String, List<Deviation>> deviations() {
        Map<String, List<Flag>> flags = new LinkedHashMap<>();
        edge.sql("""
                select o.sygnal_deviation_id, o.receiver_id, o.payload -> 'message' ->> 'reporterStatus' as flag,
                       o.status, o.attempts, o.failure_reason, o.created_at, o.sent_at
                  from sygnal_outbox o
                 order by o.created_at
                """).query(row -> {
                    flags.computeIfAbsent(row.getString("sygnal_deviation_id"), k -> new ArrayList<>())
                            .add(new Flag(party(row.getString("receiver_id")), row.getString("flag"),
                                    row.getString("status"), row.getInt("attempts"), row.getString("failure_reason"),
                                    Times.of(row, "created_at"), Times.of(row, "sent_at")));
                });

        Map<String, List<Deviation>> deviations = new LinkedHashMap<>();
        edge.sql("""
                select d.id, d.referral_id, d.deviation_type, d.severity, s.action_id, d.expected_state,
                       d.observed_state, d.reporter_status, d.respondent_status, d.respondent_status_at,
                       d.escalated_at, d.created_at
                  from sygnal_deviation d left join step_instance s on s.id = d.step_instance_id
                 order by d.created_at
                """).query(row -> {
                    String id = row.getString("id");
                    deviations.computeIfAbsent(row.getString("referral_id"), k -> new ArrayList<>())
                            .add(new Deviation(id, row.getString("deviation_type"), row.getString("severity"),
                                    row.getString("action_id"), row.getString("expected_state"),
                                    row.getString("observed_state"), row.getString("reporter_status"),
                                    row.getString("respondent_status"), Times.of(row, "respondent_status_at"),
                                    Times.of(row, "escalated_at"), Times.of(row, "created_at"),
                                    flags.getOrDefault(id, List.of())));
                });
        return deviations;
    }

    /** A, B or the centre, by subscriber id. */
    String party(String participantId) {
        if (participantId == null) {
            return null;
        }
        if (participantId.equals(properties.a().participantId())) {
            return "A";
        }
        if (participantId.equals(properties.b().participantId())) {
            return "B";
        }
        if (participantId.equals(properties.centre().participantId())) {
            return "centre";
        }
        return participantId;
    }

    private static int order(String action) {
        int i = STEP_ORDER.indexOf(action);
        return i < 0 ? STEP_ORDER.size() : i;
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.path(field);
        return value.isString() ? value.asString() : null;
    }
}
