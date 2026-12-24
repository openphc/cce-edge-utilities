package org.openphc.cce.demo.console;

import java.time.Instant;
import java.util.List;

import org.springframework.stereotype.Component;

/**
 * The centre's page: the escalations it received, one per deviation, with their closing. The centre
 * answers none (sygnal-exchange.md section 3.3): an edge takes an answer only from the counter-party it
 * flagged.
 */
@Component
public class CentrePage {

    public record State(String now, SeekerPage.Source hmis, List<ProviderPage.FlagThread> escalations) {
    }

    private final ConsoleProperties properties;
    private final Stubs stubs;
    private final ProviderPage provider;

    public CentrePage(ConsoleProperties properties, Stubs stubs, ProviderPage provider) {
        this.properties = properties;
        this.stubs = stubs;
        this.provider = provider;
    }

    public State state() {
        try {
            return new State(Instant.now().toString(), SeekerPage.Source.ok(),
                    provider.threads(stubs.received(properties.centre().stubUrl(), Stubs.FLAG_PATH), false));
        } catch (RuntimeException e) {
            return new State(Instant.now().toString(), SeekerPage.Source.down(e), List.of());
        }
    }
}
