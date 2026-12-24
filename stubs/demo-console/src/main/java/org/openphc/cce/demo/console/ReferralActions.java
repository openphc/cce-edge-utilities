package org.openphc.cce.demo.console;

import java.util.Map;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import tools.jackson.databind.JsonNode;

/**
 * What each facility's HMIS does to a referral, from its page. A places and cancels; B answers. Every
 * message goes through A's stub, which sends B's through B's stub, so that each facility's own ONIX
 * signs what it sends.
 */
@Component
public class ReferralActions {

    /** A new referral: the stub's scenario of {@code confirm} alone. */
    static final String PLACE = "AT-14";

    /** What B's HMIS can send: the Beckn action and the lifecycle state it reports. */
    public enum ProviderMove {
        RECEIPT("on_confirm", null),
        DECLINE("on_confirm", "PROVIDER_CANCELLED"),
        ACCEPT("on_status", "BOOKING_CONFIRMED"),
        ATTENDED("on_status", "ATTENDED"),
        CLOSE("on_status", "CLOSED"),
        CANCEL("on_status", "CANCELLED");

        final String action;
        final String lifecycleState;

        ProviderMove(String action, String lifecycleState) {
            this.action = action;
            this.lifecycleState = lifecycleState;
        }
    }

    public record Result(boolean ok, String message, String referral) {
    }

    private final ConsoleProperties properties;
    private final Stubs stubs;
    private final JdbcClient edgeA;

    public ReferralActions(ConsoleProperties properties, Stubs stubs, @Qualifier("databaseA") JdbcClient edgeA) {
        this.properties = properties;
        this.stubs = stubs;
        this.edgeA = edgeA;
    }

    public Result place() {
        JsonNode run = stubs.place(properties.a().stubUrl(), PLACE);
        String id = run.path("referral").path("coordinationId").asString();
        return new Result(true, "A placed referral " + id, id);
    }

    public Result cancel(String referral) {
        return sent(stubs.send(properties.a().stubUrl(), referral, "cancel", null), referral);
    }

    public Result provider(String referral, ProviderMove move) {
        return sent(stubs.send(properties.a().stubUrl(), referral, move.action, move.lifecycleState), referral);
    }

    /**
     * The presenter's shortcut of AT-15: brings the MISSED judgement of the referral's overdue
     * acceptance forward to now, in place of the plan's 1-day grace (scripts/acceptance/at-15-missed.sql).
     */
    public Result missedNow(String referral) {
        int moved = edgeA.sql("""
                update step_sla_state_transition t
                   set process_by = now(), next_attempt_at = now()
                  from step_instance s join protocol_instance p on p.id = s.protocol_instance_id
                 where t.step_instance_id = s.id
                   and p.patient_id = :referral
                   and s.action_id = 'accepted'
                   and t.transition_type = 'MISSED_DATE_REACHED'
                   and not t.is_processed
                """).params(Map.of("referral", referral)).update();
        return moved > 0
                ? new Result(true, "A's edge judges the acceptance of " + referral + " missed at its next pass", referral)
                : new Result(false, "No pending MISSED judgement of " + referral + "'s acceptance", referral);
    }

    private static Result sent(JsonNode sent, String referral) {
        boolean ok = sent.path("ok").asBoolean();
        String what = sent.path("action").asString()
                + (sent.path("lifecycleState").isString() ? " " + sent.path("lifecycleState").asString() : "");
        return new Result(ok, what + ": " + sent.path("answer").asString(), referral);
    }
}
